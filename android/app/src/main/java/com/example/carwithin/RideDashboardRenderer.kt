package com.example.carwithin

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PathMeasure
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.TextUtils
import android.text.TextPaint
import java.util.Locale
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sin

internal data class RideDashboardReading(
    val speed: Float?,
    val dialSpeed: Float,
    val bearing: Float?,
    val accuracy: Int?,
    val altitude: Int?,
    val phoneBattery: Int?,
    val kilometers: Double,
    val elapsedSeconds: Long,
    val maximumSpeed: Float,
    val averageSpeed: Double,
    val acceleration: List<RideAccelerationReading>,
    val navigation: RideNavigationCue?,
    val bms: BmsReading?,
    val track: RideTrack?,
    val trail: List<Pair<Float, Float>> = emptyList(),
    val peakPower: Int? = null,
    val peakCurrent: Double? = null,
    val peakG: Float? = null,
    val wattHoursPerKm: Double? = null,
    val rangeKm: Double? = null,
    val guideMode: RideGuideMode = RideGuideMode.FREE,
    val liveG: Float? = null,
    val trackFix: android.location.Location? = null,
    val clockText: String? = null,
    val noticeAgeSeconds: Int? = null,
)

internal class RideDashboardRenderer(context: Context) {
    private val paint = TextPaint(Paint.ANTI_ALIAS_FLAG)
    private val imagePaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val arcBounds = RectF()
    private val crop = Rect()
    private val path = Path()
    private val routePath = Path()
    private val pathMeasure = PathMeasure()
    private val position = FloatArray(2)
    private val tangent = FloatArray(2)
    private val heavy = Typeface.create("sans-serif-black", Typeface.NORMAL)
    private val bold = Typeface.create("sans-serif", Typeface.BOLD)
    private val regular = Typeface.create("sans-serif", Typeface.NORMAL)
    private val medium = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    private val italic = Typeface.create("sans-serif", Typeface.BOLD_ITALIC)
    private val dialFonts = mapOf(
        RideDialFont.ORIGINAL to Typeface.createFromAsset(context.assets, "fonts/AaFengKuangYuanShiRen.ttf"),
        RideDialFont.HEAVY to heavy,
        RideDialFont.ROUNDED to Typeface.create("sans-serif-medium", Typeface.BOLD),
        RideDialFont.MONO to Typeface.create("monospace", Typeface.BOLD),
        RideDialFont.SPORT to Typeface.create("sans-serif-condensed", Typeface.BOLD_ITALIC),
    )
    private val darkFace = RadialGradient(400f, 240f, 120f, intArrayOf(rgb(0x181C24), rgb(0x0A0C11)),
        floatArrayOf(0.1f, 1f), Shader.TileMode.CLAMP)
    private val lightFace = RadialGradient(400f, 240f, 120f,
        intArrayOf(Color.WHITE, rgb(0xF6F8FB), rgb(0xE2E8F0)), floatArrayOf(0.1f, 0.80f, 1f), Shader.TileMode.CLAMP)
    private val stripes = intArrayOf(rgb(0x1C85E6), rgb(0x331F9E), rgb(0xDB1721))

    private var logicalWidth = WIDTH.toFloat()
    private var topRightOrbInset = 0f
    private var bottomRightOrbInset = 0f
    private var topLeftClearance = 0f
    private val isWideMode get() = logicalWidth > WIDTH + 1f
    private val rightEdge get() = logicalWidth - 28f
    private val headerRightEdge get() = rightEdge - topRightOrbInset
    private val contentWidth get() = rightEdge - 28f
    private val sideGap get() = 30f
    private val cardW get() = (contentWidth - 240f - sideGap * 2f) / 2f
    private val cardCx get() = cardW / 2f
    private val dialCx get() = logicalWidth / 2f
    private val rightCardX get() = dialCx + 120f + sideGap
    private var activeCardRightInset = 0f

    private val navRenderer by lazy(LazyThreadSafetyMode.NONE) { AeroNavDashboardRenderer(context.applicationContext) }
    private val trackRenderer by lazy(LazyThreadSafetyMode.NONE) { TrackDashboardRenderer(context.applicationContext) }

    // Canvas is already translated to the top-left of the selected physical viewport.
    // Five inch uses exactly 800×384 inside the application's 800×480 phone source.
    fun drawTheme(
        canvas: Canvas, reading: RideDashboardReading, settings: RideDashboardSettings, light: Boolean,
        model: InstrumentModel, width: Float, height: Float, bootMs: Long? = null,
        nowMs: Long = android.os.SystemClock.elapsedRealtime(),
    ) {
        if (width <= 0f || height <= 0f) return
        val save = canvas.save()
        try {
            canvas.clipRect(0f, 0f, width, height)
            when (settings.theme) {
                RideTheme.NAV -> navRenderer.draw(canvas, reading, settings, light, model, width, height, nowMs, bootMs)
                RideTheme.F1 -> trackRenderer.draw(canvas, reading, settings, light, model, width, height, nowMs, bootMs)
                RideTheme.M_POWER -> {
                    val scale = minOf(width / WIDTH, height / 384f)
                    val logicalW = width / scale
                    val wide = logicalW > WIDTH + 1f
                    val seven = model == InstrumentModel.YADEA_7
                    canvas.translate(0f, (height - 384f * scale) * .5f)
                    canvas.scale(scale, scale)
                    canvas.clipRect(0f, 0f, logicalW, 384f)
                    canvas.translate(0f, -INSTRUMENT_TOP)
                    draw(canvas, reading, settings, light, logicalW, if (wide) 104f else 0f,
                        if (wide && seven) 36f else 0f, if (!wide) 0f else if (seven) 6f else 8f)
                }
            }
        } finally { canvas.restoreToCount(save) }
    }

    fun draw(
        canvas: Canvas,
        reading: RideDashboardReading,
        settings: RideDashboardSettings,
        light: Boolean,
        canvasWidth: Float = WIDTH.toFloat(),
        topRightOrbInset: Float = 0f,
        bottomRightOrbInset: Float = 0f,
        topLeftClearance: Float = 0f,
        model: InstrumentModel = InstrumentModel.YADEA,
        bootMs: Long? = null,
    ) {
        if (settings.theme != RideTheme.M_POWER) {
            val save = canvas.save()
            try {
                canvas.translate(0f, INSTRUMENT_TOP)
                drawTheme(canvas, reading, settings, light, model, canvasWidth, 384f, bootMs)
            } finally { canvas.restoreToCount(save) }
            return
        }
        logicalWidth = canvasWidth.coerceAtLeast(WIDTH.toFloat())
        this.topRightOrbInset = topRightOrbInset.coerceAtLeast(0f)
        this.bottomRightOrbInset = bottomRightOrbInset.coerceAtLeast(0f)
        this.topLeftClearance = topLeftClearance.coerceAtLeast(0f)
        this.activeCardRightInset = 0f
        val palette = if (light) LIGHT else DARK
        val dial = dialFonts.getValue(settings.dialFont)
        canvas.drawColor(palette.background)
        header(canvas, reading, palette)
        drawSide(canvas, 28f, settings.left, reading, palette, dial, topRightAvoid = 0f)
        val savedDial = canvas.save()
        canvas.translate(dialCx - 400f, 0f)
        speedDial(canvas, reading, palette, dial)
        canvas.restoreToCount(savedDial)
        val right = if (settings.autoBms && reading.bms != null) {
            settings.right.copy(bottom = RideSmallWidget.VOLT_AMP)
        } else settings.right
        drawSide(canvas, rightCardX, right, reading, palette, dial, topRightAvoid = if (topRightOrbInset > 0f) 76f else 0f)
        docks(canvas, reading, palette)
    }

