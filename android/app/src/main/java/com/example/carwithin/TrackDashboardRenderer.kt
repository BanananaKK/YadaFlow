package com.example.carwithin

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint.Align
import android.graphics.RectF
import java.util.Locale
import kotlin.math.*

/** Layout uses the iOS 384-high active crop (source y 48..432), not the letterbox.
 * Ranges are content-space values. Only the projection owner applies the hardware insets. */
internal class TrackDashboardRenderer(context: Context) {
    private val art = TrackArt(context)
    private val rise = TrackRiseGate()
    private var seenNs = -1L
    private var previousMs = -1L
    private var phase = 0f
    private var wasTiming = false
    private var finishUntil = 0L

    private class Palette(val day: Boolean) {
        private fun pick(a: Int, b: Int) = Color.BLACK or if (day) a else b
        val bg = pick(0xEEF0F3, 0x030304)
        val ink = pick(0x0B0C0E, 0xFFFFFF)
        val sub = pick(0x4B515A, 0xA2A8B1)
        val dim = pick(0x777D87, 0x777E89)
        val red = pick(0xD90D00, 0xFF1E0E)
        val warning = pick(0xD90D00, 0xFF3B30)
        val purple = pick(0x7B2FD9, 0xA35FF0)
        val mist = pick(0x2B2F36, 0xD9DCE2)
        val mid = pick(0x6E1510, 0xFFD5CF)
        val second = pick(0x2B2F36, 0xE2E4E8)
        val third = pick(0x4B515A, 0xC9CCD2)
        val gray = pick(0x3A3F47, 0xB9BEC7)
        val glasstop = pick(0xFFFFFF, 0x1A1C21)
        val glassbase = pick(0xF2F3F6, 0x0C0D0F)
    }
    private val night = Palette(false)
    private val day = Palette(true)
    private var p = night

    private fun alpha(r: RideDashboardReading, now: Long, enabled: Boolean): Float {
        val fix = r.trackFix
        val ns = fix?.elapsedRealtimeNanos ?: -1L
        if (!enabled || fix == null || !fix.hasSpeed() || !fix.hasAccuracy() || !fix.hasSpeedAccuracy() ||
            r.speed == null || !r.speed.isFinite() || r.speed <= 2 || fix.speed !in 0f..45f) {
            rise.reset()
            seenNs = ns
            return 0f
        }
        if (ns != seenNs) {
            if (ns < seenNs) rise.reset()
            else rise.push(ns / 1_000_000L, fix.speed * 3.6, fix.speedAccuracyMetersPerSecond.toDouble(),
                fix.accuracy.toDouble(), now)
            seenNs = maxOf(ns, seenNs)
        }
        return rise.level(now)
    }

