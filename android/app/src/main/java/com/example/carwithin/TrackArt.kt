package com.example.carwithin

import android.content.Context
import android.graphics.*
import android.text.TextPaint
import android.text.TextUtils
import kotlin.math.*

/** Native Canvas artwork, drawn directly at the output resolution. No bitmap frame sequence. */
internal class TrackArt(private val context: Context) {
    private val brush = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val ink = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)
    private val shape = Path()
    private val mark = Path().apply {
        moveTo(0f, 36f); lineTo(24f, 12f); quadTo(34f, 2f, 48f, 2f)
        lineTo(96f, 2f); lineTo(86f, 12f); lineTo(49f, 12f)
        quadTo(40f, 12f, 34f, 18f); lineTo(16f, 36f); close()
        moveTo(21f, 36f); lineTo(37f, 20f); quadTo(42f, 15f, 50f, 15f)
        lineTo(82f, 15f); lineTo(73f, 24f); lineTo(51f, 24f)
        quadTo(46f, 24f, 44f, 27f); lineTo(35f, 36f); close()
        moveTo(72f, 36f); lineTo(106f, 2f); lineTo(120f, 2f); lineTo(86f, 36f); close()
    }
    val zh: Typeface = Typeface.create("sans-serif", Typeface.BOLD)
    private fun face(name: String) = runCatching {
        Typeface.createFromAsset(context.assets, "fonts/Orbitron-$name.ttf")
    }.getOrDefault(zh)
    val heavy = face("Black")
    val bold = face("Bold")
    private data class Ray(val x: Float, val y: Float, val seed: Float, val tone: Float)
    private fun rnd(i: Int): Float {
        val a = sin(i * 127.1 + 311.7) * 43758.5453
        return (a - floor(a)).toFloat()
    }
    private val tunnel = Array(96) { i ->
        val a = 2 * PI * rnd(i)
        Ray(cos(a).toFloat(), .82f * sin(a).toFloat(), rnd(i + 900), rnd(i + 500))
    }
    private val lanes = Array(44) { i ->
        val a = 2 * PI * i / 44 + (i * 37 % 11) * .05 / 11
        Ray(cos(a).toFloat(), .82f * sin(a).toFloat(), (i * .618f) % 1f, 0f)
    }

    lateinit var c: Canvas
    var opacity = 1f
    fun rgb(hex: Int) = hex or Color.BLACK
    fun fade(color: Int, a: Float) = (color and 0xffffff) or
        ((Color.alpha(color) * a.coerceIn(0f, 1f)).roundToInt() shl 24)
    fun ramp(x: Float, y: Float, x1: Float, y1: Float, vararg colors: Int) =
        LinearGradient(x, y, x1, y1, colors, null, Shader.TileMode.CLAMP)
    fun box(x: Float, y: Float, w: Float, h: Float, color: Int, shader: Shader? = null, corner: Float = 0f) {
        if (w <= 0 || h <= 0) return
        brush.color = fade(color, opacity)
        brush.shader = shader
        if (corner == 0f) c.drawRect(x, y, x + w, y + h, brush)
        else c.drawRoundRect(x, y, x + w, y + h, corner, corner, brush)
        brush.shader = null
    }
    fun dot(x: Float, y: Float, radius: Float, color: Int) {
        brush.color = fade(color, opacity)
        c.drawCircle(x, y, radius, brush)
    }
    fun glow(x: Float, y: Float, radius: Float, color: Int, mid: Int = fade(color, .25f)) {
        brush.color = fade(Color.WHITE, opacity)
        brush.shader = RadialGradient(x, y, radius, intArrayOf(color, mid, Color.TRANSPARENT),
            floatArrayOf(0f, .4f, 1f), Shader.TileMode.CLAMP)
        c.drawCircle(x, y, radius, brush)
        brush.shader = null
    }
    fun line(x0: Float, y0: Float, x1: Float, y1: Float, w: Float, color: Int) {
        brush.strokeWidth = w
        brush.strokeCap = Paint.Cap.ROUND
        brush.color = fade(color, opacity)
        c.drawLine(x0, y0, x1, y1, brush)
    }
    fun poly(color: Int, vararg pts: Float, shade: Shader? = null) {
        shape.rewind()
        shape.moveTo(pts[0], pts[1])
        for (i in 2 until pts.size step 2) shape.lineTo(pts[i], pts[i + 1])
        shape.close()
        brush.shader = shade
        brush.color = fade(color, opacity)
        c.drawPath(shape, brush)
        brush.shader = null
    }
    fun slash(x: Float, y: Float, w: Float, h: Float, s: Float, col: Int) =
        poly(col, x + s, y, x + w + s, y, x + w, y + h, x, y + h)
    fun logo(cx: Float, cy: Float, scale: Float, col: Int) {
        val saved = c.save()
        c.translate(cx - 41f * scale, cy - 12f * scale)
        c.scale(scale * 82 / 120, scale * 24 / 36)
        brush.color = fade(col, opacity)
        c.drawPath(mark, brush)
        c.restoreToCount(saved)
    }
    fun image(bitmap: Bitmap, dst: RectF) {
        if (bitmap.isRecycled) return
        brush.color = fade(Color.WHITE, opacity)
        val side = min(bitmap.width, bitmap.height)
        val x = (bitmap.width - side) / 2
        val y = (bitmap.height - side) / 2
        c.drawBitmap(bitmap, Rect(x, y, x + side, y + side), dst, brush)
    }

    fun text(value: String, x: Float, base: Float, size: Float, col: Int,
             width: Float = 999f, align: Paint.Align = Paint.Align.LEFT, font: Typeface = zh,
             slope: Float = 0f, shader: Shader? = null, halo: Int? = null) {
        if (width < 1f || value.isEmpty()) return
        ink.typeface = font
        ink.textSize = size
        ink.textSkewX = slope
        ink.color = fade(col, opacity)
        ink.textAlign = align
        ink.shader = shader
        val reserve = -slope * .78f
        val used = ink.measureText(value) + reserve * size
        if (used > width) ink.textSize = size * max(if (font == zh) .86f else .50f, width / used)
        val output = if (used * ink.textSize > width * size + .5f)
            TextUtils.ellipsize(value, ink, width - reserve * ink.textSize, TextUtils.TruncateAt.END).toString() else value
        val slant = reserve * ink.textSize * when (align) {
            Paint.Align.LEFT -> 0f
            Paint.Align.RIGHT -> 1f
            else -> .5f
        }
        if (halo != null) ink.setShadowLayer(14f, 0f, 0f, fade(halo, opacity))
        c.drawText(output, x - slant, base, ink)
        ink.clearShadowLayer()
        ink.shader = null
    }
    fun value(v: String, unit: String, x: Float, y: Float, w: Float, size: Float,
              fg: Int, sub: Int, right: Boolean = false, hero: Boolean = false) {
        val face = if (hero) heavy else bold
        val uSize = if (size > 36) 18f else 13.5f
        ink.typeface = zh
        ink.textSize = uSize
        ink.textSkewX = 0f
        val extra = if (unit.isEmpty()) 0f else ink.measureText(unit) + 5f
        ink.typeface = face
        ink.textSize = size
        val digits = min(w - extra, ink.measureText(v) + .17f * size)
        val x0 = if (right) x + w - digits - extra else x
        text(v, x0, y, size, fg, digits, font = face, slope = -.2f)
        if (extra > 0) text(unit, x0 + digits + 5f, y, uSize, sub)
    }

    fun streaks(cx: Float, w: Float, phase: Float, progress: Float, alpha: Float,
                day: Boolean, over: Boolean, surge: Boolean) {
        if (alpha <= .001f || progress <= .001f) return
        for ((i, ray) in lanes.withIndex()) for (tail in 0..2) {
            val p = (phase + ray.seed + tail / 3f) % 1f
            val z = p * p
            val d = 95 + max(480f, w * .65f) * z
            val boost = surge && i % 2 == 1
            val from = max(85f, d - (18 + progress * 150) * (.28f + z) * if (boost) 1.45f else 1f)
            val a = alpha * max(.42f, (.42f + .58f * z) * (.60f + .40f * progress)) * if (day) .68f else 1f
            val col = when {
                i % 7 == 0 -> rgb(if (day) 0x282A30 else 0xFFEBE1)
                i % 5 == 2 -> rgb(if (day) 0x7B2FD9 else 0xA35FF0)
                day -> Color.rgb(224, if (over) 8 else (26 + 31 * z).toInt(), 5)
                else -> Color.rgb(255, (if (over) 34 else 68) + (52 * z).toInt(), 28)
            }
            val weight = (2.2f + 4.4f * z) * (if (boost) 1.25f else 1f) * (if (day) 1.15f else 1f)
            val x = cx + ray.x * from
            val y = 214f + ray.y * from
            val x2 = cx + ray.x * d
            val y2 = 214f + ray.y * d
            if (!day) line(x, y, x2, y2, weight * 2.7f, fade(col, a * .12f))
            line(x, y, x2, y2, weight, fade(col, a))
        }
    }

    private fun lamp(x: Float, y: Float, on: Boolean, reserve: Boolean) {
        val radius = if (reserve) 11.5f else 17.5f
        dot(x, y - 2f, radius + 3f, rgb(0x040405))
        dot(x, y, radius + 1f, rgb(if (on) 0xFF351B else 0x33373F))
        dot(x, y, radius, rgb(if (reserve) 0x090A0C else if (on) 0xFA1407 else 0x280B0C))
        if (reserve) {
            line(x - 6, y - 6, x + 6, y - 6, 2f, rgb(0x17191D))
        } else {
            if (on) glow(x, y, 49f, rgb(0xFF5A2B), fade(rgb(0xFF1805), .55f))
            for (u in -3..3) for (v in -3..3) if (u * u + v * v <= 10)
                dot(x + u * 4.3f, y + v * 4.3f, 1.35f, rgb(if (on) 0xFFCCA0 else 0x511512))
        }
    }

    private fun unit(x: Float) = x.coerceIn(0f, 1f)
    fun out(x: Float): Float { val a = 1f - unit(x); return 1f - a * a * a }
    fun ease(x: Float): Float {
        val a = unit(x)
        val k = min(a, 1f - a)
        return if (a < .5f) 4 * k * k * k else 1 - 4 * k * k * k
    }

    fun ignition(frame: Int, direct: Boolean, w: Float) {
        val cx = w / 2
        val t = frame / 10f
        val red = rgb(0xFF1E0E)
        c.drawColor(rgb(0x020203))
        if (frame < 25) {
            val n = if (frame == 24 || frame < 6) 0 else min(5, 1 + (frame - 6) / 3)
            val y = if (direct) 199f else 102f
            val d = (if (direct) 250 else 310) * out(t / .5f)
            if (!direct) {
                glow(cx, 60f, max(460f, w * .6f), fade(Color.WHITE, .05f))
                if (n > 0) glow(cx, 245f, w * .62f, fade(red, .08f + .065f * n))
                val extent = 310 * out((t - .22f) / .46f)
                if (extent > 4f) {
                    box(cx - extent, 92f, 2 * extent, 20f, Color.WHITE, ramp(0f, 92f, 0f, 112f,
                        rgb(0x22252C), rgb(0x111318), rgb(0x090A0D)))
                    var x = cx - extent
                    while (x + 36 <= cx + extent) {
                        line(x, 112f, x + 18, 92f, 1.5f, fade(Color.WHITE, .07f))
                        line(x + 18, 92f, x + 36, 112f, 1.5f, fade(Color.WHITE, .07f))
                        x += 36
                    }
                    box(cx - extent, 111f, 2 * extent, 1.5f, fade(red, .08f + .08f * n))
                }
            }
            if (d > 1f) {
                box(cx - d, y, 2 * d, 2.5f, Color.WHITE,
                    ramp(cx - d, y, cx + d, y, Color.TRANSPARENT, red, Color.TRANSPARENT))
                if (t < .6f) for (sign in -1..1 step 2) {
                    glow(cx + sign * d, y, 17f, red)
                    dot(cx + sign * d, y, 3f, Color.WHITE)
                }
            }
            if (direct) {
                val k = unit((t - .1f) / .4f)
                glow(cx, 200f, 40f + 160f * k, fade(rgb(0xFFF0E6), .9f * k), fade(red, .5f * k))
            } else for (i in 0 until 5) {
                val app = out((t - .28f - i * .05f) / .30f)
                if (app <= 0f) continue
                opacity = app
                val x = cx - 248f + 104 * i
                val top = 128f - 20f * (1 - app)
                for (z in listOf(16, 58)) box(x + z, 112f, 6f, top - 109, rgb(0x272930))
                box(x - 1, top - 1, 82f, 178f, rgb(0x36373A), corner = 11f)
                box(x, top, 80f, 176f, Color.WHITE, ramp(x, top, x, top + 176,
                    rgb(0x20232A), rgb(0x101216), rgb(0x090A0D)), 10f)
                lamp(x + 40, top + 26, false, true)
                lamp(x + 40, top + 60, false, true)
                lamp(x + 40, top + 111, i < n, false)
                lamp(x + 40, top + 151, i < n, false)
                if (frame == 24) glow(x + 40, top + 131, 50f, fade(red, .14f))
                opacity = 1f
            }
            return
        }
        val u = (frame - 25) / 8f
        val flash = 1 - unit(u / .4f)
        glow(cx, 206f, max(460f, w * .58f), fade(rgb(0xFFECE2), .55f * flash), fade(red, .18f + .22f * flash))
        val intensity = (.45f + .55f * out(u / .2f)) * (1 - .3f * unit((u - .75f) / .25f))
        for (ray in tunnel) for (tail in 0..1) {
            val pos = (ray.seed + tail * .5f + frame * .23f) % 1f
            val d = pos * pos
            val end = 50 + max(720f, w * .9f) * d
            val start = max(30f, end - (90 + 440 * d) * intensity)
            val col = when {
                ray.tone < .55f -> rgb(0xFFECE2)
                ray.tone < .85f -> Color.rgb(255, (40 + 60 * d).toInt(), 20)
                else -> rgb(0xA35FF0)
            }
            line(cx + ray.x * start, 206 + ray.y * start, cx + ray.x * end, 206 + ray.y * end,
                .8f + 5 * d, fade(col, (.15f + .85f * pos) * intensity))
        }
        glow(cx, 206f, 250f, fade(Color.BLACK, .90f), fade(Color.BLACK, .65f))
        val settle = 1f - out(u / .3f)
        val scale = 2.6f * (1 + 1.5f * settle)
        if (settle > 0) for (k in 3 downTo 1)
            logo(cx, 200f, scale * (1 + .22f * k * settle), fade(red, .22f / k))
        logo(cx, 200f, scale, red)
        if (!direct && u > .35f) slash(cx - 110, 262f, 220f * out((u - .35f) / .35f), 4f, 3f, red)
    }
}

