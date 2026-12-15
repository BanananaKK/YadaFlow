package com.example.carwithin

import kotlin.math.abs
import kotlin.math.hypot

/** B52 TrackRiseGate. All times are monotonic milliseconds. One observation per GPS fix,
 * not per render, not the filtered gauge value and not the phone IMU. */
internal class TrackRiseGate {
    private data class Fix(val time: Long, val kmh: Double, val accuracy: Double)
    private val samples = ArrayDeque<Fix>()
    private var origin: Fix? = null
    private var risingCount = 0
    private var open = false
    private var changedMs = 0L
    private var base = 0.0
    private var ttlMs = 460.0

    fun reset() {
        samples.clear()
        close()
        changedMs = 0L
        ttlMs = 460.0
    }

    private fun close() {
        open = false
        origin = null
        risingCount = 0
        base = 0.0
    }

    fun level(nowMs: Long): Float {
        val last = samples.lastOrNull() ?: return 0f
        val age = nowMs - last.time
        if (age !in -1L..1250L) { reset(); return 0f }
        if (age > ttlMs) { close(); return 0f }
        val f = ((nowMs - changedMs) / if (open) 120.0 else 230.0).coerceIn(0.0, 1.0)
        return (if (open) base + (1 - base) * f else base * (1 - f)).toFloat()
    }

    fun push(timeMs: Long, kmh: Double, accuracy: Double, positionError: Double, nowMs: Long) {
        if (timeMs < 0 || nowMs - timeMs !in -1L..450L || !kmh.isFinite() || kmh < 0 ||
            accuracy !in 0.0..1.0 || positionError !in 0.0..30.0) { reset(); return }
        val next = Fix(timeMs, kmh, accuracy)
        val last = samples.lastOrNull()
        if (last == null) { samples.add(next); return }
        val dt = timeMs - last.time
        if (dt == 0L) return
        if (dt < 0) { reset(); return }
        if (dt < 45 && kmh > 2 && kmh >= last.kmh - 0.10) return
        val delta = (kmh - last.kmh) / 3.6
        val instant = delta * 1000 / dt
        if (kmh <= 2 || dt > 1250 || abs(delta) > 0.007 * dt + 0.12 ||
            instant < -0.22 || kmh < last.kmh - 0.10) {
            reset()
            samples.add(next)
            return
        }
        if (dt > ttlMs) { close(); samples.clear(); samples.add(last) }
        ttlMs = (dt * 1.9).coerceIn(460.0, 1250.0)
        while (samples.size > 1 && timeMs - samples.first().time > 350) samples.removeFirst()
        val ref = samples.first()
        val average = (kmh - ref.kmh) * 1000 / (3.6 * (timeMs - ref.time))
        val prior = level(timeMs).toDouble()
        samples.add(next)
        if (!open) {
            if (instant < 0.85) { origin = null; risingCount = 0; return }
            val from = origin ?: last
            origin = from
            risingCount++
            val gain = (kmh - from.kmh) / 3.6
            if (risingCount >= 2 && timeMs - from.time >= 180 && average >= 0.85 &&
                gain >= maxOf(0.21, 1.4 * hypot(accuracy, from.accuracy))) {
                base = prior
                open = true
                changedMs = timeMs - minOf(50L, dt / 2)
            }
        } else if (instant <= 0.32 || average <= 0.32) {
            close()
            base = prior
            changedMs = timeMs - minOf(dt, 100L)
        }
    }
}

