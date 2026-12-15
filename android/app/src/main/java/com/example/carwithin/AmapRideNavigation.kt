package com.example.carwithin

import android.content.Context
import android.location.Location
import android.net.Uri
import android.os.SystemClock
import android.util.AtomicFile
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.URL
import java.util.Locale
import javax.net.ssl.HttpsURLConnection
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

internal data class RideCoordinate(val longitude: Double, val latitude: Double) {
    fun query(): String = "%.6f,%.6f".format(Locale.ROOT, longitude, latitude)
    fun offset(origin: RideCoordinate): Pair<Double, Double> =
        (longitude - origin.longitude) * 111_195 * cos(Math.toRadians(origin.latitude)) to
            (latitude - origin.latitude) * 111_195

    companion object {
        fun parse(raw: String): RideCoordinate? {
            val parts = raw.split(',')
            if (parts.size != 2) return null
            val lng = parts[0].toDoubleOrNull()?.takeIf { it in -180.0..180.0 } ?: return null
            val lat = parts[1].toDoubleOrNull()?.takeIf { it in -90.0..90.0 } ?: return null
            return RideCoordinate(lng, lat)
        }

        fun fromGps(lng: Double, lat: Double): RideCoordinate {
            if (lng !in 72.004..137.8347 || lat !in 0.8293..55.8271) return RideCoordinate(lng, lat)
            val x = lng - 105
            val y = lat - 35
            val wave = (20 * sin(6 * x * PI) + 20 * sin(2 * x * PI)) * 2 / 3
            var dLat = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x)) + wave
            dLat += (20 * sin(y * PI) + 40 * sin(y * PI / 3)) * 2 / 3
            dLat += (160 * sin(y * PI / 12) + 320 * sin(y * PI / 30)) * 2 / 3
            var dLng = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x)) + wave
            dLng += (20 * sin(x * PI) + 40 * sin(x * PI / 3)) * 2 / 3
            dLng += (150 * sin(x * PI / 12) + 300 * sin(x * PI / 30)) * 2 / 3
            val radians = Math.toRadians(lat)
            val eccentricity = 0.006693421622965943
            val a = 6_378_245.0
            val s = sin(radians)
            val denominator = 1 - eccentricity * s * s
            return RideCoordinate(
                lng + dLng * 180 / (a / sqrt(denominator) * cos(radians) * PI),
                lat + dLat * 180 / (a * (1 - eccentricity) / (denominator * sqrt(denominator)) * PI),
            )
        }
    }
}

internal data class RidePlace(val name: String, val address: String, val coordinate: RideCoordinate)
internal data class RideRouteStep(val points: List<RideCoordinate>, val turn: RideTurn?, val road: String)

internal class RideRoute(steps: List<RideRouteStep>, private val durationSeconds: Int? = null) {
    private data class Segment(val begin: RideCoordinate, val end: RideCoordinate, val start: Double) {
        val delta = end.offset(begin)
        val length = hypot(delta.first, delta.second)
    }
    private data class Turn(val at: Double, val direction: RideTurn, val road: String)
    private val segments = mutableListOf<Segment>()
    private val turns = mutableListOf<Turn>()
    val length: Double

    init {
        var accumulated = 0.0
        for (step in steps) {
            val start = accumulated
            for ((begin, end) in step.points.zipWithNext()) {
                val segment = Segment(begin, end, accumulated)
                if (segment.length < 0.5) continue
                segments.add(segment)
                accumulated += segment.length
            }
            if (step.turn != null && accumulated > start) turns.add(Turn(accumulated, step.turn, step.road))
        }
        length = accumulated
        turns.removeAll { length - it.at < 8 }
        turns.add(Turn(length, RideTurn.FINISH, ""))
    }

    fun nearest(point: RideCoordinate, progress: Double): Pair<Double, Double>? {
        var best: Pair<Double, Double>? = null
        for (segment in segments) {
            if (segment.start + segment.length < progress - 35 || segment.start > progress + 120) continue
            val (x, y) = point.offset(segment.begin)
            val (dx, dy) = segment.delta
            val fraction = ((x * dx + y * dy) / (segment.length * segment.length)).coerceIn(0.0, 1.0)
            val along = segment.start + segment.length * fraction
            if (along !in progress - 35..progress + 120) continue
            val separation = hypot(x - dx * fraction, y - dy * fraction)
            if (separation < (best?.second ?: Double.POSITIVE_INFINITY) - 1) best = along to separation
        }
        return best
    }

