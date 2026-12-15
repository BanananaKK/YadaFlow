package com.example.carwithin

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.automirrored.outlined.List
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.vectorResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// Sample riding reading for the home preview card (36 km/h, matching iOS HomeDashboards artwork)
// without starting location, music, BLE, or a live projection session.
private val restingReading = RideDashboardReading(
    speed = 36f, dialSpeed = 36f, bearing = 38f, accuracy = 5, altitude = 42, phoneBattery = 88,
    kilometers = 4.8, elapsedSeconds = 720L, maximumSpeed = 48f, averageSpeed = 24.0,
    acceleration = listOf(
        RideAccelerationReading(40, 3.82, false, 3.65),
        RideAccelerationReading(50, 4.95, false, 4.72),
    ),
    navigation = RideNavigationCue(
        RideTurn.LEFT, 140, "中关村大街",
        listOf(0f to -60f, 0f to 0f),
        listOf(0f to 0f, 0f to 140f, -120f to 140f),
        remainingMeters = 3200, remainingMinutes = 9,
        following = RideFollowingTurn(RideTurn.RIGHT, 120),
    ),
    bms = BmsReading(percent = 84, volts = 72.4, amps = 12.6, remaining = 58.0, capacity = null, power = 912),
    track = RideTrack("夜曲", "周杰伦", null, 112_000L, 226_000L),
    wattHoursPerKm = 18.4, rangeKm = 54.0,
    guideMode = RideGuideMode.ROUTE, liveG = 0.12f, clockText = "20:24",
)