    @Synchronized
    fun draw(c: Canvas, r: RideDashboardReading, settings: RideDashboardSettings, light: Boolean,
             model: InstrumentModel, width: Float, height: Float, nowMs: Long, bootMs: Long?) {
        if (width <= 0f || height <= 0f) return
        val cfg = settings.track
        val layout = TrackGeometry(model, width, height)
        val frame = cfg.boot.frame(bootMs)
        val dt = if (previousMs < 0) 0f else (nowMs - previousMs).coerceIn(0, 200) / 1000f
        previousMs = nowMs
        val opacity = alpha(r, nowMs, cfg.performanceMode && frame == null)
        val save = c.save()
        art.c = c
        art.opacity = 1f
        try {
            c.clipRect(0f, 0f, width, height)
            c.translate(0f, (height - 384f * layout.scale) / 2)
            c.scale(layout.scale, layout.scale)
            c.translate(0f, -48f)
            // On 5" the instrument paints its P lamp after projection. Keep the underlying
            // pixels stable even during ignition, the sweep, and live acceleration.
            if (model == InstrumentModel.YADEA) {
                val fill = if (frame != null && frame < 33) art.rgb(0x020203) else if (light) day.bg else night.bg
                val mid = layout.w / 2
                art.box(mid - 58f, 393f, 116f, 42f, fill)
                c.clipOutRect(mid - 58f, 393f, mid + 58f, 435f)
            }
            if (frame != null && frame < 33) {
                art.ignition(frame, cfg.boot == TrackBoot.DIRECT, layout.w)
                return
            }
            p = if (light) day else night
            val time = if (frame == null) null else (frame - 33) / 10f
            val speed = r.speed?.takeIf { it.isFinite() && it >= 0f }
            val over = speed != null && speed > cfg.threshold && time == null
            val full = max(60, cfg.threshold)
            val trueProgress = ((speed ?: 0f) / full).coerceIn(0f, 1f)
            // Sweep the gauge and lights during boot, never feed that sweep into the live digits or timers.
            val progress = when {
                time == null -> trueProgress
                time < .9f -> art.ease((time - .2f) / .7f)
                else -> 1f + (trueProgress - 1f) * art.out((time - .9f) / .6f)
            }
            val stream = if (time != null && cfg.performanceMode) 1f else opacity
            phase = (phase + dt * (.05f + 1.4f * progress * if (opacity > 0f) 1.9f else 1f)) % 1f
            val cue = r.navigation
            val close = time == null && cue != null && cue.distanceMeters in 0..100
            val sprint = r.acceleration.firstOrNull { it.target == 50 }
            if (wasTiming && sprint?.running == false && sprint.seconds != null) finishUntil = nowMs + 800
            wasTiming = sprint?.running == true
            val shown = speed?.roundToInt()?.toString() ?: "--"
            with(art) {
                val cx = layout.cx
                c.drawColor(p.bg)
                val strength = (if (light) .38f else 1f) * (1 + .25f * opacity)
                glow(cx, 214f, max(360f, layout.w * .48f),
                    fade(if (over) p.warning else p.red, (.16f + .22f * progress) * strength),
                    fade(rgb(if (light) 0xB80000 else 0x601607), (.08f + .11f * progress) * strength))
                streaks(cx, layout.w, phase, progress, stream, light, over, opacity > 0f)
                glow(cx, 220f, 133f, fade(p.bg, .79f), fade(p.bg, .46f))
                top(layout, r, time, progress, nowMs)
                cfg.left.take(3).forEachIndexed { i, slot ->
                    piece(time, .30f + .12f * i, .55f, dx = -80f) { left(layout, i, slot, r) }
                }
                piece(time, .60f, .55f, dx = 90f) { card(layout, cfg.card, r, close) }
                piece(time, .15f, .60f, center = cx) {
                    if (close) maneuver(layout, cue, shown, over)
                    else {
                        digits(layout, shown, over)
                        if (time == null && cfg.performanceMode && nowMs < finishUntil && sprint?.seconds != null)
                            text("0–50  " + fmt(sprint.seconds, 2) + "s", cx, 120f, 16f, p.red, 180f, Align.CENTER, bold)
                    }
                }
                if (!close) piece(time, .35f, .50f, dy = 24f) {
                    scaleBar(layout, progress, full, if (time == null) cfg.threshold else null, over)
                }
                cfg.bottom.take(4).forEachIndexed { i, slot ->
                    piece(time, .85f + .10f * i, .50f, dy = 44f) { bottom(layout, i, slot, r) }
                }
                if (time != null && time < .25f)
                    glow(layout.w / 2, 200f, max(460f, layout.w * .58f),
                        fade(rgb(0xFFF6F0), .64f * (1 - time / .25f)), fade(p.red, .25f * (1 - time / .25f)))
            }
        } finally {
            c.restoreToCount(save)
        }
    }

    private inline fun piece(time: Float?, start: Float, duration: Float, dx: Float = 0f, dy: Float = 0f,
                             center: Float? = null, draw: () -> Unit) {
        if (time == null || time >= start + duration) { draw(); return }
        if (time <= start) return
        val frac = (time - start) / duration
        val residual = 1 - art.out(frac)
        val id = art.c.save()
        art.c.translate(dx * residual, dy * residual)
        if (center != null) art.c.scale(1f - .2f * residual, 1f - .2f * residual, center, 205f)
        art.opacity = min(1f, frac * 4f)
        try { draw() } finally { art.opacity = 1f; art.c.restoreToCount(id) }
    }