    fun cue(progress: Double, destination: String): RideNavigationCue {
        val turnIndex = turns.indexOfFirst { it.at + 6 >= progress }.takeIf { it >= 0 } ?: turns.lastIndex
        val turn = turns[turnIndex]
        val meters = (turn.at - progress).roundToInt().coerceAtLeast(0)
        val segment = segments.firstOrNull { it.start + it.length >= progress } ?: segments.last()
        val fraction = ((progress - segment.start) / segment.length).coerceIn(0.0, 1.0)
        val anchor = RideCoordinate(
            segment.begin.longitude + (segment.end.longitude - segment.begin.longitude) * fraction,
            segment.begin.latitude + (segment.end.latitude - segment.begin.latitude) * fraction,
        )
        fun relative(p: RideCoordinate): Pair<Float, Float> {
            val (x, y) = p.offset(anchor)
            return x.toFloat() to y.toFloat()
        }
        val passed = mutableListOf<Pair<Float, Float>>()
        val ahead = mutableListOf(0f to 0f)
        segments.filter { it.start + it.length >= progress - 190 && it.start <= progress + 250 }
            .forEach {
                if (it.start < progress) passed.add(relative(it.begin))
                if (it.start + it.length > progress) ahead.add(relative(it.end))
            }
        passed.add(0f to 0f)
        val direction = if (turn.direction == RideTurn.FINISH && meters > 85) RideTurn.STRAIGHT else turn.direction
        val remaining = (length - progress).coerceAtLeast(0.0)
        val next = turns.getOrNull(turnIndex + 1)?.takeIf { it.at - turn.at <= 120 && it.at - progress <= 250 }
        return RideNavigationCue(
            direction, meters, turn.road.ifBlank { destination }, passed, ahead, remaining.roundToInt(),
            durationSeconds?.let { kotlin.math.ceil(it * remaining / length / 60).toInt() },
            next?.let { RideFollowingTurn(it.direction, (it.at - turn.at).roundToInt()) },
            totalMeters = length.roundToInt(),
        )
    }
}

private class AmapRideApi(private val key: String) {
    suspend fun search(keyword: String, origin: RideCoordinate): List<RidePlace> {
        val common = mapOf("keywords" to keyword, "page_size" to "6")
        val nearby = request("place/around", common + mapOf("location" to origin.query(), "radius" to "30000",
            "sortrule" to "weight")).places()
        return if (nearby.isNotEmpty()) nearby else request("place/text", common).places()
    }

    suspend fun route(origin: RideCoordinate, place: RidePlace): RideRoute {
        val response = request("direction/electrobike", mapOf("origin" to origin.query(),
            "destination" to place.coordinate.query(), "show_fields" to "cost,navi,polyline"))
        val path = response.optJSONObject("route")?.optJSONArray("paths")?.optJSONObject(0)
        val steps = path?.optJSONArray("steps")
            ?: throw IOException("高德没有返回电动车路线")
        val route = RideRoute((0 until steps.length()).mapNotNull { index ->
            val step = steps.optJSONObject(index) ?: return@mapNotNull null
            val points = step.text("polyline").split(';').mapNotNull(RideCoordinate::parse)
            val nav = step.optJSONObject("navi")
            val action = nav?.text("action").orEmpty()
            val assistant = nav?.text("assistant_action").orEmpty()
            val turn = RideTurn.parse(if (action.isBlank() || action == "无") assistant + step.text("instruction") else action + assistant)
            RideRouteStep(points, turn, step.text("road_name").ifBlank { step.text("road") })
        }, path.optJSONObject("cost")?.optString("duration")?.toIntOrNull()?.takeIf { it > 0 })
        if (route.length < 1.0) throw IOException("高德没有返回可绘制路线")
        return route
    }

    private fun JSONObject.places(): List<RidePlace> {
        val pois = optJSONArray("pois") ?: return emptyList()
        return (0 until pois.length()).mapNotNull { index ->
            val poi = pois.optJSONObject(index) ?: return@mapNotNull null
            val point = RideCoordinate.parse(poi.text("location")) ?: return@mapNotNull null
            val name = poi.text("name").takeIf(String::isNotBlank) ?: return@mapNotNull null
            RidePlace(name, listOf("cityname", "adname", "address").map { poi.text(it) }.filter(String::isNotBlank)
                .joinToString(" "), point)
        }
    }

    private fun JSONObject.text(name: String): String = opt(name) as? String ?: ""

    private suspend fun request(path: String, arguments: Map<String, String>): JSONObject = withContext(Dispatchers.IO) {
        val uri = Uri.parse("https://restapi.amap.com/v5/$path").buildUpon()
        for ((name, value) in arguments + ("key" to key)) uri.appendQueryParameter(name, value)
        val connection = URL(uri.build().toString()).openConnection() as HttpsURLConnection
        try {
            connection.connectTimeout = 8_000
            connection.readTimeout = 10_000
            connection.instanceFollowRedirects = false
            if (connection.responseCode !in 200..299) throw IOException("高德请求失败 (${connection.responseCode})")
            val result = connection.inputStream.bufferedReader(Charsets.UTF_8).use { JSONObject(it.readText()) }
            if (result.optString("status") != "1") {
                val code = result.optString("infocode").take(12).filter(Char::isDigit)
                throw AmapFailure(if (code in setOf("10001", "10002", "10009", "10013")) {
                    "请检查高德 Web 服务 Key（$code）"
                } else "高德服务暂不可用（$code）")
            }
            result
        } finally {
            connection.disconnect()
        }
    }
}

private class AmapFailure(message: String) : IOException(message)

internal data class RideNavigationState(
    val hasKey: Boolean = false,
    val busy: Boolean = false,
    val places: List<RidePlace> = emptyList(),
    val destination: RidePlace? = null,
    val status: String = "",
)

