package com.example.carwithin

import android.content.Context
import android.graphics.*
import android.text.TextPaint
import android.text.TextUtils
import java.util.Locale
import kotlin.math.*

/**
 * Android Canvas counterpart of the native B52 navigation-first cockpit.
 * Only current local points are rendered. No tile requests or stock map on loss of signal.
 */
internal class AeroNavDashboardRenderer(context: Context) {
    private val paint = TextPaint(Paint.ANTI_ALIAS_FLAG)
    private val path = Path()
    private val body = Typeface.create("sans-serif-medium", Typeface.BOLD)
    private val number = Typeface.createFromAsset(context.assets, "fonts/ChakraPetch-BoldItalic.ttf")
    private val badge = Typeface.createFromAsset(context.assets, "fonts/Michroma-Regular.ttf")
    private val display = Typeface.createFromAsset(context.assets, "fonts/ZCOOLQingKeHuangYou-Regular.ttf")
    private var day = false
    private lateinit var v: RideThemeViewport
    private lateinit var layout: NavGeometry
    private val ink get() = c(0xf8fafc, 0x0f172a)
    private val sub get() = c(0xa8b5cb, 0x45556a)
    private val deck get() = c(0x050608, 0xedf0f5)
    private val blue get() = c(0x38bdf8, 0x007aff)
    private val green get() = c(0x30d158, 0x16a34a)
    private val red get() = c(0xff3b30, 0xdc2626)
    private val orange get() = c(0xff9f0a, 0xf97316)
    private val island get() = c(0x06070a, 0x11141a)

    private fun c(night: Int, light: Int) = (if (day) light else night) or -0x1000000
    private fun alpha(color: Int, fraction: Float) =
        (color and 0xffffff) or ((255 * fraction.coerceIn(0f, 1f)).roundToInt() shl 24)
    private fun pen(color: Int, width: Float = 0f): Paint {
        paint.shader = null
        paint.color = color
        paint.style = if (width > 0f) Paint.Style.STROKE else Paint.Style.FILL
        paint.strokeWidth = width
        paint.strokeCap = Paint.Cap.ROUND
        paint.strokeJoin = Paint.Join.ROUND
        return paint
    }
    private fun fill(g: Canvas, r: NavBox, color: Int, radius: Float = 0f) =
        g.drawRoundRect(r.x, r.y, r.right, r.bottom, radius, radius, pen(color))
    private fun card(g: Canvas, r: NavBox, warn: Boolean = false) {
        val radius = if (v.small) 12f else 14f
        pen(ink).shader = LinearGradient(r.x, r.y, r.x, r.bottom, c(0x161922, 0xffffff),
            c(0x0d0f15, 0xf8fafc), Shader.TileMode.CLAMP)
        g.drawRoundRect(r.x, r.y, r.right, r.bottom, radius, radius, paint)
        if (warn) fill(g, r, alpha(red, .14f), radius)
        pen(ink, 1f).shader = LinearGradient(r.x, r.y, r.right, r.bottom,
            alpha(Color.WHITE, if (day) 1f else .28f), if (day) c(0, 0xbfc9db) else alpha(blue, .16f),
            Shader.TileMode.CLAMP)
        g.drawRoundRect(r.x + .5f, r.y + .5f, r.right - .5f, r.bottom - .5f, radius, radius, paint)
        g.drawLine(r.x + radius, r.y + 1f, r.right - radius, r.y + 1f, pen(alpha(Color.WHITE, if (day) .9f else .12f), 1f))
    }
    private fun text(g: Canvas, value: String, x: Float, y: Float, width: Float, size: Float,
                     color: Int, face: Typeface = body, align: Paint.Align = Paint.Align.CENTER) {
        if (width < 2 || value.isBlank()) return
        pen(color)
        paint.typeface = if (v.small && face === display) body else face
        paint.textAlign = align
        paint.textSize = size
        paint.isFakeBoldText = face === display && !v.small
        val flat = if ('\n' in value) value.replace('\n', ' ') else value
        val real = if (paint.measureText(flat) > width) TextUtils.ellipsize(flat, paint, width, TextUtils.TruncateAt.END).toString() else flat
        val px = when (align) { Paint.Align.LEFT -> x; Paint.Align.RIGHT -> x + width; else -> x + width * .5f }
        g.drawText(real, px, y - (paint.ascent() + paint.descent()) / 2f, paint)
        paint.isFakeBoldText = false
    }
    private fun bar(g: Canvas, b: NavBox, value: Float, color: Int) {
        fill(g, b, alpha(sub, .22f), 2f)
        if (value.isFinite() && value > 0f) fill(g, b.copy(w = b.w * value.coerceIn(0f, 1f)), color, 2f)
    }
    private inline fun fade(g: Canvas, a: Float, block: () -> Unit) {
        if (a <= 0f) return
        if (a >= 1f) { block(); return }
        val save = g.saveLayerAlpha(0f, 0f, v.w, v.h, (255f * a).roundToInt())
        try { block() } finally { g.restoreToCount(save) }
    }
    private fun arc(g: Canvas, x: Float, y: Float, radius: Float, from: Float, sweep: Float, color: Int, width: Float) =
        g.drawArc(x - radius, y - radius, x + radius, y + radius, from, sweep, false, pen(color, width))
    private fun disc(g: Canvas, x: Float, y: Float, radius: Float) {
        pen(ink).shader = RadialGradient(x, y - radius * .32f, radius * 1.18f,
            intArrayOf(c(0x374458, 0xffffff), c(0x101621, 0xeef4fa), c(0x070b11, 0xcfd9e5)),
            null, Shader.TileMode.CLAMP)
        g.drawCircle(x, y, radius, paint)
        g.drawCircle(x, y, radius, pen(alpha(sub, .28f), 1f))
    }
    private fun tick(g: Canvas, x: Float, y: Float, radius: Float, angle: Float, inner: Float, color: Int, width: Float) {
        val a = angle * (Math.PI / 180.0)
        val dx = cos(a).toFloat() * radius
        val dy = sin(a).toFloat() * radius
        g.drawLine(x + dx * inner, y + dy * inner, x + dx, y + dy, pen(color, width))
    }
    private fun ring(g: Canvas, intro: NavIntro) {
        val mix = intro.slide
        val x = v.w * .5f + (layout.dial.cx - v.w * .5f) * mix
        val y = v.h * .5f + (layout.centerY - v.h * .5f) * mix
        val start = min(v.h * .36f, 128f)
        val radius = start + (layout.radius - start) * mix
        val sweep = min(1f, (intro.tick + 1) / 12f)
        fade(g, 1f - mix) {
            disc(g, x, y, radius * .78f)
            repeat(60) { i ->
                val major = i % 5 == 0
                tick(g, x, y, radius, 6f * i - 90f, if (major) .83f else .90f,
                    if (min(i, 60 - i) <= sweep * 30f) blue else alpha(sub, .2f), if (major) 3f else 1f)
            }
            arc(g, x, y, radius * .8f, -90f - 180f * sweep, 360f * sweep, blue, 2f)
            text(g, "YADAFLOW", x - radius, y - 10f, 2 * radius, radius * .12f, ink, badge)
            text(g, "领航", x - radius, y + 16f, 2 * radius, radius * .2f, blue, display)
        }
    }

