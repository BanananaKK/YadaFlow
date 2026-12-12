package com.example.carwithin;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import java.util.Locale;

/**
 * Yadea calibration pattern with a full-frame grid and a scaled 800x384 test graphic.
 * The bottom center of the reference graphic leaves room for the native P indicator.
 */
public final class TestPattern {
    public static final int WIDTH = 800;
    public static final int HEIGHT = 384;

    private static final int BG = 0xff0a0d12;
    private static final int GRID = 0xff141b26;
    private static final int CARD_BG = 0xff11161f;
    private static final int CARD_BORDER = 0xff1f2a3a;
    private static final int PILL_BG = 0xff151e2c;
    private static final int TEXT_PRIMARY = 0xfff8fafc;
    private static final int TEXT_SECONDARY = 0xff94a3b8;
    private static final int TEXT_MUTED = 0xff64748b;
    private static final int CYAN = 0xff38bdf8;
    private static final int[] LOGO_ARC_COLORS = {
        0xff1d6fe2, 0xff1685f0, 0xff0ea5f9, 0xff06b6ef,
        0xff0ec8f7, 0xff22d3ee, 0xff4ce0f5, 0xff7ef0ff,
    };
    private static final int EMERALD = 0xff10b981;

    private static final int[] SWATCH_COLORS = {
        0xfff8fafc, // White
        0xfff59e0b, // Amber
        0xff06b6d4, // Cyan
        0xff10b981, // Emerald
        0xffef4444, // Crimson
        0xff3b82f6, // Cobalt
    };
    private static final String[] SWATCH_LABELS = { "W", "Y", "C", "G", "R", "B" };