    private fun header(c: Canvas, r: RideDashboardReading, p: Palette) {
        val logoY = 76f + topLeftClearance
        stripes(c, 28f, logoY, 9f, 20f, 10f)
        c.save()
        c.translate(57.5f, logoY)
        c.scale(0.4f, 0.4f)
        polygon(c, p.silver, 0f, 50f, 25f, 0f, 42f, 0f, 42f, 23f, 53.5f, 0f, 71f, 0f, 71f, 50f,
            56f, 50f, 56f, 26f, 44f, 50f, 30f, 50f, 30f, 26f, 18f, 50f)
        c.restore()
        text(c, "Power", 91f, logoY + 20f, 28f, p.silver, bold)
        val bearing = r.bearing ?: 0f
        val compassW = 156f
        val compassX = (dialCx - compassW - 14f).coerceAtLeast(220f)
        text(c, r.bearing?.let(::headingText) ?: "方位罗盘", compassX, 87f, 18f, p.paper, medium)
        line(c, compassX, 102f, compassX + compassW, 102f, 1f, p.border)
        for (tick in 0..12) {
            val x = compassX + tick * (compassW / 12f)
            val major = tick % 3 == 0
            val h = if (major) 3.5f else 2f
            line(c, x, 102f - h, x, 102f + h, 1f, alpha(p.secondary, if (major) 0.55f else 0.30f))
        }
        circle(c, compassX + bearing / 360f * compassW, 102f, 3f, p.paper)
        val tripX = dialCx + 24f
        valueUnit(c, decimal(r.kilometers, 2), "km", tripX, 87f, 20f, 12.5f, p, medium)
        text(c, "本次里程", tripX, 106f, 12.5f, p.secondary, medium)
        val gps = r.accuracy?.let { "GPS ±$it m" } ?: "GPS · 等待定位"
        val bms = r.bms
        if (bms != null) {
            val amps = bms.amps?.let { decimal(abs(it), 1) } ?: "—"
            val volts = bms.volts?.let { decimal(it, 1) } ?: "—"
            val x = headerRightEdge - width(amps, 20f, medium) - width(volts, 20f, medium) - width("V  ·  A", 12.5f, medium)
            val next = valueUnit(c, volts, "V  ·", x, 87f, 20f, 12.5f, p, medium, gap = 1f)
            valueUnit(c, amps, "A", next + 6f, 87f, 20f, 12.5f, p, medium, gap = 1f)
            text(c, r.phoneBattery?.let { "手机 $it% · $gps" } ?: gps, headerRightEdge, 106f, 12.5f, p.secondary, medium, RIGHT)
        } else {
            val percent = r.phoneBattery?.let { "$it%" } ?: "—%"
            val x = headerRightEdge - width(percent, 20f, medium)
            val labelX = x - width("手机  ", 13f, medium)
            val bx = labelX - 32f
            outline(c, bx, 75f, bx + 24f, 87f, 3.5f, alpha(p.secondary, 0.9f), 1.3f)
            round(c, bx + 25.5f, 77.5f, bx + 28f, 84.5f, 1f, p.secondary)
            if (r.phoneBattery != null && r.phoneBattery > 0) {
                round(c, bx + 2.5f, 77.5f, bx + 2.5f + 19f * r.phoneBattery / 100f, 84.5f, 1.5f,
                    batteryColor(r.phoneBattery, p))
            }
            text(c, "手机", labelX, 87f, 13f, p.secondary, medium)
            text(c, percent, x, 87f, 20f, p.paper, medium)
            text(c, gps, headerRightEdge, 106f, 12.5f, p.secondary, medium, RIGHT)
        }
        rect(c, 28f, 114f, headerRightEdge, 115f, p.border)
    }

    private fun speedDial(c: Canvas, r: RideDashboardReading, p: Palette, dial: Typeface) {
        fill(p.surface)
        paint.shader = if (p.light) lightFace else darkFace
        c.drawCircle(400f, 240f, 120f, paint)
        paint.shader = null
        stroke(if (p.light) rgb(0x64748B) else p.border, if (p.light) 2f else 1f)
        c.drawCircle(400f, 240f, 120f, paint)
        val progress = (r.dialSpeed / 60f).coerceIn(0f, 1f)
        val red = r.speed != null && r.dialSpeed >= 40f
        val accent = if (red) p.red else if (r.dialSpeed >= 30f) p.amber else p.cyan
        val sweep = 240f * progress
        val end = 150f + sweep
        val track = alpha(p.track, if (p.light) 0.55f else 0.78f)
        arc(c, 400f, 240f, 114f, 150f, 240f, 5f, track)
        if (progress > 0.002f) {
            val tail = minOf(sweep, 99f)
            val step = tail / 24f
            for (i in 0 until 24) {
                val f = (i + 1) / 24f
                arc(c, 400f, 240f, 100f, end - tail + step * i, step, 22f,
                    alpha(accent, (if (p.light) 0.14f else 0.24f) * f * f), Paint.Cap.BUTT)
            }
            arc(c, 400f, 240f, 114f, 150f, sweep, 5f, accent)
        }
        for (kmh in 0..60 step 2) {
            val fraction = kmh / 60f
            val rad = radians(150f + 240f * fraction)
            val major = kmh % 10 == 0
            val active = progress > 0f && fraction <= progress + 0.002f
            val outer = 109f
            val inner = outer - if (major) 11f else if (kmh % 5 == 0) 7f else 4f
            val color = when {
                major && (active || p.light) -> p.paper
                major -> alpha(p.secondary, 0.62f)
                p.light -> alpha(p.secondary, 0.62f)
                else -> alpha(p.secondary, 0.32f)
            }
            ray(c, 400f, 240f, rad, inner, outer, if (major) if (p.light) 3.2f else 2.4f
                else if (p.light) 1.5f else 1.1f, color)
            if (major) {
                val labelColor = if (kmh >= 40) alpha(p.red, if (active) 1f else 0.68f) else if (active) p.paper else p.secondary
                val x = 400f + cos(rad) * 90f
                val y = 240f + sin(rad) * 90f
                centered(c, kmh.toString(), x, y, 12.5f, labelColor, dial)
            }
        }
        circle(c, 400f, 240f, 66f, p.well)
        stroke(if (p.light) p.track else p.border, if (p.light) 1.5f else 1f)
        c.drawCircle(400f, 240f, 66f, paint)
        if (progress > 0f) ray(c, 400f, 240f, radians(end), 68f, 117f, if (p.light) 3.8f else 3.2f,
            if (red) p.red else if (p.light) p.paper else Color.WHITE)
        circle(c, 400f, 190f, 4f, accent)
        val speed = r.speed?.roundToInt()?.toString() ?: "—"
        centered(c, speed, 400f, 238f, if (speed.length > 2) 64f else 78f,
            if (r.speed == null) p.secondary else if (red) p.speedRed else p.paper, dial)
        text(c, "km/h", 400f, 289f, 13.5f, p.secondary, medium, CENTER)
        val battery = r.bms?.percent ?: r.phoneBattery
        if (battery == null) {
            stripes(c, 387f, 322f, 7f, 12f, 5f, 1f)
        } else {
            val pct = battery.coerceIn(0, 100)
            val shade = batteryColor(pct, p)
            arc(c, 400f, 240f, 74f, 140.4f, -100.8f, 4.5f, track)
            if (pct > 0) arc(c, 400f, 240f, 74f, 140.4f, -100.8f * pct / 100, 4.5f, shade)
            val value = "$pct%"
            val x = 400f - (18f + width(value, 16.5f, dial)) / 2
            val y = 323f
            polygon(c, shade, x + 7.5f, y, x + 7.5f, y + 6.5f, x + 13f, y + 6.5f,
                x + 5.5f, y + 16.5f, x + 5.5f, y + 9.5f, x, y + 9.5f)
            text(c, value, x + 18f, 337f, 16.5f, p.paper, dial)
        }
    }

