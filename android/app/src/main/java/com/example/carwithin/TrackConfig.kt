package com.example.carwithin

import android.content.SharedPreferences
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

internal enum class TrackBoot(val label: String) {
    LIGHTS("发车灯 · 5.5 秒"), DIRECT("直接进入 · 3.5 秒"), OFF("关闭");

    // A non-null time is a requested replay. The owner supplies null for automatic OFF.
    fun frame(elapsedMs: Long?): Int? {
        if (elapsedMs == null || elapsedMs !in 0L..5499L) return null
        val f = (elapsedMs / 100).toInt()
        return when {
            this != DIRECT || f < 5 -> f
            f < 35 -> f + 20
            else -> null
        }
    }
}

internal enum class TrackCard(val label: String) {
    AUTO("自动（导航优先）"), NAV("固定导航"), MUSIC("固定音乐"), PIT("纯遥测")
}

internal enum class TrackMetric(val label: String, val unit: String) {
    SOC("车辆电量", "%"), RANGE("续航", "公里"), POWER("功率", "千瓦"),
    SPRINT50("0–50 加速", "秒"), SPRINT30("0–30 加速", "秒"), LIVE_G("实时 G 值", "G"),
    ENERGY("能耗", "Wh/km"), TRIP("本次里程", "公里"),
    MAX("极速", "公里/时"), AVG("平均速度", "公里/时"), TEMP("电池温度", "°C"),
    VOLT("电压", "伏"), AMP("电流", "安"), REGEN("回馈功率", "瓦"),
    DELTA("电芯压差", "伏"), PEAK_G("峰值 G 值", "G"), ALT("海拔", "米"),
    TIME("骑行时长", ""), PHONE("手机电量", "%");

    companion object {
        val leftOptions = entries.takeWhile { it != MAX }
        val bottomOptions = entries.drop(leftOptions.size)
    }
}

private enum class TrackPreset(val label: String, val left: List<TrackMetric>, val bottom: List<TrackMetric>,
                               val card: TrackCard = TrackCard.AUTO) {
    SPRINT("冲刺计时", listOf(TrackMetric.SPRINT50, TrackMetric.LIVE_G, TrackMetric.POWER),
        listOf(TrackMetric.MAX, TrackMetric.PEAK_G, TrackMetric.VOLT, TrackMetric.AMP), TrackCard.PIT),
    DISTANCE("长途能耗", listOf(TrackMetric.RANGE, TrackMetric.ENERGY, TrackMetric.TRIP),
        listOf(TrackMetric.AVG, TrackMetric.ALT, TrackMetric.TIME, TrackMetric.PHONE)),
    CELLS("BMS 监控", listOf(TrackMetric.SOC, TrackMetric.RANGE, TrackMetric.POWER),
        listOf(TrackMetric.TEMP, TrackMetric.VOLT, TrackMetric.AMP, TrackMetric.DELTA)),
    DEFAULT("默认", listOf(TrackMetric.SOC, TrackMetric.RANGE, TrackMetric.POWER),
        listOf(TrackMetric.MAX, TrackMetric.TEMP, TrackMetric.VOLT, TrackMetric.AMP))
}

internal data class TrackConfig(
    val boot: TrackBoot = TrackBoot.LIGHTS,
    val threshold: Int = 45,
    val performanceMode: Boolean = true,
    val card: TrackCard = TrackCard.AUTO,
    val left: List<TrackMetric> = TrackPreset.DEFAULT.left,
    val bottom: List<TrackMetric> = TrackPreset.DEFAULT.bottom,
) {
    fun save(e: SharedPreferences.Editor) {
        e.putString("track_boot", boot.name).putInt("track_threshold", threshold)
            .putBoolean("track_effects", performanceMode).putString("track_card", card.name)
        left.forEachIndexed { i, field -> e.putString("track_left_$i", field.name) }
        bottom.forEachIndexed { i, field -> e.putString("track_bottom_$i", field.name) }
    }

    companion object {
        val thresholds = (25..90 step 5).toList()
        fun load(p: SharedPreferences): TrackConfig {
            val d = TrackConfig()
            fun slots(prefix: String, defaults: List<TrackMetric>, options: List<TrackMetric>) =
                defaults.mapIndexed { i, fallback ->
                    p.rideEnum(prefix + i, fallback).takeIf { it in options } ?: fallback
                }
            return TrackConfig(p.rideEnum("track_boot", d.boot),
                p.getInt("track_threshold", d.threshold).takeIf { it in thresholds } ?: d.threshold,
                p.getBoolean("track_effects", d.performanceMode), p.rideEnum("track_card", d.card),
                slots("track_left_", d.left, TrackMetric.leftOptions),
                slots("track_bottom_", d.bottom, TrackMetric.bottomOptions))
        }
    }
}

@Composable
internal fun TrackDisplayControls(config: TrackConfig, update: (TrackConfig) -> Unit) {
    val red = Color(0xFFEA321D)
    val violet = Color(0xFF8754CE)
    val preset = TrackPreset.entries.firstOrNull {
        it.left == config.left && it.bottom == config.bottom && it.card == config.card
    }
    RidePhoneGroup("F1 赛道设置") {
        RideMenuRow("启动动画", R.drawable.ic_yada_dial, red, config.boot,
            TrackBoot.entries, TrackBoot::label) { update(config.copy(boot = it)) }
        RideHairline()
        RideMenuRow("速度提醒", R.drawable.ic_yada_dial, red, config.threshold,
            TrackConfig.thresholds, { "$it 公里/时" }) { update(config.copy(threshold = it)) }
        RideHairline()
        RideSegmentRow("加速流光", R.drawable.ic_yada_appearance, violet) {
            YadaSegments(listOf(true, false), config.performanceMode, { if (it) "开启" else "关闭" }) {
                update(config.copy(performanceMode = it))
            }
        }
    }
    RidePhoneGroup("F1 小组件") {
        RideMenuRow<TrackPreset?>("一键预设", R.drawable.ic_yada_presets, red, preset,
            TrackPreset.entries, { it?.label ?: "自定义" }) {
            if (it != null) update(config.copy(left = it.left, bottom = it.bottom, card = it.card))
        }
        RideHairline()
        RideMenuRow("右侧卡片", R.drawable.ic_yada_right, violet, config.card,
            TrackCard.entries, TrackCard::label) { update(config.copy(card = it)) }
        config.left.forEachIndexed { i, slot ->
            RideHairline()
            RideMenuRow("左侧" + listOf("上", "中", "下")[i], R.drawable.ic_yada_left, red, slot,
                TrackMetric.leftOptions, TrackMetric::label) { metric ->
                update(config.copy(left = config.left.toMutableList().apply { this[i] = metric }))
            }
        }
        config.bottom.forEachIndexed { i, slot ->
            RideHairline()
            RideMenuRow("底栏 " + (i + 1), R.drawable.ic_yada_bottom, violet, slot,
                TrackMetric.bottomOptions, TrackMetric::label) { metric ->
                update(config.copy(bottom = config.bottom.toMutableList().apply { this[i] = metric }))
            }
        }
    }
}

