package com.example.carwithin

internal object AmapNotice {
    private val step = Regex("""(?<![\d.])(\d{1,5}(?:\.\d{1,2})?)\s*(公里|千米|km|米|m)\s*(?:后|处)?[，,：:\s]*(?:请|向)?(向左转|向右转|左转|右转|直行|掉头|调头|靠左|靠右|进入环岛|过街)""", RegexOption.IGNORE_CASE)

    fun parse(text: String): RideNavigationCue? {
        if (listOf("已到达目的地", "导航结束", "结束了导航", "重新规划").any { it in text }) return null
        val m = step.find(text) ?: return null
        if (text.take(m.range.first).trimEnd().endsWith("剩余")) return null
        val meters = m.groupValues[1].toDouble() * if (m.groupValues[2].lowercase() in listOf("米","m")) 1 else 1000
        if (meters !in 1.0..50000.0) return null
        val action = m.groupValues[3]
        val turn = if (action == "直行") RideTurn.STRAIGHT else RideTurn.parse(action) ?: return null
        val road = Regex("""^[，,\s]*(?:进入|驶入|转入)\s*([\p{IsHan}A-Za-z0-9]{1,16}(?:路|街|大道|巷|桥))""")
            .find(text.drop(m.range.last + 1))?.groupValues?.get(1) ?: "高德提示"
        return RideNavigationCue(turn, meters.toInt(), road, emptyList(), emptyList())
    }
}
