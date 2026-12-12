package com.example.carwithin

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.SystemClock
import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.io.IOException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketTimeoutException

/** Converts the current frame source into the instrument's JPEG transport. */
internal class YadeaSession(
    private val route: P2pController.Route,
    private val profile: StreamProfile,
    private val source: MirrorSession.FrameSource,
    private val listener: MirrorSession.Listener,
) {
    @Volatile private var stopped = false
    private var timing: YadeaSessionTiming? = null
    private var transportProgress = "TCP 建链"
    private var bitmap: Bitmap? = null
    private var frameCanvas: Canvas? = null
    private var jpeg: ByteArray? = null
    private val encoded = ByteArrayOutputStream(51_200)
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)

    fun stop() { stopped = true }

    fun run() {
        var reason: String? = null
        try {
            for (attempt in 0..MAX_RETRIES) {
                if (stopped) break
                timing = null
                transportProgress = "等待画面"
                try {
                    if (!waitForSource()) break
                    transportProgress = "TCP 建链"
                    stream()
                    break
                } catch (failure: Exception) {
                    if (stopped) break
                    val detail = "${failure.message ?: failure.javaClass.simpleName} · $transportProgress"
                    val retry = timing?.canReconnect(failure, SystemClock.elapsedRealtime()) == true
                    if (retry && attempt < MAX_RETRIES) {
                        listener.stats("雅迪控制连接已断开，正在重连")
                        listener.log("雅迪自动重连 ${attempt + 1}/$MAX_RETRIES · $detail")
                        Thread.sleep(400L * (attempt + 1))
                    } else {
                        reason = if (failure is EOFException) {
                            "仪表已结束投屏 · 若雅迪智行正在导航或投屏，请先结束，再手动启动 YadaFlow · $transportProgress"
                        } else {
                            "雅迪投屏失败 · $detail"
                        }
                        listener.log(reason)
                        break
                    }
                }
            }
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        } finally {
            bitmap?.recycle()
            source.close()
            listener.finished(reason)
        }
    }

    private fun waitForSource(): Boolean {
        val deadline = SystemClock.elapsedRealtime() + 5000L
        while (!stopped && jpeg == null && !source.hasFreshFrame()) {
            check(SystemClock.elapsedRealtime() < deadline) { "等待可投送画面超时" }
            Thread.sleep(20L)
        }
        return !stopped
    }

    private fun stream() {
        Socket().use { control ->
            DatagramSocket(null).use { video ->
                if (stopped) return
                route.network()?.bindSocket(control)
                route.network()?.bindSocket(video)
                control.bind(InetSocketAddress(route.local(), 0))
                video.bind(InetSocketAddress(route.local(), 0))
                control.connect(InetSocketAddress(route.remote(), YadeaProtocol.CONTROL_PORT), 3000)
                transportProgress = "已连接 TCP，等待仪表应答"
                if (stopped) return
                video.connect(route.remote(), YadeaProtocol.IMAGE_PORT)
                control.soTimeout = 20
                control.tcpNoDelay = true
                val input = control.getInputStream()
                val output = control.getOutputStream()
                val incoming = ByteArray(4096)
                val parser = YadeaProtocol.Reader()
                var width = profile.width()
                var height = profile.height()
                var fps = profile.fps()
                var negotiated = false
                var sent = 0
                var nextFrame = 0L
                var lastSentAt = 0L
                val clock = YadeaSessionTiming(SystemClock.elapsedRealtime())
                timing = clock
                val loggedControls = mutableSetOf<String>()

                output.write(YadeaProtocol.startup())
                listener.stats("等待雅迪仪表回应…")
                listener.log("雅迪控制 TCP 8888 · JPEG UDP 8889 · ${route.remote().hostAddress}")
                try {
                    while (!stopped) {
                        val count = try { input.read(incoming) } catch (_: SocketTimeoutException) { 0 }
                        if (count < 0) throw EOFException("仪表关闭了控制连接")
                        if (count > 0) parser.accept(incoming, count) { message ->
                            val payload = message.payload()
                            if (message.type() == YadeaProtocol.NAV_REPLY && payload.size >= 8) {
                                val size = java.nio.ByteBuffer.wrap(payload)
                                val w = size.short.toInt() and 0xffff
                                val h = size.short.toInt() and 0xffff
                                if (w in 320..1920 && h in 160..1080) {
                                    width = w
                                    height = h
                                }
                                fps = (payload[7].toInt() and 255).takeIf { it in 1..30 } ?: profile.fps()
                                if (!negotiated) {
                                    listener.log("雅迪仪表已应答 · ${width}×${height} · $fps FPS")
                                    if (sent == 0) transportProgress = "仪表已应答，首帧尚未发出"
                                    clock.beginOutput(SystemClock.elapsedRealtime())
                                }
                                negotiated = true
                            } else if (message.type() != YadeaProtocol.NAV_REPLY) {
                                val token = YadeaControls.token(message.type(), payload)
                                if (loggedControls.size < 48 && loggedControls.add(token)) listener.log("仪表上行 $token")
                            }
                        }
                        if (stopped) break
                        val now = SystemClock.elapsedRealtime()
                        val readyForFrame = clock.canSendFrame(now)
                        if (clock.takeHeartbeat(now)) output.write(YadeaProtocol.heartbeat())
                        if (!readyForFrame || now < nextFrame) continue
                        nextFrame = now + (1000L + fps - 1) / fps
                        val fresh = source.hasFreshFrame()
                        if (sent > 0 && !fresh && now - lastSentAt < 500L) continue
                        val frame = jpegFor(width, height, fps, sent, fresh) ?: continue
                        if (stopped) break
                        var packets = 0
                        YadeaProtocol.image(frame, sent, { System.currentTimeMillis().toInt() }) { packet ->
                            video.send(DatagramPacket(packet, packet.size))
                            packets++
                            if (frame.size > 20 * YadeaProtocol.CHUNK_SIZE && packets % 8 == 0 &&
                                packets * YadeaProtocol.CHUNK_SIZE < frame.size) {
                                Thread.sleep(0L, 500_000)
                            }
                        }
                        lastSentAt = now
                        clock.frameSent(now)
                        if (sent++ == 0) {
                            val mode = if (negotiated) "仪表已应答" else "默认参数试发"
                            listener.log("雅迪首帧已发送 · ${width}×${height} · ${frame.size}B / $packets 包 · 实际画面")
                            listener.stats("雅迪 ${width}×${height} · 手机已发送画面 · $mode")
                        }
                        transportProgress = "已发 $sent 帧"
                    }
                } finally {
                    if (stopped) runCatching { output.write(YadeaProtocol.end()) }
                }
            }
        }
    }

    private fun jpegFor(width: Int, height: Int, fps: Int, sequence: Int, fresh: Boolean): ByteArray? {
        val previous = bitmap
        if (previous?.width != width || previous.height != height) {
            previous?.recycle()
            val picture = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            bitmap = picture
            frameCanvas = Canvas(picture)
            jpeg = null
        }

        val cached = jpeg
        if (!fresh && cached != null) return cached
        val canvas = checkNotNull(frameCanvas)
        val nativeRide = (source as? InstrumentRideFrameSource)?.forNegotiatedSize(width, height)
        val drawn = if (source is CalibrationFrameSource) {
            source.drawOutput(canvas, paint, sequence, width, height, fps)
        } else if (nativeRide != null) {
            nativeRide.draw(canvas, paint, sequence)
        } else {
            val viewport = yadeaViewport(width, height, profile.width(), profile.height())
            val saved = canvas.save()
            try {
                if (viewport.offsetX > 0f || viewport.offsetY > 0f) canvas.drawColor(Color.BLACK)
                canvas.translate(viewport.offsetX, viewport.offsetY)
                canvas.scale(viewport.scale, viewport.scale)
                canvas.clipRect(0, 0, profile.width(), profile.height())
                source.draw(canvas, paint, sequence)
            } finally {
                canvas.restoreToCount(saved)
            }
        }
        if (!drawn) return cached
        val frame = checkNotNull(bitmap)
        var quality = profile.jpegQuality()
        do {
            encoded.reset()
            if (!frame.compress(Bitmap.CompressFormat.JPEG, quality, encoded)) error("JPEG 编码失败")
            quality -= 10
        } while (encoded.size() > 51_200 && quality >= 30)
        source.submitted()
        if (encoded.size() > YadeaProtocol.MAX_JPEG) return cached
        return encoded.toByteArray().also { jpeg = it }
    }

    private companion object {
        const val MAX_RETRIES = 3
    }
}