    private fun top(l: TrackGeometry, r: RideDashboardReading, time: Float?, progress: Float, now: Long) = with(art) {
        val move = if (time == null) 1f else ease(time / .5f)
        logo(l.w / 2 + (l.left + 41 - l.w / 2) * move, 200 - 116 * move, 2.6f - 1.6f * move, p.red)
        val lit = (progress * 12).roundToInt()
        for (i in 0..11) {
            val col = when {
                i >= lit -> fade(p.ink, .09f)
                lit == 12 -> fade(p.warning, if (now / 200 % 2 == 0L) 1f else .45f)
                i < 4 -> p.mist
                i < 8 -> p.red
                else -> p.purple
            }
            slash(l.cx - 117.5f + i * 20f, 78f, 15f, 9f, 4f, col)
        }
        if (time == null && (r.speed == null || (r.accuracy ?: -1) !in 0..30)) {
            val x = l.w - 150f - if (l.orb) max(98f, 100f / l.scale) else 0f
            slash(x, 73f, 128f, 22f, 6f, fade(p.red, .17f))
            dot(x + 18f, 84f, 4f, p.warning)
            text(if (r.speed == null) "等待定位" else "GPS 信号弱", x + 30, 90f, 15f, p.warning, 94f)
        }
    }

    private fun digits(l: TrackGeometry, speed: String, over: Boolean) = with(art) {
        val shader = if (over && !p.day) ramp(0f, 144f, 0f, 267f, rgb(0xFFD0CC), rgb(0xFF5A4A))
            else ramp(0f, 144f, 0f, 267f, p.ink, p.ink, p.gray)
        text(speed, l.cx, 266f, if (l.small) 142f else 168f, Color.WHITE, l.digitsWidth,
            Align.CENTER, heavy, -.2f, shader, if (!p.day) fade(p.red, .45f) else null)
        text("公里/时", l.cx + 3, 290f, 16f, p.sub, 72f, Align.CENTER)
        if (over && p.day) {
            slash(l.cx - 104, 276f, 64f, 20f, 6f, p.red)
            text("超速", l.cx - 69, 291f, 14f, Color.WHITE, 62f, Align.CENTER)
        } else slash(l.cx - 101, 280f, 64f, 6f, 3f, p.red)
    }

    private fun scaleBar(l: TrackGeometry, progress: Float, full: Int, threshold: Int?, over: Boolean) = with(art) {
        val width = l.bar
        val x = l.cx - width / 2
        box(x, 304f, width, 6f, fade(p.ink, .10f))
        box(x, 304f, width * progress, 6f, if (over) p.warning else Color.WHITE,
            if (over) null else ramp(x, 304f, x + width, 304f, p.ink, p.mid, p.red))
        if (threshold != null) box(x + width * threshold / full - 3, 296f, 6f, 22f, p.warning)
        for (v in 0..full step 10) {
            val tx = x + v * width / full
            val past = v <= progress * full
            box(tx - 1f, 314f, 2f, 6f, fade(p.ink, if (past) .8f else .3f))
            text(v.toString(), tx, 336f, 14f, if (past) p.ink else p.dim, 24f, Align.CENTER, bold)
        }
        box(x + progress * width - 2, 300f, 4f, 14f, p.ink)
    }

    private fun fmt(number: Number?, places: Int = 1): String {
        if (number == null || !number.toDouble().isFinite()) return "--"
        return if (places == 0) number.toDouble().roundToLong().toString()
            else String.format(Locale.ROOT, "%." + places + "f", number.toDouble())
    }
    private fun clock(seconds: Long): String = String.format(Locale.ROOT, "%02d:%02d", seconds / 60, seconds % 60)
    private fun metric(slot: TrackMetric, r: RideDashboardReading): String {
        val b = r.bms
        return when (slot) {
            TrackMetric.SOC -> fmt(b?.percent, 0)
            TrackMetric.RANGE -> fmt(r.rangeKm.takeIf { b != null }, 0)
            TrackMetric.POWER -> fmt(b?.watts?.div(1000.0))
            TrackMetric.SPRINT50, TrackMetric.SPRINT30 -> {
                val t = if (slot == TrackMetric.SPRINT50) 50 else 30
                val result = r.acceleration.firstOrNull { it.target == t }
                fmt(result?.seconds ?: result?.bestSeconds, 2)
            }
            TrackMetric.LIVE_G -> fmt(r.liveG, 2)
            TrackMetric.ENERGY -> fmt(r.wattHoursPerKm.takeIf { b != null })
            TrackMetric.TRIP -> fmt(r.kilometers)
            TrackMetric.MAX -> fmt(r.maximumSpeed.takeIf { it > 0 || r.speed != null })
            TrackMetric.AVG -> fmt(r.averageSpeed.takeIf { r.kilometers > 0 || r.speed != null })
            TrackMetric.TEMP -> fmt(b?.temperature, 0)
            TrackMetric.VOLT -> fmt(b?.volts)
            TrackMetric.AMP -> fmt(b?.amps)
            TrackMetric.REGEN -> fmt(b?.watts?.let { -it.coerceAtMost(0) }, 0)
            TrackMetric.DELTA -> fmt(b?.cellDelta, 3)
            TrackMetric.PEAK_G -> fmt(r.peakG, 2)
            TrackMetric.ALT -> fmt(r.altitude, 0)
            TrackMetric.TIME -> clock(r.elapsedSeconds)
            TrackMetric.PHONE -> fmt(r.phoneBattery, 0)
        }
    }

