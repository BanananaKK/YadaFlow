package com.example.carwithin

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import java.io.ByteArrayOutputStream
import java.net.Inet4Address
import kotlin.concurrent.thread

internal enum class OutputDestination(val title: String) {
    INSTRUMENT("雅迪仪表"), BROWSER("浏览器（HTTP）"),
}

internal enum class BrowserPicture(val label: String) {
    CARLIFE("CarLife"), RIDE("骑行表盘"),
}

internal class BrowserProjection(
    val address: Inet4Address,
    val picture: BrowserPicture,
    private val source: MirrorSession.FrameSource,
    path: String,
    private val onError: (BrowserProjection, String) -> Unit,
) : AutoCloseable {
    private val server = BrowserFrameServer(address, path, fallbackPort = 0)
    val url = server.url
    val port = server.port
    fun viewerCount(): Int = server.viewerCount()
    fun hasFrame(): Boolean = server.hasFrame()

    @Volatile private var running = true
    private var worker: Thread? = null

    fun start() {
        worker = thread(name = "YadaFlow browser encoder", isDaemon = true) { render() }
    }

    private fun render() {
        var bitmap: Bitmap? = null
        try {
            val height = if (picture == BrowserPicture.RIDE) RideDashboardRenderer.HEIGHT else 384
            bitmap = Bitmap.createBitmap(RideDashboardRenderer.WIDTH, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val paint = Paint(Paint.FILTER_BITMAP_FLAG)
            val encoded = ByteArrayOutputStream(51_200)
            var sequence = 0
            while (running) {
                if (source.hasFreshFrame() && source.draw(canvas, paint, sequence)) {
                    encoded.reset()
                    if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 80, encoded)) error("JPEG 编码失败")
                    server.publish(encoded.toByteArray())
                    source.submitted()
                    sequence++
                }
                Thread.sleep(110)
            }
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        } catch (failure: Exception) {
            if (running) onError(this, "浏览器出画失败 · ${failure.message.orEmpty()}")
        } finally {
            bitmap?.recycle()
            source.close()
        }
    }

    override fun close() {
        running = false
        worker?.interrupt()
        server.close()
    }
}
