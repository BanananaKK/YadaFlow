package com.example.carwithin

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.view.MotionEvent
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.runtime.remember
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.example.carwithin.ui.theme.CarWithinTheme
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Build
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.automirrored.outlined.List
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.Icon
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.IconButton
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.vectorResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.Image
import androidx.compose.foundation.border
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.TextButton
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color as UiColor
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalDensity
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.io.IOException
import java.time.LocalDate

private val appVersionLabel = "YadaFlow v${BuildConfig.VERSION_NAME}"

class MainActivity : ComponentActivity() {
    private var projection by mutableStateOf<ProjectionService?>(null)
    private var bound = false
    private var resumed by mutableStateOf(false)
    private var hasNotificationAccess by mutableStateOf(false)
    private var hasNetworkPermission by mutableStateOf(false)
    private var ridePrecise by mutableStateOf(false)
    private var availableCarLifeHosts by mutableStateOf(emptyList<LocalCarLifeHost>())
    private var preferredCarLifeHost by mutableStateOf<LocalCarLifeHost?>(null)
    private val selectedCarLifeHost get() = LocalCarLifeHost.resolve(preferredCarLifeHost, availableCarLifeHosts)
    private val connectionLogs by lazy { ConnectionLogs(filesDir) }
    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            projection = (binder as ProjectionService.LocalBinder).service
        }

        override fun onServiceDisconnected(name: ComponentName) {
            projection = null
        }
    }
    private val directPermissions = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        if (checkSelfPermission(directPermission()) == PackageManager.PERMISSION_GRANTED) {
            projection?.scanDirect()
        } else projection?.record("请授予附近 Wi-Fi 或定位权限后再扫描 WLAN 直连")
    }

    private fun directPermission() = if (Build.VERSION.SDK_INT >= 33) {
        Manifest.permission.NEARBY_WIFI_DEVICES
    } else Manifest.permission.ACCESS_FINE_LOCATION

    private val rideLocationPermissions = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        projection?.startRideDashboard()
    }
    private val previewLocationPermissions = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        ridePrecise = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        projection?.refreshRideLocation()
    }

    private val bmsPermissions = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        projection?.battery?.start()
    }

    private fun ridePermissions() = arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val savedHost = getSharedPreferences("projection", MODE_PRIVATE).getString("carlife_host", null)
        preferredCarLifeHost = LocalCarLifeHost.entries.firstOrNull { it.name == savedHost }
        bound = bindService(Intent(this, ProjectionService::class.java), connection, Context.BIND_AUTO_CREATE)
        setContent { CarWithinTheme { Interface() } }
    }

    override fun onResume() {
        super.onResume()
        availableCarLifeHosts = LocalCarLifeHost.installed(this)
        hasNotificationAccess = RideNowPlaying.hasAccess(this)
        ridePrecise = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        hasNetworkPermission = checkSelfPermission(directPermission()) == PackageManager.PERMISSION_GRANTED
        resumed = true
        projection?.onAppResumed()
    }

    override fun onPause() {
        resumed = false
        super.onPause()
    }

    private enum class Page {
        HOME, SETTINGS, OUTPUT, RIDE, ABOUT, TIP, HISTORY, DIAGNOSTICS, FULLSCREEN, GUIDE, NAVIGATION,
        // Redirect legacy destinations if Android restores navigation from an older build.
        COFFEE, THANKS, SUPPORT_INFO
    }

    @Composable
    private fun Interface() {
        var page by rememberSaveable { mutableStateOf(Page.HOME) }
        var outputParent by rememberSaveable { mutableStateOf(Page.HOME) }
        var diagnosticsParent by rememberSaveable { mutableStateOf(Page.HOME) }
        LaunchedEffect(page) {
            if (page == Page.COFFEE || page == Page.THANKS || page == Page.SUPPORT_INFO) page = Page.ABOUT
        }
        fun showOutput(parent: Page) {
            outputParent = parent
            page = Page.OUTPUT
        }
        fun depth(destination: Page) = when (destination) {
            Page.HOME -> 0
            Page.OUTPUT -> if (outputParent == Page.SETTINGS) 2 else 1
            Page.SETTINGS, Page.FULLSCREEN, Page.RIDE -> 1
            Page.ABOUT, Page.DIAGNOSTICS, Page.COFFEE, Page.THANKS, Page.SUPPORT_INFO, Page.GUIDE, Page.NAVIGATION -> 2
            Page.TIP, Page.HISTORY -> 3
        }
        var automatic by remember {
            mutableStateOf(getSharedPreferences("android_updates", MODE_PRIVATE).getBoolean("enabled", true))
        }
        var selectedMode by remember {
            val saved = getSharedPreferences("projection", MODE_PRIVATE).getString("selected_cast_mode", null)
            mutableStateOf(CastMode.entries.firstOrNull { it.name == saved } ?: CastMode.CARLIFE)
        }
        fun selectCastMode(mode: CastMode) {
            selectedMode = mode
            getSharedPreferences("projection", MODE_PRIVATE).edit()
                .putString("selected_cast_mode", mode.name).apply()
        }

        var showConnectionSheet by remember { mutableStateOf(false) }
        var showAmapKeySheet by remember { mutableStateOf(false) }
        var showMusicPermissionSheet by remember { mutableStateOf(false) }
        var editingAreaFromSettings by remember { mutableStateOf(false) }
        var stage4HintDismissed by remember { mutableStateOf(false) }
        var checking by remember { mutableStateOf(false) }
        var result by remember { mutableStateOf<UpdateResult?>(null) }
        val service = projection
        val state = service?.state?.collectAsState()?.value ?: ProjectionState()
        val amapState = service?.rideNavigation?.state?.collectAsState()?.value
        val stage = resolveHomeStage(state)
        val yadeaPackage = remember { findYadeaAppPackage() }
        val openYadeaInfo: (() -> Unit)? = remember(yadeaPackage) {
            yadeaPackage?.let { pkg -> { openAppDetails(pkg) } }
        }
        LaunchedEffect(state.outputRunning) {
            if (state.outputRunning) stage4HintDismissed = false
        }
        val haptics = LocalHapticFeedback.current
        fun triggerScanDirect(svc: ProjectionService) {
            val permission = directPermission()
            if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
                svc.scanDirect()
            } else {
                val permissions = if (Build.VERSION.SDK_INT >= 33) arrayOf(permission)
                else arrayOf(permission, Manifest.permission.ACCESS_COARSE_LOCATION)
                directPermissions.launch(permissions)
            }
        }
        val observingRide = page == Page.RIDE || page == Page.NAVIGATION
        DisposableEffect(service, observingRide) {
            if (observingRide) service?.openRidePreview()
            onDispose { if (observingRide) service?.closeRidePreview() }
        }
        val pageState = rememberSaveableStateHolder()
        val idle = service != null && !state.carLifeRunning && !state.outputRunning && !state.connecting
        fun check(manual: Boolean) {
            if (checking) return
            checking = true
            lifecycleScope.launch {
                try {
                    val update = AndroidUpdates.inspect()
                    AndroidUpdates.markChecked(this@MainActivity, true)
                    val current = projection?.state?.value
                    val stillIdle = current != null && !current.carLifeRunning && !current.outputRunning && !current.connecting
                    if (manual || (resumed && stillIdle && automatic && update != null &&
                            update.build > BuildConfig.VERSION_CODE && update.minSdk <= Build.VERSION.SDK_INT)) {
                        val title = when {
                            update == null -> "尚无 Android 发布"
                            update.build <= BuildConfig.VERSION_CODE -> "已是最新版本"
                            update.minSdk > Build.VERSION.SDK_INT -> "发现更新 · 系统版本不兼容"
                            else -> "发现 Android 更新"
                        }
                        result = UpdateResult(title, update?.notes.orEmpty().ifBlank {
                            if (update == null) "公开发布后，可在这里查看版本与下载入口。" else update.release.name
                        }, update)
                    }
                } catch (cancelled: kotlinx.coroutines.CancellationException) {
                    throw cancelled
                } catch (failure: Exception) {
                    AndroidUpdates.markChecked(this@MainActivity, false)
                    if (manual) result = UpdateResult("检查更新失败", failure.message ?: "请稍后重试")
                } finally {
                    checking = false
                }
            }
        }
        LaunchedEffect(resumed, idle, automatic, checking, page) {
            if (resumed && idle && automatic && !checking && page == Page.HOME && AndroidUpdates.isDue(this@MainActivity)) {
                delay(2_000)
                check(false)
            }
        }
        fun back() {
            page = when (page) {
                Page.ABOUT, Page.COFFEE, Page.THANKS, Page.SUPPORT_INFO -> Page.SETTINGS
                Page.DIAGNOSTICS -> diagnosticsParent
                Page.HISTORY, Page.TIP -> Page.ABOUT
                Page.GUIDE -> Page.SETTINGS
                Page.NAVIGATION -> Page.RIDE
                Page.OUTPUT -> outputParent
                else -> Page.HOME
            }
        }
        BackHandler(page != Page.HOME) { back() }
        if (page == Page.FULLSCREEN && service != null) {
            Box(Modifier.fillMaxSize().background(UiColor(0xFF030819))) {
                AndroidView(
                    modifier = Modifier.align(Alignment.Center).fillMaxWidth()
                        .aspectRatio(state.width.toFloat() / state.height),
                    factory = { PreviewView(it, service) },
                )
                TextButton(onClick = { back() }, modifier = Modifier.align(Alignment.TopStart).statusBarsPadding()) {
                    Text("‹ 完成", color = UiColor.White)
                }
            }
        } else {
            Scaffold(
                containerColor = MaterialTheme.colorScheme.background,
                topBar = {
                    Box(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.background)
                        .statusBarsPadding().heightIn(min = 44.dp).padding(horizontal = 16.dp)) {
                        val title = when (page) {
                            Page.HOME -> "YadaFlow"
                            Page.SETTINGS -> "设置"
                            Page.OUTPUT -> "连接与投屏"
                            Page.RIDE -> "骑行仪表盘"
                            Page.GUIDE -> "使用说明"
                            Page.NAVIGATION -> "高德骑行导航"
                            Page.ABOUT, Page.COFFEE, Page.THANKS, Page.SUPPORT_INFO -> "关于"
                            Page.TIP -> "请喝咖啡"
                            Page.HISTORY -> "版本记录"
                            Page.DIAGNOSTICS -> "日志"
                            Page.FULLSCREEN -> "CarLife"
                        }
                        if (page == Page.HOME) {
                            Row(
                                modifier = Modifier.align(Alignment.CenterStart).fillMaxWidth().heightIn(min = 50.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Image(
                                    painter = painterResource(R.drawable.yadea_dash_icon),
                                    contentDescription = null,
                                    modifier = Modifier.size(32.dp).clip(RoundedCornerShape(9.dp)),
                                )
                                Text("YadaFlow", Modifier.weight(1f), fontSize = 22.sp, lineHeight = 27.sp, fontWeight = FontWeight.Bold)
                                StatusBadge(
                                    label = if (state.destination == OutputDestination.BROWSER && stage == HomeStage.CONNECTED) "浏览器就绪" else stage.badge,
                                    dotColor = when (stage) {
                                        HomeStage.CASTING -> MaterialTheme.colorScheme.primary
                                        HomeStage.CONNECTED -> Green
                                        HomeStage.READY_TO_HANDSHAKE -> Orange
                                        HomeStage.DISCONNECTED -> Gray
                                    },
                                )
                            }
                        } else {
                            Text(title, modifier = Modifier.align(Alignment.Center).padding(horizontal = 56.dp),
                                fontSize = 18.sp,
                                textAlign = TextAlign.Center, fontWeight = FontWeight.Bold)
                        }
                        if (page != Page.HOME) {
                            NavigationButton(Icons.AutoMirrored.Outlined.ArrowBack, "返回",
                                Modifier.align(Alignment.CenterStart), onClick = ::back)
                        }
                        when (page) {
                            Page.RIDE -> Text(state.rideSettings.theme.label, Modifier.align(Alignment.CenterEnd)
                                .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.13f), RoundedCornerShape(999.dp))
                                .padding(horizontal = 10.dp, vertical = 4.dp),
                                color = MaterialTheme.colorScheme.primary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                            else -> Unit
                        }
                    }
                },
                bottomBar = {
                    if (page == Page.HOME && service != null) {
                        HomeBottomActionBar(
                            state = state,
                            stage = stage,
                            selectedMode = selectedMode,
                            onHome = { page = Page.HOME },
                            onSettings = { page = Page.SETTINGS },
                            onLogs = { diagnosticsParent = Page.HOME; page = Page.DIAGNOSTICS },
                            onScan = { triggerScanDirect(service) },
                            onLockedTap = {
                                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                Toast.makeText(
                                    this@MainActivity,
                                    if (state.destination == OutputDestination.BROWSER) "请先连接同一 Wi-Fi 后再启动浏览器投屏"
                                    else "请先完成上方第 1 步「仪表连接」",
                                    Toast.LENGTH_SHORT,
                                ).show()
                            },
                            onStartCast = {
                                when (selectedMode) {
                                    CastMode.CARLIFE -> startLocalCarLife(service, withOutput = true)
                                    CastMode.RIDE -> startRideProjection(service)
                                }
                            },
                            onStopCast = {
                                service.pauseOutput()
                                if (state.carLifeRunning) service.stopCarLife()
                            },
                        )
                    } else if (page == Page.HOME || page == Page.SETTINGS || page == Page.DIAGNOSTICS) {
                        Column(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surface).navigationBarsPadding()) {
                            HorizontalDivider(thickness = 0.5.dp, color = MaterialTheme.colorScheme.outlineVariant)
                            HomeLinks(
                                selected = when (page) {
                                    Page.SETTINGS -> 1
                                    Page.DIAGNOSTICS -> 2
                                    else -> 0
                                },
                                home = { page = Page.HOME },
                                settings = { page = Page.SETTINGS },
                                logs = { diagnosticsParent = Page.HOME; page = Page.DIAGNOSTICS },
                            )
                        }
                    }
                },
            ) { padding ->
                AnimatedContent(
                    targetState = page,
                    modifier = Modifier.fillMaxSize().padding(padding).clipToBounds(),
                    transitionSpec = {
                        val direction = if (depth(targetState) >= depth(initialState)) 1 else -1
                        (slideInHorizontally(tween(250, easing = FastOutSlowInEasing)) { direction * it / 5 } +
                            fadeIn(tween(200))) togetherWith
                            (slideOutHorizontally(tween(220, easing = FastOutSlowInEasing)) { -direction * it / 7 } +
                                fadeOut(tween(140)))
                    },
                    label = "YadaFlow page transition",
                ) { visiblePage ->
                    pageState.SaveableStateProvider(visiblePage.name) {
                        Column(
                            Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                                .padding(start = 16.dp, end = 16.dp, top = if (visiblePage == Page.HOME) 4.dp else 10.dp, bottom = 24.dp),
                            verticalArrangement = Arrangement.spacedBy(if (visiblePage == Page.HOME) 10.dp else 14.dp),
                        ) {
                            when (visiblePage) {
                                Page.HOME -> {
                                    if (service == null) Text("正在启动投屏服务…")
                                    else Home(
                                        service = service,
                                        state = state,
                                        stage = stage,
                                        selectedMode = selectedMode,
                                        onSelectMode = ::selectCastMode,
                                        showStage4Hint = state.destination == OutputDestination.INSTRUMENT &&
                                            state.outputRunning && !stage4HintDismissed,
                                        onDismissStage4Hint = { stage4HintDismissed = true },
                                        amapHasKey = amapState?.hasKey == true,
                                        hasNotificationAccess = hasNotificationAccess,
                                        onOpenConnectionSheet = { showConnectionSheet = true },
                                        onOpenMusicSheet = { showMusicPermissionSheet = true },
                                        onOpenAmapKeySheet = { showAmapKeySheet = true },
                                        fullScreen = { page = Page.FULLSCREEN },
                                        showRide = { page = Page.RIDE },
                                        showLiveSurface = visiblePage == page,
                                        openYadeaInfo = openYadeaInfo,
                                    )
                                }
                                Page.RIDE -> if (service != null) RidePreview(
                                    service = service,
                                    state = state,
                                    hasNotificationAccess = hasNotificationAccess,
                                    onOpenConnectionSheet = { showConnectionSheet = true },
                                    onOpenMusicSheet = { showMusicPermissionSheet = true },
                                    showNavigation = { page = Page.NAVIGATION },
                                    openYadeaInfo = openYadeaInfo,
                                )
                                Page.GUIDE -> UsageGuide()
                                Page.NAVIGATION -> if (service != null) RideNavigationPanel(
                                    navigation = service.rideNavigation,
                                    onOpenKeySheet = { showAmapKeySheet = true },
                                )
                                Page.OUTPUT -> if (service != null) Output(
                                    service = service,
                                    state = state,
                                    openYadeaInfo = openYadeaInfo,
                                )
                                Page.SETTINGS -> {
                                    Group("仪表与连接") {
                                        Setting(Icons.Outlined.Refresh, Green, "回到前台自动握手",
                                            "检测到已连雅迪 Wi-Fi 时自动连接",
                                            trailing = {
                                                Switch(state.autoHandshakeOnResume, onCheckedChange = {
                                                    service?.setAutoHandshakeOnResume(it)
                                                })
                                            })
                                        Rule()
                                        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                            Text("仪表型号与尺寸", fontSize = 14.sp, fontWeight = FontWeight.Medium)
                                            YadaSegments(
                                                InstrumentModel.entries,
                                                state.model,
                                                { it.title.substringBefore('·') },
                                                enabled = !state.outputRunning && !state.carLifeRunning,
                                                onSelect = { service?.selectModel(it) },
                                            )
                                            val profile = state.model.profile
                                            Text(
                                                "实时投屏 ${profile.width()}×${profile.height()} · ${profile.fps()} FPS · 自动等比防拉伸",
                                                fontSize = 12.sp,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        }
                                        Rule()
                                        Setting(Icons.Outlined.Search, Blue, "其他连接方式与网络诊断") {
                                            showConnectionSheet = true
                                        }
                                        Rule()
                                        Setting(ImageVector.vectorResource(R.drawable.ic_test_grid), Orange, "动态校准测试图",
                                            "${state.model.profile.width()}×${state.model.profile.height()}",
                                            enabled = state.connected && !state.outputRunning) {
                                            service?.startOutput(true)
                                        }
                                        Rule()
                                        Setting(Icons.Outlined.Build, Gray, "显示区域裁剪",
                                            enabled = !state.outputRunning || state.testPattern) {
                                            editingAreaFromSettings = true
                                        }
                                    }
                                    Group("输出目标") {
                                        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                            YadaSegments(
                                                OutputDestination.entries,
                                                state.destination,
                                                OutputDestination::title,
                                                enabled = !state.outputSelectionLocked,
                                                onSelect = { service?.selectDestination(it) },
                                            )
                                            Text(
                                                if (state.outputSelectionLocked) "投屏进行中，请先停止投屏后再切换输出目标。"
                                                else "默认输出到雅迪仪表；也可切至「浏览器（HTTP）」在电脑或平板查看。",
                                                fontSize = 12.sp,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        }
                                    }
                                    Group("表盘、导航与 BMS") {
                                        Setting(ImageVector.vectorResource(R.drawable.ic_yada_scooter), Indigo, "表盘外观、小组件与 BMS 监控") {
                                            page = Page.RIDE
                                        }
                                        Rule()
                                        Setting(ImageVector.vectorResource(R.drawable.ic_yada_navigate), Blue, "高德骑行导航 Web 服务 Key",
                                            if (amapState?.hasKey == true) "已配置" else "未配置") {
                                            showAmapKeySheet = true
                                        }
                                        Rule()
                                        Setting(ImageVector.vectorResource(R.drawable.ic_yada_music), Orange, "表盘音乐权限自检",
                                            if (state.rideSettings.showMusic && hasNotificationAccess) "已就绪" else "去检查") {
                                            showMusicPermissionSheet = true
                                        }
                                    }
                                    CarLifeHostSettings(enabled = !state.carLifeRunning)
                                    Group("CarLife 画面") {
                                        var expanded by remember { mutableStateOf(false) }
                                        Box {
                                            Setting(ImageVector.vectorResource(R.drawable.ic_frame_speed), Green, "CarLife 帧率", "${state.fps} FPS",
                                                enabled = idle, selector = true) { expanded = true }
                                            DropdownMenu(expanded, { expanded = false }) {
                                                listOf(20, 25, 30).forEach { fps ->
                                                    DropdownMenuItem(text = { Text("$fps FPS") }, onClick = {
                                                        service?.selectFps(fps)
                                                        expanded = false
                                                    })
                                                }
                                            }
                                        }
                                        Rule()
                                        Setting(Icons.AutoMirrored.Outlined.List, Blue, "使用说明") { page = Page.GUIDE }
                                    }
                                    Group("诊断与更新") {
                                        Setting(Icons.Outlined.Build, Indigo, "连接诊断与日志") { diagnosticsParent = Page.SETTINGS; page = Page.DIAGNOSTICS }
                                        Rule()
                                        Setting(Icons.Outlined.Refresh, Blue, "自动检查更新", trailing = {
                                            Switch(automatic, onCheckedChange = {
                                                automatic = it
                                                getSharedPreferences("android_updates", MODE_PRIVATE).edit()
                                                    .putBoolean("enabled", it).apply()
                                            })
                                        })
                                    }
                                    Group("关于") {
                                        Setting(Icons.Outlined.Info, Gray, "关于 YadaFlow", appVersionLabel) { page = Page.ABOUT }
                                    }
                                }
                                Page.ABOUT -> {
                                    Group {
                                        Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 28.dp),
                                            horizontalAlignment = Alignment.CenterHorizontally,
                                            verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                             Image(painterResource(R.drawable.yadea_dash_icon), null,
                                                Modifier.size(76.dp).clip(RoundedCornerShape(16.dp)))
                                            Text(appVersionLabel, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Medium)
                                            Text("在 Android 手机上运行本机 CarLife，并把画面投送到兼容仪表。",
                                                modifier = Modifier.padding(top = 4.dp), textAlign = TextAlign.Center,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                style = MaterialTheme.typography.bodyMedium)
                                        }
                                    }
                                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Group {
                                            Setting(Icons.Outlined.Share, Indigo, "GitHub 项目", external = true) { open(AndroidUpdates.REPO) }
                                            Rule()
                                            Setting(Icons.Outlined.Refresh, Blue, "检查更新", if (checking) "正在检查" else null,
                                                enabled = !checking, chevron = false) { check(true) }
                                            Rule()
                                            Setting(Icons.Outlined.DateRange, Purple, "版本记录", chevron = false) { page = Page.HISTORY }
                                            Rule()
                                            Setting(ImageVector.vectorResource(R.drawable.ic_yada_music), Purple, "作者主页", external = true) {
                                                open("https://v.douyin.com/Xr4PpN5nPeo/")
                                            }
                                            Rule()
                                            Setting(ImageVector.vectorResource(R.drawable.ic_yada_heart), Orange, "请喝咖啡") { page = Page.TIP }
                                        }
                                        TextButton(onClick = {
                                            val text = listOf("CarWithin-NOTICE.txt", "CarNine-NOTICE.txt", "ANTBMS-LICENSE.txt", "DL-BMS-LICENSE.txt", "BouncyCastle-LICENSE.txt").joinToString("\n\n") { file ->
                                                assets.open("licenses/$file").bufferedReader().use { it.readText() }
                                            }
                                            result = UpdateResult("第三方许可", text)
                                        }) { Text("第三方许可") }
                                    }
                                }
                                Page.TIP -> YadeaTipPage()
                                Page.HISTORY -> History { release ->
                                    result = UpdateResult(release.name, release.notes.ifBlank { release.tag }, url = release.url)
                                }
                                Page.DIAGNOSTICS -> {
                                    Group("CarLife") {
                                        Setting(Icons.AutoMirrored.Outlined.ArrowForward, Blue, "仅连接 CarLife", enabled = !state.carLifeRunning && service != null) {
                                            service?.let {
                                                startLocalCarLife(it)
                                            }
                                        }
                                    }
                                    ConnectionLogPanel(state.logs)
                                }
                                Page.COFFEE, Page.THANKS, Page.SUPPORT_INFO -> Unit
                                Page.FULLSCREEN -> Unit
                            }
                        }
                    }
                }
            }
        }

        if (showConnectionSheet && service != null) {
            ConnectionMethodSheet(
                state = state,
                hasNetworkPermission = hasNetworkPermission,
                onDismiss = { showConnectionSheet = false },
                onOpenWifiSettings = {
                    startActivity(Intent(android.provider.Settings.ACTION_WIFI_SETTINGS))
                },
                onUseJoinedWifi = service::useYadeaWifi,
                onDisconnect = service::disconnect,
                onScanDirect = { triggerScanDirect(service) },
                onConnectPeer = service::connectDirect,
                onSaveInstrumentIp = service::setInstrumentIp,
            )
        }
        if (showAmapKeySheet && service != null) {
            AmapKeySheet(
                hasKey = amapState?.hasKey == true,
                onDismiss = { showAmapKeySheet = false },
                onCopyConsoleUrl = {
                    getSystemService(ClipboardManager::class.java)
                        ?.setPrimaryClip(ClipData.newPlainText("高德开放平台", "https://console.amap.com"))
                    Toast.makeText(this@MainActivity, "已复制 https://console.amap.com", Toast.LENGTH_SHORT).show()
                },
                onSaveKey = { key ->
                    service.rideNavigation.setKey(key)
                    Toast.makeText(this@MainActivity, "高德 Web 服务 Key 已保存", Toast.LENGTH_SHORT).show()
                },
                onDeleteKey = {
                    service.rideNavigation.setKey("")
                    Toast.makeText(this@MainActivity, "已删除高德 Key", Toast.LENGTH_SHORT).show()
                },
            )
        }
        if (showMusicPermissionSheet && service != null) {
            MusicPermissionSheet(
                showMusicEnabled = state.rideSettings.showMusic,
                hasNotificationAccess = hasNotificationAccess,
                onToggleShowMusic = { enabled ->
                    service.changeRideSettings(state.rideSettings.copy(showMusic = enabled))
                },
                onOpenNotificationSettings = {
                    open("", android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                },
                onOpenAppDetails = {
                    openAppDetails(packageName)
                },
                onDismiss = { showMusicPermissionSheet = false },
            )
        }
        if (editingAreaFromSettings && service != null) {
            val model = state.model
            DisposableEffect(service, model) {
                onDispose { service.previewDisplayArea(model, service.displayArea(model)) }
            }
            OutputDisplayAreaDialog(
                model,
                service.displayArea(model),
                dismiss = { editingAreaFromSettings = false },
                preview = { service.previewDisplayArea(model, it) },
            ) {
                service.saveDisplayArea(model, it)
                editingAreaFromSettings = false
            }
        }
        result?.let { detail ->
            AlertDialog(
                onDismissRequest = { result = null },
                title = { Text(detail.title) },
                text = {
                    Column(Modifier.heightIn(max = 340.dp).verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        detail.update?.let { Text("YadaFlow v${it.version}", fontWeight = FontWeight.Bold) }
                        Text(detail.message)
                    }
                },
                confirmButton = {
                    val update = detail.update
                    when {
                        update != null && update.build > BuildConfig.VERSION_CODE && update.minSdk <= Build.VERSION.SDK_INT ->
                            TextButton(onClick = { result = null; open(update.download) }) { Text("下载 APK") }
                        update != null -> TextButton(onClick = { result = null; open(update.release.url) }) { Text("发布详情") }
                        detail.url != null -> TextButton(onClick = { result = null; open(detail.url) }) { Text("打开链接") }
                        else -> TextButton(onClick = { result = null }) { Text("完成") }
                    }
                },
                dismissButton = if (detail.update != null || detail.url != null) {
                    { TextButton(onClick = { result = null }) { Text("关闭") } }
                } else null,
            )
        }
    }

    private data class UpdateResult(
        val title: String,
        val message: String,
        val update: AndroidUpdates.Update? = null,
        val url: String? = null,
    )

    @Composable
    private fun History(show: (AndroidUpdates.Release) -> Unit) {
        var items by remember { mutableStateOf<List<AndroidUpdates.Release>?>(null) }
        var failed by remember { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            try {
                items = AndroidUpdates.history()
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                failed = true
            }
        }
        Group {
            when {
                failed -> Text("加载失败，请稍后重试", Modifier.padding(16.dp))
                items == null -> Text("正在读取 Android 发布…", Modifier.padding(16.dp))
                items.orEmpty().isEmpty() -> Text("暂无 Android 发布记录", Modifier.padding(16.dp))
                else -> items.orEmpty().forEachIndexed { index, release ->
                    if (index > 0) Rule()
                    Setting(Icons.Outlined.DateRange, Blue, release.name) { show(release) }
                }
            }
            Rule()
            Setting(Icons.Outlined.Share, Indigo, "在 GitHub 查看", external = true) { open(AndroidUpdates.REPO + "/releases") }
        }
    }

    @Composable
    private fun HomeBottomActionBar(
        state: ProjectionState,
        stage: HomeStage,
        selectedMode: CastMode,
        onHome: () -> Unit,
        onSettings: () -> Unit,
        onLogs: () -> Unit,
        onScan: () -> Unit,
        onLockedTap: () -> Unit,
        onStartCast: () -> Unit,
        onStopCast: () -> Unit,
    ) {
        val colors = MaterialTheme.colorScheme
        val isCasting = stage == HomeStage.CASTING
        val readyToCast = stage == HomeStage.CONNECTED
        Column(
            Modifier.fillMaxWidth()
                .background(colors.surface)
                .navigationBarsPadding(),
        ) {
            HorizontalDivider(thickness = 0.5.dp, color = colors.outlineVariant)
            Box(Modifier.fillMaxWidth().background(colors.background).padding(horizontal = 16.dp, vertical = 9.dp)) {
                when {
                    isCasting -> YadaAction(
                        label = "停止投屏",
                        onClick = onStopCast,
                        icon = ImageVector.vectorResource(R.drawable.ic_stop_screen),
                        destructive = true,
                    )
                    readyToCast -> ProjectionButton(
                        if (selectedMode == CastMode.CARLIFE) "开始本机 CarLife 投屏" else "启动 "+state.rideSettings.theme.label+" 表盘",
                        Icons.Outlined.PlayArrow, action = onStartCast,
                    )
                    state.destination == OutputDestination.INSTRUMENT -> ProjectionButton(
                        if (state.connecting) "正在连接仪表…" else "扫描 WLAN 直连",
                        Icons.Outlined.Search, enabled = !state.connecting, action = onScan,
                    )
                    else -> {
                        val lockedShape = RoundedCornerShape(14.dp)
                        Row(
                            Modifier.fillMaxWidth()
                                .clip(lockedShape)
                                .background(colors.surfaceVariant)
                                .border(1.dp, colors.outlineVariant, lockedShape)
                                .clickable(onClick = onLockedTap)
                                .heightIn(min = 50.dp)
                                .padding(horizontal = 16.dp, vertical = 10.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(Icons.Outlined.Warning, null, Modifier.size(16.dp), tint = colors.onSurfaceVariant)
                            Text(
                                if (state.destination == OutputDestination.BROWSER) "请先连接同一 Wi-Fi"
                                else "请先完成上方仪表连接",
                                color = colors.onSurfaceVariant,
                                fontSize = 15.sp,
                                fontWeight = FontWeight.SemiBold,
                            )
                        }
                    }
                }
            }
            HorizontalDivider(thickness = 0.5.dp, color = colors.outlineVariant)
            HomeLinks(selected = 0, home = onHome, settings = onSettings, logs = onLogs)
        }
    }

    @Composable
    private fun Home(
        service: ProjectionService,
        state: ProjectionState,
        stage: HomeStage,
        selectedMode: CastMode,
        onSelectMode: (CastMode) -> Unit,
        showStage4Hint: Boolean,
        onDismissStage4Hint: () -> Unit,
        amapHasKey: Boolean,
        hasNotificationAccess: Boolean,
        onOpenConnectionSheet: () -> Unit,
        onOpenMusicSheet: () -> Unit,
        onOpenAmapKeySheet: () -> Unit,
        fullScreen: () -> Unit,
        showRide: () -> Unit,
        showLiveSurface: Boolean,
        openYadeaInfo: (() -> Unit)?,
    ) {
        val colors = MaterialTheme.colorScheme
        val browser = state.destination == OutputDestination.BROWSER
        if (showStage4Hint) {
            Stage4ExitHintBanner(
                onOpenYadeaInfo = openYadeaInfo,
                onDismiss = onDismissStage4Hint,
            )
        }

        if (state.conflictMessage != null) {
            ConflictAlertBanner(
                onOpenYadeaInfo = openYadeaInfo,
                onDismiss = service::dismissConflict,
            )
        }

        // Live CarLife Preview & Host Launch Button (only when CarLife is running)
        if (state.carLifeRunning && selectedMode == CastMode.CARLIFE) {
            HomeCard {
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text("CarLife 实时画面", fontSize = 14.5.sp, fontWeight = FontWeight.Bold)
                    YadaAction("全屏", fullScreen, modifier = Modifier, compact = true)
                }
                if (!state.carLifePictureReady) {
                    val hostTitle = service.currentCarLifeHost?.title ?: selectedCarLifeHost?.title ?: "手机车联"
                    YadaAction("打开 $hostTitle", {
                        service.currentCarLifeHost?.launch(this@MainActivity, service::carLifeLaunchStatus)
                            ?: Toast.makeText(this@MainActivity, missingCarLifeHost, Toast.LENGTH_LONG).show()
                    })
                }
                if (showLiveSurface) {
                    Box(
                        Modifier.fillMaxWidth().aspectRatio(state.width.toFloat() / state.height)
                            .clip(RoundedCornerShape(14.dp)).background(UiColor(0xFF080F24)),
                    ) {
                        AndroidView(modifier = Modifier.fillMaxSize(), factory = { PreviewView(it, service) })
                    }
                }
            }
        } else {
            RideSample(
                state.model, state.rideSettings, service::changeRideSettings,
                allowBootPreview = stage != HomeStage.CASTING,
            )

        }

        // Keep destination and handshake controls distinct from selecting a picture.
        var vehicleMenuOpen by remember { mutableStateOf(false) }
        RidePanel {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text("车型", Modifier.padding(start = 3.dp, end = 10.dp), fontSize = 14.sp, color = colors.onSurfaceVariant)
                if (browser) {
                    Text("浏览器", Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                } else {
                    Box(Modifier.weight(1f)) {
                        TextButton(
                            onClick = { vehicleMenuOpen = true },
                            enabled = !state.outputSelectionLocked,
                            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 5.dp),
                        ) {
                            Text("雅迪通用 ▾", fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                        }
                        DropdownMenu(vehicleMenuOpen && !state.outputSelectionLocked, { vehicleMenuOpen = false }) {
                            InstrumentModel.entries.forEach { choice ->
                                DropdownMenuItem(
                                    text = { Text("雅迪通用 · " + choice.title.replace("·", " · ")) },
                                    onClick = {
                                        vehicleMenuOpen = false
                                        service.selectModel(choice)
                                    },
                                )
                            }
                        }
                    }
                }
                if (!browser) RideTextAction("连接方式", onOpenConnectionSheet, ImageVector.vectorResource(R.drawable.ic_yada_wifi))
                else Text("HTTP", color = colors.onSurfaceVariant, fontSize = 13.sp)
            }
            if (!browser) {
                YadaSegments(InstrumentModel.entries, state.model, { it.title.substringBefore('·') },
                    enabled = !state.outputSelectionLocked, onSelect = service::selectModel)
            }
            if (!browser && !state.connected) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(when {
                        state.connecting -> state.connection
                        stage == HomeStage.READY_TO_HANDSHAKE -> "已检测到仪表 Wi-Fi"
                        else -> "已加入仪表热点？"
                    }, Modifier.weight(1f).padding(start = 3.dp), fontSize = 13.sp, lineHeight = 18.sp, color = colors.onSurfaceVariant)
                    RideTextAction("使用当前 Wi-Fi", service::useYadeaWifi)
                }
                if (state.directPeers.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text("发现附近仪表（点选连接）：", fontSize = 12.sp, color = colors.onSurfaceVariant)
                        state.directPeers.forEach { peer ->
                            Row(
                                Modifier.fillMaxWidth()
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(colors.surfaceVariant)
                                    .clickable { service.connectDirect(peer) }
                                    .padding(horizontal = 12.dp, vertical = 10.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(peer.name(), fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                                Text(peer.mac().takeLast(5), fontSize = 12.sp, fontFamily = FontFamily.Monospace, color = colors.onSurfaceVariant)
                            }
                        }
                    }
                }
                if (state.directPeers.isNotEmpty()) Box(Modifier.size(10.dp))
            } else if (!browser) {
                Box(Modifier.size(10.dp))
            }
        }
        if (browser) {
            HomeCard {
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(ImageVector.vectorResource(R.drawable.ic_yada_globe), null, Modifier.size(18.dp), tint = Green)
                        Text("浏览器 (HTTP) 输出", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                    }
                    if (!state.outputSelectionLocked) {
                        YadaAction("切回雅迪仪表", { service.selectDestination(OutputDestination.INSTRUMENT) },
                            modifier = Modifier, compact = true)
                    }
                }
                BrowserAddressInline(state)
            }
        } else if (state.connected) {
            // Stage 3 / 4: Collapsed single-line green status bar
            val barShape = RoundedCornerShape(18.dp)
            Row(
                Modifier.fillMaxWidth()
                    .clip(barShape)
                    .background(colors.surface)
                    .border(0.5.dp, Green.copy(alpha = 0.45f), barShape)
                    .padding(horizontal = 14.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Box(Modifier.size(8.dp).background(Green, CircleShape))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                    Text(
                        "${state.model.title.substringBefore('·')} · ${if (state.usingDirect) "WLAN 直连" else "已连仪表 Wi-Fi"}",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.onSurface,
                    )
                    Text(
                        if (state.outputRunning) state.output else state.connection,
                        fontSize = 11.5.sp,
                        color = colors.onSurfaceVariant,
                    )
                }
                YadaAction("切换", onOpenConnectionSheet, modifier = Modifier, compact = true)
                TextButton(onClick = service::disconnect) {
                    Text("断开", color = Red, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }

        RideThemePicker(
            state.model,
            state.rideSettings,
            enabled = stage != HomeStage.CASTING,
            onTheme = { choice ->
                if (state.rideSettings.theme != choice) service.changeRideSettings(state.rideSettings.copy(theme = choice))
                onSelectMode(CastMode.RIDE)
            },
            onCustomize = showRide,
        )

        RidePanel {
            Row(Modifier.fillMaxWidth().heightIn(min = 41.dp), verticalAlignment = Alignment.CenterVertically) {
                RidePanelTitle("投屏画面", Modifier.weight(1f).padding(start = 3.dp))
                Text("二选一", color = colors.onSurfaceVariant, fontSize = 12.sp, modifier = Modifier.padding(end = 3.dp))
            }
            YadaSegments(CastMode.entries, selectedMode, { if (it == CastMode.RIDE) state.rideSettings.theme.label + " 表盘" else it.title }, enabled = true, onSelect = onSelectMode)
            Box(Modifier.size(6.dp))
            if (selectedMode == CastMode.RIDE) {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    QuickChip("音乐权限", if (state.rideSettings.showMusic && hasNotificationAccess) Green
                        else if (state.rideSettings.showMusic) Red else Orange, onOpenMusicSheet)
                    QuickChip(if (amapHasKey) "高德 Key · 已配置" else "高德 Key", if (amapHasKey) Green else Orange, onOpenAmapKeySheet)
                    QuickChip("表盘与 BMS ›", null, showRide)
                }
            } else {
                var hostExpanded by remember { mutableStateOf(false) }
                val host = selectedCarLifeHost
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box {
                        QuickChip(
                            label = host?.title ?: "未检测到车联组件",
                            dotColor = if (host != null) Green else Red,
                            onClick = { if (!state.carLifeRunning) hostExpanded = true },
                        )
                        DropdownMenu(hostExpanded, { hostExpanded = false }) {
                            (listOf(null) + availableCarLifeHosts).forEach { choice ->
                                DropdownMenuItem(
                                    text = { Text(choice?.title ?: "自动识别") },
                                    onClick = {
                                        preferredCarLifeHost = choice
                                        getSharedPreferences("projection", MODE_PRIVATE).edit()
                                            .putString("carlife_host", choice?.name).apply()
                                        hostExpanded = false
                                    },
                                )
                            }
                        }
                    }
                    Text(
                        if (state.carLifeRunning) state.source
                        else if (host != null) "车联组件已就绪"
                        else "请先安装百度 CarLife+ 或系统车联",
                        Modifier.weight(1f),
                        fontSize = 12.sp,
                        color = colors.onSurfaceVariant,
                    )
                }
            }
            Box(Modifier.size(9.dp))
        }

        // Seamless switch confirmation bar when casting one mode and tapping the other card
        val activeMode = when {
            state.rideDashboard || state.browserPicture == BrowserPicture.RIDE -> CastMode.RIDE
            state.outputRunning || state.browserPicture == BrowserPicture.CARLIFE -> CastMode.CARLIFE
            else -> null
        }
        if (stage == HomeStage.CASTING && activeMode != null && selectedMode != activeMode) {
            val switchShape = RoundedCornerShape(16.dp)
            Row(
                Modifier.fillMaxWidth()
                    .clip(switchShape)
                    .background(colors.primaryContainer)
                    .border(1.dp, colors.primary.copy(alpha = 0.35f), switchShape)
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text(
                    "当前正在投屏「${activeMode.title}」，可免重连切换为「${selectedMode.title}」",
                    Modifier.weight(1f),
                    fontSize = 12.5.sp,
                    lineHeight = 17.sp,
                    color = colors.onPrimaryContainer,
                    fontWeight = FontWeight.Medium,
                )
                YadaAction(
                    label = "立即切换",
                    onClick = {
                        when (selectedMode) {
                            CastMode.RIDE -> startRideProjection(service)
                            CastMode.CARLIFE -> {
                                if (state.carLifeRunning) service.showCarLifeOutput()
                                else startLocalCarLife(service, withOutput = true)
                            }
                        }
                    },
                    modifier = Modifier,
                    compact = true,
                    strong = true,
                )
            }
        }
    }

    @Composable
    private fun QuickChip(label: String, dotColor: UiColor?, onClick: () -> Unit) {
        val colors = MaterialTheme.colorScheme
        val shape = RoundedCornerShape(999.dp)
        Row(
            Modifier.clip(shape)
                .background(colors.surface)
                .border(0.5.dp, colors.outlineVariant, shape)
                .clickable(onClick = onClick)
                .padding(horizontal = 11.dp, vertical = 7.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (dotColor != null) {
                Box(Modifier.size(6.dp).background(dotColor, CircleShape))
            }
            Text(label, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = colors.onSurface)
        }
    }

    @Composable
    private fun BrowserAddressInline(state: ProjectionState) {
        val colors = MaterialTheme.colorScheme
        val port = state.browserPort ?: BrowserFrameServer.DEFAULT_PORT
        val url = state.browserUrl
        val address = state.browserIp?.let { "http://$it:$port" }
        Row(
            Modifier.fillMaxWidth().background(colors.surfaceVariant, RoundedCornerShape(12.dp))
                .padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                url ?: address ?: "等待 Wi-Fi 获取局域网地址",
                Modifier.weight(1f),
                fontSize = 13.5.sp,
                fontFamily = FontFamily.Monospace,
                fontWeight = FontWeight.SemiBold,
                lineHeight = 17.sp,
            )
            YadaAction("复制", {
                if (url != null) {
                    getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("YadaFlow", url))
                    Toast.makeText(this@MainActivity, "已复制地址", Toast.LENGTH_SHORT).show()
                }
            }, modifier = Modifier, compact = true, enabled = url != null)
        }
        Text(
            if (url == null) "同 Wi-Fi 下的电脑或平板启动后可在浏览器打开此地址"
            else "接收页运行中（端口 $port）· 当前 ${state.browserViewers} 台已连接",
            fontSize = 12.sp,
            lineHeight = 17.sp,
            color = colors.onSurfaceVariant,
        )
        if (state.browserStatus.isNotBlank() && url == null) {
            Text(state.browserStatus, fontSize = 12.sp, color = colors.onSurfaceVariant)
        }
    }

    @Composable
    private fun BrowserAddressCard(state: ProjectionState) {
        HomeCard {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(ImageVector.vectorResource(R.drawable.ic_yada_globe), null, Modifier.size(18.dp), tint = Green)
                Text("局域网浏览器访问", fontSize = 16.sp, lineHeight = 20.sp, fontWeight = FontWeight.Bold)
            }
            BrowserAddressInline(state)
        }
    }

    @Composable
    private fun UsageGuide() {
        Group("1. 先连 Wi-Fi") {
            GuideRow("让手机加入 Wi-Fi", "在系统 Wi-Fi 设置中加入雅迪仪表热点，也可在连接设置中扫描 WLAN 直连。",
                R.drawable.ic_yada_wifi, Blue)
        }
        Group("2. 启动雅迪投屏") {
            GuideRow("雅迪仪表", "可选 4.3 寸（480×272）、5 寸（800×384）、6 寸（960×384）和 7 寸星舰（1024×448）。4.3、6、7 寸为测试档。在仪表上打开投屏后，回到首页启动本机 CarLife。",
                R.drawable.ic_yada_scooter, Indigo)
            Rule()
            GuideRow("网页浏览器（HTTP）", "首页或输出设置切换至「浏览器（HTTP）」。接收设备和手机连接同一 Wi-Fi，启动后复制 HTTP 地址（默认端口 9888），在电脑或平板的浏览器打开。",
                R.drawable.ic_yada_globe, UiColor(0xFF30B0C7), highlighted = true)
        }
        Group("3. 本机 CarLife 的手机要求") {
            LocalCarLifeHost.entries.forEach { host ->
                GuideRow(host.title, host.instructions, R.drawable.ic_frame_speed, Green)
            }
        }
        Group("4. 常见问题") {
            GuideRow("卡在正在连接", "检查手机是否连上仪表 Wi-Fi，并确认仪表停留在投屏界面。仍连不上时，关闭再打开 Wi-Fi 后重试。",
                R.drawable.ic_frame_speed, Orange)
            Rule()
            GuideRow("画面反复切回原车界面", "先用雅迪智行开启投屏并连接仪表 Wi-Fi。切换到 YadaFlow 启动投屏后，退出雅迪智行后台，避免两个 App 抢连。",
                R.drawable.ic_yada_scooter, Orange)
            Rule()
            GuideRow("表盘音乐组件", "在骑行表盘开启「在表盘显示歌曲」，并授予通知访问权限。支持提供 Android 媒体会话信息的播放器。",
                R.drawable.ic_yada_music, UiColor(0xFFFF2D55), highlighted = true)
        }
    }

    @Composable
    private fun GuideRow(title: String, detail: String, icon: Int, tint: UiColor, highlighted: Boolean = false) {
        val background = if (highlighted) MaterialTheme.colorScheme.primary.copy(alpha = 0.06f) else UiColor.Transparent
        Row(Modifier.fillMaxWidth().background(background).padding(horizontal = 14.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(11.dp)) {
            Box(Modifier.size(28.dp).background(tint, RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
                Icon(ImageVector.vectorResource(icon), null, Modifier.size(16.dp), tint = UiColor.White)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(title, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                Text(detail, fontSize = 12.5.sp, lineHeight = 18.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }

    @Composable
    private fun ConnectionLogPanel(logs: List<String>) {
        var availableDates by remember { mutableStateOf<List<LocalDate>?>(null) }
        var selectedDate by rememberSaveable { mutableStateOf<String?>(null) }
        var working by remember { mutableStateOf(false) }
        val saveLog = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) { uri ->
            if (uri != null) {
                val date = selectedDate?.let(LocalDate::parse)
                working = true
                lifecycleScope.launch {
                    try {
                        connectionLogs.export(date) {
                            contentResolver.openOutputStream(uri, "wt") ?: throw IOException("无法打开所选文件")
                        }
                        Toast.makeText(this@MainActivity, "连接日志已导出", Toast.LENGTH_SHORT).show()
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (failure: Exception) {
                        Toast.makeText(this@MainActivity, "日志导出失败 · ${failure.message.orEmpty()}", Toast.LENGTH_LONG).show()
                    } finally {
                        working = false
                    }
                }
            }
        }
        fun chooseDate(date: LocalDate?) {
            selectedDate = date?.toString()
            availableDates = null
            saveLog.launch("YadaFlow-连接日志-${selectedDate ?: "全部"}.txt")
        }

        Group("连接日志") {
            Setting(Icons.Outlined.Share, Blue, "导出日志", enabled = !working) {
                working = true
                lifecycleScope.launch {
                    try {
                        val dates = connectionLogs.dates()
                        if (dates.isEmpty()) {
                            Toast.makeText(this@MainActivity, "暂无可导出的日志", Toast.LENGTH_SHORT).show()
                        } else {
                            availableDates = dates
                        }
                    } finally {
                        working = false
                    }
                }
            }
            Rule()
            if (logs.isEmpty()) Text("当前会话暂无日志", Modifier.padding(16.dp))
            else logs.forEach { Text(it, Modifier.padding(horizontal = 16.dp, vertical = 7.dp),
                style = MaterialTheme.typography.bodySmall) }
        }
        availableDates?.let { dates ->
            AlertDialog(
                onDismissRequest = { availableDates = null },
                title = { Text("选择导出日期") },
                text = {
                    Column(Modifier.heightIn(max = 280.dp).verticalScroll(rememberScrollState())) {
                        TextButton(onClick = { chooseDate(null) }) { Text("全部日期") }
                        dates.forEach { date ->
                            TextButton(onClick = { chooseDate(date) }) { Text(date.toString()) }
                        }
                    }
                },
                confirmButton = {
                    TextButton(onClick = { availableDates = null }) { Text("取消") }
                },
            )
        }
    }

    @Composable
    private fun Output(
        service: ProjectionService,
        state: ProjectionState,
        openYadeaInfo: (() -> Unit)?,
    ) {
        if (state.destination == OutputDestination.BROWSER) {
            BrowserOutputPanel(service, state)
            return
        }
        var editingArea by remember(state.model) { mutableStateOf(false) }
        var editingIp by remember { mutableStateOf(false) }

        if (state.conflictMessage != null) {
            ConflictAlertBanner(
                onOpenYadeaInfo = openYadeaInfo,
                onDismiss = service::dismissConflict,
            )
        }

        // Live connection summary header
        HomeCard {
            Row(
                Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                StatusBadge(
                    label = when {
                        state.outputRunning -> "投屏中"
                        state.connected -> "已连接仪表"
                        state.connecting -> "正在连接"
                        else -> "未连接"
                    },
                    dotColor = when {
                        state.outputRunning -> MaterialTheme.colorScheme.primary
                        state.connected -> Green
                        state.connecting -> Orange
                        else -> Gray
                    },
                )
                Text(
                    state.instrumentIp.ifBlank { "自动网关" },
                    fontSize = 12.sp,
                    fontFamily = FontFamily.Monospace,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Text(state.connection, fontSize = 13.5.sp, fontWeight = FontWeight.Medium)
            if (state.outputRunning || state.connected) {
                Text(state.output, fontSize = 12.5.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }

        Group("仪表型号与尺寸") {
            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                YadaSegments(
                    InstrumentModel.entries,
                    state.model,
                    { it.title.substringBefore('·') },
                    enabled = !state.outputRunning && !state.carLifeRunning,
                    onSelect = service::selectModel,
                )
                val profile = state.model.profile
                Text(
                    "实时投屏 ${profile.width()}×${profile.height()} · ${profile.fps()} FPS · 若实车回报其他尺寸将自动等比防拉伸",
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }

        Group("仪表连接") {
            if (!state.connected && !state.connecting) {
                Setting(Icons.Outlined.Search, Blue, "扫描 WLAN 直连", "推荐") {
                    val permission = directPermission()
                    if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
                        service.scanDirect()
                    } else {
                        val permissions = if (Build.VERSION.SDK_INT >= 33) arrayOf(permission)
                        else arrayOf(permission, Manifest.permission.ACCESS_COARSE_LOCATION)
                        directPermissions.launch(permissions)
                    }
                }
                state.directPeers.forEach { peer ->
                    Rule()
                    Setting(Icons.Outlined.CheckCircle, Green, peer.name(), peer.mac().takeLast(5)) {
                        service.connectDirect(peer)
                    }
                }
                Rule()
                Setting(Icons.Outlined.CheckCircle, Green, "使用已加入的仪表 Wi-Fi", "备用", onClick = service::useYadeaWifi)
                Rule()
                Setting(Icons.Outlined.Settings, Gray, "打开系统 Wi-Fi 设置") {
                    startActivity(Intent(android.provider.Settings.ACTION_WIFI_SETTINGS))
                }
            } else {
                Setting(Icons.Outlined.Close, Red, "断开仪表连接", onClick = service::disconnect)
            }
        }

        Group("校准与投屏") {
            if (state.outputRunning) {
                Setting(ImageVector.vectorResource(R.drawable.ic_stop_screen), Red, "停止仪表投屏") { service.pauseOutput() }
                if (state.rideDashboard && state.carLifeRunning) {
                    Rule()
                    Setting(Icons.Outlined.PlayArrow, Blue, "切回 CarLife", onClick = service::showCarLifeOutput)
                }
            } else {
                Setting(ImageVector.vectorResource(R.drawable.ic_test_grid), Orange, "动态校准测试图",
                    "${state.model.profile.width()}×${state.model.profile.height()} 校准", enabled = state.connected) {
                    service.startOutput(true)
                }
                Rule()
                Setting(Icons.Outlined.PlayArrow, Blue, "投送骑行表盘", enabled = state.connected) {
                    startRideProjection(service)
                }
                if (state.carLifeRunning) {
                    Rule()
                    Setting(Icons.Outlined.PlayArrow, Green, "投送 CarLife", enabled = state.connected) {
                        service.showCarLifeOutput()
                    }
                }
            }
        }

        Group("高级") {
            Setting(Icons.Outlined.Build, Gray, "显示区域裁剪", enabled = !state.outputRunning || state.testPattern) {
                editingArea = true
            }
            Rule()
            Setting(Icons.Outlined.Build, Gray, "手动仪表 IP", state.instrumentIp.ifBlank { "自动" },
                enabled = !state.outputRunning) { editingIp = true }
        }
        if (editingIp) {
            var address by remember { mutableStateOf(state.instrumentIp) }
            var invalid by remember { mutableStateOf(false) }
            AlertDialog(
                onDismissRequest = { editingIp = false },
                title = { Text("雅迪仪表 IP") },
                text = {
                    OutlinedTextField(address, { address = it; invalid = false }, singleLine = true,
                        isError = invalid, label = { Text("IPv4 地址") },
                        supportingText = { Text(if (invalid) "请输入有效的 IPv4 地址" else "留空时使用仪表 Wi-Fi 网关") })
                },
                confirmButton = { TextButton(onClick = {
                    if (service.setInstrumentIp(address)) editingIp = false else invalid = true
                }) { Text("保存") } },
                dismissButton = { TextButton(onClick = { editingIp = false }) { Text("取消") } },
            )
        }
        if (editingArea) {
            val model = state.model
            DisposableEffect(service, model) {
                onDispose { service.previewDisplayArea(model, service.displayArea(model)) }
            }
            OutputDisplayAreaDialog(model, service.displayArea(model), dismiss = { editingArea = false },
                preview = { service.previewDisplayArea(model, it) }) {
                service.saveDisplayArea(model, it)
                editingArea = false
            }
        }
    }

    @Composable
    private fun BrowserOutputPanel(service: ProjectionService, state: ProjectionState) {
        BrowserAddressCard(state)
        Group("投屏") {
            val url = state.browserUrl
            if (url != null) {
                Setting(Icons.Outlined.Close, Red, "停止浏览器输出", state.browserPicture?.label, onClick = service::pauseOutput)
                Text("接收网页右上角可调整显示尺寸。", Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            } else if (state.browserIp == null) {
                Rule()
                Setting(Icons.Outlined.Settings, Blue, "打开系统 Wi-Fi 设置") {
                    startActivity(Intent(android.provider.Settings.ACTION_WIFI_SETTINGS))
                }
            } else {
                Rule()
                Setting(Icons.Outlined.PlayArrow, Blue, "在浏览器显示骑行表盘") { startRideProjection(service) }
                Rule()
                Setting(Icons.Outlined.PlayArrow, Blue, "在浏览器显示 CarLife", enabled = state.carLifeRunning,
                    onClick = service::showCarLifeOutput)
            }
        }
    }

    private fun startRideProjection(service: ProjectionService) {
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) {
            service.startRideDashboard()
        } else {
            rideLocationPermissions.launch(ridePermissions())
        }
    }

    @Composable
    private fun RidePreview(
        service: ProjectionService,
        state: ProjectionState,
        hasNotificationAccess: Boolean,
        onOpenConnectionSheet: () -> Unit,
        onOpenMusicSheet: () -> Unit,
        showNavigation: () -> Unit,
        openYadeaInfo: (() -> Unit)?,
    ) {
        if (state.conflictMessage != null) {
            ConflictAlertBanner(
                onOpenYadeaInfo = openYadeaInfo,
                onDismiss = service::dismissConflict,
            )
        }
        val previewShape = RoundedCornerShape(20.dp)
        Box(Modifier.fillMaxWidth().clip(previewShape).background(MaterialTheme.colorScheme.surface)
            .border(0.5.dp, MaterialTheme.colorScheme.outlineVariant, previewShape).padding(6.dp)) {
            AndroidView(
                modifier = Modifier.fillMaxWidth().aspectRatio(800f / 480f).clip(RoundedCornerShape(14.dp))
                    .semantics { contentDescription = state.rideSettings.theme.label + " 骑行表盘预览" },
                factory = { context -> RideDashboardPreview(context, service::drawRidePreview) },
            )
        }
        val projectingRide = state.rideDashboard || state.browserPicture == BrowserPicture.RIDE
        val canProject = if (state.destination == OutputDestination.BROWSER) state.browserIp != null else state.connected
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (projectingRide) {
                YadaAction(
                    "停止表盘投屏",
                    onClick = service::pauseOutput,
                    modifier = Modifier.weight(1f),
                    icon = ImageVector.vectorResource(R.drawable.ic_stop_screen),
                    destructive = true,
                )
            } else if (canProject) {
                YadaAction(
                    "投送骑行表盘",
                    onClick = { startRideProjection(service) },
                    modifier = Modifier.weight(1f),
                    icon = Icons.Outlined.PlayArrow,
                    homePrimary = true,
                )
            } else {
                YadaAction(
                    "先连接仪表",
                    onClick = onOpenConnectionSheet,
                    modifier = Modifier.weight(1f),
                    icon = Icons.Outlined.Settings,
                    strong = true,
                )
            }
            YadaAction(
                "高德导航",
                onClick = showNavigation,
                modifier = Modifier.weight(1f),
                icon = ImageVector.vectorResource(R.drawable.ic_yada_navigate),
            )
        }
        RideDisplayControls(state.rideSettings, service::changeRideSettings)
        Group("正在播放与音乐权限") {
            val enabled = state.rideSettings.showMusic
            Setting(Icons.Outlined.Info, Gray, "在表盘显示歌曲", trailing = {
                Switch(enabled, onCheckedChange = { checked ->
                    service.changeRideSettings(state.rideSettings.copy(showMusic = checked))
                    if (checked && !hasNotificationAccess) onOpenMusicSheet()
                })
            })
            Rule()
            Setting(
                ImageVector.vectorResource(R.drawable.ic_yada_music),
                if (enabled && !hasNotificationAccess) Red else Orange,
                "表盘音乐 3 项权限自检",
                if (enabled && hasNotificationAccess) "已就绪" else "点击排查",
                onClick = onOpenMusicSheet,
            )
        }
        BmsPanel(service.battery)
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            Group("测速定位权限") {
                Setting(Icons.Outlined.Settings, Gray, "允许位置权限") {
                    previewLocationPermissions.launch(ridePermissions())
                }
            }
        }
    }

    @Composable
    private fun BmsPanel(client: BmsBattery) {
        val state by client.state.collectAsState()
        var selectedDevice by remember { mutableStateOf<BmsDevice?>(null) }
        Group("电池 BMS（只读）") {
            Text(state.status.ifBlank { "未连接电池 BMS" }, Modifier.padding(14.dp))
            if (state.connected != null) {
                Setting(Icons.Outlined.Close, Red, "断开电池 BMS", state.connected) { client.disconnect() }
                state.reading?.let { Text(it.summary(), Modifier.padding(horizontal = 14.dp, vertical = 8.dp)) }
            } else {
                Setting(Icons.Outlined.Search, Blue, "扫描保护板与电量计", enabled = !state.scanning) {
                    val permissions = BmsBattery.permissions()
                    if (permissions.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }) client.start()
                    else bmsPermissions.launch(permissions)
                }
                state.devices.forEach { device ->
                    Setting(Icons.Outlined.Check, Gray, device.label, device.device.address.takeLast(5)) {
                        if (device.protocol in listOf(ReadOnlyBms.JBD, ReadOnlyBms.LANBAO)) {
                            client.stopScan()
                            selectedDevice = device
                        } else client.connect(device)
                    }
                }
            }
        }
        selectedDevice?.let { device ->
            val jbd = device.protocol == ReadOnlyBms.JBD
            var input by remember(device) { mutableStateOf(if (jbd) "" else client.lanbaoCode) }
            val valid = input.isEmpty() || input.matches(
                if (jbd) Regex("[0-9]{6}") else Regex("[0-9]{6}|[0-9a-fA-F]{12}"))
            AlertDialog(
                onDismissRequest = { selectedDevice = null },
                title = { Text(device.label) },
                text = {
                    OutlinedTextField(input, { input = it }, singleLine = true,
                        label = { Text(if (jbd) "设备原有密码（可留空）" else "6 位数字或 12 位十六进制识别码") },
                        visualTransformation = if (jbd) androidx.compose.ui.text.input.PasswordVisualTransformation()
                            else androidx.compose.ui.text.input.VisualTransformation.None)
                },
                confirmButton = {
                    TextButton(enabled = valid, onClick = {
                        if (!jbd) client.lanbaoCode = input
                        client.connect(device, password = if (jbd) input else "")
                        selectedDevice = null
                    }) { Text("连接") }
                },
                dismissButton = { TextButton(onClick = { selectedDevice = null }) { Text("取消") } },
            )
        }
    }

    @Composable
    private fun RideNavigationPanel(
        navigation: AmapRideNavigation,
        onOpenKeySheet: () -> Unit,
    ) {
        val state by navigation.state.collectAsState()
        var keyword by rememberSaveable { mutableStateOf("") }
        var linked by remember { mutableStateOf(RideMediaAccessService.enabled(this@MainActivity)) }
        Group("高德地图联动 · 免 Key") {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("系统通知访问权限范围较广。开启后，本功能仅在本机解析高德地图通知，不保存通知内容。")
                Text("在高德开始骑行导航。仅显示通知中的转向和距离，15 秒未更新即隐藏。无路线底图，请以高德为准。")
                Button(onClick = {
                    linked = !linked
                    RideMediaAccessService.enable(this@MainActivity, linked)
                }) { Text(if (linked) "关闭导航联动" else "开启导航联动") }
                if (linked) {
                    if (state.destination != null) Text("内置路线优先，请先结束下方导航。")
                    TextButton(onClick = { open("", android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS) }) {
                        Text("管理通知访问权限")
                    }
                    Button(onClick = {
                        if (!RideNowPlaying.hasAccess(this@MainActivity)) {
                            open("", android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                        } else {
                            val intent = packageManager.getLaunchIntentForPackage(RideMediaAccessService.AMAP)
                            if (intent == null || runCatching { startActivity(intent) }.isFailure)
                                Toast.makeText(this@MainActivity, "请先安装或手动打开高德地图", Toast.LENGTH_SHORT).show()
                        }
                    }) { Text("打开高德地图") }
                }
            }
        }
        val gpsEnabled = remember(resumed, ridePrecise) {
            runCatching {
                getSystemService(android.location.LocationManager::class.java)
                    ?.isProviderEnabled(android.location.LocationManager.GPS_PROVIDER) == true
            }.getOrDefault(false)
        }
        LaunchedEffect(resumed, ridePrecise, gpsEnabled, state.hasKey) {
            if (resumed && ridePrecise && gpsEnabled && state.hasKey) projection?.refreshRideLocation()
        }
        Group("内置路线 · 可选 Key") {
            Setting(Icons.Outlined.Settings, Blue, "高德 Web 服务 Key（申请教程与配置）",
                if (state.hasKey) "已配置" else "未配置", onClick = onOpenKeySheet)
            if (state.hasKey) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("按高德电动车路线绘制指引线，不含街道底图。定位过期时暂停指引。",
                        style = MaterialTheme.typography.bodySmall)
                    if (!ridePrecise) {
                        Text("搜索和规划路线需要精确位置。", style = MaterialTheme.typography.bodyMedium)
                        TextButton(onClick = { previewLocationPermissions.launch(ridePermissions()) }) {
                            Text("允许精确位置")
                        }
                        TextButton(onClick = { openAppDetails(packageName) }) { Text("打开应用设置") }
                    } else if (!gpsEnabled) {
                        Text("请开启系统定位后再规划路线。", style = MaterialTheme.typography.bodyMedium)
                        TextButton(onClick = { open("", android.provider.Settings.ACTION_LOCATION_SOURCE_SETTINGS) }) {
                            Text("打开定位设置")
                        }
                    }
                    if (state.destination == null) {
                        OutlinedTextField(keyword, { keyword = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                            label = { Text("目的地") })
                        Button(onClick = { navigation.search(keyword) }, enabled = keyword.isNotBlank() && !state.busy && ridePrecise && gpsEnabled) {
                            Text("搜索目的地")
                        }
                    } else {
                        Text("目的地 · ${state.destination?.name.orEmpty()}", style = MaterialTheme.typography.bodyMedium)
                        TextButton(onClick = navigation::stop) { Text("结束导航") }
                    }
                    if (state.status.isNotBlank()) {
                        Text(state.status, style = MaterialTheme.typography.bodySmall)
                    }
                }
                state.places.forEach { place ->
                    Rule()
                    Setting(Icons.Outlined.PlayArrow, Blue, place.name, place.address, enabled = !state.busy && ridePrecise && gpsEnabled) {
                        navigation.start(place)
                    }
                }
            }
        }
    }

    private fun open(url: String, action: String = Intent.ACTION_VIEW) {
        runCatching { startActivity(Intent(action).apply { if (url.isNotEmpty()) data = android.net.Uri.parse(url) }) }
            .onFailure { android.widget.Toast.makeText(this, "找不到可打开此链接的应用", android.widget.Toast.LENGTH_SHORT).show() }
    }

    private fun findYadeaAppPackage(): String? {
        val candidates = listOf(
            "com.yadea.zhineng",
            "com.yadea.zhixing",
            "com.yadea.smart",
            "com.yadea.app",
            "com.yadea.yadeasmart",
            "com.yadea.yadeago",
        )
        return candidates.firstOrNull { pkg ->
            runCatching { packageManager.getPackageInfo(pkg, 0) }.isSuccess
        }
    }

    private fun openAppDetails(packageName: String) {
        runCatching {
            startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = android.net.Uri.fromParts("package", packageName, null)
            })
        }.onFailure {
            Toast.makeText(this, "无法打开应用信息页", Toast.LENGTH_SHORT).show()
        }
    }


    override fun onDestroy() {
        if (bound) unbindService(connection)
        super.onDestroy()
    }

    private val missingCarLifeHost = "暂无可用的车联组件。请在使用说明查看本机 CarLife 要求，或安装支持无线连接的百度 CarLife+。"

    private fun startLocalCarLife(service: ProjectionService, withOutput: Boolean = false) {
        availableCarLifeHosts = LocalCarLifeHost.installed(this)
        val host = selectedCarLifeHost
        if (host == null) {
            Toast.makeText(this, missingCarLifeHost, Toast.LENGTH_LONG).show()
            return
        }
        if (service.startCarLife(host, withOutput)) host.launch(this, service::carLifeLaunchStatus)
    }

    @Composable
    private fun CarLifeHostSettings(enabled: Boolean) {
        var expanded by remember { mutableStateOf(false) }
        Group("本机 CarLife") {
            val host = selectedCarLifeHost
            val label = when {
                host == null -> "未检测到可用组件"
                host == preferredCarLifeHost -> host.title
                else -> "自动 · ${host.title}"
            }
            Box {
                Setting(Icons.Outlined.Build, Blue, "手机车联组件", label, enabled = enabled,
                    selector = true) { expanded = true }
                DropdownMenu(expanded, { expanded = false }) {
                    (listOf(null) + availableCarLifeHosts).forEach { choice ->
                        DropdownMenuItem(text = { Text(choice?.title ?: "自动识别") }, onClick = {
                            preferredCarLifeHost = choice
                            getSharedPreferences("projection", MODE_PRIVATE).edit()
                                .putString("carlife_host", choice?.name).apply()
                            expanded = false
                        })
                    }
                }
            }
            Text(host?.instructions ?: missingCarLifeHost, Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
                style = MaterialTheme.typography.bodySmall)
        }
    }
}


private val Blue = UiColor(0xFF0066FF)
private val Indigo = UiColor(0xFF6366F1)
private val Orange = UiColor(0xFFF59E0B)
private val Red = UiColor(0xFFEF4444)
private val Purple = UiColor(0xFFA855F7)
private val Green = UiColor(0xFF10B981)
private val Gray = UiColor(0xFF64748B)

@Composable
private fun NavigationButton(
    icon: ImageVector, label: String, modifier: Modifier = Modifier, primary: Boolean = false, onClick: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    IconButton(onClick, modifier.size(40.dp), colors = IconButtonDefaults.iconButtonColors(
        containerColor = if (primary) colors.primary else colors.surface,
        contentColor = if (primary) colors.onPrimary else colors.onSurface,
    )) { Icon(icon, label, Modifier.size(20.dp)) }
}

@Composable
internal fun Group(
    title: String? = null,
    titleStyle: androidx.compose.ui.text.TextStyle = MaterialTheme.typography.titleSmall,
    content: @Composable ColumnScope.() -> Unit,
) {
    val shape = RoundedCornerShape(20.dp)
    Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
        if (title != null) Text(title, Modifier.padding(horizontal = 10.dp),
            style = titleStyle, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Surface(
            shape = shape,
            color = MaterialTheme.colorScheme.surface,
            border = androidx.compose.foundation.BorderStroke(0.5.dp, MaterialTheme.colorScheme.outlineVariant),
        ) {
            Column(Modifier.fillMaxWidth(), content = content)
        }
    }
}

@Composable
private fun Rule() = HorizontalDivider(Modifier.padding(start = 60.dp, end = 16.dp),
    thickness = 0.5.dp,
    color = MaterialTheme.colorScheme.outlineVariant)

@Composable
private fun Setting(
    icon: ImageVector, accent: UiColor, label: String, detail: String? = null,
    enabled: Boolean = true, external: Boolean = false, trailing: (@Composable () -> Unit)? = null,
    selector: Boolean = false, chevron: Boolean = true, onClick: (() -> Unit)? = null,
) {
    val action = if (onClick == null) Modifier else Modifier.clickable(enabled = enabled, onClick = onClick)
    val colors = MaterialTheme.colorScheme
    val detailBelow = LocalDensity.current.fontScale >= 1.3f
    BoxWithConstraints(Modifier.fillMaxWidth().then(action).heightIn(min = 56.dp)
        .padding(horizontal = 18.dp, vertical = 10.dp)) {
        val inlineDetail = !detailBelow && maxWidth >= 255.dp
        val detailWidth = maxWidth * 0.42f
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(29.dp).background(if (enabled) accent else colors.surfaceVariant, RoundedCornerShape(7.dp)),
                contentAlignment = Alignment.Center) {
                Icon(icon, contentDescription = null, tint = if (enabled) UiColor.White else colors.onSurfaceVariant,
                    modifier = Modifier.size(18.dp))
            }
            Column(Modifier.weight(1f)) {
                Text(label, style = MaterialTheme.typography.bodyLarge,
                    color = if (enabled) colors.onSurface else colors.onSurfaceVariant)
                if (detail != null && !inlineDetail) Text(detail, style = MaterialTheme.typography.bodySmall,
                    color = colors.onSurfaceVariant)
            }
            if (detail != null && inlineDetail) Text(detail, Modifier.widthIn(max = detailWidth),
                textAlign = TextAlign.End, style = MaterialTheme.typography.bodyMedium, color = colors.onSurfaceVariant)
            if (trailing != null) trailing()
            else if (onClick != null && enabled && chevron) Icon(
                when {
                    external -> ImageVector.vectorResource(R.drawable.ic_external_link)
                    selector -> Icons.Outlined.KeyboardArrowDown
                    else -> Icons.AutoMirrored.Outlined.KeyboardArrowRight
                },
                contentDescription = null, tint = colors.onSurfaceVariant, modifier = Modifier.size(17.dp),
            )
        }
    }
}

private class PreviewView(context: Context, private val service: ProjectionService) :
    SurfaceView(context), SurfaceHolder.Callback {
    private var surface: android.view.Surface? = null
    private var dragging = false
    private var lastX = 0f
    private var lastY = 0f

    init {
        holder.addCallback(this)
        contentDescription = "CarLife 画面与触控区域"
    }

    override fun surfaceCreated(holder: SurfaceHolder) {
        surface = holder.surface
        service.attachPreview(holder.surface)
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = Unit

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        cancelTouch()
        surface?.let(service::detachPreview)
        surface = null
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                dragging = send(event, MotionEvent.ACTION_DOWN)
                if (dragging) parent.requestDisallowInterceptTouchEvent(true)
                return dragging
            }
            MotionEvent.ACTION_MOVE -> if (dragging) send(event, MotionEvent.ACTION_MOVE)
            MotionEvent.ACTION_UP -> {
                if (!dragging) return false
                send(event, MotionEvent.ACTION_UP)
                dragging = false
                parent.requestDisallowInterceptTouchEvent(false)
                performClick()
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                cancelTouch()
                return true
            }
        }
        return dragging
    }

    override fun performClick(): Boolean = super.performClick()

    private fun send(event: MotionEvent, action: Int): Boolean {
        if (width <= 0 || height <= 0) return false
        lastX = (event.x / width).coerceIn(0f, 1f)
        lastY = (event.y / height).coerceIn(0f, 1f)
        return service.touch(action, lastX, lastY)
    }

    private fun cancelTouch() {
        if (dragging) {
            service.touch(MotionEvent.ACTION_UP, lastX, lastY)
            parent?.requestDisallowInterceptTouchEvent(false)
            dragging = false
        }
    }
}