    fun draw(g: Canvas, r: RideDashboardReading, settings: RideDashboardSettings, light: Boolean,
             model: InstrumentModel, width: Float, height: Float, nowMs: Long, bootMs: Long?) {
        day = light
        if (!::v.isInitialized || v.model != model || v.width != width || v.height != height) {
            v = RideThemeViewport(model, width, height)
            layout = NavGeometry(v)
        }
        g.drawColor(deck)
        val save = g.save()
        try {
            g.scale(v.scale, v.scale)
            val intro = NavIntro.at(bootMs, r.speed)
            val over = (r.speed ?: 0f) > settings.track.threshold
            val cfg = settings.nav
            fade(g, intro.slide) {
                drawMap(g, r, cfg, nowMs)
                card(g, layout.dial, over)
                layout.widgetA?.let { widget(g, it, cfg.slotA, r, intro.reveal) }
                layout.widgetB?.let { widget(g, it, cfg.slotB, r, intro.reveal) }
                layout.mini?.let { mini ->
                    card(g, mini)
                    val hasClock = cfg.slotA == NavWidget.CLOCK || cfg.slotB == NavWidget.CLOCK
                    text(g, if (hasClock) "YADAFLOW" else r.clockText ?: "--:--", mini.x + 9, 30f, mini.w - 18, 19f, ink, number, Paint.Align.LEFT)
                    if (cfg.slotA != NavWidget.TRIP && cfg.slotB != NavWidget.TRIP)
                        text(g, "本次 " + fmt("%.1f km", r.kilometers), mini.x + 9, 52f, mini.w - 18, 12f, sub, body, Paint.Align.LEFT)
                    text(g, if (hasClock) screen() + "″ 领航" else heading(r), mini.x + 9, 73f, mini.w - 18, 12f, blue, body, Paint.Align.LEFT)
                }
                turn(g, layout.turn, r)
                eta(g, layout.eta, r, intro.reveal)
            }
            if (intro.tick < 22) ring(g, intro)
            fade(g, intro.slide) { dial(g, r, settings, intro, over) }
            if (intro.tick in 22..28) {
                val at = (v.w + v.h + 120f) * intro.reveal - 80f
                val layer = g.save()
                g.translate(at, 0f)
                g.rotate(45f)
                pen(ink).shader = LinearGradient(-40f, 0f, 40f, 0f, intArrayOf(0, 0x38ffffff, 0), null, Shader.TileMode.CLAMP)
                g.drawRect(-40f, -v.w, 40f, v.w + v.h, paint)
                g.restoreToCount(layer)
            }
            if (over) {
                val emphasis = (0.72 + .18 * sin((nowMs % 1600) * Math.PI / 800.0)).toFloat()
                g.drawRect(2.5f, 2.5f, v.w - 2.5f, v.h - 2.5f, pen(alpha(red, emphasis), 5f))
            }
            // The actual vehicle owns its parking indicator. Never draw a counterfeit P.
            if (v.five) g.drawRect(v.w / 2f - 56f / v.scale, v.h - 30f / v.scale,
                v.w / 2f + 56f / v.scale, v.h, pen(deck))
        } finally { g.restoreToCount(save) }
    }

    private fun screen() = when (v.model) {
        InstrumentModel.YADEA_43 -> "4.3"
        InstrumentModel.YADEA -> "5"
        InstrumentModel.YADEA_6 -> "6"
        InstrumentModel.YADEA_7 -> "7"
    }
    private fun fmt(format: String, value: Double) = String.format(Locale.ROOT, format, value)
    private fun heading(r: RideDashboardReading): String {
        val bearing = r.bearing?.takeIf { it.isFinite() } ?: return "航向待定"
        val names = arrayOf("北", "东北", "东", "东南", "南", "西南", "西", "西北")
        return "%03d°  %s".format(Locale.ROOT, (bearing.roundToInt() + 360) % 360, names[((bearing / 45f).roundToInt() + 8) % 8])
    }
    private fun distance(m: Int) = if (m < 1000) "$m m" else fmt("%.1f km", m / 1000.0)

    private fun dial(g: Canvas, r: RideDashboardReading, settings: RideDashboardSettings, intro: NavIntro, over: Boolean) {
        val box = layout.dial
        val x = box.cx
        val y = layout.centerY
        val radius = layout.radius
        val hudY = box.y + if (v.small) 13f else 15f
        val status = if (over) "速度提醒" else if (r.speed == null) "GPS 待定位" else "● GPS"
        text(g, if (v.small) status else screen() + "″ · 领航", box.x + 10, hudY, 85f, 11f,
            if (over && v.small) red else sub, body, Paint.Align.LEFT)
        if (v.small) {
            text(g, data(settings.nav.slotA, r).value, x - 9, hudY, box.w / 2f, 11f, ink, body, Paint.Align.RIGHT)
        } else {
            if (over) fill(g, NavBox(box.right - 83f, hudY - 10f, 73f, 20f), red, 10f)
            text(g, status, box.right - 83, hudY, 73f, 11f, if (over) Color.WHITE else if (r.speed == null) sub else green)
        }
        val count = if (v.small) 36 else 48
        val ratio = (r.dialSpeed / max(60, settings.track.threshold)).coerceIn(0f, 1f)
        val progress = intro.slide * (1f - intro.reveal) + ratio * intro.reveal
        val active = if (over) red else blue
        repeat(count) { i ->
            val t = i.toFloat() / (count - 1)
            val major = i % 4 == 0 || i == count - 1
            val color = when {
                t > progress -> alpha(sub, .32f)
                over -> red
                t < .35f -> c(0x2563eb, 0x007aff)
                t < .72f -> blue
                else -> c(0xbae6fd, 0x0284c7)
            }
            tick(g, x, y, radius, 145f + 250f * t, if (major) .8f else .87f, color, if (major) 2.5f else 1.25f)
        }
        disc(g, x, y, radius * .72f)
        arc(g, x, y, radius * .765f, 145f, 250f * progress, active, if (v.small) 2f else 3f)
        val angle = (145f + 250f * progress) * Math.PI / 180
        g.drawCircle(x + cos(angle).toFloat() * radius * .765f, y + sin(angle).toFloat() * radius * .765f,
            3f, pen(if (day) blue else Color.WHITE))
        val speed = r.speed?.roundToInt()?.toString() ?: "—"
        val font = if (v.small) 35f else (radius * .67f).coerceIn(54f, 62f)
        text(g, speed, x - radius, y - if (v.small) 5f else 8f, radius * 2, font, if (over) red else ink, number)
        text(g, "KM/H", x - radius, y + if (v.small) 17f else 27f, radius * 2, if (v.small) 8f else 9f, sub, badge)
        if (!v.small && r.speed != null && y + radius + 14f < box.bottom) {
            text(g, "均速 " + r.averageSpeed.roundToInt() + "   ·   极速 " + r.maximumSpeed.roundToInt(),
                box.x + 8, box.bottom - 16f, box.w - 16, 12f, sub)
        }
    }

