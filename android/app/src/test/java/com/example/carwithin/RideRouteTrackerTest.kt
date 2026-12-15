package com.example.carwithin

import org.junit.Assert.*
import org.junit.Test

class RideRouteTrackerTest {
    private val origin = RideCoordinate(113.0, 23.0)
    private val corner = RideCoordinate(113.0, 23.00054)
    private val destination = RideCoordinate(113.0005, 23.00054)
    private val away = RideCoordinate(113.01, 23.01)
    private val route = RideRoute(listOf(
        RideRouteStep(listOf(origin, corner), RideTurn.RIGHT, "示例路"),
        RideRouteStep(listOf(corner, destination), null, "终点路"),
    ), 120)
    private val notice = checkNotNull(AmapNotice.parse("前方80米后左转"))
    private fun tracking(at: Long = 1_000L) = RideRouteTracker().apply {
        start(route, "目的地", RideRouteFix(origin, at), at)
    }
    private fun RideRouteTracker.frame(at: Long, gps: Boolean = true) =
        display(at, gps) { error("an internal route must not fall back to external notifications") }

    @Test fun expiryFollowsElapsedTimeWithExactBoundaries() {
        assertTrue(rideDataFresh(1_000, 6_000))
        assertFalse(rideDataFresh(1_000, 6_001))
        assertFalse(rideDataFresh(1_001, 1_000))
        assertFalse(rideDataFresh(-1, 0))
        assertTrue(rideDataFresh(1_000, 16_000, AMAP_NOTICE_TTL_MS))
        assertFalse(rideDataFresh(1_000, 16_001, AMAP_NOTICE_TTL_MS))
    }

    @Test fun frozenCallbacksDoNotLeaveDirectionDistanceOrGeometry() {
        val t = tracking()
        val fresh = t.frame(6_000)
        assertTrue(fresh.canDrawRoute)
        assertEquals(60, fresh.cue!!.distanceMeters)
        assertEquals(RideTurn.RIGHT, fresh.cue.turn)
        val stale = t.frame(6_001)
        assertEquals(RideGuideMode.GPS, stale.mode)
        assertNull(stale.cue)
        assertFalse(stale.canDrawRoute)
        assertFalse(stale.canDrawTrail(90))
    }

    @Test fun currentDashboardMustAlsoHaveAFixAndFreshFixCanRestoreGuidance() {
        val t = tracking()
        assertNull(t.frame(1_500, false).cue)
        assertEquals(RideGuideMode.GPS, t.frame(8_000).mode)
        assertFalse(t.update(RideRouteFix(RideCoordinate(113.0, 23.00027), 8_100), 8_100))
        assertEquals(30, t.frame(8_100).cue!!.distanceMeters)
    }

    @Test fun slowHttpResponseDoesNotResurrectAnExpiredOrigin() {
        val t = RideRouteTracker()
        t.start(route, "目的地", RideRouteFix(origin, 1_000), 7_000)
        assertEquals(RideGuideMode.GPS, t.frame(7_000).mode)
        assertNull(t.frame(7_000).cue)
        t.update(RideRouteFix(origin, 7_001), 7_001)
        assertTrue(t.frame(7_001).canDrawRoute)
    }

    @Test fun newRouteMatchesActualLatestFixRatherThanBlindlyStartingAtZero() {
        val t = RideRouteTracker()
        t.start(route, "目的地", RideRouteFix(RideCoordinate(113.0, 23.00027), 1_000), 1_010)
        assertEquals(30, t.frame(1_010).cue!!.distanceMeters)
        t.start(route, "目的地", RideRouteFix(away, 1_020), 1_020)
        assertNull(t.frame(1_020).cue)
    }

    @Test fun staleFutureAndOutOfOrderFixesCannotAdvanceOrRefreshTheRoute() {
        val t = tracking()
        for ((at, now) in listOf(900L to 1_001L, 2_000L to 1_002L, 1_000L to 1_003L, 1_100L to 7_000L)) {
            assertFalse(t.update(RideRouteFix(destination, at), now))
        }
        assertEquals(RideGuideMode.ROUTE, t.mode)
        assertNull(t.frame(7_000).cue)
    }