    private fun drawSide(
        c: Canvas, x: Float, side: RideSide, r: RideDashboardReading, p: Palette, dial: Typeface, topRightAvoid: Float,
    ) {
        val saved = c.save()
        c.translate(x, 122f)
        if (side.mode == RideSideMode.SINGLE) {
            activeCardRightInset = topRightAvoid
            when (side.large) {
                RideLargeWidget.NAV -> navigation(c, r, p, dial)
                RideLargeWidget.POWER -> power(c, r, p, dial)
                RideLargeWidget.MUSIC -> music(c, r.track, p, dial, full = true)
                RideLargeWidget.EMPTY -> Unit
            }
        } else {
            activeCardRightInset = topRightAvoid
            drawSmall(c, side.top, r, p, dial)
            c.translate(0f, 131f)
            activeCardRightInset = 0f
            drawSmall(c, side.bottom, r, p, dial)
        }
        activeCardRightInset = 0f
        c.restoreToCount(saved)
    }

    private fun drawSmall(c: Canvas, widget: RideSmallWidget, r: RideDashboardReading, p: Palette, dial: Typeface) {
        when (widget) {
            RideSmallWidget.NAV -> miniNav(c, r, p, dial)
            RideSmallWidget.MUSIC -> music(c, r.track, p, dial, full = false)
            RideSmallWidget.VOLT_AMP -> voltage(c, r, p, dial)
            RideSmallWidget.TEMP_DELTA -> temperature(c, r, p, dial)
            RideSmallWidget.ACCEL_50, RideSmallWidget.ACCEL_30, RideSmallWidget.ACCEL_40 ->
                acceleration(c, r, p, dial, checkNotNull(widget.accelerationTarget))
            RideSmallWidget.RANGE -> range(c, r, p, dial)
            RideSmallWidget.TRIP -> trip(c, r, p, dial)
            RideSmallWidget.EMPTY -> Unit
        }
    }

    private fun navigation(c: Canvas, r: RideDashboardReading, p: Palette, dial: Typeface) {
        val cue = r.navigation
        val close = cue != null && cue.distanceMeters in 1..45 && cue.turn != RideTurn.STRAIGHT
        val accent = if (close) p.amber else p.cyan
        cardBody(c, 252f, p, if (close) alpha(p.amber, 0.72f) else p.border) {
            if (close) rect(c, 0f, 0f, cardW, 70f, alpha(p.amber, 0.08f))
            round(c, 12f, 13f, 56f, 57f, 12f, alpha(accent, if (close) 0.22f else 0.16f))
            direction(c, cue?.turn, 34f, 35f, 26f, 3f, if (close || cue == null || p.light) accent else p.paper)
            if (cue == null) {
                val label = if (r.guideMode == RideGuideMode.FREE) r.bearing?.let(::headingText) else null
                bounded(c, label ?: r.guideMode.title, 66f, 39f, cardW - 74f, 23f, p.paper, bold)
                bounded(c, r.guideMode.detail, 66f, 61f, cardW - 74f, 12.5f, p.secondary, medium)
            } else {
                valueUnit(c, distanceNumber(cue.distanceMeters), if (cue.distanceMeters < 1000) "m" else "km",
                    66f, 41f, 28f, 13.5f, p, dial)
                bounded(c, "${cue.turn.label} · ${cue.road}", 66f, 61f, cardW - 74f, 13.5f,
                    if (close) p.amber else p.paper, medium)
            }
            rect(c, 12f, 70f, cardW - 12f, 71f, p.border)
            val frame = RideGuideFrame(r.guideMode, cue)
            if (frame.canDrawRoute || frame.canDrawTrail(r.trail.size)) {
                radar(c, r, p, accent)
            } else {
                guidanceFallback(c, frame, p, accent)
            }
            val left = cue?.remainingMeters?.let { "剩余 ${distanceText(it)}" }
                ?: r.accuracy?.let { "GPS ±$it m" } ?: "GPS 未定位"
            val right = cue?.remainingMinutes?.let { "约 $it 分钟" } ?: r.bearing?.let(::headingText).orEmpty()
            capsule(c, 10f, 212f, cardW - 20f, 28f, p, left, right, accent)
        }
    }

    // Never substitute a radar, a marker or invented streets for missing geometry.
    private fun guidanceFallback(c: Canvas, frame: RideGuideFrame, p: Palette, accent: Int) {
        val turn = frame.cue?.turn
        val notice = frame.mode == RideGuideMode.NOTICE
        val label = when (frame.mode) {
            RideGuideMode.NOTICE -> "高德通知 · 无路线图"
            RideGuideMode.GPS -> "定位后显示轨迹"
            RideGuideMode.ARRIVED -> "本次导航完成"
            RideGuideMode.REROUTING, RideGuideMode.MATCHING, RideGuideMode.OFF_ROUTE -> "路线指引已暂停"
            else -> "暂无路线图"
        }
        round(c, 10f, 81f, cardW - 10f, 202f, 11f, alpha(accent, 0.045f))
        if (notice && turn != null) {
            direction(c, turn, cardCx, 124f, 50f, 5f, accent)
        } else if (frame.mode == RideGuideMode.ARRIVED) {
            direction(c, RideTurn.FINISH, cardCx, 124f, 38f, 3f, accent)
        } else {
            // A neutral broken line denotes unavailable data, not a position.
            for (i in -1..1) round(c, cardCx + i * 16f - 5f, 123f,
                cardCx + i * 16f + 5f, 127f, 2f, alpha(accent, if (i == 0) 0.8f else 0.4f))
        }
        centered(c, label, cardCx, 174f, 14f, if (notice) p.paper else p.secondary, medium)
    }