    private fun glyph(g: Canvas, x: Float, y: Float, size: Float, turn: RideTurn?, color: Int) {
        val save = g.save()
        g.translate(x, y)
        g.scale(size / 40f, size / 40f)
        path.reset()
        when (turn) {
            RideTurn.LEFT, RideTurn.RIGHT -> {
                if (turn == RideTurn.LEFT) g.scale(-1f, 1f)
                path.moveTo(-9f, 14f); path.lineTo(-9f, 1f); path.quadTo(-9f, -9f, 1f, -9f)
                path.lineTo(13f, -9f); path.moveTo(6f, -16f); path.lineTo(13f, -9f); path.lineTo(6f, -2f)
            }
            RideTurn.KEEP_LEFT, RideTurn.KEEP_RIGHT -> {
                if (turn == RideTurn.KEEP_LEFT) g.scale(-1f, 1f)
                path.moveTo(-8f, 13f); path.lineTo(-8f, 4f); path.quadTo(-8f, 0f, -2f, -5f)
                path.lineTo(9f, -14f); path.lineTo(9f, -3f); path.moveTo(-2f, -14f); path.lineTo(9f, -14f)
            }
            RideTurn.ROUNDABOUT -> {
                path.arcTo(-12f, -10f, 12f, 14f, 90f, 306f, true)
                path.moveTo(7f, -8f); path.lineTo(15f, -16f); path.lineTo(15f, -7f); path.moveTo(7f, -16f); path.lineTo(15f, -16f)
            }
            RideTurn.CROSS -> for (dy in -12..12 step 6) { path.moveTo(-13f, dy.toFloat()); path.lineTo(13f, dy.toFloat()) }
            RideTurn.U_TURN -> {
                path.moveTo(10f, 14f); path.lineTo(10f, -4f)
                path.cubicTo(10f, -18f, -10f, -18f, -10f, -4f); path.lineTo(-10f, 9f)
                path.moveTo(-16f, 3f); path.lineTo(-10f, 9f); path.lineTo(-4f, 3f)
            }
            RideTurn.STRAIGHT -> {
                path.moveTo(0f, 14f); path.lineTo(0f, -14f); path.moveTo(-9f, -5f); path.lineTo(0f, -14f); path.lineTo(9f, -5f)
            }
            RideTurn.FINISH -> {
                path.moveTo(-10f, 15f); path.lineTo(-10f, -15f); path.lineTo(13f, -15f)
                path.lineTo(7f, -7f); path.lineTo(13f, 1f); path.lineTo(-10f, 1f)
            }
            null -> {
                g.drawCircle(0f, 0f, 11f, pen(color, 3f))
                for (d in intArrayOf(-1, 1)) {
                    path.moveTo(0f, 9f * d); path.lineTo(0f, 16f * d)
                    path.moveTo(9f * d, 0f); path.lineTo(16f * d, 0f)
                }
            }
        }
        g.drawPath(path, pen(color, if (turn == null) 3f else 4.5f))
        g.restoreToCount(save)
    }

    private fun turn(g: Canvas, box: NavBox, r: RideDashboardReading) {
        card(g, box)
        val cue = r.navigation
        val close = (cue?.distanceMeters ?: Int.MAX_VALUE) <= 80 || r.guideMode == RideGuideMode.OFF_ROUTE
        val color = if (close) orange else if (cue != null) green else blue
        val size = if (v.small) 38f else 44f
        val y = box.y + box.h * .255f
        fill(g, NavBox(box.x + 10, y - size / 2, size, size), alpha(color, .13f), size * .24f)
        glyph(g, box.x + 10 + size * .5f, y, size * .82f,
            if (r.guideMode == RideGuideMode.ARRIVED) RideTurn.FINISH else cue?.turn, color)
        val tx = box.x + size + 20
        val primary = cue?.let { distance(it.distanceMeters) } ?: r.guideMode.title
        val font = if (cue == null) { if (v.small) 16f else 19f } else { if (v.small) 28f else 34f }
        text(g, primary, tx, y, box.right - tx - 7, if (primary.length > 6) font * .82f else font,
            ink, if (cue == null) display else number, Paint.Align.LEFT)
        val detail = cue?.let { if (it.road.isBlank()) it.turn.label else it.turn.label + " · " + it.road } ?: r.guideMode.detail
        text(g, detail, box.x + 10, box.y + box.h * .56f, box.w - 20, if (v.small) 16f else 20f, ink, display)
        val h = if (v.small) 22f else 28f
        val cap = NavBox(box.x + 9, box.bottom - h - 8, box.w - 18, h)
        fill(g, cap, c(0x1d2432, 0xe2e8f0), h / 2)
        g.drawRoundRect(cap.x, cap.y, cap.right, cap.bottom, h / 2, h / 2, pen(alpha(sub, .3f), 1f))
        val next = cue?.following
        if (next != null) {
            glyph(g, cap.x + 15, cap.cy, 14f, next.turn, color)
            text(g, "随后 " + distance(next.distanceMeters) + " · " + next.turn.label,
                cap.x + 26, cap.cy, cap.w - 32, if (v.small) 11f else 13f, ink, body, Paint.Align.LEFT)
        } else {
            val label = if (r.guideMode == RideGuideMode.NOTICE) "高德通知联动中" else cue?.turn?.label ?: "高德骑行导航"
            text(g, label, cap.x + 5, cap.cy, cap.w - 10, 12.5f, color)
        }
    }

