package com.example.carwithin

import org.junit.Assert.*
import org.junit.Test

class TrackF1Test {
    private fun TrackRiseGate.fix(ms: Long, kmh: Double, error: Double = .08) =
        push(ms, kmh, error, 5.0, ms)

    @Test fun lightsAndDirectUseDifferentB52TimelinesAndRespectDisabledAutoplay() {
        val a = TrackBoot.LIGHTS
        val b = TrackBoot.DIRECT
        assertNull(a.frame(null))
        assertNull(b.frame(-1L))
        assertEquals(24, a.frame(2499))
        assertEquals(25, a.frame(2500))
        assertEquals(33, a.frame(3300))
        assertEquals(54, a.frame(5499))
        assertNull(a.frame(5500))
        assertEquals(4, b.frame(499))
        assertEquals(25, b.frame(500))
        assertEquals(33, b.frame(1300))
        assertEquals(54, b.frame(3499))
        assertNull(b.frame(3500))
        val settings = RideDashboardSettings(theme = RideTheme.F1, track = TrackConfig(boot = TrackBoot.OFF))
        assertEquals(0L, settings.bootDurationMs(manual = false))
        assertEquals(5500L, settings.bootDurationMs(manual = true))
        assertNull(RideThemeBoot().elapsed(settings, 0f, 1000))
        assertNull(RideThemeBoot().elapsed(settings.copy(track = TrackConfig()), 6f, 1000))
    }

    @Test fun risingRequiresTwoNewSamplesAndCruiseFadesIn230ms() {
        val gate = TrackRiseGate()
        gate.fix(0, 15.0)
        gate.fix(300, 16.5)
        repeat(12) { gate.fix(300, 16.5) }
        assertEquals(0f, gate.level(490), 0f)
        gate.fix(600, 18.0)
        assertTrue(gate.level(600) in .40f.. .43f)
        assertEquals(1f, gate.level(680), .001f)
        gate.fix(900, 18.0)
        assertTrue(gate.level(900) in .55f.. .58f)
        assertEquals(0f, gate.level(1031), 0f)
        repeat(5) { gate.fix(1200 + it * 300L, 18.0) }
        assertEquals(0f, gate.level(2400), 0f)
    }

    @Test fun badAccuracyBrakeStaleCrawlAndSingleSpikeImmediatelyClose() {
        fun armed() = TrackRiseGate().apply {
            fix(0, 15.0); fix(300, 16.5); fix(600, 18.0)
            assertEquals(1f, level(700), .001f)
        }
        for (speed in listOf(0.0, 1.9, 17.0, 40.0, Double.NaN)) {
            val gate = armed()
            gate.fix(900, speed)
            assertEquals(0f, gate.level(900), 0f)
        }
        assertEquals(0f, armed().level(1171), 0f)
        assertEquals(0f, armed().level(1900), 0f)
        for ((error, horizontal, now) in listOf(Triple(1.1, 3.0, 900L),
            Triple(.1, 31.0, 900L), Triple(.1, 3.0, 1351L), Triple(-1.0, 3.0, 900L))) {
            val gate = armed()
            gate.push(900, 19.6, error, horizontal, now)
            assertEquals(0f, gate.level(now), 0f)
        }
    }

    @Test fun noiseLimitedSlowGpsAndLossOfFixDoNotReopenOnRepaint() {
        val gate = TrackRiseGate()
        gate.fix(0, 12.0, .90)
        gate.fix(300, 13.2, .90)
        gate.fix(600, 14.4, .90)
        assertEquals(0f, gate.level(690), 0f)
        gate.reset()
        gate.fix(1000, 13.0)
        gate.fix(2000, 17.0)
        assertEquals(0f, gate.level(2050), 0f)
        gate.fix(3000, 21.0)
        assertEquals(1f, gate.level(3150), .001f)
        assertEquals(0f, gate.level(4251), 0f)
        gate.fix(4300, 24.0)
        assertEquals(0f, gate.level(4320), 0f)
    }

    @Test fun slotsDoNotOverlapAndFactoryPIsKeptClear() {
        val cases = listOf(
            Triple(InstrumentModel.YADEA_43, 480f, 272f),
            Triple(InstrumentModel.YADEA, 800f, 384f),
            Triple(InstrumentModel.YADEA_6, 960f, 288f),
            Triple(InstrumentModel.YADEA_6, 960f, 384f),
            Triple(InstrumentModel.YADEA_7, 1024f, 448f))
        for ((model, width, height) in cases) {
            val g = TrackGeometry(model, width, height)
            assertTrue(g.slotX.first() >= 0)
            assertTrue(g.slotX.last() + g.slotWidth <= g.w)
            for (i in 0..2) assertTrue(g.slotX[i] + g.slotWidth < g.slotX[i + 1])
            assertTrue(g.cx - g.digitsWidth / 2 > g.left + g.leftW)
            assertTrue(g.cx + g.digitsWidth / 2 < g.right)
            assertTrue(g.right + g.rightW <= g.w)
            if (model == InstrumentModel.YADEA) {
                assertTrue(g.slotX[1] + g.slotWidth < 344f)
                assertTrue(g.slotX[2] > 456f)
            }
        }
    }
}