    private fun miniNav(c: Canvas, r: RideDashboardReading, p: Palette, dial: Typeface) {
        val cue = r.navigation
        val close = cue != null && cue.distanceMeters in 1..45 && cue.turn != RideTurn.STRAIGHT
        val accent = if (close) p.amber else p.cyan
        cardBody(c, 121f, p) {
            rect(c, 0f, 0f, cardW, 74f, p.navIsland)
            if (!p.light || close) rect(c, 0f, 72f, cardW, 74f, accent)
            direction(c, cue?.turn, 32f, 38f, 28f, 3f, Color.WHITE)
            if (cue == null) {
                bounded(c, r.guideMode.title, 60f, 38f, cardW - 72f, 21f, Color.WHITE, bold)
                bounded(c, r.guideMode.detail, 60f, 59f, cardW - 72f, 13f, p.islandSub, medium)
            } else {
                text(c, distanceText(cue.distanceMeters), 60f, 38f, 24f, Color.WHITE, dial)
                bounded(c, "${cue.turn.label} · ${cue.road}", 60f, 59f, cardW - 72f, 13f, p.islandSub, medium)
            }
            val source = when {
                r.guideMode == RideGuideMode.NOTICE -> "高德通知"
                cue?.remainingMeters != null -> "剩余 ${distanceText(cue.remainingMeters)}"
                else -> "无路线图"
            }
            text(c, source, 14f, 102f, 12f, p.secondary, medium)
            val hint = cue?.remainingMinutes?.let { "约 $it 分钟" }
                ?: r.accuracy?.let { "GPS ±$it m" } ?: "等待 GPS"
            text(c, hint, cardW - 14f, 102f, 12f, accent, medium, RIGHT)
        }
    }

    private fun radar(c: Canvas, r: RideDashboardReading, p: Palette, accent: Int) {
        val ax = cardCx
        val ay = 182f
        c.save()
        c.clipRect(1f, 71f, cardW - 1f, 206f)
        rect(c, 1f, 71f, cardW - 1f, 206f, if (p.light) rgb(0xF2F5FA) else rgb(0x0D1016))
        val grid = if (p.light) alpha(rgb(0x121A29), 0.045f) else alpha(Color.WHITE, 0.035f)
        var gx = 18f
        while (gx <= cardW - 2f) {
            line(c, gx, 71f, gx, 206f, 1f, grid)
            gx += 24f
        }
        for (y in 83..205 step 24) line(c, 1f, y.toFloat(), cardW - 1f, y.toFloat(), 1f, grid)
        stroke(if (p.light) alpha(rgb(0x121A29), 0.07f) else alpha(Color.WHITE, 0.06f), 1f)
        c.drawCircle(ax, ay, 40f, paint)
        c.drawCircle(ax, ay, 80f, paint)
        fill(accent)
        paint.shader = LinearGradient(ax, ay, ax, ay - 74f,
            alpha(accent, if (p.light) 0.12f else 0.14f), alpha(accent, 0f), Shader.TileMode.CLAMP)
        c.drawArc(arcRect(ax, ay, 74f), 242f, 56f, true, paint)
        paint.shader = null

        val cue = r.navigation
        val direction = r.bearing ?: cue?.upcoming?.firstOrNull { hypot(it.first, it.second) > 4f }?.let {
            Math.toDegrees(kotlin.math.atan2(it.first, it.second).toDouble()).toFloat()
        } ?: 0f
        val theta = radians(direction)
        val sinH = sin(theta)
        val cosH = cos(theta)
        val scale = if (cue != null && ((r.speed ?: 0f) < 18f || cue.distanceMeters in 1..45)) 104f / 90f else 104f / 180f
        fun project(points: List<Pair<Float, Float>>) = points.map { (east, north) ->
            (ax + (east * cosH - north * sinH) * scale) to (ay - (east * sinH + north * cosH) * scale)
        }
        if (cue == null || cue.upcoming.isEmpty()) {
            val compass = listOf("N", "E", "S", "W")
            for ((i, label) in compass.withIndex()) {
                val rad = radians(i * 90f - direction)
                val x = ax + sin(rad) * 92f
                val y = ay - cos(rad) * 92f
                if (x in 12f..210f && y in 81f..198f) centered(c, label, x, y, 10f, p.secondary, medium)
            }
            polyline(c, project(r.trail), 3f, alpha(accent, 0.60f))
        } else {
            val passed = project(cue.passed)
            val upcoming = project(cue.upcoming)
            val casing = if (p.light) rgb(0xD6DEEB) else rgb(0x222834)
            polyline(c, passed + if (passed.isEmpty()) upcoming else upcoming.drop(1), 14f, casing)
            polyline(c, passed, 3f, alpha(p.secondary, 0.30f))
            polyline(c, upcoming, 10f, alpha(accent, 0.20f))
            polyline(c, upcoming, 5f, accent)
            if (upcoming.size >= 2) {
                pathMeasure.setPath(routePath, false)
                var distance = 16.8f
                while (distance < pathMeasure.length - 6f) {
                    if (pathMeasure.getPosTan(distance, position, tangent)) {
                        val (x, y) = position
                        val (ux, uy) = tangent
                        path.reset()
                        path.moveTo(x - ux * 2.2f - uy * 2.6f, y - uy * 2.2f + ux * 2.6f)
                        path.lineTo(x + ux * 2.5f, y + uy * 2.5f)
                        path.lineTo(x - ux * 2.2f + uy * 2.6f, y - uy * 2.2f - ux * 2.6f)
                        stroke(alpha(Color.WHITE, 0.75f), 1.4f)
                        c.drawPath(path, paint)
                    }
                    distance += 28f
                }
                if (cue.turn != RideTurn.STRAIGHT && cue.distanceMeters * scale <= pathMeasure.length &&
                    pathMeasure.getPosTan(cue.distanceMeters * scale, position, null)) {
                    circle(c, position[0], position[1], 4.5f, if (cue.distanceMeters in 1..45) p.amber else p.paper)
                }
            }
            cue.following?.let { next ->
                val distance = distanceText(next.distanceMeters)
                val w = 54f + width(distance, 11f, medium)
                round(c, 10f, 79f, 10f + w, 101f, 7f, alpha(p.surface, 0.92f))
                outline(c, 10f, 79f, 10f + w, 101f, 7f, p.border, 1f)
                text(c, "随后", 18f, 94f, 11f, p.secondary, medium)
                direction(c, next.turn, 50f, 90f, 11f, 1.6f, p.paper)
                text(c, distance, 60f, 94f, 11f, p.paper, medium)
            }
        }
        polygon(c, p.paper, ax, ay - 9.5f, ax + 8f, ay + 8.5f, ax, ay + 4.5f, ax - 8f, ay + 8.5f)
        stroke(if (p.light) rgb(0x141923) else rgb(0x0C0F16), 1.8f)
        c.drawPath(path, paint)
        c.restore()
    }

