package com.example.carwithin

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * No Android service, location provider, API key, real map, network or wall clock.
 * Positions are made-up east/north offsets about (0, 0). The only background
 * supplied to this fixture is a delayed *failed* render; it cannot draw streets.
 */
class RideStaticMapFallbackTest {
    private fun point(east: Int = 0, north: Int = 0) =
        RideCoordinate(east / 111_195.0, north / 111_195.0)

    private fun route(sign: Int = 1): RideRoute {
        val corner = point(80 * sign)
        val bend = point(80 * sign, 90)
        return RideRoute(
            listOf(
                RideRouteStep(listOf(point(), corner), if (sign > 0) RideTurn.LEFT else RideTurn.RIGHT, "A"),
                RideRouteStep(listOf(corner, bend), if (sign > 0) RideTurn.RIGHT else RideTurn.LEFT, "B"),
                RideRouteStep(listOf(bend, point(180 * sign, 90)), null, "C"),
            ),
            270,
        )
    }

    private fun RideRouteTracker.frame(at: Long, fresh: Boolean = true) =
        display(at, fresh) { null }

    // A deterministic failure queue for this test only. A sampling cadence must
    // never throttle, refresh or suspend the independent route renderer.
    private class MissingBackdrop {
        private var pending: Any? = null
        private var next = 0L
        private var retryMs = 2_000L

        fun begin(at: Long): Any? {
            if (pending != null || at < next) return null
            return Any().also { pending = it }
        }

        fun fail(id: Any, at: Long) {
            if (pending !== id) return
            pending = null
            next = at + retryMs
            retryMs = (retryMs * 2).coerceAtMost(16_000L)
        }

        fun endSession() {
            pending = null
            next = 0L
            retryMs = 2_000L
        }
    }

    @Test fun routeKeepsMovingWhileMockBackdropIsBusyOrBackingOff() {
        val tracker = RideRouteTracker()
        tracker.start(route(), "Z", RideRouteFix(point(), 0L), 0L)
        val background = MissingBackdrop()
        val stale = checkNotNull(background.begin(0L))
        val first = checkNotNull(tracker.frame(0L).cue)
        for (second in 1..10) {
            val now = second * 1_000L
            if (second == 5) background.fail(stale, now)
            val retry = background.begin(now)
            if (second == 7) background.fail(checkNotNull(retry), now) else assertNull(retry)
            assertFalse(tracker.update(RideRouteFix(point(4 * second), now), now))
            val frame = tracker.frame(now)
            assertTrue(frame.canDrawRoute)
            val cue = checkNotNull(frame.cue)
            assertEquals(RideTurn.LEFT, cue.turn)
            assertEquals(80 - 4 * second, cue.distanceMeters)
            assertEquals(270 - 4 * second, cue.remainingMeters)
            assertEquals(RideFollowingTurn(RideTurn.RIGHT, 90), cue.following)
            assertEquals(0f to 0f, cue.upcoming.first())
            assertEquals(0f to 0f, cue.passed.last())
            assertEquals((80 - 4 * second).toFloat(), cue.upcoming[1].first, .02f)
            assertEquals(90f, cue.upcoming[2].second, .02f)
        }
        // A frame already published to the encoder was never rewritten in place.
        assertEquals(80, first.distanceMeters)
        assertEquals(80f, first.upcoming[1].first, .02f)
    }

    @Test fun aLateMockReplyCannotResurrectTheOppositeRouteAfterRestart() {
        val tracker = RideRouteTracker()
        val background = MissingBackdrop()
        tracker.start(route(), "east", RideRouteFix(point(), 1_000), 1_000)
        val old = checkNotNull(background.begin(1_000))
        tracker.stop()
        background.endSession()
        assertNull(tracker.frame(1_100).cue)
        tracker.start(route(-1), "west", RideRouteFix(point(-8), 1_200), 1_200)
        val current = checkNotNull(background.begin(1_200))
        background.fail(old, 1_300)
        assertNull(background.begin(4_000))
        background.fail(current, 4_100)
        val cue = checkNotNull(tracker.frame(4_200).cue)
        assertEquals(RideTurn.RIGHT, cue.turn)
        assertEquals(-72f, cue.upcoming[1].first, .02f)
        assertEquals(RideFollowingTurn(RideTurn.LEFT, 90), cue.following)
    }

    @Test fun anEncoderStillDrawingAfterLockCannotKeepAStaleRouteAlive() {
        val tracker = RideRouteTracker()
        tracker.start(route(), "Z", RideRouteFix(point(20), 100), 100)
        val background = MissingBackdrop()
        val pending = checkNotNull(background.begin(100))
        // Clock advances even when the UI no longer receives callbacks.
        for (now in 100L..5_100L step 40L) assertTrue(tracker.frame(now).canDrawRoute)
        background.fail(pending, 5_101)
        for (now in listOf(5_101L, 9_000L, 60_000L)) {
            val frame = tracker.frame(now)
            assertEquals(RideGuideMode.GPS, frame.mode)
            assertFalse(frame.canDrawRoute)
            assertFalse(frame.canDrawTrail(40))
            assertNull(frame.cue)
        }
        assertFalse(tracker.update(RideRouteFix(point(80, 12), 60_100), 60_100))
        assertNull(tracker.frame(60_101, fresh = false).cue)
        val recovered = checkNotNull(tracker.frame(60_101).cue)
        assertEquals(RideTurn.RIGHT, recovered.turn)
        assertEquals(78, recovered.distanceMeters)
        assertEquals(78f, recovered.upcoming[1].second, .02f)
    }

    @Test fun notificationAfterStopHasNoStalePolylineOrBreadcrumbs() {
        val tracker = RideRouteTracker()
        tracker.start(route(), "Z", RideRouteFix(point(), 1), 1)
        val notice = checkNotNull(AmapNotice.parse("前方40米后右转"))
        // Once a route loses its match, it must not mix in a different guidance source.
        tracker.update(RideRouteFix(point(-120, -120), 10), 10)
        val lost = tracker.display(10, true) { notice }
        assertEquals(RideGuideMode.MATCHING, lost.mode)
        assertFalse(lost.canDrawRoute)
        assertNull(lost.cue)
        tracker.stop()
        val text = tracker.display(11, false) { notice }
        assertEquals(RideGuideMode.NOTICE, text.mode)
        assertEquals(40, text.cue?.distanceMeters)
        assertFalse(text.canDrawRoute)
        assertFalse(text.canDrawTrail(100))
        assertTrue(notice.passed.isEmpty() && notice.upcoming.isEmpty())
    }
}
