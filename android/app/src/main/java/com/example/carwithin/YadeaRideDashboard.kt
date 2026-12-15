package com.example.carwithin

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.BatteryManager
import android.os.Bundle
import android.os.Looper
import android.os.SystemClock
import android.view.View
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.roundToInt

internal class YadeaRideDashboard(
    private val context: Context,
    private val settings: () -> RideDashboardSettings,
    private val onFix: (Location) -> Unit = {},
    private val guidance: (Long, Boolean) -> RideGuideFrame = { _, _ -> RideGuideFrame() },
    private val batteryReading: () -> BmsReading? = { null },
) {
    private val manager = context.getSystemService(LocationManager::class.java)
    private val battery = context.getSystemService(BatteryManager::class.java)
    private val prefs = context.getSharedPreferences("ride_statistics", Context.MODE_PRIVATE)
    private val started = SystemClock.elapsedRealtime()
    private val renderer = RideDashboardRenderer(context)
    private val nowPlaying = RideNowPlaying(context)
    private val sensors = context.getSystemService(SensorManager::class.java)
    private val estimator = RideSpeedEstimator()
    private val rotation = FloatArray(9)
    private var rotationAt = 0L
    private var trackingSensors = false
    private val acceleration = RideAcceleration(
        listOf(30, 40, 50).mapNotNull { target ->
            prefs.getFloat("best_$target", 0f).takeIf { it > 0f }?.let { target to it.toDouble() }
        }.toMap(),
    ) { target, seconds -> prefs.edit().putFloat("best_$target", seconds.toFloat()).apply() }
    private var latest: Location? = null
    private var anchor: Location? = null
    private val recentTrail = ArrayDeque<RideCoordinate>()
    private var previousBms: BmsReading? = null
    private var previousBmsAt = 0L
    private var previousBmsMeters = 0.0
    private var bmsTripMeters = 0.0
    private var bmsWattHours = 0.0
    private var bmsStartCharge: Int? = null
    private var peakPower: Int? = null
    private var peakCurrent: Double? = null
    private var peakG: Float? = null
    private var liveG: Float? = null
    private val clockFormat = java.text.SimpleDateFormat("HH:mm", java.util.Locale.ROOT)
    private var clockMinute = -1L
    private var clockText = "--:--"
    private var meters = 0.0
    private var maximumSpeed = 0f
    private var dialSpeed = 0f
    private var lastDraw = 0L
    private var batteryPercent: Int? = null
    private var batteryRefreshAt = 0L
    private var subscribed = false
    private var closed = false

    private val motionListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            synchronized(this@YadeaRideDashboard) {
                if (closed || !trackingSensors) return
                val at = event.timestamp / 1_000_000
                if (event.sensor.type == Sensor.TYPE_ROTATION_VECTOR) {
                    SensorManager.getRotationMatrixFromVector(rotation, event.values)
                    rotationAt = at
                } else if (at - rotationAt in 0..500L) {
                    val x = event.values[0]
                    val y = event.values[1]
                    val z = event.values[2]
                    val east = rotation[0] * x + rotation[1] * y + rotation[2] * z
                    val north = rotation[3] * x + rotation[4] * y + rotation[5] * z
                    estimator.motion(east, north, at, settings().fusion.horizonMs)
                }
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
    }

    private val listener = object : LocationListener {
        override fun onLocationChanged(fix: Location) {
            if (!fix.hasAccuracy() || fix.accuracy > 35) return
            synchronized(this@YadeaRideDashboard) {
                if (closed || fix.elapsedRealtimeNanos <= (latest?.elapsedRealtimeNanos ?: 0L)) return
                val previous = latest
                latest = fix
                liveG = null
                val coordinate = RideCoordinate(fix.longitude, fix.latitude)
                val delta = recentTrail.lastOrNull()?.let(coordinate::offset)
                if (delta == null || hypot(delta.first, delta.second) >= 3.0) {
                    if (recentTrail.size == 100) recentTrail.removeFirst()
                    recentTrail.addLast(coordinate)
                }
                if (fix.hasSpeed() && fix.speed.isFinite() && fix.speed >= 0f && fix.speed < 45f) {
                    val speed = fix.speed * 3.6f
                    maximumSpeed = maxOf(maximumSpeed, speed)
                    if (previous != null && previous.hasSpeed() && previous.speed in 0f..45f) {
                        val seconds = (fix.elapsedRealtimeNanos - previous.elapsedRealtimeNanos) / 1e9f
                        if (seconds in 0.25f..3f) {
                            val g = (fix.speed - previous.speed) / seconds / 9.80665f
                            liveG = g.takeIf { it in -1.5f..1.5f }
                            if (g in 0f..1.5f) peakG = maxOf(peakG ?: 0f, g)
                        }
                    }
                    val at = fix.elapsedRealtimeNanos / 1_000_000
                    acceleration.sample(speed, at)
                    val heading = fix.bearing.takeIf {
                        fix.hasBearing() && (!fix.hasBearingAccuracy() || fix.bearingAccuracyDegrees <= 30f)
                    }
                    estimator.fix(fix.speed, heading, at)
                }
                val from = anchor
                if (from == null || fix.elapsedRealtimeNanos - from.elapsedRealtimeNanos > 10_000_000_000L) {
                    anchor = fix
                } else if (fix.hasSpeed() && fix.speed > 0.8f) {
                    val distance = from.distanceTo(fix)
                    val seconds = (fix.elapsedRealtimeNanos - from.elapsedRealtimeNanos) / 1e9
                    if (distance >= maxOf(3f, fix.accuracy / 2) && distance < 45 * seconds) {
                        meters += distance
                        anchor = fix
                    }
                }
            }
            onFix(fix)
        }

        override fun onProviderEnabled(provider: String) = Unit
        override fun onProviderDisabled(provider: String) = Unit
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
    }

    fun ensureLocation() {
        if (closed || subscribed ||
            context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) return
        subscribed = runCatching {
            manager?.requestLocationUpdates(LocationManager.GPS_PROVIDER, 300L, 0f, listener, Looper.getMainLooper())
            manager != null
        }.getOrDefault(false)
        refreshSensors()
    }

    fun refreshSettings() {
        nowPlaying.setEnabled(settings().showMusic)
        refreshSensors()
    }

    @Synchronized
    private fun refreshSensors() {
        val manager = sensors ?: return
        val enabled = !closed && subscribed && settings().fusion != RideSpeedFusion.OFF
        if (trackingSensors == enabled) return
        if (!enabled) {
            trackingSensors = false
            manager.unregisterListener(motionListener)
            estimator.clearPrediction()
            return
        }
        val attitude = manager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR) ?: return
        val acceleration = manager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION) ?: return
        rotationAt = 0L
        val rotationStarted = manager.registerListener(motionListener, attitude, 20_000)
        val accelerationStarted = manager.registerListener(motionListener, acceleration, 20_000)
        trackingSensors = rotationStarted && accelerationStarted
        if (!trackingSensors) manager.unregisterListener(motionListener)
    }

    fun asFrameSource(
        instrument: Boolean,
        targetWidth: Int = RideDashboardRenderer.WIDTH,
        targetHeight: Int = if (instrument) 384 else RideDashboardRenderer.HEIGHT,
        displayArea: OutputDisplayArea = OutputDisplayArea(),
        outputModel: InstrumentModel = InstrumentModel.YADEA,
    ): MirrorSession.FrameSource {
        val outputBoot = RideThemeBoot()
        return MirrorSession.FrameSource { canvas, _, _ ->
        val profileSettings = settings()
        if (profileSettings.theme != RideTheme.M_POWER) {
            val output = if (instrument) RideThemeOutput(outputModel, displayArea.left.toFloat(), displayArea.top.toFloat(),
                displayArea.contentWidth(targetWidth).toFloat(), displayArea.contentHeight(targetHeight).toFloat())
                else RideThemeOutput(InstrumentModel.YADEA, 0f, 48f, 800f, 384f)
            return@FrameSource draw(canvas, themeOutput = output, profileSettings = profileSettings, boot = outputBoot)
        }
        outputBoot.reset()

        val saved = canvas.save()
        var logicalW = RideDashboardRenderer.WIDTH.toFloat()
        var rightSafe = 0f
        var dockRightSafe = 0f
        var topLeftClear = 0f
        if (instrument) {
            val contentWidth = displayArea.contentWidth(targetWidth)
            val contentHeight = displayArea.contentHeight(targetHeight)
            if (contentWidth != targetWidth || contentHeight != targetHeight) {
                canvas.drawColor(android.graphics.Color.BLACK)
                canvas.clipRect(displayArea.left, displayArea.top,
                    targetWidth - displayArea.right, targetHeight - displayArea.bottom)
                canvas.translate(displayArea.left.toFloat(), displayArea.top.toFloat())
            }
            val logicalHeight = 384f
            val scale = contentHeight / logicalHeight
            val wideLogicalW = contentWidth / scale
            if (wideLogicalW > RideDashboardRenderer.WIDTH + 1f) {
                logicalW = wideLogicalW
                canvas.scale(scale, scale)
                val is7Inch = targetWidth >= 1024 && targetHeight >= 448
                rightSafe = 104f
                dockRightSafe = if (is7Inch) 36f else 0f
                topLeftClear = if (is7Inch) 6f else 8f
            } else {
                val fitScale = minOf(contentWidth / RideDashboardRenderer.WIDTH.toFloat(), scale)
                val ox = (contentWidth - RideDashboardRenderer.WIDTH * fitScale) / 2f
                val oy = (contentHeight - logicalHeight * fitScale) / 2f
                canvas.translate(ox, oy)
                canvas.scale(fitScale, fitScale)
            }
            canvas.translate(0f, -RideDashboardRenderer.INSTRUMENT_TOP)
        }
        val drawn = draw(canvas, logicalW, rightSafe, dockRightSafe, topLeftClear, profileSettings = profileSettings)
        canvas.restoreToCount(saved)
        drawn
        }
    }

    @Synchronized
    fun draw(
        canvas: Canvas,
        canvasWidth: Float = RideDashboardRenderer.WIDTH.toFloat(),
        rightSafeInset: Float = 0f,
        dockRightInset: Float = 0f,
        topLeftClearance: Float = 0f,
        phoneModel: InstrumentModel = InstrumentModel.YADEA,
        themeOutput: RideThemeOutput? = null,
        profileSettings: RideDashboardSettings? = null,
        boot: RideThemeBoot? = null,
    ): Boolean {
        if (closed) return false
        val now = SystemClock.elapsedRealtime()
        val current = latest?.takeIf { rideDataFresh(it.elapsedRealtimeNanos / 1_000_000, now) }
        val config = profileSettings ?: settings()
        val speed = current?.takeIf { it.hasSpeed() && it.speed in 0f..45f }?.speed?.let { gps ->
            (if (trackingSensors) estimator.speed(now, config.fusion.horizonMs) ?: gps else gps) * 3.6f
        }
        dialSpeed = when {
            speed == null -> 0f
            lastDraw == 0L -> speed
            else -> {
                val blend = ((now - lastDraw) / 280f).coerceIn(0f, 1f)
                dialSpeed + (speed - dialSpeed) * blend
            }
        }
        lastDraw = now
        if (now >= batteryRefreshAt) {
            batteryPercent = battery?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)?.takeIf { it in 0..100 }
            batteryRefreshAt = now + 10_000L
        }
        val elapsed = (now - started) / 1000
        val bms = batteryReading()
        updateBatteryTelemetry(bms, now)
        val trail = current?.let { fix ->
            val origin = RideCoordinate(fix.longitude, fix.latitude)
            recentTrail.mapNotNull {
                val (east, north) = it.offset(origin)
                if (hypot(east, north) <= 220.0) east.toFloat() to north.toFloat() else null
            }
        }.orEmpty()
        val charge = bms?.percent
        val chargeUsed = charge?.let { (bmsStartCharge ?: it) - it } ?: 0
        val rangeKm = if (charge != null && chargeUsed >= 3 && bmsTripMeters >= 1000) {
            bmsTripMeters / 1000 * charge / chargeUsed
        } else null
        val guide = guidance(now, current != null)
        val wallTime = System.currentTimeMillis()
        if (wallTime / 60_000L != clockMinute) {
            clockText = clockFormat.format(java.util.Date(wallTime))
            clockMinute = wallTime / 60_000L
        }
        val reading = RideDashboardReading(
            speed, dialSpeed, current?.takeIf { it.hasBearing() }?.bearing,
            current?.accuracy?.roundToInt(),
            current?.takeIf { it.hasAltitude() && it.hasVerticalAccuracy() && it.verticalAccuracyMeters <= 80f }
                ?.altitude?.roundToInt(),
            batteryPercent, meters / 1000, elapsed, maximumSpeed,
            if (elapsed > 0) meters * 3.6 / elapsed else 0.0, acceleration.readings(now), guide.cue, bms, nowPlaying.track,
            trail, peakPower, peakCurrent, peakG,
            (bmsWattHours * 1000 / bmsTripMeters).takeIf { bmsTripMeters >= 300 && it.isFinite() && it > 0 },
            rangeKm, guideMode = guide.mode, liveG = liveG.takeIf { current != null },
            trackFix = current, clockText = clockText,
            noticeAgeSeconds = if (guide.mode == RideGuideMode.NOTICE) RideMediaAccessService.noticeAgeSeconds(now) else null,
        )
        if (config.theme != RideTheme.M_POWER) {
            canvas.drawColor(android.graphics.Color.BLACK)
            val region = themeOutput ?: RideThemeOutput(phoneModel, 0f, 0f,
                phoneModel.profile.width().toFloat(), phoneModel.profile.height().toFloat())
            val save = canvas.save()
            try {
                if (themeOutput == null) {
                    val scale = minOf(800f / region.width, 480f / region.height)
                    canvas.translate((800f - region.width * scale) / 2f, (480f - region.height * scale) / 2f)
                    canvas.scale(scale, scale)
                    val area = phoneModel.defaultDisplayArea
                    canvas.translate(area.left.toFloat(), area.top.toFloat())
                    renderer.drawTheme(canvas, reading, config, config.appearance.isLight(context.resources.configuration),
                        phoneModel, area.contentWidth(phoneModel.profile.width()).toFloat(),
                        area.contentHeight(phoneModel.profile.height()).toFloat(), nowMs = now)
                } else {
                    canvas.translate(region.left, region.top)
                    val bootMs = boot?.elapsed(config, speed, now)
                    renderer.drawTheme(canvas, reading, config, config.appearance.isLight(context.resources.configuration),
                        region.model, region.width, region.height, bootMs, now)
                }
            } finally { canvas.restoreToCount(save) }
            return true
        }
        renderer.draw(
            canvas, reading, config, config.appearance.isLight(context.resources.configuration),
            canvasWidth, rightSafeInset, dockRightInset, topLeftClearance,
        )
        return true
    }

    private fun updateBatteryTelemetry(bms: BmsReading?, now: Long) {
        val previous = previousBms
        if (bms != null) {
            val power = bms.watts
            val charge = bms.percent
            power?.let { peakPower = maxOf(peakPower ?: 0, it) }
            bms.amps?.let { peakCurrent = maxOf(peakCurrent ?: 0.0, abs(it)) }
            val elapsed = now - previousBmsAt
            if (previous == null || elapsed > 2_000 || charge != null && charge > (bmsStartCharge ?: 100) + 1) {
                bmsStartCharge = charge
                bmsTripMeters = 0.0
                bmsWattHours = 0.0
            } else if (elapsed > 0) {
                bmsTripMeters += (meters - previousBmsMeters).coerceAtLeast(0.0)
                if (bmsStartCharge == null) bmsStartCharge = charge
                val previousPower = previous.watts
                if (previousPower != null && power != null) {
                    val meanPower = (previousPower.toDouble() + power) / 2
                    bmsWattHours = (bmsWattHours + meanPower * elapsed / 3_600_000).coerceAtLeast(0.0)
                }
            }
        }
        previousBms = bms
        previousBmsAt = now
        previousBmsMeters = meters
    }

    @Synchronized
    fun close() {
        closed = true
        nowPlaying.setEnabled(false)
        if (trackingSensors) {
            trackingSensors = false
            sensors?.unregisterListener(motionListener)
        }
        if (subscribed) {
            subscribed = false
            runCatching { manager?.removeUpdates(listener) }
        }
    }
}

internal class RideDashboardPreview(context: Context, private val render: (Canvas) -> Unit) : View(context) {
    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (width <= 0 || height <= 0) return
        canvas.save()
        canvas.scale(width / RideDashboardRenderer.WIDTH.toFloat(), height / RideDashboardRenderer.HEIGHT.toFloat())
        render(canvas)
        canvas.restore()
        if (isShown && windowVisibility == VISIBLE) postInvalidateDelayed(100)
    }
}