    private fun left(l: TrackGeometry, i: Int, item: TrackMetric, r: RideDashboardReading) = with(art) {
        val x = l.left
        val y = 104f + 76 * i
        val a = when (i) { 0 -> .15f; 1 -> .09f; else -> .05f }
        val soc = r.bms?.percent?.takeIf { item == TrackMetric.SOC }
        val low = soc != null && soc <= 20
        val fg = when { low -> p.warning; i == 0 -> p.ink; i == 1 -> p.second; else -> p.third }
        box(x, y, l.leftW, 66f, Color.WHITE,
            ramp(x, y, x + l.leftW, y, fade(p.ink, a), fade(p.ink, .35f * a), fade(p.ink, 0f)))
        box(x, y, 4f, 66f, if (low) p.warning else fade(p.ink, a / .15f))
        text(item.label, x + 16, y + 24, 15f, p.sub)
        val bar = soc != null && l.leftW >= 205
        value(metric(item, r), item.unit, x + 16, y + 56, l.leftW - if (bar) 106 else 20, 30f, fg, p.sub)
        if (bar) for (k in 0..9) {
            slash(x + l.leftW - 82 + k * 8, y + 38, 5f, 18f, 3f,
                if (k * 10 < soc) fg else fade(p.ink, .10f))
        }
    }

    private fun bottom(l: TrackGeometry, i: Int, item: TrackMetric, r: RideDashboardReading) = with(art) {
        val x = l.slotX[i]
        val right = i >= 2
        val width = l.slotWidth - if (i == 3) l.dockInset else 0f
        box(x, 362f, width, 2f, fade(p.ink, .14f))
        text(item.label, if (right) x + width else x, 386f, 14.5f, p.sub, width,
            if (right) Align.RIGHT else Align.LEFT)
        value(metric(item, r), item.unit, x, 418f, width, 26f, p.ink, p.sub, right)
    }

    private fun TrackArt.arrow(turn: RideTurn, x: Float, y: Float, size: Float, color: Int) {
        val saved = c.save()
        c.translate(x, y)
        c.scale(size / 44, size / 44)
        if (turn == RideTurn.LEFT || turn == RideTurn.KEEP_LEFT) c.scale(-1f, 1f)
        when (turn) {
            RideTurn.RIGHT, RideTurn.LEFT -> {
                line(-14f, 18f, -14f, 0f, 6f, color)
                line(-14f, 0f, -7f, -8f, 6f, color)
                line(-7f, -8f, 7f, -8f, 6f, color)
                poly(color, 6f, -18f, 20f, -8f, 6f, 2f)
            }
            RideTurn.U_TURN -> {
                line(13f, 18f, 13f, -8f, 6f, color)
                line(13f, -8f, 6f, -15f, 6f, color)
                line(6f, -15f, -6f, -15f, 6f, color)
                line(-6f, -15f, -13f, -8f, 6f, color)
                line(-13f, -8f, -13f, 4f, 6f, color)
                poly(color, -22f, 2f, -13f, 17f, -4f, 2f)
            }
            RideTurn.ROUNDABOUT -> {
                for (k in 0..14) {
                    val a = k * PI / 8
                    val b = a + PI / 8
                    line(14 * cos(a).toFloat(), 14 * sin(a).toFloat(),
                        14 * cos(b).toFloat(), 14 * sin(b).toFloat(), 4f, color)
                }
                poly(color, 6f, -6f, 19f, -1f, 15f, -13f)
            }
            RideTurn.FINISH -> {
                line(-13f, 18f, -13f, -17f, 4f, color)
                poly(color, -10f, -17f, 17f, -8f, -10f, 2f)
            }
            else -> {
                if (turn == RideTurn.KEEP_RIGHT || turn == RideTurn.KEEP_LEFT) c.rotate(40f)
                line(0f, 17f, 0f, -7f, 6f, color)
                poly(color, -11f, -4f, 0f, -20f, 11f, -4f)
            }
        }
        c.restoreToCount(saved)
    }
    private fun distance(m: Int) = if (m >= 1000) fmt(m / 1000.0) + " 公里" else "$m 米"
    private fun maneuver(l: TrackGeometry, cue: RideNavigationCue, speed: String, over: Boolean) = with(art) {
        val w = l.digitsWidth
        arrow(cue.turn, l.cx - .31f * w, 193f, min(102f, w * .36f), p.ink)
        value(cue.distanceMeters.toString(), "米", l.cx - .07f * w, 234f, .57f * w,
            84f, p.ink, p.sub, hero = true)
        text(cue.turn.label + "  " + cue.road, l.cx, 282f, 22f, p.ink, w, Align.CENTER)
        text("$speed 公里/时", l.cx, 322f, 24f, if (over) p.warning else p.sub, w, Align.CENTER)
    }

