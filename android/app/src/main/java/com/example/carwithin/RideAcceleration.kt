package com.example.carwithin

internal data class RideAccelerationReading(
    val target: Int,
    val seconds: Double?,
    val running: Boolean,
    val bestSeconds: Double?,
)

/** Uses accepted GPS samples. All times are monotonic. */
internal class RideAcceleration(initialBest: Map<Int, Double>, private val saveBest: (Int, Double) -> Unit) {
    private val targets = listOf(30, 40, 50)
    private val results = mutableMapOf<Int, Double>()
    private val best = initialBest.toMutableMap()
    private var previousSpeed: Float? = null
    private var previousMs = 0L
    private var startedMs: Long? = null
    private var armed = false

    fun sample(speedKmh: Float, timeMs: Long) {
        if (!speedKmh.isFinite() || speedKmh < 0f) return
        val previous = previousSpeed
        val interval = timeMs - previousMs
        if (previous != null && interval <= 0) return
        if (previous == null || interval > 5_000L) {
            startedMs = null
            armed = false
        }
        previousSpeed = speedKmh
        previousMs = timeMs
        if (speedKmh <= 1.5f) {
            if (startedMs != null) startedMs = null
            armed = true
            return
        }
        if (previous == null || interval > 5_000L || speedKmh <= previous) return
        if (armed && speedKmh >= 2f) {
            results.clear()
            startedMs = timeMs - interval
            armed = false
        }
        val start = startedMs ?: return
        for (target in targets) {
            if (results.containsKey(target) || speedKmh < target || previous >= target) continue
            val hit = timeMs - interval + interval * (target - previous).toDouble() / (speedKmh - previous)
            val seconds = (hit - start) / 1000.0
            results[target] = seconds
            if (seconds < (best[target] ?: Double.POSITIVE_INFINITY)) {
                best[target] = seconds
                saveBest(target, seconds)
            }
        }
    }

    fun readings(nowMs: Long): List<RideAccelerationReading> {
        val start = startedMs?.takeIf { nowMs - previousMs <= 5_000L }
        return targets.map { target ->
            val recorded = results[target]
            RideAccelerationReading(target, recorded ?: start?.let { (nowMs - it) / 1000.0 },
                start != null && recorded == null, best[target])
        }
    }
}
