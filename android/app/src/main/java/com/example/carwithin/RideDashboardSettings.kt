package com.example.carwithin

import android.content.SharedPreferences
import android.content.res.Configuration

internal enum class RideAppearance(val label: String) {
    SYSTEM("跟随系统"), LIGHT("亮白"), DARK("暗黑");

    fun isLight(configuration: Configuration): Boolean = when (this) {
        SYSTEM -> configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK != Configuration.UI_MODE_NIGHT_YES
        LIGHT -> true
        DARK -> false
    }
}

internal enum class RideDialFont(val label: String) {
    ORIGINAL("疯狂原始人"), HEAVY("系统粗体"), ROUNDED("系统圆体"), MONO("等宽科技"), SPORT("竞技斜体")
}

internal enum class RideSideMode(val label: String) {
    SINGLE("整块单组件"), SPLIT("上下双组件")
}

internal enum class RideLargeWidget(val label: String) {
    NAV("高德微缩导航"), POWER("动力负荷 / 功率弧表"), MUSIC("沉浸音乐大封面"), EMPTY("留空")
}

internal enum class RideSmallWidget(val label: String, val accelerationTarget: Int? = null) {
    NAV("极简 TBT 转向条"), MUSIC("紧凑音乐药丸"), VOLT_AMP("BMS 电压 / 电流"),
    TEMP_DELTA("BMS 温控与压差"), ACCEL_50("0–50 加速计时器", 50),
    ACCEL_30("0–30 加速计时器", 30), ACCEL_40("0–40 加速计时器", 40),
    RANGE("BMS 真续航与电耗"), TRIP("骑行概况"), EMPTY("留空")
}

internal data class RideSide(
    val mode: RideSideMode,
    val large: RideLargeWidget,
    val top: RideSmallWidget,
    val bottom: RideSmallWidget,
) {
    fun restore(prefs: SharedPreferences, side: String): RideSide {
        if (!prefs.contains("ride_${side}_mode")) {
            return when (prefs.getString("ride_${side}_widget", null)) {
                "LOCATION" -> copy(mode = RideSideMode.SINGLE, large = RideLargeWidget.NAV)
                "POWER" -> copy(mode = RideSideMode.SINGLE, large = RideLargeWidget.POWER)
                "MUSIC" -> copy(mode = RideSideMode.SINGLE, large = RideLargeWidget.MUSIC)
                "EMPTY" -> copy(mode = RideSideMode.SINGLE, large = RideLargeWidget.EMPTY)
                "TRIP" -> copy(mode = RideSideMode.SPLIT, top = RideSmallWidget.TRIP, bottom = RideSmallWidget.EMPTY)
                "ACCELERATION" -> copy(mode = RideSideMode.SPLIT, top = RideSmallWidget.ACCEL_50, bottom = RideSmallWidget.EMPTY)
                "BMS" -> copy(mode = RideSideMode.SPLIT, top = RideSmallWidget.VOLT_AMP, bottom = RideSmallWidget.TEMP_DELTA)
                else -> this
            }
        }
        return RideSide(
            prefs.rideEnum("ride_${side}_mode", mode),
            prefs.rideEnum("ride_${side}_large", large),
            prefs.rideEnum("ride_${side}_top", top),
            prefs.rideEnum("ride_${side}_bottom", bottom),
        )
    }

    fun save(editor: SharedPreferences.Editor, side: String) {
        editor.putString("ride_${side}_mode", mode.name)
            .putString("ride_${side}_large", large.name)
            .putString("ride_${side}_top", top.name)
            .putString("ride_${side}_bottom", bottom.name)
    }
}

internal enum class RideLayout(val label: String) {
    COMMUTE("日常全能通勤（默认）"), SPORT("M Power 战斗性能"), BMS("改装锂电 / BMS 监控"), CUSTOM("自定义");

    val left: RideSide
        get() = RideSide(if (this == SPORT) RideSideMode.SPLIT else RideSideMode.SINGLE,
            RideLargeWidget.NAV, RideSmallWidget.NAV, RideSmallWidget.ACCEL_50)
    val right: RideSide
        get() = RideSide(
            if (this == SPORT) RideSideMode.SINGLE else RideSideMode.SPLIT, RideLargeWidget.POWER,
            if (this == BMS) RideSmallWidget.VOLT_AMP else RideSmallWidget.MUSIC,
            when (this) {
                BMS -> RideSmallWidget.TEMP_DELTA
                SPORT -> RideSmallWidget.VOLT_AMP
                else -> RideSmallWidget.ACCEL_50
            },
        )
}

internal enum class RideSpeedFusion(val label: String, val horizonMs: Long) {
    OFF("纯 GPS", 0), LIGHT("0.8s", 800), STANDARD("1.4s", 1400), AGGRESSIVE("2.0s", 2000)
}

internal data class RideDashboardSettings(
    val appearance: RideAppearance = RideAppearance.SYSTEM,
    val dialFont: RideDialFont = RideDialFont.ORIGINAL,
    val layout: RideLayout = RideLayout.COMMUTE,
    val fusion: RideSpeedFusion = RideSpeedFusion.OFF,
    val left: RideSide = layout.left,
    val right: RideSide = layout.right,
    val autoBms: Boolean = layout == RideLayout.COMMUTE,
    val showMusic: Boolean = false,
    val theme: RideTheme = RideTheme.M_POWER,
    val nav: NavConfig = NavConfig(),
    val track: TrackConfig = TrackConfig(),
) {
    fun withPreset(preset: RideLayout) = if (preset == RideLayout.CUSTOM) copy(layout = preset)
        else copy(layout = preset, left = preset.left, right = preset.right, autoBms = preset == RideLayout.COMMUTE)
}

internal inline fun <reified T : Enum<T>> SharedPreferences.rideEnum(key: String, fallback: T): T {
    val name = getString(key, null)
    return enumValues<T>().firstOrNull { it.name == name } ?: fallback
}