    private fun eta(g: Canvas, b: NavBox, r: RideDashboardReading, reveal: Float) {
        val floating = !v.five
        if (floating) fill(g, b, island, b.h / 2) else card(g, b)
        val color = if (floating) Color.WHITE else ink
        val cue = r.navigation
        val meters = cue?.remainingMeters
        if (meters == null) {
            if (r.guideMode == RideGuideMode.NOTICE && !floating) {
                val age = r.noticeAgeSeconds ?: 0
                text(g, "更新于 ${age}s 前", b.x + 8, b.cy - 9f, b.w - 16, 13.5f, color)
                text(g, "15s 无更新自动隐藏", b.x + 8, b.cy + 10f, b.w - 16, 11f, sub)
                return
            }
            val label = if (r.guideMode == RideGuideMode.NOTICE) "高德通知联动中" else r.guideMode.title
            text(g, label, b.x + 8, b.cy, b.w - 16, 14f, color)
            return
        }
        val eta = cue.remainingMinutes?.let { "约 $it 分钟" } ?: "时间待定"
        text(g, distance(meters) + "  ·  " + eta, b.x + 6, b.cy - if (floating) 1 else 5, b.w - 12,
            if (floating) 13f else 15f, color)
        cue.totalMeters?.takeIf { it > 0 }?.let { total ->
            bar(g, NavBox(b.x + 16, b.bottom - if (floating) 4 else 12, b.w - 32, 3f), (1f - meters.toFloat() / total) * reveal, green)
        }
    }

    private data class Widget(val value: String, val detail: String, val ratio: Float?, val tint: Int)
    private fun data(kind: NavWidget, r: RideDashboardReading): Widget {
        when (kind) {
            NavWidget.MUSIC -> {
                val track = r.track ?: return Widget("暂无播放", "手机音乐", null, sub)
                val progress = track.durationMillis?.takeIf { it > 0 }?.let { d -> track.positionMillis?.toFloat()?.div(d) }
                return Widget(track.title, track.artist.ifBlank { "正在播放" }, progress, blue)
            }
            NavWidget.CLOCK -> return Widget(r.clockText ?: "--:--", heading(r), null, blue)
            NavWidget.TRIP -> return Widget(fmt("%.2f km", r.kilometers),
                (r.elapsedSeconds / 60).toString() + " 分钟 · 极速 " + if (r.speed == null && r.maximumSpeed == 0f) "—" else r.maximumSpeed.roundToInt().toString() + " km/h", null, blue)
            NavWidget.ACCEL -> {
                val elapsed = r.acceleration.firstOrNull { it.target == 40 }?.seconds
                return Widget(elapsed?.let { fmt("%.2f s", it) } ?: "— s",
                    r.liveG?.let { fmt("%+.2f G", it.toDouble()) } ?: "— G", r.liveG, blue)
            }
            else -> Unit
        }
        val b = r.bms ?: return Widget("BMS 未连接", "可切换纯手机预设", null, sub)
        return when (kind) {
            NavWidget.RANGE -> {
                val charge = b.percent?.let { "$it%" } ?: "—%"
                val estimate = r.rangeKm?.let { fmt("%.1f km", it) } ?: "— km"
                Widget("$charge  ·  $estimate", r.wattHoursPerKm?.let { fmt("均耗 %.1f Wh/km", it) } ?: "等待行程电耗",
                    b.percent?.div(100f), green)
            }
            NavWidget.POWER -> {
                val watts = b.watts
                val current = b.amps?.let { fmt("%+.1f A", it) } ?: "— A"
                val volts = b.volts?.let { fmt("%.1f V", it) } ?: "— V"
                Widget(watts?.let { "$it W" } ?: "— W", "$volts  ·  $current", watts?.let { abs(it / 5000f) },
                    if (watts != null && watts < 0) green else blue)
            }
            else -> Widget(b.cellDelta?.let { fmt("%.0f mV", it * 1000) } ?: "— mV",
                (b.temperature?.let { fmt("电池 %.0f°C", it) } ?: "温度 —°C") + " · 均衡 " + (b.details["均衡"] ?: "—"),
                null, if (b.hasAlarm) red else green)
        }
    }

    private fun widget(g: Canvas, b: NavBox, kind: NavWidget, r: RideDashboardReading, reveal: Float) {
        card(g, b)
        val item = data(kind, r)
        val music = kind == NavWidget.MUSIC
        val x = b.x + 12f
        val w = b.w - 24f
        val compact = b.h <= 76f
        val tiny = if (compact) 10.5f else 12f
        if (music) {
            g.drawCircle(x + 7f, b.y + 15f, 7f, pen(item.tint, 1.5f))
            g.drawCircle(x + 7f, b.y + 15f, 2.5f, pen(item.tint))
        }
        val offset = if (music) 21f else 0f
        text(g, kind.label, x + offset, b.y + if (compact) 11f else 15f, w - offset, tiny, sub, body, Paint.Align.LEFT)
        val chinese = music || item.value.any { it.code >= 0x4e00 && it.code <= 0x9fff }
        val size = when { compact -> 16f; chinese -> 18f; item.value.length > 13 -> 20f; else -> 24f }
        text(g, item.value, x, b.cy - 1f, w, size, ink, if (chinese) display else number, Paint.Align.LEFT)
        text(g, item.detail, x, b.bottom - if (compact) 13f else 18f, w, tiny, sub, body, Paint.Align.LEFT)
        val ratio = item.ratio?.takeIf { it.isFinite() } ?: return
        val track = NavBox(x, b.bottom - if (compact) 6f else 8f, w, 3f)
        if (kind == NavWidget.ACCEL) {
            fill(g, track, alpha(sub, .25f), 1.5f)
            val length = min(1f, abs(ratio)) * w / 2
            fill(g, track.copy(x = track.cx - if (ratio < 0) length else 0f, w = length),
                if (ratio < 0) orange else blue, 1.5f)
        } else bar(g, track, ratio * reveal, item.tint)
    }

    private fun line(g: Canvas, points: List<Pair<Float, Float>>, color: Int, thickness: Float) {
        path.reset()
        if (points.size < 2) return
        points.forEachIndexed { i, pt ->
            if (i == 0) path.moveTo(pt.first, -pt.second) else path.lineTo(pt.first, -pt.second)
        }
        g.drawPath(path, pen(color, thickness))
    }

