package com.example.carwithin

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF

internal enum class InstrumentModel(
    val title: String,
    val profile: StreamProfile,
    val defaultDisplayArea: OutputDisplayArea = OutputDisplayArea(),
) {
    YADEA_43("4.3 寸·测试", StreamProfile.yadea43()),
    YADEA("5 寸", StreamProfile.yadea5()),
    // Aligned with iOS sixInch navDefaultArea (936x368 logical viewport, matching RideThemeViewport).
    YADEA_6("6 寸·测试", StreamProfile.yadea6(), OutputDisplayArea(left = 12, right = 12, top = 8, bottom = 8)),
    YADEA_7("7 寸·测试", StreamProfile.yadea7());

    fun carLifeCanvas(area: OutputDisplayArea): Pair<Int, Int> {
        if (this == YADEA) return profile.width() to profile.height()
        val width = area.contentWidth(profile.width())
        val height = area.contentHeight(profile.height())
        return (width - width % 2) to (height - height % 2)
    }

    companion object {
        fun wideRideModel(width: Int, height: Int): InstrumentModel? = when {
            width == YADEA_6.profile.width() && height == YADEA_6.profile.height() -> YADEA_6
            width == YADEA_7.profile.width() && height == YADEA_7.profile.height() -> YADEA_7
            else -> null
        }
    }
}

internal class InstrumentRideFrameSource(
    private val selectedModel: InstrumentModel,
    private val frames: Map<InstrumentModel, MirrorSession.FrameSource>,
) : MirrorSession.FrameSource {
    override fun draw(canvas: Canvas, paint: Paint, frame: Int): Boolean =
        frames.getValue(selectedModel).draw(canvas, paint, frame)

    fun forNegotiatedSize(width: Int, height: Int): MirrorSession.FrameSource? =
        InstrumentModel.wideRideModel(width, height)?.let(frames::get)
}

/** The decoder owns its input bitmap. Copy once only for an active instrument output. */
internal class VideoPreview {
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private var bitmap: Bitmap? = null
    private var serial = 0L

    @Synchronized
    fun update(frame: Bitmap) {
        val previous = bitmap
        val target = if (previous?.width == frame.width && previous.height == frame.height) {
            previous
        } else {
            previous?.recycle()
            Bitmap.createBitmap(frame.width, frame.height, Bitmap.Config.ARGB_8888).also { bitmap = it }
        }
        Canvas(target).drawBitmap(frame, 0f, 0f, paint)
        serial++
    }

    @Synchronized
    fun clear() {
        bitmap?.recycle()
        bitmap = null
        serial++
    }

    fun source(
        profile: StreamProfile,
        displayArea: OutputDisplayArea,
        scale: StreamProfile.Scale = profile.scale(),
    ): MirrorSession.FrameSource = object : MirrorSession.FrameSource {
        private var drawn = -1L
        private var fresh = false
        private var updates = 0L
        private val area = RectF()

        override fun draw(canvas: Canvas, paint: Paint, frame: Int): Boolean = synchronized(this@VideoPreview) {
            val picture = bitmap ?: return@synchronized false
            val usableWidth = displayArea.contentWidth(profile.width())
            val usableHeight = displayArea.contentHeight(profile.height())
            val bounds = profile.rect(picture.width, picture.height, usableWidth, usableHeight, scale)
            area.set(displayArea.left + bounds[0], displayArea.top + bounds[1],
                displayArea.left + bounds[2], displayArea.top + bounds[3])
            canvas.drawColor(Color.BLACK)
            canvas.save()
            canvas.clipRect(displayArea.left, displayArea.top, profile.width() - displayArea.right, profile.height() - displayArea.bottom)
            canvas.drawBitmap(picture, null, area, this@VideoPreview.paint)
            canvas.restore()
            if (drawn != serial) {
                drawn = serial
                fresh = true
                updates++
            }
            true
        }

        override fun hasFreshFrame(): Boolean = synchronized(this@VideoPreview) {
            bitmap != null && (drawn != serial || fresh)
        }
        override fun freshFrame() = fresh
        override fun freshFrames() = updates
        override fun submitted() { fresh = false }
    }
}

internal class CalibrationFrameSource(
    private val profile: StreamProfile,
    @Volatile var displayArea: OutputDisplayArea,
) : MirrorSession.FrameSource {
    private val bounds = RectF()

    override fun draw(canvas: Canvas, paint: Paint, frame: Int): Boolean =
        drawOutput(canvas, paint, frame, profile.width(), profile.height(), profile.fps())

    fun drawOutput(canvas: Canvas, paint: Paint, frame: Int, width: Int, height: Int, fps: Int): Boolean {
        val area = displayArea
        val viewport = yadeaViewport(width, height, profile.width(), profile.height())
        bounds.set(
            viewport.offsetX + area.left * viewport.scale,
            viewport.offsetY + area.top * viewport.scale,
            viewport.offsetX + (profile.width() - area.right) * viewport.scale,
            viewport.offsetY + (profile.height() - area.bottom) * viewport.scale,
        )
        TestPattern.draw(canvas, paint, frame, fps, width, height, bounds)
        return true
    }
}

internal class InstrumentOutput(
    route: P2pController.Route,
    profile: StreamProfile,
    preview: VideoPreview?,
    displayArea: OutputDisplayArea,
    videoScale: StreamProfile.Scale,
    dashboard: MirrorSession.FrameSource?,
    onStatus: (String) -> Unit,
    onLog: (String) -> Unit,
    onFinished: (String?) -> Unit,
) {
    private val calibration = if (preview == null && dashboard == null) CalibrationFrameSource(profile, displayArea) else null
    private val frames = dashboard ?: preview?.source(profile, displayArea, videoScale) ?: checkNotNull(calibration)
    private val session = MirrorSession(route, profile, frames, object : MirrorSession.Listener {
        override fun log(message: String) {
            if (!message.startsWith("FPS：") && !message.startsWith("手机耗时") &&
                !message.startsWith("新来源帧") && !message.startsWith("封包/发送") &&
                !message.startsWith("节奏：")) onLog(message)
        }
        override fun stats(message: String) = onStatus(message)
        override fun finished() = onFinished(null)
        override fun finished(reason: String?) = onFinished(reason)
    })

    fun previewCalibration(area: OutputDisplayArea) {
        calibration?.displayArea = area
    }

    fun run() = session.run()
    fun stop() = session.stop()

    companion object {
        const val WIDTH = 848
        const val HEIGHT = 480
        const val FPS = 20
    }
}
