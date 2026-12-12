package com.example.carwithin

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager

// Host entry points adapted from contributions #118 and #92.
internal enum class LocalCarLifeHost(val title: String, private val packageName: String) {
    OPPO("OPPO Car+", "com.oplus.ocar"),
    XIAOMI("小米 CarWith", "com.miui.carlink"),
    VIVO_JOVI("vivo Jovi InCar", "com.vivo.carlauncher"),
    BAIDU_CARLIFE("百度 CarLife+", "com.baidu.carlife");

    val instructions: String get() = when (this) {
        OPPO -> "需要手机支持 OPPO Car+，在车联内进入 CarLife 连接。"
        XIAOMI -> "需要 MIUI 或 HyperOS 提供 CarWith。按系统提示连接蓝牙设备，再选择百度 CarLife 无线连接。"
        VIVO_JOVI -> "需要 Jovi InCar 和 vivo 的 CarLife 无线组件。按系统提示连接蓝牙设备后点「开始连接」。"
        BAIDU_CARLIFE -> "需要安装支持无线连接的百度 CarLife+。打开后按应用提示连接，再返回 YadaFlow。"
    }

    fun launch(activity: Activity, log: (String) -> Unit) {
        fun open(intent: Intent?) = intent != null && runCatching { activity.startActivity(intent) }.isSuccess
        fun action(name: String) = open(Intent(name).setPackage(packageName))
        fun component(name: String) = open(Intent().setComponent(ComponentName(packageName, name)))
        fun menu() = open(activity.packageManager.getLaunchIntentForPackage(packageName))

        when (this) {
            OPPO -> {
                if (component("com.oplus.ocar.CarlifeActivity")) return
                if (menu() || open(activity.packageManager.getLaunchIntentForPackage("com.baidu.carlife.oppo"))) {
                    log("已打开 OPPO 车联，请进入 CarLife 连接界面")
                }
                else log("请手动打开 OPPO Car+ 的 CarLife 连接界面")
            }
            XIAOMI -> {
                if (action("miui.intent.action.UCAR_CONNECT_SETTINGS") || menu()) {
                    log("已打开小米 CarWith，请连接蓝牙设备并进入百度 CarLife 无线连接")
                } else log("请手动打开小米 CarWith 的百度 CarLife 无线连接")
            }
            VIVO_JOVI -> {
                val opened = action("vivo.carlauncher.intent.action.CARLIFE_WLAN") ||
                    component("com.vivo.connectguide.activity.connect.CarLifeWlanConnectActivity") ||
                    action("vivo.carlauncher.intent.action.WIRELESS_CONNECT_GUIDE")
                if (opened) log("已打开 vivo Jovi InCar，请连接蓝牙设备并点击「开始连接」")
                else log("请在 vivo 智能车载中手动打开无线连接")
            }
            BAIDU_CARLIFE -> {
                if (component("com.baidu.carlife.CarlifeActivity") || menu()) {
                    log("已打开百度 CarLife+，等待本机连接")
                } else log("请手动打开百度 CarLife+，再返回 YadaFlow")
            }
        }
    }

    companion object {
        @Suppress("DEPRECATION")
        fun installed(activity: Activity): List<LocalCarLifeHost> = installed { name ->
            try {
                activity.packageManager.getApplicationInfo(name, 0).enabled
            } catch (_: PackageManager.NameNotFoundException) {
                false
            }
        }

        fun installed(hasPackage: (String) -> Boolean): List<LocalCarLifeHost> = entries.filter {
            when (it) {
                OPPO -> hasPackage(it.packageName) || hasPackage("com.baidu.carlife.oppo")
                VIVO_JOVI -> hasPackage(it.packageName) && hasPackage("com.baidu.carlife.vivo")
                else -> hasPackage(it.packageName)
            }
        }

        fun resolve(preferred: LocalCarLifeHost?, available: List<LocalCarLifeHost>): LocalCarLifeHost? =
            preferred?.takeIf { it in available } ?: available.firstOrNull()
    }
}
