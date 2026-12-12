package com.example.carwithin

import kotlin.math.cos
import kotlin.math.sin

internal class RideSpeedEstimator {
    private var gpsSpeed = 0f
    private var heading: Double? = null
    private var fixMs = 0L
    private var motionMs = 0L
    private var velocity = 0f

    fun fix(speed: Float, bearing: Float?, timeMs: Long) {
        gpsSpeed = speed
        velocity = speed
        heading = bearing?.takeIf { speed >= 2f }?.let { Math.toRadians(it.toDouble()) }
        fixMs = timeMs
        motionMs = timeMs
    }

    fun motion(east: Float, north: Float, timeMs: Long, horizonMs: Long) {
        val course = heading ?: return
        if (timeMs - fixMs !in 1..horizonMs) return
        val elapsed = timeMs - motionMs
        if (elapsed <= 0) return
        if (elapsed > 150 || !east.isFinite() || !north.isFinite()) {
            motionMs = timeMs
            velocity = gpsSpeed
            return
        }
        motionMs = timeMs
        val longitudinal = (east * sin(course) + north * cos(course)).coerceIn(-5.0, 5.0)
        velocity = (velocity + longitudinal.toFloat() * elapsed / 1000).coerceIn(
            (gpsSpeed - 3f).coerceAtLeast(0f), (gpsSpeed + 3f).coerceAtMost(45f),
        )
    }

    fun speed(nowMs: Long, horizonMs: Long): Float? = velocity.takeIf {
        heading != null && motionMs > fixMs && nowMs - fixMs in 1..horizonMs && nowMs - motionMs in 0..250
    }

    fun clearPrediction() {
        velocity = gpsSpeed
        motionMs = fixMs
    }
}
