package com.example.carwithin

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.location.Location
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** Execute on an Android device/emulator: the same drawTheme path as RideHome and projection.
 * All GPS fixtures are in-memory inputs to this test only; no provider is registered. */
@RunWith(AndroidJUnit4::class)
class TrackFrameTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val renderer = RideDashboardRenderer(context)
    private val settings = RideDashboardSettings(theme = RideTheme.F1)
    private val idle = RideDashboardReading(null, 0f, null, null, null, null,
        0.0, 0L, 0f, 0.0, emptyList(), null, null, null)

    @Test fun offlinePreviewAnimatesThenMatchesIdleAtEachPhysicalSize() {
        for (model in InstrumentModel.entries) {
            val w = model.defaultDisplayArea.contentWidth(model.profile.width())
            val h = model.defaultDisplayArea.contentHeight(model.profile.height())
            val still = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val replay = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            try {
                for (day in listOf(false, true)) for (mode in listOf(TrackBoot.LIGHTS, TrackBoot.DIRECT)) {
                    val cfg = settings.copy(track = TrackConfig(boot = mode))
                    fun frame(out: Bitmap, t: Long?) {
                        val canvas = Canvas(out)
                        renderer.drawTheme(canvas, idle, cfg, day, model, w.toFloat(), h.toFloat(),
                            bootMs = t, nowMs = 10000 + (t ?: 0L))
                        assertEquals(1, canvas.saveCount)
                        assertEquals(255, Color.alpha(out.getPixel(w / 2, h / 2)))
                    }
                    frame(still, null)
                    for (time in listOf(200L, 800L, 1600L, cfg.bootDurationMs() - 1500L)) {
                        frame(replay, time)
                        assertFalse("$model $mode $day $time", still.sameAs(replay))
                    }
                    frame(replay, cfg.bootDurationMs())
                    assertTrue(still.sameAs(replay))
                }
            } finally {
                still.recycle(); replay.recycle()
            }
        }
    }

    @Test fun onlyFreshAndRisingGpsCanMakeTheLanesMove() {
        val a = Bitmap.createBitmap(800, 384, Bitmap.Config.ARGB_8888)
        val b = Bitmap.createBitmap(800, 384, Bitmap.Config.ARGB_8888)
        fun paint(image: Bitmap, time: Long, fixTime: Long, kmh: Float) {
            val fix = Location("unit-test").apply {
                elapsedRealtimeNanos = fixTime * 1_000_000
                speed = kmh / 3.6f
                speedAccuracyMetersPerSecond = .07f
                accuracy = 4f
            }
            val reading = idle.copy(speed = kmh, accuracy = 4, trackFix = fix)
            renderer.drawTheme(Canvas(image), reading, settings, false,
                InstrumentModel.YADEA, 800f, 384f, nowMs = time)
        }
        try {
            paint(a, 1000, 1000, 15f)
            paint(b, 1100, 1000, 15f)
            assertTrue(a.sameAs(b))
            paint(a, 1300, 1300, 16.5f)
            paint(a, 1600, 1600, 18f)
            paint(b, 1700, 1600, 18f)
            assertFalse(a.sameAs(b))
            paint(a, 1900, 1900, 17f)
            paint(b, 2000, 1900, 17f)
            assertTrue(a.sameAs(b))
            paint(a, 3500, 1900, 17f)
            assertTrue(a.sameAs(b))
        } finally {
            a.recycle(); b.recycle()
        }
    }
}

