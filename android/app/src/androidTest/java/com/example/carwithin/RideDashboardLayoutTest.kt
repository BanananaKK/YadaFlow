package com.example.carwithin

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RideDashboardLayoutTest {
    @Test
    fun twinDocksFitTheInstrumentBandAndLeaveTheParkingIndicatorClear() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val renderer = RideDashboardRenderer(context)
        val reading = RideDashboardReading(
            speed = 36f, dialSpeed = 36f, bearing = 247f, accuracy = 6, altitude = 42, phoneBattery = 87,
            kilometers = 3.4, elapsedSeconds = 165, maximumSpeed = 48f, averageSpeed = 23.1,
            acceleration = emptyList(),
            navigation = RideNavigationCue(RideTurn.LEFT, 38, "测试路",
                listOf(0f to -50f, 0f to 0f), listOf(0f to 0f, 0f to 38f, -40f to 38f)),
            bms = BmsReading(percent = 78, volts = 74.8, amps = 22.4, remaining = 58.0, capacity = null, power = 1680), track = null,
        )
        for (light in listOf(true, false)) {
            val full = Bitmap.createBitmap(RideDashboardRenderer.WIDTH, RideDashboardRenderer.HEIGHT, Bitmap.Config.ARGB_8888)
            val band = Bitmap.createBitmap(RideDashboardRenderer.WIDTH, 384, Bitmap.Config.ARGB_8888)
            try {
                val bandCanvas = Canvas(band).apply { translate(0f, -RideDashboardRenderer.INSTRUMENT_TOP) }
                for (preset in listOf(RideLayout.COMMUTE, RideLayout.SPORT, RideLayout.BMS)) {
                    val settings = RideDashboardSettings().withPreset(preset)
                    renderer.draw(Canvas(full), reading, settings, light)
                    renderer.draw(bandCanvas, reading, settings, light)
                    val background = full.getPixel(0, 0)
                    for (y in 394 until 444) {
                        for (x in 344..456) assertEquals(background, full.getPixel(x, y))
                    }
                    assertNotEquals(background, full.getPixel(45, 442))
                    assertNotEquals(background, full.getPixel(755, 442))
                    assertEquals(full.getPixel(45, 442), band.getPixel(45, 382))
                    assertEquals(full.getPixel(755, 442), band.getPixel(755, 382))
                }
            } finally {
                full.recycle()
                band.recycle()
            }
        }
    }

    @Test
    fun navUsesRealFramesAndClearsTheParkingCutout() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val renderer = RideDashboardRenderer(context)
        val settings = RideDashboardSettings(theme = RideTheme.NAV)
        val data = RideDashboardReading(
            speed = null, dialSpeed = 0f, bearing = null, accuracy = null, altitude = null,
            phoneBattery = null, kilometers = 0.0, elapsedSeconds = 0L, maximumSpeed = 0f,
            averageSpeed = 0.0, acceleration = emptyList(), navigation = null, bms = null, track = null,
            guideMode = RideGuideMode.GPS,
        )
        for (model in InstrumentModel.entries) for (light in listOf(false, true)) {
            val w = model.profile.width()
            val h = model.defaultDisplayArea.contentHeight(model.profile.height())
            fun frame(at: Long?): Bitmap {
                val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                renderer.drawTheme(Canvas(out), data, settings, light, model, w.toFloat(), h.toFloat(), bootMs = at, nowMs = 5_000L)
                return out
            }
            val start = frame(400)
            val second = frame(1600)
            val final = frame(3000)
            val idle = frame(null)
            try {
                org.junit.Assert.assertFalse(start.sameAs(second))
                org.junit.Assert.assertFalse(second.sameAs(idle))
                org.junit.Assert.assertTrue(final.sameAs(idle))
                if (model == InstrumentModel.YADEA) {
                    for (bitmap in listOf(start, second, final)) {
                        val deck = bitmap.getPixel(400, 383)
                        for (x in 344 until 456) for (y in 354 until 384) assertEquals(deck, bitmap.getPixel(x, y))
                    }
                }
            } finally {
                start.recycle(); second.recycle(); final.recycle(); idle.recycle()
            }
        }
    }
}