    private fun direction(c: Canvas, turn: RideTurn?, x: Float, y: Float, size: Float, weight: Float, color: Int) {
        c.save()
        c.translate(x, y)
        val scale = size / 26f
        c.scale(scale, scale)
        path.reset()
        fun arrow(px: Float, py: Float, angle: Float) {
            val t = radians(angle)
            val f = cos(t)
            val s = sin(t)
            path.moveTo(px - 6f * f + 5f * s, py - 6f * s - 5f * f)
            path.lineTo(px, py)
            path.lineTo(px - 6f * f - 5f * s, py - 6f * s + 5f * f)
        }
        when (turn) {
            RideTurn.LEFT, RideTurn.RIGHT -> {
                val d = if (turn == RideTurn.LEFT) -1f else 1f
                path.moveTo(-4f * d, 11f)
                path.lineTo(-4f * d, -2f)
                path.quadTo(-4f * d, -7f, d, -7f)
                path.lineTo(11f * d, -7f)
                arrow(11f * d, -7f, if (d < 0f) 180f else 0f)
            }
            RideTurn.KEEP_LEFT, RideTurn.KEEP_RIGHT -> {
                val d = if (turn == RideTurn.KEEP_LEFT) -1f else 1f
                path.moveTo(-3f * d, 11f)
                path.lineTo(-3f * d, 5f)
                path.quadTo(-3f * d, 0f, 1f * d, -4f)
                path.lineTo(9f * d, -12f)
                arrow(9f * d, -12f, if (d < 0f) -135f else -45f)
            }
            RideTurn.U_TURN -> {
                path.moveTo(7f, 11f)
                path.lineTo(7f, -2f)
                path.cubicTo(7f, -14f, -8f, -14f, -8f, -2f)
                path.lineTo(-8f, 6f)
                arrow(-8f, 6f, 90f)
            }
            RideTurn.ROUNDABOUT -> {
                path.arcTo(-8f, -9f, 8f, 7f, 90f, 286f, true)
                path.lineTo(13f, -7f)
                arrow(13f, -7f, -55f)
            }
            RideTurn.CROSS -> {
                for (yLine in -8..8 step 4) {
                    path.moveTo(-10f, yLine.toFloat())
                    path.lineTo(10f, yLine.toFloat())
                }
            }
            RideTurn.FINISH -> {
                path.moveTo(-8f, 11f)
                path.lineTo(-8f, -11f)
                path.lineTo(11f, -11f)
                path.lineTo(7f, -5f)
                path.lineTo(11f, 1f)
                path.lineTo(-8f, 1f)
            }
            RideTurn.STRAIGHT -> {
                path.moveTo(0f, 11f)
                path.lineTo(0f, -11f)
                arrow(0f, -11f, -90f)
            }
            null -> {
                line(c, -8f, 0f, 8f, 0f, 2.5f, color)
                c.restore()
                return
            }
        }
        stroke(color, weight / scale)
        c.drawPath(path, paint)
        c.restore()
    }

    private fun power(c: Canvas, r: RideDashboardReading, p: Palette, dial: Typeface) {
        val watts = r.bms?.watts
        val load = (r.dialSpeed / 60f).coerceIn(0f, 1f)
        val active = when {
            watts == null -> (load * 28).roundToInt()
            watts < 0 -> (-watts / 1500f * 6).roundToInt().coerceIn(0, 6)
            else -> (watts / 3000f * 22).roundToInt().coerceIn(0, 22)
        }
        cardBody(c, 252f, p) {
            text(c, if (watts == null) "SPORT 负荷" else "实时功率", 14f, 23f, 12f, p.secondary, italic)
            for (i in 0 until 28) {
                val angle = radians(140.4f + 259.2f * i / 27f)
                val shade = when {
                    watts == null && i < active -> if (i > 21) p.red else if (r.dialSpeed >= 30f) p.amber else p.cyan
                    watts != null && watts < 0 && i in (6 - active) until 6 -> p.green
                    watts != null && watts >= 0 && i in 6 until (6 + active) -> if (i >= 22) p.red else p.cyan
                    else -> alpha(p.track, if (p.light) 0.55f else 0.45f)
                }
                ray(c, cardCx, 122f, angle, 76f, 88f, 3f, shade)
            }
            text(c, if (watts == null) "0%" else "0", 28f, 194f, 12f, p.secondary, dial)
            text(c, if (watts == null) "100%" else "3.0", cardW - 28f, 194f, 12f, p.secondary, dial, RIGHT)
            val readout = watts?.let { if (abs(it) >= 1000) decimal(it / 1000.0, 2) else it.toString() }
                ?: if (r.speed == null) "—" else (load * 100).roundToInt().toString()
            val unit = when {
                watts == null -> "负荷 %"
                abs(watts) < 1000 -> if (watts < 0) "回充 W" else "输出 W"
                watts < 0 -> "回充 kW"
                else -> "输出 kW"
            }
            text(c, readout, cardCx, 134f, 38f, if (watts != null && watts < 0) p.green else p.paper, dial, CENTER)
            text(c, unit, cardCx, 158f, 12.5f, p.secondary, italic, CENTER)
            rect(c, 0f, 212f, cardW, 252f, p.darkIsland)
            rect(c, 0f, 212f, cardW, 214f, if (p.light) p.cyan else alpha(Color.WHITE, 0.14f))
            text(c, if (watts == null) "峰值负荷" else "峰值功率", 14f, 237f, 12f, p.islandSub, italic)
            val peak = if (watts == null) r.peakG?.let { "+${decimal(it, 2)} G" }
                else r.peakPower?.let { "${decimal(it / 1000.0, 2)} kW" }
            text(c, peak ?: "—", cardW - 14f, 237f, 14f, Color.WHITE, dial, RIGHT)
        }
    }

