package com.example.carwithin

// Timestamps are elapsedRealtime milliseconds, never wall time. A notification is an
// independent, text-only source. A phone GPS fix must never refresh its lifetime.
internal const val RIDE_GPS_TTL_MS = 5_000L
internal const val AMAP_NOTICE_TTL_MS = 15_000L

internal fun rideDataFresh(at: Long, now: Long, ttl: Long = RIDE_GPS_TTL_MS): Boolean =
    at >= 0 && now >= at && now - at <= ttl

internal enum class RideGuideMode(val title: String, val detail: String) {
    FREE("自由骑行", "未开启导航"),
    GPS("等待 GPS", "等待有效定位"),
    NOTICE("高德通知", "仅转向提示 · 无路线图"),
    ROUTE("内置导航", "高德路线"),
    MATCHING("确认位置", "正在匹配路线"),
    OFF_ROUTE("已偏航", "等待重新规划"),
    REROUTING("重新规划", "正在获取新路线"),
    ARRIVED("已到达", "本次路线已结束"),
}

internal data class RideGuideFrame(
    val mode: RideGuideMode = RideGuideMode.FREE,
    val cue: RideNavigationCue? = null,
) {
    val canDrawRoute get() = mode == RideGuideMode.ROUTE && (cue?.upcoming?.size ?: 0) >= 2
    fun canDrawTrail(count: Int) = mode == RideGuideMode.FREE && count >= 2
}

internal data class RideRouteFix(val point: RideCoordinate, val at: Long)

// Main-thread updates, immutable publication to the encoder. Only a successful match
// can publish a cue, and an encoder draw checks its age even if GPS callbacks stop.
internal class RideRouteTracker {
    private data class Sample(val frame: RideGuideFrame, val at: Long)
    @Volatile private var sample = Sample(RideGuideFrame(), 0)
    private var route: RideRoute? = null
    private var destination = ""
    private var progress = 0.0
    private var misses = 0
    private var lastReplan = -15_000L
    private var lastProcessed = -1L
    val mode get() = sample.frame.mode

    fun display(now: Long, gpsCurrent: Boolean, notice: () -> RideNavigationCue?): RideGuideFrame {
        val value = sample
        return when (value.frame.mode) {
            RideGuideMode.FREE -> notice()?.let { RideGuideFrame(RideGuideMode.NOTICE, it) }
                ?: if (gpsCurrent) value.frame else RideGuideFrame(RideGuideMode.GPS)
            RideGuideMode.ARRIVED -> value.frame
            else -> if (gpsCurrent && rideDataFresh(value.at, now)) value.frame else RideGuideFrame(RideGuideMode.GPS)
        }
    }

    fun stop() {
        route = null
        destination = ""
        progress = 0.0
        misses = 0
        lastProcessed = -1L
        lastReplan = -15_000L
        sample = Sample(RideGuideFrame(), 0)
    }

    fun start(path: RideRoute, name: String, fix: RideRouteFix?, now: Long) {
        require(path.length.isFinite() && path.length >= 1)
        route = path
        destination = name
        progress = 0.0
        misses = 0
        lastProcessed = -1L
        sample = Sample(RideGuideFrame(RideGuideMode.GPS), 0)
        // A slow HTTP response must not revive the origin's stale first instruction.
        if (fix != null) update(fix, now)
    }

    fun replanFailed() {
        if (mode == RideGuideMode.REROUTING) sample = Sample(RideGuideFrame(RideGuideMode.OFF_ROUTE), lastProcessed)
    }

    // A true return asks the owner to replan once. Keep the old path for local
    // rematching after a failed request, never as a displayed off-route cue.
    fun update(fix: RideRouteFix, now: Long): Boolean {
        val path = route ?: return false
        if (fix.at <= lastProcessed || !rideDataFresh(fix.at, now) || mode == RideGuideMode.REROUTING) return false
        lastProcessed = fix.at
        val match = path.nearest(fix.point, progress)
        if (match == null || match.second > 55) {
            misses++
            val replan = misses >= 3 && now - lastReplan >= 15_000L
            val status = when {
                replan -> RideGuideMode.REROUTING
                misses >= 3 -> RideGuideMode.OFF_ROUTE
                else -> RideGuideMode.MATCHING
            }
            sample = Sample(RideGuideFrame(status), fix.at)
            if (replan) lastReplan = now
            return replan
        }
        misses = 0
        progress = maxOf(progress, match.first)
        if (path.length - match.first <= 8 && match.second <= 15) {
            route = null
            sample = Sample(RideGuideFrame(RideGuideMode.ARRIVED), fix.at)
        } else {
            sample = Sample(RideGuideFrame(RideGuideMode.ROUTE, path.cue(progress, destination)), fix.at)
        }
        return false
    }
}