    @Test fun arrivalClearsAllRouteFieldsAndCannotBeRevivedByMovement() {
        val t = tracking()
        assertFalse(t.update(RideRouteFix(destination, 2_000), 2_000))
        assertEquals(RideGuideMode.ARRIVED, t.frame(2_001).mode)
        assertNull(t.frame(2_001).cue)
        assertFalse(t.frame(2_001).canDrawRoute)
        assertFalse(t.update(RideRouteFix(origin, 7_800), 7_800))
        assertEquals(RideGuideMode.ARRIVED, t.frame(7_900, false).mode)
        t.stop()
        assertEquals(RideGuideMode.FREE, t.display(8_000, true) { null }.mode)
    }

    @Test fun offRouteSuspendsImmediateGuidanceAndTriggersOnlyOneConfirmedReplan() {
        val t = tracking()
        assertFalse(t.update(RideRouteFix(away, 2_000), 2_000))
        assertNull(t.frame(2_000).cue)
        assertEquals(RideGuideMode.MATCHING, t.frame(2_000).mode)
        assertFalse(t.update(RideRouteFix(away, 3_000), 3_000))
        assertTrue(t.update(RideRouteFix(away, 4_000), 4_000))
        assertEquals(RideGuideMode.REROUTING, t.frame(4_000).mode)
        assertFalse(t.update(RideRouteFix(away, 4_500), 4_500))
        t.replanFailed()
        assertFalse(t.update(RideRouteFix(away, 5_000), 5_000))
        assertEquals(RideGuideMode.OFF_ROUTE, t.frame(5_000).mode)
        assertNull(t.frame(5_000).cue)
        assertFalse(t.update(RideRouteFix(away, 18_999), 18_999))
        assertTrue(t.update(RideRouteFix(away, 19_000), 19_000))
    }

    @Test fun validRematchAfterDepartureRestartsTheCounter() {
        val t = tracking()
        t.update(RideRouteFix(away, 2_000), 2_000)
        t.update(RideRouteFix(away, 2_100), 2_100)
        t.update(RideRouteFix(origin, 2_200), 2_200)
        assertTrue(t.frame(2_200).canDrawRoute)
        assertFalse(t.update(RideRouteFix(away, 2_300), 2_300))
        assertEquals(RideGuideMode.MATCHING, t.mode)
    }

    @Test fun notificationRemainsTextOnlyWithOrWithoutGpsAndExpiresAfter15Seconds() {
        val t = RideRouteTracker()
        for (gps in listOf(true, false)) {
            val active = t.display(16_000, gps) { notice.takeIf { rideDataFresh(1_000, 16_000, AMAP_NOTICE_TTL_MS) } }
            assertEquals(RideGuideMode.NOTICE, active.mode)
            assertEquals(80, active.cue!!.distanceMeters)
            assertFalse(active.canDrawRoute)
            assertFalse(active.canDrawTrail(100))
            val expired = t.display(16_001, gps) { notice.takeIf { rideDataFresh(1_000, 16_001, AMAP_NOTICE_TTL_MS) } }
            assertEquals(if (gps) RideGuideMode.FREE else RideGuideMode.GPS, expired.mode)
            assertNull(expired.cue)
        }
    }

    @Test fun blankMapAndShortTrailsDoNotDrawAMarker() {
        assertFalse(RideGuideFrame(RideGuideMode.ROUTE, notice).canDrawRoute)
        assertFalse(RideGuideFrame(RideGuideMode.NOTICE, route.cue(1.0, "终点")).canDrawRoute)
        assertFalse(RideGuideFrame().canDrawTrail(1))
        assertTrue(RideGuideFrame().canDrawTrail(2))
        assertFalse(RideGuideFrame(RideGuideMode.GPS).canDrawTrail(2))
    }
}