    private fun music(c: Canvas, track: RideTrack?, p: Palette, dial: Typeface, full: Boolean) {
        cardBody(c, if (full) 252f else 121f, p) {
            val position = track?.positionMillis
            val duration = track?.durationMillis
            val ratio = if (duration != null && position != null && duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f
            val times = if (position != null && duration != null) "${clock(position / 1000)} / ${clock(duration / 1000)}" else "— / —"
            if (full) {
                artwork(c, track, cardCx - 64f, 18f, cardCx + 64f, 146f, 14f, p)
                bounded(c, track?.title ?: "暂无播放", cardCx, 176f, cardW - 34f, 19f, p.paper, bold, CENTER)
                bounded(c, track?.artist?.ifBlank { "—" } ?: "沉浸音乐", cardCx, 196f, cardW - 36f, 12.5f, p.secondary, medium, CENTER)
                progressBar(c, 18f, 210f, cardW - 36f, 4f, ratio, p.track, p.cyan)
                if (position != null && duration != null) {
                    text(c, clock(position / 1000), 18f, 233f, 12f, p.secondary, dial)
                    text(c, clock(duration / 1000), cardW - 18f, 233f, 12f, p.secondary, dial, RIGHT)
                } else text(c, times, cardCx, 233f, 12f, p.secondary, dial, CENTER)
            } else {
                val artW = if (activeCardRightInset > 0f) 76f else 90f
                val textX = artW + 12f
                val notchLeft = if (activeCardRightInset > 0f) cardW - 88f - 10f else cardW - 12f
                val upperTextW = (notchLeft - textX).coerceAtLeast(64f)
                val fullTextW = (cardW - textX - 12f).coerceAtLeast(72f)
                artwork(c, track, 0f, 0f, artW, 121f, 0f, p)
                rect(c, artW - 1f, 0f, artW, 121f, p.border)
                bounded(c, track?.title ?: "暂无播放", textX, 32f, upperTextW, 15.5f, p.paper, bold)
                bounded(c, track?.artist?.ifBlank { "—" } ?: "紧凑音乐", textX, 53f, upperTextW, 12f, p.secondary, medium)
                bounded(c, times, textX, 79f, fullTextW, 12f, p.secondary, dial)
                progressBar(c, textX, 96f, fullTextW, 5f, ratio, p.track, p.cyan)
            }
        }
    }

    private fun artwork(c: Canvas, track: RideTrack?, l: Float, t: Float, r: Float, b: Float, radius: Float, p: Palette) {
        val src = track?.artwork?.takeUnless { it.isRecycled }
        val target = RectF(l, t, r, b)
        c.save()
        clipRound(c, l, t, r, b, radius)
        if (src != null) {
            val scale = maxOf(target.width() / src.width, target.height() / src.height)
            val w = (target.width() / scale).roundToInt().coerceIn(1, src.width)
            val h = (target.height() / scale).roundToInt().coerceIn(1, src.height)
            val x = (src.width - w) / 2
            val y = (src.height - h) / 2
            crop.set(x, y, x + w, y + h)
            c.drawBitmap(src, crop, target, imagePaint)
        } else {
            fill(p.surface)
            paint.shader = LinearGradient(l, t, r, b,
                if (p.light) rgb(0xD1D9EA) else rgb(0x242936),
                if (p.light) rgb(0xEFF3FA) else rgb(0x111620), Shader.TileMode.CLAMP)
            c.drawRect(target, paint)
            paint.shader = null
            stroke(alpha(p.cyan, 0.37f), 1.5f)
            c.drawCircle(target.centerX(), target.centerY(), minOf(target.width(), target.height()) * 0.31f, paint)
            centered(c, "♪", target.centerX(), target.centerY(), 25f, p.cyan, bold)
        }
        c.restore()
    }

    private fun voltage(c: Canvas, r: RideDashboardReading, p: Palette, dial: Typeface) {
        val bms = r.bms
        val amps = bms?.amps
        metric(c, p, dial, "总电压", bms?.volts?.let { decimal(it, 1) } ?: "—", "V",
            if (bms == null) "BMS 未连接" else r.peakCurrent?.let { "MAX ${decimal(it, 1)} A" } ?: "BMS 已连接",
            amps?.let { "${decimal(it, 1)}A" } ?: "—", "电流", abs(amps ?: 0.0).toFloat() / 60f,
            if (amps != null && amps < 0) p.green else p.cyan)
    }

    private fun temperature(c: Canvas, r: RideDashboardReading, p: Palette, dial: Typeface) {
        val bms = r.bms
        val temp = bms?.temperature
        val danger = bms?.hasAlarm == true || temp != null && temp >= 75
        val warn = temp != null && temp >= 55
        val accent = if (danger) p.red else if (warn) p.amber else p.green
        metric(c, p, dial, "电池温度", temp?.let { decimal(it, 0) } ?: "—", "°C",
            if (bms == null) "未连接 BMS" else bms.cellDelta?.let { "电芯压差 · Δ${(it * 1000).roundToInt()}mV" } ?: "电芯压差 · —",
            temp?.let { "${decimal(it, 0)}°" } ?: "—", "温控", (temp?.toFloat() ?: 0f) / 90f, accent,
            badge = if (danger) "警报" else if (warn) "偏高" else null, alert = danger || warn)
    }

    private fun acceleration(c: Canvas, r: RideDashboardReading, p: Palette, dial: Typeface, target: Int) {
        val timer = r.acceleration.firstOrNull { it.target == target }
        val result = timer?.seconds
        val running = timer?.running == true
        val accent = if (running) p.red else if (result != null) p.green else p.cyan
        val status = if (running) "RUN" else if (result != null) "DONE" else "READY"
        metric(c, p, dial, "0–$target KM/H", result?.let { decimal(it, 2) } ?: "—", "s",
            timer?.bestSeconds?.let { "BEST ${decimal(it, 2)} s" } ?: "BEST —",
            r.peakG?.let { "${decimal(it, 2)}G" } ?: "—", "峰值 G", (r.peakG ?: 0f) / 0.6f, accent, badge = status)
    }

    private fun range(c: Canvas, r: RideDashboardReading, p: Palette, dial: Typeface) {
        val bms = r.bms
        val info = if (bms == null) "需连接 BMS"
            else r.wattHoursPerKm?.let { "${decimal(it, 0)} Wh/km" } ?: "电耗数据收集中"
        metric(c, p, dial, "预估真续航", r.rangeKm?.let { decimal(it, 1) } ?: "—", "km", info,
            bms?.percent?.let { "$it%" } ?: "—", "电量", (bms?.percent ?: 0) / 100f, p.green)
    }

    private fun trip(c: Canvas, r: RideDashboardReading, p: Palette, dial: Typeface) {
        metric(c, p, dial, "本次里程", decimal(r.kilometers, 2), "km", "已骑行 ${clock(r.elapsedSeconds)}",
            decimal(r.averageSpeed, 1), "均速", r.averageSpeed.toFloat() / 60f, p.cyan)
    }

    private fun metric(
        c: Canvas, p: Palette, dial: Typeface, title: String, value: String, unit: String, detail: String,
        sideValue: String, sideTitle: String, ratio: Float, accent: Int, badge: String? = null, alert: Boolean = false,
    ) {
        cardBody(c, 121f, p, if (alert) alpha(accent, 0.72f) else p.border) {
            val divX = cardW - 68f
            val sideCx = divX + 34f
            if (alert) rect(c, 0f, 0f, cardW, 121f, alpha(accent, 0.07f))
            rect(c, divX, 10f, divX + 1f, 111f, p.border)
            text(c, title, 14f, 24f, 12f, p.secondary, italic)
            if (badge != null) {
                round(c, divX - 60f, 11f, divX - 10f, 28f, 8.5f, alpha(accent, 0.16f))
                text(c, badge, divX - 35f, 23f, 10f, accent, bold, CENTER)
            }
            val numberColor = if (alert) accent else p.paper
            val size = if (value.length > 4) 30f else 36f
            valueUnit(c, value, unit, 14f, 67f, size, 14f, p, dial, numberColor)
            bounded(c, detail, 14f, 102f, divX - 24f, 12f, p.secondary, medium)
            bounded(c, sideValue, sideCx, 23f, 57f, 13f, p.paper, dial, CENTER)
            val lit = (ratio.coerceIn(0f, 1f) * 12).roundToInt()
            for (i in 0 until 12) {
                val y = 91f - i * 5.1f
                val shade = if (i >= lit) alpha(p.track, if (p.light) 0.65f else 1f) else accent
                round(c, divX + 13f, y, divX + 55f, y + 3.5f, 1f, shade)
            }
            text(c, sideTitle, sideCx, 109f, 10.5f, p.secondary, medium, CENTER)
        }
    }

    private fun docks(c: Canvas, r: RideDashboardReading, p: Palette) {
        val items = listOf(
            DockItem("计时", clock(r.elapsedSeconds), "", 0),
            DockItem("海拔", r.altitude?.toString() ?: "—", if (r.altitude != null) "m" else "", 1),
            DockItem("极速", decimal(r.maximumSpeed, 1), "km/h", 2, r.maximumSpeed / 60f),
            DockItem("均速", decimal(r.averageSpeed, 1), "km/h", 3, (r.averageSpeed / 60.0).toFloat()),
        )
        if (isWideMode) {
            unifiedDock(c, 28f, logicalWidth - 56f, p, items, lastColRightInset = bottomRightOrbInset)
        } else {
            twinDock(c, 28f, p, items[0], items[1])
            twinDock(c, 464f, p, items[2], items[3])
        }
    }

    private data class DockItem(val title: String, val value: String, val unit: String, val icon: Int, val ratio: Float? = null)

    private fun unifiedDock(
        c: Canvas, x: Float, totalW: Float, p: Palette, items: List<DockItem>, lastColRightInset: Float = 0f,
    ) {
        val y = 394f
        val colW = totalW / items.size
        round(c, x, y, x + totalW, y + 50f, 16f, p.surface)
        outline(c, x + 0.5f, y + 0.5f, x + totalW - 0.5f, y + 49.5f, 16f, p.border, 1f)
        for (i in 1 until items.size) {
            val divX = x + colW * i
            rect(c, divX - 0.5f, y + 11f, divX + 0.5f, y + 39f, p.border)
        }
        for ((index, item) in items.withIndex()) {
            val dx = x + 16f + index * colW
            dockIcon(c, dx, y + 7.5f, item.icon, p.secondary)
            text(c, item.title, dx + 17f, y + 18f, 12f, p.secondary, medium)
            val bar = item.ratio
            valueUnit(c, item.value, item.unit, dx, y + if (bar == null) 41f else 39.5f,
                21f, 11.5f, p, bold)
            val barInset = if (index == items.lastIndex) lastColRightInset else 0f
            if (bar != null) progressBar(c, dx, y + 44f, (colW - 32f - barInset).coerceAtLeast(48f), 4f, bar, p.track, if (item.icon == 2) p.amber else p.cyan, minWidth = 6f)
        }
    }

    private fun twinDock(c: Canvas, x: Float, p: Palette, left: DockItem, right: DockItem) {
        val y = 394f
        round(c, x, y, x + 308f, y + 50f, 16f, p.surface)
        outline(c, x + 0.5f, y + 0.5f, x + 307.5f, y + 49.5f, 16f, p.border, 1f)
        rect(c, x + 153.5f, y + 11f, x + 154.5f, y + 39f, p.border)
        for ((index, item) in listOf(left, right).withIndex()) {
            val dx = x + 14f + index * 154f
            dockIcon(c, dx, y + 7.5f, item.icon, p.secondary)
            text(c, item.title, dx + 17f, y + 18f, 12f, p.secondary, medium)
            val bar = item.ratio
            valueUnit(c, item.value, item.unit, dx, y + if (bar == null) 41f else 39.5f,
                21f, 11.5f, p, bold)
            if (bar != null) progressBar(c, dx, y + 44f, 126f, 4f, bar, p.track, if (item.icon == 2) p.amber else p.cyan, minWidth = 6f)
        }
    }

    private fun dockIcon(c: Canvas, x: Float, y: Float, icon: Int, color: Int) {
        c.save()
        c.translate(x, y)
        path.reset()
        when (icon) {
            0 -> {
                stroke(color, 1.4f)
                c.drawCircle(5.5f, 6.5f, 4.5f, paint)
                path.moveTo(5.5f, 4f)
                path.lineTo(5.5f, 6.5f)
                path.lineTo(7.5f, 6.5f)
                path.moveTo(4f, 1f)
                path.lineTo(7f, 1f)
            }
            1 -> {
                path.moveTo(0.5f, 10f)
                path.lineTo(4.5f, 3f)
                path.lineTo(7.5f, 7.5f)
                path.lineTo(9.5f, 5f)
                path.lineTo(12f, 10f)
            }
            2 -> {
                path.moveTo(2f, 9.5f)
                path.lineTo(9.5f, 2f)
                path.moveTo(5f, 2f)
                path.lineTo(9.5f, 2f)
                path.lineTo(9.5f, 6.5f)
            }
            else -> {
                path.arcTo(1.2f, 2.7f, 10.8f, 12.3f, 180f, 180f, true)
                path.moveTo(6f, 7.5f)
                path.lineTo(8.8f, 4.5f)
            }
        }
        stroke(color, 1.4f)
        c.drawPath(path, paint)
        c.restore()
    }

    private fun buildCardPath(w: Float, h: Float, notched: Boolean): Path {
        val r = 14f
        path.reset()
        if (!notched) {
            path.addRoundRect(0.5f, 0.5f, w - 0.5f, h - 0.5f, r, r, Path.Direction.CW)
            return path
        }
        val nx = (w - 88f).coerceAtLeast(r + 40f)
        val ny = 66f
        val nr = 12f
        path.moveTo(0.5f + r, 0.5f)
        path.lineTo(nx - nr, 0.5f)
        path.quadTo(nx, 0.5f, nx, 0.5f + nr)
        path.cubicTo(nx, ny - 4f, nx + 20f, ny, w - 0.5f - nr, ny)
        path.quadTo(w - 0.5f, ny, w - 0.5f, ny + nr)
        path.lineTo(w - 0.5f, h - 0.5f - r)
        path.quadTo(w - 0.5f, h - 0.5f, w - 0.5f - r, h - 0.5f)
        path.lineTo(0.5f + r, h - 0.5f)
        path.quadTo(0.5f, h - 0.5f, 0.5f, h - 0.5f - r)
        path.lineTo(0.5f, 0.5f + r)
        path.quadTo(0.5f, 0.5f, 0.5f + r, 0.5f)
        path.close()
        return path
    }

    private inline fun cardBody(c: Canvas, h: Float, p: Palette, border: Int = p.border, draw: () -> Unit) {
        val notched = activeCardRightInset > 0f
        c.save()
        c.clipPath(buildCardPath(cardW, h, notched))
        rect(c, 0f, 0f, cardW, h, p.surface)
        draw()
        c.restore()
        stroke(border, 1f)
        c.drawPath(buildCardPath(cardW, h, notched), paint)
    }

    private fun capsule(c: Canvas, x: Float, y: Float, w: Float, h: Float, p: Palette,
                        left: String, right: String, accent: Int) {
        round(c, x, y, x + w, y + h, h / 2f, p.capsule)
        text(c, left, x + 10f, y + 18.5f, 12.5f, p.secondary, medium)
        text(c, right, x + w - 10f, y + 18.5f, 12.5f, accent, medium, RIGHT)
    }

    private fun progressBar(c: Canvas, x: Float, y: Float, w: Float, h: Float, ratio: Float,
                            track: Int, accent: Int, minWidth: Float = 0f) {
        round(c, x, y, x + w, y + h, h / 2f, track)
        if (ratio > 0.01f) round(c, x, y, x + maxOf(minWidth, w * ratio.coerceAtMost(1f)), y + h, h / 2f, accent)
    }

    private fun stripes(c: Canvas, x: Float, y: Float, w: Float, h: Float, skew: Float, gap: Float = 0f) {
        stripes.forEachIndexed { index, color ->
            val l = x + index * (w + gap)
            polygon(c, color, l + skew, y, l + w + skew, y, l + w, y + h, l, y + h)
        }
    }

    private fun polyline(c: Canvas, points: List<Pair<Float, Float>>, w: Float, shade: Int) {
        routePath.reset()
        if (points.size < 2) return
        routePath.moveTo(points.first().first, points.first().second)
        for (i in 1 until points.size) routePath.lineTo(points[i].first, points[i].second)
        stroke(shade, w)
        c.drawPath(routePath, paint)
    }

    private fun polygon(c: Canvas, shade: Int, vararg points: Float) {
        path.reset()
        path.moveTo(points[0], points[1])
        for (i in 2 until points.size step 2) path.lineTo(points[i], points[i + 1])
        path.close()
        fill(shade)
        c.drawPath(path, paint)
    }

    private fun clipRound(c: Canvas, l: Float, t: Float, r: Float, b: Float, radius: Float) {
        path.reset()
        path.addRoundRect(l, t, r, b, radius, radius, Path.Direction.CW)
        c.clipPath(path)
    }

    private fun round(c: Canvas, l: Float, t: Float, r: Float, b: Float, radius: Float, shade: Int) {
        fill(shade)
        c.drawRoundRect(l, t, r, b, radius, radius, paint)
    }

    private fun outline(c: Canvas, l: Float, t: Float, r: Float, b: Float, radius: Float, shade: Int, width: Float) {
        stroke(shade, width)
        c.drawRoundRect(l, t, r, b, radius, radius, paint)
    }

    private fun rect(c: Canvas, l: Float, t: Float, r: Float, b: Float, shade: Int) {
        fill(shade)
        c.drawRect(l, t, r, b, paint)
    }

    private fun circle(c: Canvas, x: Float, y: Float, radius: Float, shade: Int) {
        fill(shade)
        c.drawCircle(x, y, radius, paint)
    }

    private fun arcRect(x: Float, y: Float, radius: Float): RectF {
        arcBounds.set(x - radius, y - radius, x + radius, y + radius)
        return arcBounds
    }

    private fun arc(c: Canvas, x: Float, y: Float, radius: Float, start: Float, sweep: Float, w: Float, shade: Int,
                    cap: Paint.Cap = Paint.Cap.ROUND) {
        stroke(shade, w)
        paint.strokeCap = cap
        c.drawArc(arcRect(x, y, radius), start, sweep, false, paint)
    }

    private fun ray(c: Canvas, x: Float, y: Float, angle: Float, a: Float, b: Float, w: Float, shade: Int) {
        val dx = cos(angle)
        val dy = sin(angle)
        line(c, x + dx * a, y + dy * a, x + dx * b, y + dy * b, w, shade)
    }

    private fun line(c: Canvas, x1: Float, y1: Float, x2: Float, y2: Float, w: Float, shade: Int) {
        stroke(shade, w)
        c.drawLine(x1, y1, x2, y2, paint)
    }

    private fun text(c: Canvas, value: String, x: Float, y: Float, size: Float, shade: Int,
                     font: Typeface = regular, align: Paint.Align = LEFT) {
        fill(shade)
        paint.textSize = size
        paint.typeface = font
        paint.textAlign = align
        c.drawText(value, x, y, paint)
    }

    private fun bounded(c: Canvas, value: String, x: Float, y: Float, available: Float, size: Float, shade: Int,
                        font: Typeface, align: Paint.Align = LEFT) {
        paint.textSize = size
        paint.typeface = font
        val fitted = TextUtils.ellipsize(value, paint, available, TextUtils.TruncateAt.END).toString()
        text(c, fitted, x, y, size, shade, font, align)
    }

    private fun centered(c: Canvas, value: String, x: Float, y: Float, size: Float, shade: Int, font: Typeface) {
        paint.textSize = size
        paint.typeface = font
        text(c, value, x, y - (paint.ascent() + paint.descent()) / 2f, size, shade, font, CENTER)
    }

    private fun width(value: String, size: Float, font: Typeface): Float {
        paint.textSize = size
        paint.typeface = font
        return paint.measureText(value)
    }

    private fun valueUnit(c: Canvas, value: String, unit: String, x: Float, y: Float, size: Float,
                          unitSize: Float, p: Palette, face: Typeface, shade: Int = p.paper, gap: Float = 4f): Float {
        text(c, value, x, y, size, shade, face)
        val end = x + width(value, size, face)
        if (unit.isEmpty()) return end
        text(c, unit, end + gap, y, unitSize, p.secondary, medium)
        return end + gap + width(unit, unitSize, medium)
    }

    private fun fill(shade: Int) {
        paint.style = Paint.Style.FILL
        paint.color = shade
    }

    private fun stroke(shade: Int, width: Float) {
        paint.style = Paint.Style.STROKE
        paint.color = shade
        paint.strokeWidth = width
        paint.strokeCap = Paint.Cap.ROUND
        paint.strokeJoin = Paint.Join.ROUND
    }

    private fun batteryColor(pct: Int, p: Palette) = if (pct <= 20) p.red else if (pct <= 40) p.amber else p.green
    private fun headingText(heading: Float): String {
        val name = HEADINGS[((heading + 22.5f) / 45f).toInt() % HEADINGS.size]
        return "$name ${heading.roundToInt() % 360}°"
    }
    private fun distanceNumber(meters: Int) = if (meters < 1000) meters.toString() else decimal(meters / 1000.0, 1)
    private fun distanceText(meters: Int) = "${distanceNumber(meters)} ${if (meters < 1000) "m" else "km"}"
    private fun clock(seconds: Long) = if (seconds >= 3600) "%d:%02d:%02d".format(Locale.ROOT, seconds / 3600, seconds / 60 % 60, seconds % 60)
        else "%02d:%02d".format(Locale.ROOT, seconds / 60, seconds % 60)
    private fun decimal(value: Number, places: Int) = "%.${places}f".format(Locale.ROOT, value.toDouble())
    private fun radians(degrees: Float) = Math.toRadians(degrees.toDouble()).toFloat()

    private data class Palette(
        val light: Boolean, val background: Int, val surface: Int, val border: Int, val capsule: Int,
        val paper: Int, val silver: Int, val secondary: Int, val cyan: Int, val green: Int, val amber: Int,
        val red: Int, val speedRed: Int, val track: Int, val well: Int, val darkIsland: Int, val navIsland: Int, val islandSub: Int,
    )

    companion object {
        const val WIDTH = 800
        const val HEIGHT = 480
        // The five-inch transport carries 384 rows. The 60..444 band includes the lower docks.
        const val INSTRUMENT_TOP = 60f
        private val LEFT = Paint.Align.LEFT
        private val CENTER = Paint.Align.CENTER
        private val RIGHT = Paint.Align.RIGHT
        private val HEADINGS = arrayOf("北", "东北", "东", "东南", "南", "西南", "西", "西北")
        private fun rgb(color: Int) = color or 0xFF000000.toInt()
        private fun alpha(color: Int, opacity: Float) = (color and 0xFFFFFF) or ((Color.alpha(color) * opacity).roundToInt() shl 24)
        private val LIGHT = Palette(true, rgb(0xD0D7E2), rgb(0xF6F8FB), alpha(rgb(0x94A3B8), 0.6f), rgb(0xE2E8F0),
            rgb(0x0B1120), rgb(0x0B1120), rgb(0x334155), rgb(0x0052CC), rgb(0x047857), rgb(0xB45309),
            rgb(0xC8102E), rgb(0xC8102E), rgb(0x94A3B8), rgb(0xF6F8FB), rgb(0x111827), rgb(0x0044B3), alpha(Color.WHITE, 0.78f))
        private val DARK = Palette(false, Color.BLACK, rgb(0x161920), alpha(Color.WHITE, 0.10f), rgb(0x222733),
            rgb(0xF8FAFC), rgb(0xD9E1EC), rgb(0x94A3B8), rgb(0x0EA5E9), rgb(0x10B981), rgb(0xF59E0B),
            rgb(0xE11D48), rgb(0xFB355B), alpha(Color.WHITE, 0.16f), rgb(0x080A0D), rgb(0x0B0E14), rgb(0x0B0E14), rgb(0x94A3B8))
    }
}