private fun RideDashboardRenderer.homeImage(
    model: InstrumentModel, settings: RideDashboardSettings, light: Boolean, small: Boolean,
    bootMs: Long? = null,
): ImageBitmap {
    val width = model.profile.width()
    val height = model.profile.height()
    val divisor = if (small) 2 else 1
    val image = Bitmap.createBitmap(width / divisor, height / divisor, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(image)
    canvas.scale(1f / divisor, 1f / divisor)
    // Match the instrument's normal safe band, centering a narrower 4.3" frame.
    val area = model.defaultDisplayArea
    val w = area.contentWidth(width)
    val h = area.contentHeight(height)
    if (settings.theme != RideTheme.M_POWER) {
        canvas.drawColor(android.graphics.Color.BLACK)
        canvas.translate(area.left.toFloat(), area.top.toFloat())
        canvas.clipRect(0f, 0f, w.toFloat(), h.toFloat())
        drawTheme(canvas, restingReading, settings, light, model, w.toFloat(), h.toFloat(), bootMs = bootMs)
        return image.asImageBitmap()
    }
    val scale = minOf(w / RideDashboardRenderer.WIDTH.toFloat(), h / 384f)
    val wide = w / (h / 384f) > RideDashboardRenderer.WIDTH + 1f
    val logicalWidth = if (wide) w / scale else RideDashboardRenderer.WIDTH.toFloat()
    val seven = model == InstrumentModel.YADEA_7
    canvas.drawColor(android.graphics.Color.BLACK)
    canvas.translate(area.left + (w - logicalWidth * scale) * .5f, area.top + (h - 384f * scale) * .5f)
    canvas.scale(scale, scale)
    canvas.clipRect(0f, 0f, logicalWidth, 384f)
    canvas.translate(0f, -RideDashboardRenderer.INSTRUMENT_TOP)
    draw(canvas, restingReading, settings, light, logicalWidth,
        if (wide) 104f else 0f, if (wide && seven) 36f else 0f, if (!wide) 0f else if (seven) 6f else 8f)
    return image.asImageBitmap()
}

private val RideLayout.shortLabel: String
    get() = when (this) {
        RideLayout.COMMUTE -> "通勤"
        RideLayout.SPORT -> "性能"
        RideLayout.BMS -> "BMS"
        RideLayout.CUSTOM -> "自定义"
    }

@Composable
internal fun RidePanel(content: @Composable ColumnScope.() -> Unit) {
    val color = MaterialTheme.colorScheme
    val shape = RoundedCornerShape(19.dp)
    Column(Modifier.fillMaxWidth().clip(shape).background(color.surface)
        .border(.75.dp, color.outlineVariant, shape).padding(horizontal = 11.dp),
        content = content)
}

@Composable
internal fun RideTextAction(label: String, action: () -> Unit, icon: ImageVector? = null) {
    val accent = if (isSystemInDarkTheme()) Color(0xff58cfff) else Color(0xff116bd4)
    Row(Modifier.clip(RoundedCornerShape(9.dp)).clickable(role = Role.Button, onClick = action)
        .heightIn(min = 44.dp).padding(horizontal = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) Icon(icon, null, Modifier.size(16.dp), tint = accent)
        Text(label, color = accent, fontSize = 14.sp, lineHeight = 18.sp, fontWeight = FontWeight.Medium)
    }
}

@Composable
internal fun RidePanelTitle(label: String, modifier: Modifier = Modifier) {
    Text(label, modifier, color = MaterialTheme.colorScheme.onSurface, fontSize = 16.sp,
        lineHeight = 21.sp, fontWeight = FontWeight.SemiBold)
}

@Composable
internal fun RideSample(
    model: InstrumentModel,
    settings: RideDashboardSettings,
    change: (RideDashboardSettings) -> Unit,
    allowBootPreview: Boolean = true,
) {
    val colors = MaterialTheme.colorScheme
    val context = LocalContext.current
    val renderer = remember(context) { RideDashboardRenderer(context) }
    val light = settings.appearance.isLight(LocalConfiguration.current)
    val duration = settings.bootDurationMs()
    var playingFrom by remember(model, settings, light, allowBootPreview) { mutableStateOf<Long?>(null) }
    var frameMs by remember(model, settings, light, allowBootPreview) { mutableStateOf<Long?>(null) }
    LaunchedEffect(playingFrom, duration, allowBootPreview) {
        val start = playingFrom
        if (start == null || duration <= 0L || !allowBootPreview) {
            frameMs = null
            return@LaunchedEffect
        }
        while (true) {
            val elapsed = android.os.SystemClock.elapsedRealtime() - start
            if (elapsed >= duration) break
            frameMs = elapsed
            kotlinx.coroutines.delay(100)
        }
        playingFrom = null
        frameMs = null
    }
    val still = remember(model, settings, light) { renderer.homeImage(model, settings, light, false) }
    val frame = frameMs?.let { elapsed ->
        remember(model, settings, light, elapsed) { renderer.homeImage(model, settings, light, false, elapsed) }
    }
    val themeTitle = if (settings.theme == RideTheme.M_POWER) "M Power · " + settings.layout.shortLabel else settings.theme.label
    RidePanel {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            RidePanelTitle("仪表预览", Modifier.weight(1f).padding(start = 3.dp))
            RideTextAction(if (light) "夜间" else "日间", {
                change(settings.copy(appearance = if (light) RideAppearance.DARK else RideAppearance.LIGHT))
            }, ImageVector.vectorResource(R.drawable.ic_yada_appearance))
        }
        val preview = Modifier.fillMaxWidth()
            .aspectRatio(model.profile.width().toFloat() / model.profile.height().toFloat())
            .clip(RoundedCornerShape(11.dp)).background(Color(0xff0b1017))
        if (frame != null) {
            Image(frame, themeTitle + "开机动画", preview, contentScale = ContentScale.Fit)
        } else {
            Crossfade(still, preview, animationSpec = tween(160), label = "仪表布局") { picture ->
                Image(picture, themeTitle + "表盘效果预览", Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
            }
        }
        Row(Modifier.fillMaxWidth().heightIn(min = 42.dp).padding(horizontal = 3.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(themeTitle, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text("预览中", Modifier.background(colors.primaryContainer, RoundedCornerShape(6.dp))
                .padding(horizontal = 7.dp, vertical = 3.dp), fontSize = 11.sp, lineHeight = 14.sp,
                color = colors.onPrimaryContainer, fontWeight = FontWeight.Medium)
            Spacer(Modifier.weight(1f))
            if (duration > 0L && allowBootPreview) {
                RideTextAction(if (playingFrom == null) "播放开机动画" else "停止播放", {
                    playingFrom = if (playingFrom == null) android.os.SystemClock.elapsedRealtime() else null
                    if (playingFrom == null) frameMs = null
                })
            }
            Text(model.title.substringBefore('·'), color = colors.onSurfaceVariant, fontSize = 12.sp)
        }
    }
}

@Composable
internal fun RideThemePicker(
    model: InstrumentModel,
    settings: RideDashboardSettings,
    enabled: Boolean,
    onTheme: (RideTheme) -> Unit,
    onCustomize: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val context = LocalContext.current
    val renderer = remember(context) { RideDashboardRenderer(context) }
    val light = settings.appearance.isLight(LocalConfiguration.current)
    val large = LocalDensity.current.fontScale > 1.5f
    val rows = listOf(RideTheme.M_POWER, RideTheme.NAV, RideTheme.F1)
    val layouts = remember(model, settings, light) {
        rows.associateWith { renderer.homeImage(model, settings.copy(theme = it), light, true) }
    }
    RidePanel {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            RidePanelTitle("表盘主题", Modifier.weight(1f).padding(start = 3.dp))
            RideTextAction(settings.theme.label + "设置", onCustomize, ImageVector.vectorResource(R.drawable.ic_yada_tiles))
        }
        Row(Modifier.fillMaxWidth().selectableGroup().padding(bottom = 9.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            rows.forEach { item ->
                val on = item == settings.theme
                val bg by animateColorAsState(
                    if (on) colors.primaryContainer else colors.surfaceVariant.copy(alpha = .62f),
                    tween(155), label = "选中布局")
                Box(Modifier.weight(1f).clip(RoundedCornerShape(11.dp)).background(bg)
                    .selectable(selected = on, enabled = enabled, role = Role.RadioButton) { onTheme(item) }) {
                    Column(Modifier.padding(top = 3.dp, start = 3.dp, end = 3.dp)) {
                        Image(layouts.getValue(item), null, Modifier.fillMaxWidth().aspectRatio(800f / 384f)
                            .clip(RoundedCornerShape(8.dp)).background(Color(0xff0b1017)), contentScale = ContentScale.Fit)
                        Row(Modifier.fillMaxWidth().heightIn(min = if (large) 44.dp else 30.dp).padding(vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally)) {
                            Text(item.label, fontSize = 13.sp, lineHeight = 17.sp,
                                fontWeight = if (on) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (on) colors.onPrimaryContainer else colors.onSurface)
                            if (on) Icon(Icons.Outlined.Check, null, Modifier.size(14.dp), tint = colors.onPrimaryContainer)
                        }
                    }
                    if (on) Box(Modifier.align(Alignment.BottomCenter).size(44.dp, 2.dp)
                        .background(Brush.horizontalGradient(listOf(Color(0xff2371f5), Color(0xff21bcde)))))
                }
            }
        }
    }
}

@Composable
internal fun ProjectionButton(label: String, icon: ImageVector, enabled: Boolean = true, action: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(15.dp))
        .background(Brush.horizontalGradient(if (enabled) listOf(Color(0xff195ed5), Color(0xff1376d6), Color(0xff0088ae))
        else listOf(Color(0xff526a82), Color(0xff4f6981))))
        .clickable(enabled = enabled, role = Role.Button, onClick = action)
        .heightIn(min = 51.dp).padding(horizontal = 12.dp, vertical = 9.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(21.dp), tint = Color.White)
        Text(label, color = Color.White, fontSize = 16.sp, lineHeight = 21.sp,
            textAlign = TextAlign.Center, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
internal fun HomeLinks(selected: Int, home: () -> Unit, settings: () -> Unit, logs: () -> Unit) {
    val links = listOf(
        Triple("连接", ImageVector.vectorResource(R.drawable.ic_yada_dial), home),
        Triple("设置", Icons.Outlined.Settings, settings),
        Triple("日志", Icons.AutoMirrored.Outlined.List, logs),
    )
    val colors = MaterialTheme.colorScheme
    Row(Modifier.fillMaxWidth().background(colors.surface).selectableGroup()) {
        links.forEachIndexed { index, (name, icon, action) ->
            val current = index == selected
            val tint = if (current) colors.primary else colors.onSurfaceVariant
            Column(Modifier.weight(1f).selectable(selected = current, role = Role.Tab, onClick = action)
                .heightIn(min = 54.dp).padding(vertical = 6.dp), horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterVertically)) {
                Icon(icon, null, Modifier.size(21.dp), tint = tint)
                Text(name, fontSize = 12.sp, lineHeight = 16.sp, textAlign = TextAlign.Center,
                    fontWeight = if (current) FontWeight.SemiBold else FontWeight.Medium, color = tint)
            }
        }
    }
}
