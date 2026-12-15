package com.example.carwithin

import android.content.SharedPreferences
import kotlin.math.min

/** Theme selection is independent of M Power's commute / sport / BMS widget layouts. */
internal enum class RideTheme(val label: String) {
    M_POWER("M Power"), NAV("领航"), F1("F1")
}

internal enum class NavWidget(val label: String) {
    RANGE("续航与电耗"), POWER("电压与功率"), TEMP("温度与压差"), MUSIC("正在播放"),
    ACCEL("0–40 加速"), TRIP("本次行程"), CLOCK("时钟与航向")
}

internal enum class NavPreset(val label: String, val a: NavWidget, val b: NavWidget) {
    COMMUTE("通勤全能", NavWidget.RANGE, NavWidget.MUSIC),
    BMS("改装 BMS", NavWidget.POWER, NavWidget.TEMP),
    SPORT("性能骑行", NavWidget.ACCEL, NavWidget.TRIP),
    PHONE("纯手机无 BMS", NavWidget.TRIP, NavWidget.MUSIC)
}

internal data class NavConfig(val slotA: NavWidget = NavWidget.RANGE, val slotB: NavWidget = NavWidget.MUSIC) {
    val preset get() = NavPreset.entries.firstOrNull { it.a == slotA && it.b == slotB }
    fun select(widget: NavWidget, left: Boolean): NavConfig = if (left)
        NavConfig(widget, if (widget == slotB) slotA else slotB)
    else NavConfig(if (widget == slotA) slotB else slotA, widget)
    fun save(e: SharedPreferences.Editor) {
        e.putString("nav_widget_a", slotA.name).putString("nav_widget_b", slotB.name)
    }

    companion object {
        fun load(p: SharedPreferences): NavConfig {
            val a = p.rideEnum("nav_widget_a", NavWidget.RANGE)
            val b = p.rideEnum("nav_widget_b", NavWidget.MUSIC)
            return if (a == b) NavConfig() else NavConfig(a, b)
        }
    }
}

internal fun RideDashboardSettings.bootDurationMs(manual: Boolean = true): Long = when (theme) {
    RideTheme.M_POWER -> 0L
    RideTheme.NAV -> 3_000L
    RideTheme.F1 -> when (track.boot) {
        TrackBoot.LIGHTS -> 5_500L
        TrackBoot.DIRECT -> 3_500L
        TrackBoot.OFF -> if (manual) 5_500L else 0L
    }
}

/** Player ownership belongs to the output, not the Compose preview. Never replay on a GPS recovery. */
internal class RideThemeBoot {
    private var previous: RideTheme? = null
    private var started = -1L
    private var duration = 0L
    fun reset() { previous = null; started = -1L; duration = 0L }
    fun elapsed(settings: RideDashboardSettings, speed: Float?, now: Long): Long? {
        val mode = settings.theme
        val ms = settings.bootDurationMs(manual = false)
        val allowed = speed != null && speed in 0f..5f && ms > 0
        if (mode != previous) {
            previous = mode
            started = if (allowed) now else -1L
            duration = ms
        }
        if (!allowed || duration != ms || started < 0 || now - started !in 0 until duration) {
            started = -1L
            return null
        }
        return now - started
    }
}

internal data class RideThemeViewport(val model: InstrumentModel, val width: Float, val height: Float) {
    val small = model == InstrumentModel.YADEA_43
    val five = model == InstrumentModel.YADEA
    val seven = model == InstrumentModel.YADEA_7
    // Do not squeeze components independently. Preserve the complete scene under custom insets.
    val scale = min(1f, min(width / (if (small) 480f else if (five) 800f else 936f),
        height / (if (small) 272f else if (five) 384f else 368f))).coerceAtLeast(0.0001f)
    val w = width / scale
    val h = height / scale
}

internal data class RideThemeOutput(
    val model: InstrumentModel, val left: Float, val top: Float, val width: Float, val height: Float,
)
