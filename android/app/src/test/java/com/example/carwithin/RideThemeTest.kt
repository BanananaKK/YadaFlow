package com.example.carwithin

import org.junit.Assert.*
import org.junit.Test

class RideThemeTest {
    @Test fun dashboardAndMLayoutAreIndependent() {
        val base = RideDashboardSettings().withPreset(RideLayout.BMS)
        assertEquals(listOf("M Power", "领航", "F1"), RideTheme.entries.map { it.label })
        val nav = base.copy(theme = RideTheme.NAV, nav = NavConfig(NavWidget.ACCEL, NavWidget.CLOCK))
        val race = nav.copy(theme = RideTheme.F1)
        assertEquals(nav.nav, race.nav)
        assertEquals(race.nav, race.copy(theme = RideTheme.M_POWER).nav)
        assertEquals(base.layout, race.layout)
        assertEquals(RideTheme.F1, race.withPreset(RideLayout.COMMUTE).theme)
    }
    @Test fun navigationPicksSwapInsteadOfDuplicatingWidgets() {
        for (a in NavWidget.entries) for (b in NavWidget.entries) if (a != b) {
            val config = NavConfig(a,b)
            assertEquals(NavConfig(b,a), config.select(b, true))
            assertEquals(NavConfig(b,a), config.select(a, false))
            for (next in NavWidget.entries) for (left in listOf(true,false)) {
                val selected = config.select(next, left)
                assertNotEquals(selected.slotA, selected.slotB)
                assertEquals(next, if (left) selected.slotA else selected.slotB)
            }
        }
        for (preset in NavPreset.entries) assertEquals(preset, NavConfig(preset.a, preset.b).preset)
        assertNull(NavConfig(NavWidget.CLOCK, NavWidget.TEMP).preset)
    }
    @Test fun explicitReplayAndAutomaticPlaybackFollowB52() {
        val m = RideDashboardSettings()
        val nav = m.copy(theme = RideTheme.NAV)
        val f1 = m.copy(theme = RideTheme.F1)
        assertEquals(0L, m.bootDurationMs())
        assertEquals(3000L, nav.bootDurationMs())
        assertEquals(5500L, f1.bootDurationMs())
        assertEquals(3500L, f1.copy(track = TrackConfig(boot = TrackBoot.DIRECT)).bootDurationMs())
        val off = f1.copy(track = TrackConfig(boot = TrackBoot.OFF))
        assertEquals(0L, off.bootDurationMs(false))
        assertEquals(5500L, off.bootDurationMs(true))
    }
    @Test fun stationaryPlaybackStopsOnSpeedOrLossAndNeverRestartsUntilAThemeChange() {
        val boot = RideThemeBoot()
        val nav = RideDashboardSettings(theme = RideTheme.NAV)
        assertEquals(0L, boot.elapsed(nav, 0f, 100))
        assertEquals(500L, boot.elapsed(nav, 2f, 600))
        assertNull(boot.elapsed(nav, 5.1f, 800))
        assertNull(boot.elapsed(nav, 0f, 810))
        val f1 = nav.copy(theme = RideTheme.F1)
        assertEquals(0L, boot.elapsed(f1, 0f, 1_000))
        assertNull(boot.elapsed(f1, null, 1_200))
        assertNull(boot.elapsed(f1, 0f, 1_300))
        boot.reset()
        assertNull(boot.elapsed(nav, null, 2_000))
        assertNull(boot.elapsed(nav, 0f, 2_100))
        boot.reset()
        assertEquals(0L, boot.elapsed(nav, 0f, 3_000))
        assertEquals(2_999L, boot.elapsed(nav, 0f, 5_999))
        assertNull(boot.elapsed(nav, 0f, 6_000))
    }
    @Test fun bootThreeSecondsContainsThirtyMonotonicFrames() {
        val frames = (0L..29L).map { NavIntro.at(it * 100L, null) }
        assertEquals((0..29).toList(), frames.map { it.tick })
        assertEquals(0f, frames[12].slide, .001f)
        assertEquals(1f, frames[22].slide, .001f)
        assertEquals(0f, frames[22].reveal, .001f)
        assertEquals(1f, frames[29].reveal, .001f)
        for ((a,b) in frames.zipWithNext()) {
            assertTrue(a.slide <= b.slide && a.reveal <= b.reveal)
        }
        assertEquals(30, NavIntro.at(3_000L, null).tick)
        assertEquals(30, NavIntro.at(100L, 7f).tick)
        assertEquals(30, NavIntro.at(null, 0f).tick)
    }
    @Test fun allNativeAndCroppedProfilesKeepCardsInsideLogicalFrame() {
        val profiles = listOf(
            RideThemeViewport(InstrumentModel.YADEA_43, 480f, 272f),
            RideThemeViewport(InstrumentModel.YADEA, 800f, 384f),
            RideThemeViewport(InstrumentModel.YADEA_6, 960f, 384f),
            RideThemeViewport(InstrumentModel.YADEA_6, 960f, 288f),
            RideThemeViewport(InstrumentModel.YADEA_7, 1024f, 448f),
            RideThemeViewport(InstrumentModel.YADEA, 672f, 320f),
        )
        for (v in profiles) {
            val a = NavGeometry(v)
            for (box in listOfNotNull(a.map, a.dial, a.turn, a.widgetA, a.widgetB, a.mini, a.eta)) {
                assertTrue(box.w > 0 && box.h > 0)
                assertTrue(box.x >= 0 && box.y >= 0 && box.right <= v.w + .1f && box.bottom <= v.h + .1f)
            }
            assertTrue(a.dial.right < a.map.x)
            if (v.small) {
                assertTrue(a.turn.bottom < a.dial.y)
                assertNull(a.widgetA)
                assertNull(a.widgetB)
            } else {
                assertTrue(a.turn.x > a.map.right)
                assertTrue(a.dial.bottom < a.widgetA!!.y)
                assertTrue(a.turn.bottom < a.widgetB!!.y)
            }
            if (v.five) {
                assertTrue(a.widgetB!!.bottom <= a.eta.y)
                assertTrue(a.widgetA!!.right < v.w / 2f - 56f / v.scale)
                assertTrue(a.eta.x > v.w / 2f + 56f / v.scale)
            }
            if (!v.five && !v.small) {
                assertTrue(a.dial.y * v.scale >= 24f)
                assertTrue((v.w - a.mini!!.right) * v.scale >= 80f)
            }
        }
    }

