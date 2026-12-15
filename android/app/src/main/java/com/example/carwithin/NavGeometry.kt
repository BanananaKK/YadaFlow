package com.example.carwithin

import kotlin.math.min
import kotlin.math.round

internal data class NavBox(val x: Float, val y: Float, val w: Float, val h: Float) {
    val right get() = x + w
    val bottom get() = y + h
    val cx get() = x + w / 2f
    val cy get() = y + h / 2f
}

/** Geometry in B52's logical viewport. Only the 5-inch transport omits the top/bottom bands. */
internal class NavGeometry(val v: RideThemeViewport) {
    val left = if (v.small) 204f else if (v.five) 226f else round(v.w * .265f)
    val right = if (v.small) 0f else if (v.five) 222f else left
    val map = NavBox(left, 0f, v.w - left - right, v.h)
    private val top = when {
        v.small -> 130f
        v.five -> 10f
        v.seven -> 36f
        else -> 34f
    }
    private val pad = if (v.small) 8f else 10f
    private val room = v.h - top - pad
    private val slotH = if (v.small) 0f else round(room * .27f).coerceIn(58f, 84f)
    val dial = NavBox(pad, top, left - 2f * pad, room - if (v.small) 0f else slotH + 8f)
    val centerY = dial.y + if (v.small) 22f + (dial.h - 30f) * .53f else 24f + (dial.h - 32f) * .51f
    val radius = min((dial.w - 2f * pad - 4f) * .45f, (dial.h - if (v.small) 30f else 32f) * .49f)
    val widgetA = if (v.small) null else NavBox(pad, dial.bottom + 8f, dial.w, slotH)
    private val rx = map.right + 10f
    private val rw = right - 20f
    private val clearance = when { v.five -> 10f; v.seven -> 116f; else -> 106f }
    val mini = if (v.small || v.five) null else NavBox(rx, 10f, rw - if (v.seven) 110f else 100f, clearance - 18f)
    private val available = v.h - clearance - 10f - if (v.five) 72f else 0f
    private val turnH = round(available * .56f)
    val turn = if (v.small) NavBox(8f, 8f, left - 16f, 114f) else NavBox(rx, clearance, rw, turnH)
    val widgetB = if (v.small) null else NavBox(rx, turn.bottom + 8f, rw, available - turnH - if (v.five) 0f else 8f)
    val eta = if (v.five) NavBox(rx, v.h - 66f, rw, 56f) else {
        val width = min(map.w - 24f, 230f)
        NavBox(map.cx - width / 2f, map.bottom - 36f, width, 28f)
    }
}

internal data class NavIntro(val tick: Int, val slide: Float, val reveal: Float) {
    companion object {
        fun at(bootMs: Long?, liveSpeed: Float?): NavIntro {
            if (bootMs == null || bootMs >= 3000L || (liveSpeed ?: 0f) > 5f) return NavIntro(30, 1f, 1f)
            val tick = (bootMs.coerceAtLeast(0) / 100).toInt()
            val t = ((tick - 12) / 10f).coerceIn(0f, 1f)
            val u = 1f - t
            val slide = if (t < .5f) 4f * t * t * t else 1f - 4f * u * u * u
            return NavIntro(tick, slide, ((tick - 22) / 7f).coerceIn(0f, 1f))
        }
    }
}

internal enum class NavCanvasMode { ROUTE, TRAIL, POSITION, NOTICE, AWAIT, ARRIVED, OFF_ROUTE }

internal fun navCanvasMode(frame: RideGuideFrame, hasFix: Boolean, trailSize: Int): NavCanvasMode = when {
    frame.mode == RideGuideMode.NOTICE -> NavCanvasMode.NOTICE
    frame.mode == RideGuideMode.ARRIVED -> NavCanvasMode.ARRIVED
    !hasFix || frame.mode == RideGuideMode.GPS -> NavCanvasMode.AWAIT
    frame.canDrawRoute -> NavCanvasMode.ROUTE
    frame.canDrawTrail(trailSize) -> NavCanvasMode.TRAIL
    frame.mode in setOf(RideGuideMode.MATCHING, RideGuideMode.OFF_ROUTE, RideGuideMode.REROUTING) -> NavCanvasMode.OFF_ROUTE
    else -> NavCanvasMode.POSITION
}
