package com.example.carwithin

internal enum class RideTurn(val label: String) {
    STRAIGHT("直行"), LEFT("左转"), RIGHT("右转"), KEEP_LEFT("靠左"), KEEP_RIGHT("靠右"),
    U_TURN("掉头"), ROUNDABOUT("环岛"), CROSS("过街"), FINISH("目的地");

    companion object {
        fun parse(action: String): RideTurn? = when {
            "掉头" in action || "调头" in action -> U_TURN
            "环岛" in action -> ROUNDABOUT
            "左转" in action || "左后" in action -> LEFT
            "右转" in action || "右后" in action -> RIGHT
            "靠左" in action || "左前方" in action || action == "向左" -> KEEP_LEFT
            "靠右" in action || "右前方" in action || action == "向右" -> KEEP_RIGHT
            "过街" in action || "人行横道" in action -> CROSS
            else -> null
        }
    }
}

internal data class RideFollowingTurn(val turn: RideTurn, val distanceMeters: Int)

internal data class RideNavigationCue(
    val turn: RideTurn,
    val distanceMeters: Int,
    val road: String,
    val passed: List<Pair<Float, Float>>,
    val upcoming: List<Pair<Float, Float>>,
    val remainingMeters: Int? = null,
    val remainingMinutes: Int? = null,
    val following: RideFollowingTurn? = null,
    val totalMeters: Int? = null,
)