    private fun card(l: TrackGeometry, choice: TrackCard, r: RideDashboardReading, close: Boolean) = with(art) {
        val x = l.right
        val w = l.rightW
        val y = 104f
        val side = if (l.orb) max(94f, 90f / l.scale) else 18f
        val corner = if (l.orb) 44f else 18f
        val mode = if (choice == TrackCard.AUTO) {
            if (r.navigation != null) TrackCard.NAV else TrackCard.MUSIC
        } else choice
        val opacity = if (p.day) .95f else .86f
        poly(Color.WHITE, x, y, x + w - side, y, x + w - side, y + corner - 16,
            x + w - side + 16, y + corner, x + w, y + corner, x + w, y + 222, x, y + 222,
            shade = ramp(x, y, x, y + 222, fade(p.glasstop, opacity), fade(p.glassbase, opacity)))
        box(x, y, w - side, 2f, Color.WHITE, ramp(x, y, x + w, y,
            fade(if (mode == TrackCard.NAV) p.red else p.ink, .75f), Color.TRANSPARENT))
        val px = x + 16f
        val inner = w - 32f
        when (mode) {
            TrackCard.AUTO -> Unit
            TrackCard.PIT -> {
                text("赛道遥测", px, y + 28, 15f, p.red)
                text("0–50 加速", px, y + 62, 15f, p.sub)
                value(metric(TrackMetric.SPRINT50, r), "秒", px, y + 102, inner, 38f, p.ink, p.sub, hero = true)
                text("实时 G  " + metric(TrackMetric.LIVE_G, r), px, y + 143, 15f, p.ink, inner * .52f)
                text("峰值 " + metric(TrackMetric.PEAK_G, r) + "G", px + inner, y + 143, 14f,
                    p.red, inner * .47f, Align.RIGHT)
                box(px, y + 160, inner, 6f, fade(p.ink, .10f))
                r.liveG?.takeIf { it.isFinite() }?.let {
                    box(px, y + 160, inner * min(1f, abs(it) / .8f), 6f, p.red)
                }
                text("极速", px, y + 199, 15f, p.sub)
                value(metric(TrackMetric.MAX, r), "公里/时", px + 36, y + 200, inner - 36, 22f,
                    p.ink, p.sub, right = true)
            }
            TrackCard.NAV -> {
                val cue = r.navigation
                if (cue == null) {
                    text("未开始导航", px, y + 40, 18f, p.sub, w - side - 18)
                } else {
                    if (close) text("之后", px, y + 34, 16f, p.sub)
                    else {
                        val start = if (l.orb) y + corner else y
                        val h = if (l.orb) 54f else 70f
                        poly(Color.WHITE, x, start, x + w - 18, start, x + w - 32, start + h, x, start + h,
                            shade = ramp(x, start, x + w, start + h, rgb(0xFF2A12), rgb(0xA30800)))
                        arrow(cue.turn, px + 19, start + h / 2, 42f, Color.WHITE)
                        val m = cue.distanceMeters.coerceAtLeast(0)
                        value(if (m >= 1000) fmt(m / 1000.0) else m.toString(),
                            if (m >= 1000) "公里" else "米", px + 50, start + h / 2 + 13, inner - 70, 38f,
                            Color.WHITE, Color.WHITE, hero = true)
                        text(cue.turn.label + " · " + cue.road, px, start + h + 30, 21f, p.ink, inner)
                    }
                    val next = cue.following
                    if (next != null) {
                        val msg = (if (close) "" else "之后  ") + next.turn.label + " " + distance(next.distanceMeters)
                        text(msg, px, y + (if (close) 82 else if (l.orb) 155 else 138),
                            if (close) 20f else 15f, if (close) p.ink else p.sub, inner)
                    } else if (close) text("暂无下一步指引", px, y + 82, 17f, p.sub, inner)
                    if (cue.remainingMeters != null || cue.remainingMinutes != null) {
                        box(px, y + 166, inner, 3f, fade(p.ink, .18f))
                        cue.remainingMeters?.let {
                            value(fmt(it / 1000.0), "公里", px, y + 202, inner * .52f, 23f, p.ink, p.sub)
                        }
                        cue.remainingMinutes?.let {
                            value(it.toString(), "分钟", px + inner * .54f, y + 202, inner * .46f, 23f,
                                p.ink, p.sub, right = true)
                        }
                    }
                }
            }
            TrackCard.MUSIC -> {
                val music = r.track
                if (music == null) {
                    text("未在播放", px, y + 40, 18f, p.sub, w - side - 18)
                    text("播放后显示歌曲与封面", px, y + 82, 16f, p.sub, inner)
                } else {
                    val rect = RectF(px, y + 18, px + 96, y + 114)
                    val cover = music.artwork
                    if (cover != null && !cover.isRecycled) image(cover, rect)
                    else {
                        box(px, y + 18, 96f, 96f, Color.WHITE, ramp(px, y + 18, px + 96, y + 114,
                            rgb(0x381317), rgb(0x120B14)))
                        text("♪", px + 48, y + 82, 44f, Color.WHITE, 88f, Align.CENTER)
                    }
                    text("音乐", px + inner, y + 110, 14f, p.sub, inner - 103f, Align.RIGHT)
                    text(music.title, px, y + 147, 21f, p.ink, inner)
                    text(music.artist, px, y + 174, 15f, p.sub, inner)
                    val position = music.positionMillis?.takeIf { it >= 0L }
                    val duration = music.durationMillis?.takeIf { it > 0L }
                    box(px, y + 188, inner, 4f, fade(p.ink, .15f))
                    if (position != null && duration != null)
                        box(px, y + 188, inner * (position.toFloat() / duration).coerceIn(0f, 1f), 4f, p.ink)
                    text(position?.let { clock(it / 1000L) } ?: "--:--", px, y + 212, 14f,
                        p.sub, inner / 2, font = bold)
                    val remaining = if (duration != null && position != null)
                        "-" + clock(max(0L, duration - position) / 1000L) else "--:--"
                    text(remaining, px + inner, y + 212, 14f, p.sub, inner / 2, Align.RIGHT, bold)
                }
            }
        }
    }
}

