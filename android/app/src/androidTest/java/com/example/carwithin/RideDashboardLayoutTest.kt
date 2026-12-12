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
            bms = AntBmsReading(74.8, 22.4, 1680, 78, 58, 18, false), track = null,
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
}