    private data class ProjectedPoint(val x: Float, val y: Float, val persp: Float)

    private fun drawNotice3D(g: Canvas, box: NavBox, r: RideDashboardReading, cue: RideNavigationCue, nowMs: Long) {
        val scale = box.h / 384f
        val cx = box.cx
        val egoY = box.y + 312f * scale
        val horY = box.y + 58f * scale
        fun project(wx: Float, wz: Float): ProjectedPoint {
            val persp = 1f / (1f + wz * 2.35f)
            val sy = horY + (egoY - horY) * persp + (1f - persp) * 6f * scale
            val sx = cx + wx * persp * scale
            return ProjectedPoint(sx, sy, persp)
        }
        fun quad(p0: ProjectedPoint, p1: ProjectedPoint, p2: ProjectedPoint, p3: ProjectedPoint, fillColor: Int, strokeColor: Int = 0, strokeW: Float = 0f) {
            path.reset()
            path.moveTo(p0.x, p0.y); path.lineTo(p1.x, p1.y); path.lineTo(p2.x, p2.y); path.lineTo(p3.x, p3.y)
            path.close()
            g.drawPath(path, pen(fillColor))
            if (strokeW > 0f) g.drawPath(path, pen(strokeColor, strokeW))
        }

        val turn = cue.turn
        val distMeters = cue.distanceMeters
        val close = distMeters <= 80
        val frame = (nowMs / 100L).toInt()
        val scrollPhase = (((frame % 24) + 24) % 24) / 24f
        val chevPhase = (((frame % 10) + 10) % 10) / 10f
        val zJ = (0.14f + (distMeters / 360f) * 0.56f).coerceIn(0.17f, 0.68f)
        val roadHalfW = 72f
        val crossHalfZ = 0.11f
        val zJ0 = max(-0.05f, zJ - crossHalfZ)
        val zJ1 = min(1.02f, zJ + crossHalfZ)
        val isLeft = turn == RideTurn.LEFT || turn == RideTurn.KEEP_LEFT
        val isRight = turn == RideTurn.RIGHT || turn == RideTurn.KEEP_RIGHT
        val isUTurn = turn == RideTurn.U_TURN

        // 1. Authentic Map Canvas Ground
        fill(g, box, c(0x0c1018, 0xe8edf3))

        // 2. Subtle Elevated 3D City Block Footprints (scrolling toward ego at 10 FPS)
        val blockFill = c(0x131926, 0xf4f7fb)
        val blockTop = c(0x171f2e, 0xffffff)
        val blockEdge = c(0x1f2a3d, 0xd4dde8)
        for (i in 0 until 6) {
            val z0 = ((i + (1f - scrollPhase)) / 6f) * 1.12f - 0.10f
            val z1 = z0 + 0.12f
            if (z1 < -0.05f || z0 > 1.05f) continue
            if (isLeft || isRight) {
                if (!(z1 < zJ - crossHalfZ - 0.03f || z0 > zJ + crossHalfZ + 0.03f)) continue
            }
            for (side in intArrayOf(-1, 1)) {
                val innerX = side * (roadHalfW + 18f)
                val outerX = side * (roadHalfW + 150f)
                val za = max(-0.08f, z0)
                val zb = min(1.05f, z1)
                val a = project(innerX, za); val b = project(outerX, za)
                val cPt = project(outerX, zb); val d = project(innerX, zb)
                quad(a, b, cPt, d, blockFill, blockEdge, 0.8f * scale)
                val lift0 = 4f * a.persp * scale
                val lift1 = 4f * d.persp * scale
                quad(
                    ProjectedPoint(a.x, a.y - lift0, a.persp),
                    ProjectedPoint(b.x, b.y - lift0, b.persp),
                    ProjectedPoint(cPt.x, cPt.y - lift1, cPt.persp),
                    ProjectedPoint(d.x, d.y - lift1, d.persp),
                    blockTop, blockEdge, 0.7f * scale,
                )
            }
        }

        // 3. Main Avenue Asphalt + 4-Way Cross-Street Intersection
        val roadFill = c(0x1b2333, 0xffffff)
        val roadCasing = c(0x28344a, 0xcad4e2)
        quad(
            project(-roadHalfW, -0.18f), project(roadHalfW, -0.18f),
            project(roadHalfW, 1.08f), project(-roadHalfW, 1.08f), roadFill,
        )
        if (!isUTurn) {
            quad(
                project(-360f, zJ0), project(360f, zJ0),
                project(360f, zJ1), project(-360f, zJ1), roadFill,
            )
        }
        val curbPen = pen(roadCasing, 1.5f * scale)
        for (side in intArrayOf(-1, 1)) {
            val x = side * roadHalfW
            if (isUTurn) {
                val p0 = project(x, -0.18f); val p1 = project(x, 1.08f)
                g.drawLine(p0.x, p0.y, p1.x, p1.y, curbPen)
            } else {
                val p0 = project(x, -0.18f); val p1 = project(x, zJ0)
                val p2 = project(x, zJ1); val p3 = project(x, 1.08f)
                val cOut0 = project(side * 360f, zJ0); val cOut1 = project(side * 360f, zJ1)
                path.reset(); path.moveTo(p0.x, p0.y); path.lineTo(p1.x, p1.y); path.lineTo(cOut0.x, cOut0.y)
                g.drawPath(path, curbPen)
                path.reset(); path.moveTo(cOut1.x, cOut1.y); path.lineTo(p2.x, p2.y); path.lineTo(p3.x, p3.y)
                g.drawPath(path, curbPen)
            }
        }
        if (isUTurn) {
            val medCol = c(0x0f1520, 0xd8e0eb)
            quad(project(-7f, -0.18f), project(7f, -0.18f), project(7f, zJ - 0.06f), project(-7f, zJ - 0.06f), medCol, roadCasing, 1f * scale)
            quad(project(-7f, zJ + 0.14f), project(7f, zJ + 0.14f), project(7f, 1.08f), project(-7f, 1.08f), medCol, roadCasing, 1f * scale)
        }

        // 4. Scrolling Perspective Lane Dashes + Zebra Crosswalk & Stop Line
        val laneCol = c(0x334155, 0xcbd5e1)
        val laneXs = if (isUTurn) floatArrayOf(-38f, 38f) else floatArrayOf(-24f, 24f)
        for (i in 0 until 7) {
            val zd0 = ((i + (1f - scrollPhase)) / 7f) * 1.05f - 0.08f
            val zd1 = zd0 + 0.045f
            if (zd1 < -0.05f || zd0 > 1.02f) continue
            if (!isUTurn && !(zd1 < zJ0 - 0.04f || zd0 > zJ1 + 0.02f)) continue
            for (lx in laneXs) {
                val a = project(lx, zd0); val b = project(lx, zd1)
                g.drawLine(a.x, a.y, b.x, b.y, pen(laneCol, max(1f, 2f * a.persp * scale)))
            }
        }
        if (!isUTurn) {
            val cwZ0 = zJ0 - 0.036f
            val cwZ1 = zJ0 - 0.008f
            if (cwZ0 > -0.08f) {
                val zebraCol = if (close) alpha(orange, if (day) 0.50f else 0.45f) else alpha(c(0x94a3b8, 0x94a3b8), if (day) 0.42f else 0.24f)
                var wx = -54f
                while (wx <= 54f) {
                    quad(project(wx - 5f, cwZ0), project(wx + 5f, cwZ0), project(wx + 5f, cwZ1), project(wx - 5f, cwZ1), zebraCol)
                    wx += 18f
                }
                val sL = project(-roadHalfW + 8f, cwZ0 - 0.012f)
                val sR = project(roadHalfW - 8f, cwZ0 - 0.012f)
                g.drawLine(sL.x, sL.y, sR.x, sR.y,
                    pen(if (close) orange else alpha(c(0xcbd5e1, 0x64748b), 0.55f), (if (close) 2.5f else 1.5f) * scale))
            }
        }

        // 5. Cased 3D Navigation Route Ribbon (Amap Emerald Green) + Flowing Chevrons
        val routeMain = c(0x22c55e, 0x16a34a)
        val routeCasing = c(0x14532d, 0x15803d)
        val worldPts = ArrayList<Pair<Float, Float>>(40)
        if (isLeft || isRight) {
            val sgn = if (isLeft) -1f else 1f
            val turnR = 0.08f
            for (i in 0..14) {
                val z = -0.10f + (i / 14f) * ((zJ - turnR) - (-0.10f))
                worldPts.add(0f to z)
            }
            val p0x = 0f; val p0z = zJ - turnR
            val p1x = 0f; val p1z = zJ
            val p2x = sgn * 52f; val p2z = zJ
            for (i in 1..12) {
                val u = i / 12f
                val v1 = 1f - u
                worldPts.add(
                    (v1 * v1 * p0x + 2f * v1 * u * p1x + u * u * p2x) to
                        (v1 * v1 * p0z + 2f * v1 * u * p1z + u * u * p2z),
                )
            }
            for (i in 1..12) {
                worldPts.add((sgn * (52f + (i / 12f) * 280f)) to zJ)
            }
        } else if (isUTurn) {
            for (i in 0..14) {
                worldPts.add(32f to (-0.10f + (i / 14f) * (zJ - (-0.10f))))
            }
            for (i in 1..14) {
                val ang = (i / 14.0) * Math.PI
                worldPts.add((cos(ang).toFloat() * 32f) to (zJ + sin(ang).toFloat() * 0.11f))
            }
            for (i in 1..12) {
                worldPts.add(-32f to (zJ - (i / 12f) * (zJ + 0.08f)))
            }
        } else {
            for (i in 0..24) {
                worldPts.add(0f to (-0.10f + (i / 24f) * 1.15f))
            }
        }
        val routePts = worldPts.map { project(it.first, it.second) }

        fun strokeProjectedRibbon(baseHalfW: Float, color: Int) {
            val fillPen = pen(color)
            for (i in 0 until routePts.size - 1) {
                val p0 = routePts[i]; val p1 = routePts[i + 1]
                val dx = p1.x - p0.x; val dy = p1.y - p0.y
                val len = hypot(dx, dy).coerceAtLeast(1f)
                val nx = -dy / len; val ny = dx / len
                val w0 = baseHalfW * p0.persp * scale
                val w1 = baseHalfW * p1.persp * scale
                path.reset()
                path.moveTo(p0.x + nx * w0, p0.y + ny * w0)
                path.lineTo(p1.x + nx * w1, p1.y + ny * w1)
                path.lineTo(p1.x - nx * w1, p1.y - ny * w1)
                path.lineTo(p0.x - nx * w0, p0.y - ny * w0)
                path.close()
                g.drawPath(path, fillPen)
                g.drawCircle(p1.x, p1.y, w1, fillPen)
            }
        }
        strokeProjectedRibbon(15.5f, routeCasing)
        strokeProjectedRibbon(12.2f, routeMain)

        // Flowing white directional chevrons along the route
        var ci = 2
        while (ci < routePts.size - 3) {
            val idx = min(routePts.size - 2, (ci + chevPhase * 4f).toInt())
            val p0 = routePts[idx]; val p1 = routePts[idx + 1]
            val angDeg = Math.toDegrees(atan2((p1.y - p0.y).toDouble(), (p1.x - p0.x).toDouble())).toFloat()
            val sc = p0.persp * scale
            val sv = g.save()
            g.translate(p0.x, p0.y)
            g.rotate(angDeg)
            path.reset()
            path.moveTo(-4.5f * sc, -5.5f * sc)
            path.lineTo(2.5f * sc, 0f)
            path.lineTo(-4.5f * sc, 5.5f * sc)
            g.drawPath(path, pen(alpha(Color.WHITE, 0.82f), max(1.2f, 2.2f * sc)))
            g.restoreToCount(sv)
            ci += 4
        }

        // 6. Iconic Real-Nav Bold White Turn Guidance Arrow Locked on the Intersection
        if (turn != RideTurn.STRAIGHT) {
            val jCenter = project(0f, zJ)
            val sc = (jCenter.persp * 1.15f).coerceIn(0.58f, 1.05f) * scale
            val blinkScale = if (close && (frame / 2) % 2 == 0) 1.07f else 1.0f
            val arrowOutline = if (close) orange else routeCasing
            val sv = g.save()
            g.translate(jCenter.x, jCenter.y)
            g.scale(sc * blinkScale, sc * blinkScale)
            path.reset()
            if (isLeft || isRight) {
                if (isRight) g.scale(-1f, 1f)
                path.moveTo(7f, 30f)
                path.lineTo(7f, 4f)
                path.quadTo(7f, -8f, -5f, -8f)
                path.lineTo(-22f, -8f)
                path.lineTo(-22f, -18f)
                path.lineTo(-44f, 0f)
                path.lineTo(-22f, 18f)
                path.lineTo(-22f, 8f)
                path.lineTo(-5f, 8f)
                path.quadTo(-7f, 8f, -7f, 10f)
                path.lineTo(-7f, 30f)
                path.close()
            } else {
                path.moveTo(22f, 24f)
                path.lineTo(22f, -4f)
                path.cubicTo(22f, -26f, -22f, -26f, -22f, -4f)
                path.lineTo(-22f, 6f)
                path.lineTo(-32f, 6f)
                path.lineTo(-16f, 26f)
                path.lineTo(0f, 6f)
                path.lineTo(-10f, 6f)
                path.lineTo(-10f, -4f)
                path.cubicTo(-10f, -12f, 10f, -12f, 10f, -4f)
                path.lineTo(10f, 24f)
                path.close()
            }
            g.drawPath(path, pen(arrowOutline, if (close) 5.5f else 4f))
            g.drawPath(path, pen(Color.WHITE))
            g.restoreToCount(sv)
        }

        // 7. Spatial Mini Road-Name Label Anchored on Target Branch
        if ((isLeft || isRight) && cue.road.isNotBlank()) {
            val sgn = if (isLeft) -1f else 1f
            val lblPt = project(sgn * 138f, zJ)
            val pillW = 86f * scale
            val pillH = 22f * scale
            val px = (lblPt.x - pillW / 2f).coerceIn(box.x + 8f, box.right - pillW - 8f)
            val py = (lblPt.y - 30f * scale).coerceIn(box.y + 42f * scale, egoY - pillH - 22f * scale)
            val labelBox = NavBox(px, py, pillW, pillH)
            fill(g, labelBox, c(0x0b1019, 0xffffff), 6f * scale)
            g.drawRoundRect(labelBox.x + 0.5f, labelBox.y + 0.5f, labelBox.right - 0.5f, labelBox.bottom - 0.5f,
                6f * scale, 6f * scale, pen(if (close) orange else routeMain, 1.2f * scale))
            text(g, cue.road, labelBox.x + 4f, labelBox.cy, labelBox.w - 8f, 11.5f * scale, ink, body)
        }

        // 8. Authentic Ego-Vehicle Navigation Puck (at y = 312, cleanly above P-gear y = 354)
        val egoX = if (isUTurn) project(32f, 0f).x else cx
        val fanR = 52f * scale
        pen(green).shader = RadialGradient(egoX, egoY - 10f * scale, fanR,
            intArrayOf(alpha(green, 0.32f), alpha(green, 0f)),
            null, Shader.TileMode.CLAMP)
        g.drawArc(egoX - fanR, egoY - fanR, egoX + fanR, egoY + fanR, -129.6f, 79.2f, true, paint)
        paint.shader = null
        val discR = 16f * scale
        g.drawCircle(egoX, egoY, discR, pen(Color.WHITE))
        g.drawCircle(egoX, egoY, discR, pen(if (day) alpha(c(0, 0x0f172a), 0.18f) else alpha(blue, 0.45f), 1.5f * scale))
        path.reset()
        path.moveTo(egoX, egoY - 9f * scale)
        path.lineTo(egoX + 7.5f * scale, egoY + 6.5f * scale)
        path.lineTo(egoX, egoY + 3f * scale)
        path.lineTo(egoX - 7.5f * scale, egoY + 6.5f * scale)
        path.close()
        g.drawPath(path, pen(c(0x16a34a, 0x16a34a)))

        // 9. Atmospheric Horizon Sky Vignette + Bottom P-gear Fade + <=80m Side Pulse Strip
        val skyH = 88f * scale
        val skyCol = c(0x06080d, 0xdbe3ee)
        pen(skyCol).shader = LinearGradient(0f, box.y, 0f, box.y + skyH,
            intArrayOf(skyCol, alpha(skyCol, 0.78f), alpha(skyCol, 0f)),
            floatArrayOf(0f, 0.45f, 1f), Shader.TileMode.CLAMP)
        g.drawRect(box.x, box.y, box.right, box.y + skyH, paint)
        paint.shader = null

        val bot0 = box.y + 338f * scale
        val bot1 = box.y + 354f * scale
        pen(deck).shader = LinearGradient(0f, bot0, 0f, bot1, alpha(deck, 0f), deck, Shader.TileMode.CLAMP)
        g.drawRect(box.x, bot0, box.right, box.y + 356f * scale, paint)
        paint.shader = null

        if (close && (frame / 2) % 2 == 0) {
            val ex = if (isRight) box.right - 3f else box.x
            pen(orange).shader = LinearGradient(0f, box.y + 50f * scale, 0f, box.y + 340f * scale,
                intArrayOf(alpha(orange, 0f), alpha(orange, 0.95f), alpha(orange, 0f)),
                floatArrayOf(0f, 0.5f, 1f), Shader.TileMode.CLAMP)
            g.drawRect(ex, box.y + 50f * scale, ex + 3f, box.y + 340f * scale, paint)
            if (turn == RideTurn.STRAIGHT) {
                g.drawRect(box.right - 3f, box.y + 50f * scale, box.right, box.y + 340f * scale, paint)
            }
            paint.shader = null
        }
    }