/** Reserve the factory P gap between the inner slots and the status overlay on 6/7-inch units. */
internal class TrackGeometry(model: InstrumentModel, width: Float, height: Float) {
    val small = model == InstrumentModel.YADEA_43
    private val five = model == InstrumentModel.YADEA
    private val six = model == InstrumentModel.YADEA_6
    val orb = six || model == InstrumentModel.YADEA_7
    val scale = min(height / 384f, width / when { small -> 677f; five -> 800f; else -> 874f })
    val w = width / scale
    val cx = w / 2 - if (five) 4f else 0f
    val left = when { small -> 16f; six || five -> 24f; else -> 22f }
    val leftW = when {
        small -> 184f
        five -> 212f
        six -> min(325f, w / 2 - 206f)
        else -> 244f
    }
    val rightW = when { small -> 190f; five -> 222f; six -> leftW; else -> 246f }
    val right = w - (if (six) 24f else if (small) 16f else 22f) - rightW
    val digitsWidth = min(300f, 2 * min(cx - left - leftW, right - cx) - 12)
    val bar = when { small -> 214f; five -> 260f; six -> 290f; else -> 276f }
    val slotWidth = when {
        small -> 152f
        five -> 130f
        six -> (w - 112f) / 4
        else -> 192f
    }
    val dockInset = if (model == InstrumentModel.YADEA_7) 36f else 0f
    private val gap = when { small -> 10f; five -> 16f; six -> 20f; else -> 18f }
    val slotX = floatArrayOf(left, left + slotWidth + gap,
        w - left - 2 * slotWidth - gap, w - left - slotWidth)
}