internal class AmapRideNavigation(context: Context, private val scope: CoroutineScope) {
    private val keyFile = AtomicFile(File(context.noBackupFilesDir, "amap_ride_key"))
    private var key = runCatching { keyFile.readFully().toString(Charsets.UTF_8) }.getOrDefault("")
    private val mutable = MutableStateFlow(RideNavigationState(hasKey = key.isNotBlank()))
    val state = mutable.asStateFlow()
    private val tracker = RideRouteTracker()
    private var lastFix: RideRouteFix? = null
    private var request: Job? = null

    fun display(now: Long, gpsCurrent: Boolean): RideGuideFrame =
        tracker.display(now, gpsCurrent) { RideMediaAccessService.hint() }

    fun setKey(value: String) {
        val candidate = value.trim()
        if (candidate == key) return
        val saved = runCatching {
            if (candidate.isEmpty()) keyFile.delete()
            else {
                val buffer = keyFile.startWrite()
                try {
                    buffer.write(candidate.toByteArray(Charsets.UTF_8))
                    keyFile.finishWrite(buffer)
                } catch (failure: IOException) {
                    keyFile.failWrite(buffer)
                    throw failure
                }
            }
        }.isSuccess
        if (saved) {
            stop()
            key = candidate
            mutable.update { it.copy(hasKey = key.isNotBlank()) }
        } else {
            mutable.update { it.copy(status = "无法保存高德 Key") }
        }
    }

    fun search(keyword: String) {
        val origin = origin() ?: return
        val query = keyword.trim()
        if (query.isEmpty()) return
        if (key.isEmpty()) {
            mutable.update { it.copy(status = "请先填写高德 Web 服务 Key") }
            return
        }
        execute("正在搜索…") {
            val places = AmapRideApi(key).search(query, origin)
            mutable.update { it.copy(places = places, status = if (places.isEmpty()) "没有找到匹配的地点" else "") }
        }
    }

    fun start(place: RidePlace) {
        val origin = origin() ?: return
        plan(place, origin, false)
    }

    fun stop() {
        request?.cancel()
        request = null
        tracker.stop()
        mutable.value = RideNavigationState(hasKey = key.isNotBlank())
    }

    fun onFix(fix: Location) {
        val now = SystemClock.elapsedRealtime()
        val at = fix.elapsedRealtimeNanos / 1_000_000
        if (at <= (lastFix?.at ?: -1L) || !rideDataFresh(at, now) ||
            !fix.hasAccuracy() || fix.accuracy !in 0f..35f ||
            fix.longitude !in -180.0..180.0 || fix.latitude !in -90.0..90.0) return
        val position = RideRouteFix(RideCoordinate.fromGps(fix.longitude, fix.latitude), at)
        lastFix = position
        val place = mutable.value.destination ?: return
        if (mutable.value.busy || tracker.mode == RideGuideMode.ARRIVED) return
        val before = tracker.mode
        if (tracker.update(position, now)) {
            plan(place, position.point, true)
        } else if (before != tracker.mode) {
            when (tracker.mode) {
                RideGuideMode.ARRIVED -> mutable.update { it.copy(status = "已到达目的地") }
                RideGuideMode.ROUTE -> mutable.update { it.copy(status = "") }
                RideGuideMode.MATCHING -> mutable.update { it.copy(status = "正在确认当前位置…") }
                RideGuideMode.OFF_ROUTE -> mutable.update { it.copy(status = "已偏航，等待重新规划") }
                else -> Unit
            }
        }
    }

    private fun origin(): RideCoordinate? {
        val now = SystemClock.elapsedRealtime()
        val fix = lastFix?.takeIf { rideDataFresh(it.at, now) }
        if (fix == null) mutable.update { it.copy(status = "等待 GPS 定位，请检查精确位置权限和系统定位开关") }
        return fix?.point
    }

    private fun plan(place: RidePlace, origin: RideCoordinate, reroute: Boolean) {
        execute(if (reroute) "偏离路线，正在重新规划…" else "正在规划电动车路线…") {
            val current = AmapRideApi(key).route(origin, place)
            tracker.start(current, place.name, lastFix, SystemClock.elapsedRealtime())
            val hint = when (tracker.mode) {
                RideGuideMode.GPS -> "等待 GPS 恢复定位"
                RideGuideMode.ARRIVED -> "已到达目的地"
                RideGuideMode.MATCHING -> "正在确认当前位置…"
                else -> ""
            }
            mutable.update { it.copy(places = emptyList(), destination = place, status = hint) }
        }
    }

    private fun execute(status: String, action: suspend () -> Unit) {
        request?.cancel()
        mutable.update { it.copy(busy = true, status = status) }
        request = scope.launch {
            try {
                action()
                mutable.update { it.copy(busy = false) }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                tracker.replanFailed()
                val message = if (failure is AmapFailure) failure.message.orEmpty() else "无法获取高德数据，请检查网络后重试"
                mutable.update { it.copy(busy = false, status = message) }
            }
        }
    }
}