    private fun drawMap(g: Canvas, r: RideDashboardReading, cfg: NavConfig, nowMs: Long) {
        val box = layout.map
        val guide = RideGuideFrame(r.guideMode, r.navigation)
        val kind = navCanvasMode(guide, r.accuracy != null, r.trail.size)
        val cue = r.navigation
        val route = cue?.takeIf { kind == NavCanvasMode.ROUTE }
        val near = (route?.distanceMeters ?: Int.MAX_VALUE) <= 80
        val riderX = box.cx
        val riderY = box.h * if (v.five) .67f else .65f
        val heading = r.bearing?.takeIf { it.isFinite() && it >= 0f && it <= 360f }
            ?: route?.upcoming?.firstOrNull { hypot(it.first, it.second) > 4f }?.let {
                Math.toDegrees(atan2(it.first, it.second).toDouble()).toFloat()
            }
        val scale = if (v.small) .93f else if (near) 1.58f else 1.24f
        val base = g.save()
        g.clipRect(box.x, box.y, box.right, box.bottom)
        fill(g, box, c(0x0d1016, 0xe8ecf2))
        val pose = kind == NavCanvasMode.POSITION || kind == NavCanvasMode.ROUTE || kind == NavCanvasMode.TRAIL
        if (pose) {
            val transformed = g.save()
            g.translate(riderX, riderY)
            g.rotate(-(heading ?: 0f))
            g.scale(scale, scale)
            for (i in -500..500 step 50) {
                val grid = pen(alpha(sub, .13f), .8f / scale)
                g.drawLine(-500f, i.toFloat(), 500f, i.toFloat(), grid)
                g.drawLine(i.toFloat(), -500f, i.toFloat(), 500f, grid)
            }
            g.drawCircle(0f, 0f, 100f, pen(alpha(blue, .32f), 1f / scale))
            g.drawCircle(0f, 0f, 200f, pen(alpha(blue, .32f), 1f / scale))
            if (route != null) {
                line(g, route.passed, alpha(sub, .8f), 6f / scale)
                line(g, route.upcoming, alpha(island, .75f), (if (v.small) 10f else 14f) / scale)
                line(g, route.upcoming, if (near) orange else green, (if (v.small) 7f else 10f) / scale)
                var toTurn = route.distanceMeters.toFloat()
                for (i in 1 until route.upcoming.size) {
                    val a = route.upcoming[i - 1]
                    val b = route.upcoming[i]
                    val length = hypot(b.first - a.first, b.second - a.second)
                    if (length < .5f) continue
                    val ux = (b.first - a.first) / length
                    val uy = (a.second - b.second) / length
                    if (toTurn in 0f..length && route.turn != RideTurn.STRAIGHT) {
                        g.drawCircle(a.first + ux * toTurn, -a.second + uy * toTurn, 7f / scale, pen(Color.WHITE, 2f / scale))
                    }
                    toTurn -= length
                    var d = 26f
                    while (length > 35f && d < min(length, 400f)) {
                        val x = a.first + ux * d
                        val y = -a.second + uy * d
                        path.reset()
                        path.moveTo(x - 3f * uy, y + 3f * ux)
                        path.lineTo(x + 4f * ux, y + 4f * uy)
                        path.lineTo(x + 3f * uy, y - 3f * ux)
                        g.drawPath(path, pen(Color.WHITE, 2f / scale))
                        d += 50f
                    }
                }
            } else if (kind == NavCanvasMode.TRAIL) {
                line(g, r.trail, alpha(blue, .75f), 3f / scale)
            }
            g.restoreToCount(transformed)
            for (meters in intArrayOf(100, 200)) {
                val y = riderY - meters * scale
                if (y > 52f) text(g, meters.toString() + "m", riderX + 12, y, 48f, 10f, sub, body, Paint.Align.LEFT)
            }
            g.drawCircle(riderX, riderY, 23f, pen(alpha(blue, .18f)))
            path.reset()
            if (heading == null) path.addCircle(riderX, riderY, 8f, Path.Direction.CW)
            else {
                path.moveTo(riderX, riderY - 21)
                path.lineTo(riderX + 15, riderY + 15)
                path.lineTo(riderX, riderY + 9)
                path.lineTo(riderX - 15, riderY + 15)
                path.close()
            }
            g.drawPath(path, pen(c(0x0a84ff, 0x007aff)))
            g.drawPath(path, pen(Color.WHITE, 3f))
        } else if (kind == NavCanvasMode.NOTICE && cue != null) {
            drawNotice3D(g, box, r, cue, nowMs)
        } else {
            // Non-notice fallback (OFF_ROUTE / ARRIVED / AWAIT).
            val title = when (kind) {
                NavCanvasMode.OFF_ROUTE -> r.guideMode.detail
                NavCanvasMode.ARRIVED -> "已到达目的地"
                else -> "等待 GPS 定位"
            }
            val tint = when (kind) {
                NavCanvasMode.OFF_ROUTE -> orange
                NavCanvasMode.ARRIVED -> green
                else -> blue
            }
            val cy = box.cy - 16f
            val icon = if (kind == NavCanvasMode.ARRIVED) RideTurn.FINISH else cue?.turn
            g.drawCircle(box.cx, cy, 38f, pen(alpha(tint, .1f)))
            glyph(g, box.cx, cy, 42f, icon, tint)
            text(g, title, box.x + 12, cy + 65f, box.w - 24, if (v.small) 14f else 18f, ink, display)
        }
        val showClock = cfg.slotA != NavWidget.CLOCK && (v.small || cfg.slotB != NavWidget.CLOCK) && (v.small || v.five)
        val label = when (kind) {
            NavCanvasMode.ROUTE -> "矢量路线"
            NavCanvasMode.TRAIL -> "骑行轨迹"
            NavCanvasMode.POSITION -> "已定位 · 无路线"
            NavCanvasMode.NOTICE -> "高德通知"
            NavCanvasMode.OFF_ROUTE -> r.guideMode.title
            NavCanvasMode.ARRIVED -> "导航结束"
            NavCanvasMode.AWAIT -> "等待定位"
        }
        val status = if (showClock && r.clockText != null) label + "  ·  " + r.clockText else label
        val pw = if (showClock) 172f else 132f
        val pill = NavBox(box.cx - pw / 2f, 10f, pw, 28f)
        fill(g, pill, island, 14f)
        if (kind == NavCanvasMode.NOTICE) {
            val age = r.noticeAgeSeconds ?: 0
            val fresh = max(0.15f, 1f - age / 15f)
            g.drawRoundRect(pill.x + 0.5f, pill.y + 0.5f, pill.right - 0.5f, pill.bottom - 0.5f, 14f, 14f,
                pen(if (day) alpha(c(0, 0x0f172a), 0.16f) else alpha(Color.WHITE, 0.14f), 1f))
            val dotColor = if (fresh > 0.3f) alpha(c(0x30d158, 0x22c55e), 0.35f + 0.65f * fresh) else orange
            g.drawCircle(pill.x + 17f, pill.cy, 3.4f, pen(dotColor))
            text(g, status, pill.x + 13f, pill.cy, pill.w - 16f, 12.5f, Color.WHITE)
        } else {
            text(g, status, pill.x + 5, pill.cy, pill.w - 10, 13f, Color.WHITE)
        }
        if (route != null && route.road.isNotBlank()) {
            val w = min(box.w - 24f, route.road.length * 16f + 38f)
            val road = NavBox(box.cx - w / 2, riderY + 26, w, 27f)
            fill(g, road, island, 13.5f)
            text(g, route.road, road.x + 8, road.cy, road.w - 16, if (v.small) 13f else 16f, Color.WHITE, display)
        }
        g.restoreToCount(base)
        g.drawLine(box.x, 0f, box.x, v.h, pen(alpha(sub, .22f), 1f))
        if (!v.small) g.drawLine(box.right, 0f, box.right, v.h, pen(alpha(sub, .22f), 1f))
    }
}