internal data class YadeaViewport(val scale: Float, val offsetX: Float, val offsetY: Float)

/** Uniform aspect-preserving placement so non-800x384 negotiated clusters never stretch frames. */
internal fun yadeaViewport(
    targetWidth: Int,
    targetHeight: Int,
    logicalWidth: Int,
    logicalHeight: Int,
): YadeaViewport {
    val scale = minOf(targetWidth.toFloat() / logicalWidth, targetHeight.toFloat() / logicalHeight)
    val offsetX = (targetWidth - logicalWidth * scale) / 2f
    val offsetY = (targetHeight - logicalHeight * scale) / 2f
    return YadeaViewport(scale, offsetX, offsetY)
}

/** Monotonic control timing. Recovery is only useful after output has become stable. */
internal class YadeaSessionTiming(private val startedAt: Long) {
    private var nextHeartbeatAt = startedAt + 1000L
    private var outputStarted = false
    private var firstFrameAt: Long? = null

    fun beginOutput(now: Long) {
        if (!outputStarted) {
            outputStarted = true
            nextHeartbeatAt = now
        }
    }

    fun canSendFrame(now: Long): Boolean {
        if (!outputStarted && now - startedAt >= 4000L) beginOutput(now)
        return outputStarted
    }

    fun takeHeartbeat(now: Long): Boolean {
        if (now < nextHeartbeatAt) return false
        nextHeartbeatAt = now + 1000L
        return true
    }

    fun frameSent(now: Long) {
        if (firstFrameAt == null) firstFrameAt = now
    }

    fun canReconnect(failure: Exception, now: Long): Boolean {
        val first = firstFrameAt ?: return false
        // A remote FIN explicitly ends the projection, including when another app takes over.
        return failure is IOException && failure !is EOFException && now - first >= 3000L
    }
}