    private static final Typeface SANS_BOLD = Typeface.create("sans-serif", Typeface.BOLD);
    private static final Typeface SANS_MEDIUM = Typeface.create("sans-serif-medium", Typeface.NORMAL);
    private static final Typeface MONO_BOLD = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD);

    private TestPattern() {}

    public static void draw(Canvas canvas, Paint paint, int frame, int fps) {
        draw(canvas, paint, frame, fps, WIDTH, HEIGHT);
    }

    public static void draw(Canvas canvas, Paint paint, int frame, int fps, int targetWidth, int targetHeight) {
        draw(canvas, paint, frame, fps, targetWidth, targetHeight, null);
    }

    public static void draw(Canvas canvas, Paint paint, int frame, int fps, int targetWidth, int targetHeight,
                            RectF displayBounds) {
        paint.reset();
        paint.setAntiAlias(true);

        int w = targetWidth;
        int h = targetHeight;
        float scale = Math.min(w / (float) WIDTH, h / (float) HEIGHT);
        float ox = (w - WIDTH * scale) / 2f;
        float oy = (h - HEIGHT * scale) / 2f;
        float safeLeft = ox + 268f * scale;
        float safeRight = ox + 532f * scale;
        float safeTop = oy + 292f * scale;

        // 1. Deep obsidian carbon background
        canvas.drawColor(BG);

        // 2. Subtle 32px technical micro-grid (excluding bottom-center P-gear safe zone)
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1f);
        paint.setColor(GRID);
        for (int x = 32; x < w; x += 32) {
            float bottom = (x >= safeLeft && x <= safeRight) ? safeTop - 4f : h - 16f;
            canvas.drawLine(x, 16, x, bottom, paint);
        }
        for (int y = 32; y < h; y += 32) {
            if (y >= safeTop) {
                canvas.drawLine(16, y, safeLeft - 8f, y, paint);
                canvas.drawLine(safeRight + 8f, y, w - 16f, y, paint);
            } else {
                canvas.drawLine(16, y, w - 16f, y, paint);
            }
        }

        // 3. Outer safe-zone hairline frame (broken cleanly at bottom-center P-gear zone)
        paint.setColor(CARD_BORDER);
        paint.setStrokeWidth(1f);
        canvas.drawLine(14, 14, w - 14, 14, paint);
        canvas.drawLine(14, 14, 14, h - 14, paint);
        canvas.drawLine(w - 14, 14, w - 14, h - 14, paint);
        canvas.drawLine(14, h - 14, safeLeft - 8f, h - 14, paint);
        canvas.drawLine(safeRight + 8f, h - 14, w - 14, h - 14, paint);

        // Precision corner L-markers & edge center ticks
        drawCorner(canvas, paint, 14, 14, 1, 1);
        drawCorner(canvas, paint, w - 14, 14, -1, 1);
        drawCorner(canvas, paint, 14, h - 14, 1, -1);
        drawCorner(canvas, paint, w - 14, h - 14, -1, -1);

        paint.setColor(CYAN);
        paint.setStrokeWidth(1.5f);
        canvas.drawLine(w / 2f, 10, w / 2f, 20, paint);
        canvas.drawLine(10, h / 2f - 14f, 20, h / 2f - 14f, paint);
        canvas.drawLine(w - 20, h / 2f - 14f, w - 10, h / 2f - 14f, paint);

        float contentScale = displayBounds == null ? scale
            : Math.min(displayBounds.width() / WIDTH, displayBounds.height() / HEIGHT);
        float contentX = displayBounds == null ? ox : displayBounds.centerX() - WIDTH * contentScale / 2f;
        float contentY = displayBounds == null ? oy : displayBounds.centerY() - HEIGHT * contentScale / 2f;
        int saved = canvas.save();
        if (displayBounds != null) canvas.clipRect(displayBounds);
        canvas.translate(contentX, contentY);
        canvas.scale(contentScale, contentScale);

        // 4. Top header bar
        drawHeader(canvas, paint, fps, targetWidth, targetHeight);

        // 5. Left card: Color Gamut & 12-Step Luminance Grayscale
        drawColorCard(canvas, paint);

        // 6. Centerpiece: 1:1 Aspect Ratio & Geometry Target with smooth live phase dot
        drawCenterTarget(canvas, paint, frame);

        // 7. Right card: Resolution Sharpness Burst & 10-FPS Live Sync Bar
        drawSyncCard(canvas, paint, frame);

        // 8. Bottom footer (bottom-center 268..532 x 292..384 left completely pure BG for P-gear)
        drawFooter(canvas, paint, frame);

        canvas.restoreToCount(saved);
        if (displayBounds != null && (displayBounds.left > 0.5f || displayBounds.top > 0.5f
            || displayBounds.right < w - 0.5f || displayBounds.bottom < h - 0.5f)) {
            drawDisplayBounds(canvas, paint, displayBounds);
        }
    }

    private static void drawDisplayBounds(Canvas canvas, Paint paint, RectF bounds) {
        float l = bounds.left + 1f, t = bounds.top + 1f, r = bounds.right - 1f, b = bounds.bottom - 1f;
        float tick = Math.min(32f, Math.min(bounds.width(), bounds.height()) / 4f);
        paint.setStrokeWidth(2f);
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(EMERALD);
        canvas.drawLines(new float[] {
            l, t, l + tick, t, l, t, l, t + tick,
            r, t, r - tick, t, r, t, r, t + tick,
            l, b, l + tick, b, l, b, l, b - tick,
            r, b, r - tick, b, r, b, r, b - tick
        }, paint);
    }

    private static void drawHeader(Canvas canvas, Paint paint, int fps, int targetWidth, int targetHeight) {
        // YadaFlow app icon (segmented blue-cyan dial arc + faceted Y)
        drawYadaFlowLogo(canvas, paint, 28f, 25f, 34f);

        text(canvas, paint, "YadaFlow", 72, 51, 26f, TEXT_PRIMARY, SANS_BOLD, Paint.Align.LEFT);
        text(canvas, paint, "DISPLAY CALIBRATION", 206, 49, 11f, TEXT_MUTED, SANS_MEDIUM, Paint.Align.LEFT);

        // Right telemetry badge
        RectF badge = new RectF(538, 27, 772, 57);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(PILL_BG);
        canvas.drawRoundRect(badge, 15f, 15f, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1f);
        paint.setColor(CARD_BORDER);
        canvas.drawRoundRect(badge, 15f, 15f, paint);

        paint.setStyle(Paint.Style.FILL);
        text(canvas, paint, targetWidth + "×" + targetHeight, 554, 46.5f, 12.5f, TEXT_PRIMARY, MONO_BOLD, Paint.Align.LEFT);
        text(canvas, paint, "·", 636, 46.5f, 12.5f, TEXT_MUTED, SANS_BOLD, Paint.Align.CENTER);
        text(canvas, paint, fps + " FPS", 676, 46.5f, 12.5f, CYAN, MONO_BOLD, Paint.Align.CENTER);
        text(canvas, paint, "·", 718, 46.5f, 12.5f, TEXT_MUTED, SANS_BOLD, Paint.Align.CENTER);
        text(canvas, paint, "JPEG", 756, 46.5f, 12f, TEXT_SECONDARY, MONO_BOLD, Paint.Align.RIGHT);
    }

    private static void drawYadaFlowLogo(Canvas canvas, Paint paint, float x, float y, float size) {
        // Rounded dark icon container
        RectF box = new RectF(x, y, x + size, y + size);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(0xff0b0f17);
        canvas.drawRoundRect(box, size * 0.24f, size * 0.24f, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1f);
        paint.setColor(0xff233146);
        canvas.drawRoundRect(box, size * 0.24f, size * 0.24f, paint);

        float cx = x + size * 0.5f;
        float cy = y + size * 0.52f;
        float arcR = size * 0.35f;
        RectF arcRect = new RectF(cx - arcR, cy - arcR, cx + arcR, cy + arcR);

        // Background gauge track (135 deg to 405 deg = 270 deg sweep)
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(size * 0.11f);
        paint.setStrokeCap(Paint.Cap.BUTT);
        paint.setColor(0xff1b2535);
        canvas.drawArc(arcRect, 135f, 270f, false, paint);

        // 8 segmented cobalt-to-cyan arc blocks
        float segSweep = 18f;
        float segGap = 4f;
        for (int i = 0; i < LOGO_ARC_COLORS.length; i++) {
            paint.setColor(LOGO_ARC_COLORS[i]);
            canvas.drawArc(arcRect, 136f + i * (segSweep + segGap), segSweep, false, paint);
        }
        // Bright white needle tip segment
        paint.setColor(0xffffffff);
        canvas.drawArc(arcRect, 136f + LOGO_ARC_COLORS.length * (segSweep + segGap), 8f, false, paint);

        // Faceted white/silver Y mark
        paint.setStyle(Paint.Style.FILL);
        Path leftHalf = new Path();
        leftHalf.moveTo(cx - size * 0.21f, cy - size * 0.17f);
        leftHalf.lineTo(cx - size * 0.10f, cy - size * 0.17f);
        leftHalf.lineTo(cx, cy - size * 0.01f);
        leftHalf.lineTo(cx, cy + size * 0.22f);
        leftHalf.lineTo(cx - size * 0.055f, cy + size * 0.22f);
        leftHalf.lineTo(cx - size * 0.055f, cy + size * 0.04f);
        leftHalf.close();
        paint.setColor(0xffffffff);
        canvas.drawPath(leftHalf, paint);

        Path rightHalf = new Path();
        rightHalf.moveTo(cx + size * 0.21f, cy - size * 0.17f);
        rightHalf.lineTo(cx + size * 0.10f, cy - size * 0.17f);
        rightHalf.lineTo(cx, cy - size * 0.01f);
        rightHalf.lineTo(cx, cy + size * 0.22f);
        rightHalf.lineTo(cx + size * 0.055f, cy + size * 0.22f);
        rightHalf.lineTo(cx + size * 0.055f, cy + size * 0.04f);
        rightHalf.close();
        paint.setColor(0xffcbd5e1);
        canvas.drawPath(rightHalf, paint);

        // Cyan bottom cap on Y stem
        Path cap = new Path();
        cap.moveTo(cx - size * 0.055f, cy + size * 0.22f);
        cap.lineTo(cx + size * 0.055f, cy + size * 0.22f);
        cap.lineTo(cx + size * 0.032f, cy + size * 0.265f);
        cap.lineTo(cx - size * 0.032f, cy + size * 0.265f);
        cap.close();
        paint.setColor(0xff00c2ff);
        canvas.drawPath(cap, paint);
    }

    private static void drawColorCard(Canvas canvas, Paint paint) {
        drawCard(canvas, paint, 28, 76, 304, 276);
        text(canvas, paint, "COLOR GAMUT", 44, 98, 10.5f, TEXT_MUTED, SANS_BOLD, Paint.Align.LEFT);

        // 6 automotive color swatches
        float startX = 44f;
        float swatchW = 36f;
        float gap = 6f;
        for (int i = 0; i < SWATCH_COLORS.length; i++) {
            float left = startX + i * (swatchW + gap);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(SWATCH_COLORS[i]);
            canvas.drawRoundRect(new RectF(left, 110, left + swatchW, 162), 6f, 6f, paint);
            text(canvas, paint, SWATCH_LABELS[i], left + swatchW / 2f, 177, 10.5f, TEXT_SECONDARY, MONO_BOLD, Paint.Align.CENTER);
        }

        // 12-step luminance grayscale ramp
        text(canvas, paint, "LUMINANCE RAMP", 44, 202, 10.5f, TEXT_MUTED, SANS_BOLD, Paint.Align.LEFT);
        int steps = 12;
        float rampLeft = 44f;
        float rampWidth = 244f;
        float stepW = rampWidth / steps;
        for (int i = 0; i < steps; i++) {
            int level = Math.round(i * 255f / (steps - 1));
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(0xff000000 | (level << 16) | (level << 8) | level);
            float x0 = rampLeft + i * stepW;
            canvas.drawRect(x0, 212, x0 + stepW + 0.5f, 246, paint);
        }
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1f);
        paint.setColor(CARD_BORDER);
        canvas.drawRect(rampLeft, 212, rampLeft + rampWidth, 246, paint);

        text(canvas, paint, "0%", rampLeft, 261, 10f, TEXT_MUTED, MONO_BOLD, Paint.Align.LEFT);
        text(canvas, paint, "50%", rampLeft + rampWidth / 2f, 261, 10f, TEXT_MUTED, MONO_BOLD, Paint.Align.CENTER);
        text(canvas, paint, "100%", rampLeft + rampWidth, 261, 10f, TEXT_MUTED, MONO_BOLD, Paint.Align.RIGHT);
    }

    private static void drawCenterTarget(Canvas canvas, Paint paint, int frame) {
        float cx = 400f;
        float cy = 176f;

        // Concentric calibration circles (verifies 1:1 aspect ratio)
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(0xff0e141e);
        canvas.drawCircle(cx, cy, 74f, paint);

        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1.5f);
        paint.setColor(0xff233146);
        canvas.drawCircle(cx, cy, 74f, paint);

        paint.setStrokeWidth(1f);
        paint.setColor(0x6638bdf8);
        canvas.drawCircle(cx, cy, 52f, paint);

        paint.setColor(0xff1e293b);
        canvas.drawCircle(cx, cy, 26f, paint);

        // 12 radial precision ticks
        paint.setStrokeWidth(1.5f);
        for (int i = 0; i < 12; i++) {
            double rad = Math.toRadians(i * 30.0);
            float inner = (i % 3 == 0) ? 65f : 69f;
            float outer = 77f;
            paint.setColor((i % 3 == 0) ? CYAN : 0xff334155);
            canvas.drawLine(
                cx + (float) Math.cos(rad) * inner,
                cy + (float) Math.sin(rad) * inner,
                cx + (float) Math.cos(rad) * outer,
                cy + (float) Math.sin(rad) * outer,
                paint
            );
        }

        // Crosshair
        paint.setColor(0x5594a3b8);
        paint.setStrokeWidth(1f);
        canvas.drawLine(cx - 84f, cy, cx - 10f, cy, paint);
        canvas.drawLine(cx + 10f, cy, cx + 84f, cy, paint);
        canvas.drawLine(cx, cy - 84f, cx, cy - 10f, paint);
        canvas.drawLine(cx, cy + 10f, cx, cy + 84f, paint);

        // Center dot
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(TEXT_PRIMARY);
        canvas.drawCircle(cx, cy, 2.8f, paint);

        // Smooth orbiting phase dot (visually proves 10 FPS motion continuity)
        int phase = Math.floorMod(frame, 40);
        for (int trail = 2; trail >= 0; trail--) {
            int step = Math.floorMod(phase - trail, 40);
            double rad = Math.toRadians(step * 9.0 - 90.0);
            float ox = cx + (float) Math.cos(rad) * 63f;
            float oy = cy + (float) Math.sin(rad) * 63f;
            if (trail == 0) {
                paint.setColor(0x4438bdf8);
                canvas.drawCircle(ox, oy, 7f, paint);
                paint.setColor(CYAN);
                canvas.drawCircle(ox, oy, 3.6f, paint);
            } else {
                paint.setColor(trail == 1 ? 0x9938bdf8 : 0x4438bdf8);
                canvas.drawCircle(ox, oy, trail == 1 ? 2.6f : 1.8f, paint);
            }
        }

        text(canvas, paint, "1:1 RATIO", cx, cy + 42f, 9.5f, TEXT_MUTED, MONO_BOLD, Paint.Align.CENTER);
    }

    private static void drawSyncCard(Canvas canvas, Paint paint, int frame) {
        drawCard(canvas, paint, 496, 76, 772, 276);
        text(canvas, paint, "SHARPNESS & SYNC", 512, 98, 10.5f, TEXT_MUTED, SANS_BOLD, Paint.Align.LEFT);

        // Resolution sharpness burst (1px / 2px / 3px vertical stripes)
        drawStripeBlock(canvas, paint, 512, 110, 72, 46, 1);
        drawStripeBlock(canvas, paint, 598, 110, 72, 46, 2);
        drawStripeBlock(canvas, paint, 684, 110, 72, 46, 3);
        text(canvas, paint, "1PX", 548, 170, 9.5f, TEXT_MUTED, MONO_BOLD, Paint.Align.CENTER);
        text(canvas, paint, "2PX", 634, 170, 9.5f, TEXT_MUTED, MONO_BOLD, Paint.Align.CENTER);
        text(canvas, paint, "3PX", 720, 170, 9.5f, TEXT_MUTED, MONO_BOLD, Paint.Align.CENTER);

        // Live 10-segment cadence bar
        text(canvas, paint, "FRAME CADENCE", 512, 196, 10.5f, TEXT_MUTED, SANS_BOLD, Paint.Align.LEFT);
        int active = Math.floorMod(frame, 10);
        int prev1 = Math.floorMod(frame - 1, 10);
        int prev2 = Math.floorMod(frame - 2, 10);
        float segStartX = 512f;
        float segW = 20f;
        float segGap = 4.8f;
        paint.setStyle(Paint.Style.FILL);
        for (int i = 0; i < 10; i++) {
            float left = segStartX + i * (segW + segGap);
            if (i == active) {
                paint.setColor(CYAN);
            } else if (i == prev1) {
                paint.setColor(0xff1d6a96);
            } else if (i == prev2) {
                paint.setColor(0xff143a54);
            } else {
                paint.setColor(0xff1a2433);
            }
            canvas.drawRoundRect(new RectF(left, 206, left + segW, 224), 4f, 4f, paint);
        }

        // Protocol chips
        drawChip(canvas, paint, "TCP 8888", 512, 238, 628, 264);
        drawChip(canvas, paint, "UDP 8889", 640, 238, 756, 264);
    }

    private static void drawFooter(Canvas canvas, Paint paint, int frame) {
        // Bottom-left: Frame sequence counter
        paint.setStyle(Paint.Style.FILL);
        paint.setColor((frame % 10) < 5 ? EMERALD : 0xff0d7a56);
        canvas.drawCircle(34, 307, 4f, paint);
        text(canvas, paint, "FRAME SEQ", 45, 311, 10.5f, TEXT_MUTED, SANS_BOLD, Paint.Align.LEFT);
        text(canvas, paint, String.format(Locale.ROOT, "%06d", frame), 28, 349, 30f, TEXT_PRIMARY, MONO_BOLD, Paint.Align.LEFT);

        // Bottom-right: Cluster link status
        text(canvas, paint, "YADEA CLUSTER", 772, 311, 10.5f, TEXT_MUTED, SANS_BOLD, Paint.Align.RIGHT);
        text(canvas, paint, "SIGNAL ACTIVE", 772, 336, 14f, EMERALD, SANS_BOLD, Paint.Align.RIGHT);
        text(canvas, paint, "SAFE P-ZONE RESERVED", 772, 354, 10f, TEXT_MUTED, MONO_BOLD, Paint.Align.RIGHT);
    }

    private static void drawCard(Canvas canvas, Paint paint, float l, float t, float r, float b) {
        RectF rect = new RectF(l, t, r, b);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(CARD_BG);
        canvas.drawRoundRect(rect, 12f, 12f, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1f);
        paint.setColor(CARD_BORDER);
        canvas.drawRoundRect(rect, 12f, 12f, paint);
    }

    private static void drawChip(Canvas canvas, Paint paint, String label, float l, float t, float r, float b) {
        RectF rect = new RectF(l, t, r, b);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(PILL_BG);
        canvas.drawRoundRect(rect, 6f, 6f, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1f);
        paint.setColor(CARD_BORDER);
        canvas.drawRoundRect(rect, 6f, 6f, paint);
        text(canvas, paint, label, (l + r) / 2f, (t + b) / 2f + 4f, 11f, TEXT_SECONDARY, MONO_BOLD, Paint.Align.CENTER);
    }

    private static void drawStripeBlock(Canvas canvas, Paint paint, int x, int y, int w, int h, int pitch) {
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(BG);
        canvas.drawRect(x, y, x + w, y + h, paint);
        paint.setColor(0xffe2e8f0);
        for (int dx = 0; dx < w; dx += pitch * 2) {
            int barW = Math.min(pitch, w - dx);
            canvas.drawRect(x + dx, y, x + dx + barW, y + h, paint);
        }
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1f);
        paint.setColor(CARD_BORDER);
        canvas.drawRect(x, y, x + w, y + h, paint);
    }

    private static void drawCorner(Canvas canvas, Paint paint, float x, float y, int dx, int dy) {
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(CYAN);
        paint.setStrokeWidth(2f);
        canvas.drawLine(x, y, x + dx * 16f, y, paint);
        canvas.drawLine(x, y, x, y + dy * 16f, paint);
    }

    private static void text(Canvas canvas, Paint paint, String label, float x, float y, float size,
            int color, Typeface typeface, Paint.Align alignment) {
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(color);
        paint.setTypeface(typeface);
        paint.setTextSize(size);
        paint.setTextAlign(alignment);
        canvas.drawText(label, x, y, paint);
    }
}