    @Test fun noStreetOrRouteIsInventedWhenGeometryIsMissing() {
        val cue = checkNotNull(AmapNotice.parse("100米后右转"))
        val withLine = cue.copy(upcoming = listOf(0f to 0f, 0f to 80f))
        fun mode(source: RideGuideMode, fix: Boolean, points: RideNavigationCue? = null) =
            navCanvasMode(RideGuideFrame(source, points), fix, 4)
        assertEquals(NavCanvasMode.NOTICE, mode(RideGuideMode.NOTICE, true, withLine))
        assertEquals(NavCanvasMode.NOTICE, mode(RideGuideMode.NOTICE, false, cue))
        assertEquals(NavCanvasMode.POSITION, mode(RideGuideMode.ROUTE, true, cue))
        assertEquals(NavCanvasMode.ROUTE, mode(RideGuideMode.ROUTE, true, withLine))
        assertEquals(NavCanvasMode.AWAIT, mode(RideGuideMode.ROUTE, false, withLine))
        assertEquals(NavCanvasMode.TRAIL, mode(RideGuideMode.FREE, true))
        assertEquals(NavCanvasMode.OFF_ROUTE, mode(RideGuideMode.OFF_ROUTE, true))
        assertEquals(NavCanvasMode.ARRIVED, mode(RideGuideMode.ARRIVED, false))
    }
}
