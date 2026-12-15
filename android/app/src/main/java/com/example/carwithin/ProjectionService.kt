package com.example.carwithin

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.ConnectivityManager
import android.net.wifi.WifiManager
import android.net.wifi.p2p.WifiP2pDevice
import android.os.Binder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.view.Surface
import com.example.carwithin.vendor.carlife.CarLifeLink
import com.example.carwithin.vendor.media.H264Decoder
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.net.BindException
import java.time.LocalDateTime
import java.util.UUID
import java.util.concurrent.Executors

internal data class ProjectionState(
    val source: String = "CarLife 未连接",
    val connection: String = "仪表未连接",
    val output: String = "投屏未开始",
    val connected: Boolean = false,
    val connecting: Boolean = false,
    val directPeers: List<Target> = emptyList(),
    val carLifeRunning: Boolean = false,
    val carLifePictureReady: Boolean = false,
    val width: Int = InstrumentOutput.WIDTH,
    val height: Int = InstrumentOutput.HEIGHT,
    val outputRunning: Boolean = false,
    val testPattern: Boolean = false,
    val rideDashboard: Boolean = false,
    val rideSettings: RideDashboardSettings = RideDashboardSettings(),
    val destination: OutputDestination = OutputDestination.INSTRUMENT,
    val browserIp: String? = null,
    val browserViewers: Int = 0,
    val browserUrl: String? = null,
    val browserPort: Int? = null,
    val browserStatus: String = "",
    val browserPicture: BrowserPicture? = null,
    val fps: Int = 20,
    val model: InstrumentModel = InstrumentModel.YADEA,
    val instrumentIp: String = "",
    val conflictMessage: String? = null,
    val yadeaGateConfirmed: Boolean = false,
    val wifiSsid: String = "",
    val hasWifi: Boolean = false,
    val yadeaWifiDetected: Boolean = false,
    val usingDirect: Boolean = false,
    val autoHandshakeOnResume: Boolean = true,
    val logs: List<String> = emptyList(),
)

internal val ProjectionState.outputSelectionLocked: Boolean
    get() = carLifeRunning || outputRunning || browserPicture != null || browserUrl != null

class ProjectionService : Service() {
    internal inner class LocalBinder : Binder() {
        val service get() = this@ProjectionService
    }

    private val main = Handler(Looper.getMainLooper())
    private val rideScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    internal val rideNavigation by lazy { AmapRideNavigation(this, rideScope) }
    private val bmsClient = lazy { BmsBattery(this) }
    internal val battery get() = bmsClient.value
    private val receiver = Executors.newSingleThreadExecutor()
    private val sender = Executors.newSingleThreadExecutor()
    private val mutableState = MutableStateFlow(ProjectionState())
    internal val state = mutableState.asStateFlow()
    private val preview = VideoPreview()
    private var previewSurface: Surface? = null
    private lateinit var yadeaWifi: YadeaWifi
    private var watchYadeaWifi = true
    private var p2p: P2pController? = null
    private var usingDirect = false
    private var directRoute: P2pController.Route? = null
    private var directStatus = ""
    private var directConnecting = false
    private var route: P2pController.Route? = null
    private var source: CarLifeSession? = null
    private var output: InstrumentOutput? = null
    private var browser: BrowserProjection? = null
    private val browserPath = "/" + UUID.randomUUID().toString().replace("-", "")
    private var browserWakeLock: PowerManager.WakeLock? = null
    private var renewBrowserWakeAt = 0L
    private var retainDashboard = false
    private val browserTick = object : Runnable {
        override fun run() {
            val session = browser ?: return
            val now = SystemClock.elapsedRealtime()
            val lock = browserWakeLock
            if (lock != null && (!lock.isHeld || now >= renewBrowserWakeAt)) {
                lock.acquire(120_000L)
                renewBrowserWakeAt = now + 60_000L
            }
            val count = session.viewerCount()
            if (state.value.browserViewers != count) {
                mutableState.update { it.copy(browserViewers = count) }
            }
            if (session.hasFrame() && state.value.browserStatus.isNotEmpty()) {
                mutableState.update { it.copy(browserStatus = "") }
                record("浏览器首帧已就绪 · ${session.picture.label}")
            }
            main.postDelayed(this, 1000L)
        }
    }
    private var dashboardFrame: YadeaRideDashboard? = null
    private var previewingDashboard = false
    private var dashboardRequested = false
    private var foreground = false
    private var foregroundLocation = false
    private var autoOutput = false
    private val settings by lazy { getSharedPreferences("projection", MODE_PRIVATE) }
    private val connectionLogs by lazy { ConnectionLogs(filesDir) }

    override fun onCreate() {
        super.onCreate()

        val instrumentIp = settings.getString("yadea_manual_ip", null) ?: run {
            val previous = settings.getString("yadea_ip", "").orEmpty()
            // Discard the obsolete default address and keep a different manual entry.
            val migrated = previous.takeUnless { it == "192.168.7.1" }.orEmpty()
            settings.edit().remove("yadea_ip").putString("yadea_manual_ip", migrated).apply()
            migrated
        }
        val preset = settings.rideEnum("ride_layout", RideLayout.COMMUTE)
        val left = preset.left.restore(settings, "left")
        val right = preset.right.restore(settings, "right")
        val layout = if (left == preset.left && right == preset.right) preset else RideLayout.CUSTOM
        mutableState.update {
            it.copy(fps = settings.getInt("fps", 20).takeIf { fps -> fps in listOf(20, 25, 30) } ?: 20,
                instrumentIp = instrumentIp,
                model = InstrumentModel.entries.firstOrNull { m ->
                    m.name == settings.getString("instrument_model", null)
                } ?: InstrumentModel.YADEA,
                destination = OutputDestination.entries.firstOrNull {
                    it.name == settings.getString("output_destination", null)
                } ?: OutputDestination.INSTRUMENT,
                autoHandshakeOnResume = settings.getBoolean("auto_handshake_on_resume", true),
                rideSettings = RideDashboardSettings(
                    appearance = RideAppearance.entries.firstOrNull { mode ->
                        mode.name == settings.getString("ride_appearance", null)
                    } ?: if (settings.contains("yadea_light_dashboard")) {
                        if (settings.getBoolean("yadea_light_dashboard", false)) RideAppearance.LIGHT else RideAppearance.DARK
                    } else RideAppearance.SYSTEM,
                    dialFont = RideDialFont.entries.firstOrNull { font -> font.name == settings.getString("ride_font", null) }
                        ?: RideDialFont.ORIGINAL,
                    layout = layout,
                    fusion = settings.rideEnum("ride_fusion", RideSpeedFusion.OFF),
                    left = left,
                    right = right,
                    autoBms = settings.getBoolean("ride_auto_bms", preset == RideLayout.COMMUTE && right == preset.right),
                    showMusic = settings.getBoolean("ride_music", false),
                    theme = settings.rideEnum("ride_theme", RideTheme.M_POWER),
                    nav = NavConfig.load(settings), track = TrackConfig.load(settings),
                ))
        }
        yadeaWifi = YadeaWifi(getSystemService(ConnectivityManager::class.java),
            applicationContext.getSystemService(WifiManager::class.java), main, ::refreshYadeaRoute)
        yadeaWifi.start()
        val notifications = getSystemService(NotificationManager::class.java)
        notifications.createNotificationChannel(NotificationChannel(CHANNEL, "投屏会话", NotificationManager.IMPORTANCE_LOW))
    }

    override fun onBind(intent: Intent): IBinder = LocalBinder()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            pauseOutput()
            stopCarLife()
        }
        return START_NOT_STICKY
    }

    internal fun confirmYadeaExit() {
        mutableState.update { it.copy(yadeaGateConfirmed = true, conflictMessage = null) }
    }

    internal fun dismissConflict() {
        mutableState.update { it.copy(conflictMessage = null) }
    }

    internal fun setAutoHandshakeOnResume(enabled: Boolean) {
        settings.edit().putBoolean("auto_handshake_on_resume", enabled).apply()
        mutableState.update { it.copy(autoHandshakeOnResume = enabled) }
    }

    internal fun onAppResumed() {
        val snap = yadeaWifi.snapshot()
        if (state.value.autoHandshakeOnResume && !state.value.connected && !state.value.connecting &&
            !usingDirect && watchYadeaWifi && snap.isYadeaCandidate) {
            useYadeaWifi()
        } else {
            refreshYadeaRoute()
        }
    }

    internal fun disconnect() {
        watchYadeaWifi = false
        yadeaWifi.clearConfirmation()
        pauseOutput()
        stopDirect()
        mutableState.update { it.copy(yadeaGateConfirmed = false, conflictMessage = null) }
        refreshYadeaRoute()
    }

    internal fun useYadeaWifi() {
        watchYadeaWifi = true
        stopDirect()
        yadeaWifi.confirmCurrentWifi()
        refreshYadeaRoute()
    }

    internal fun scanDirect() {
        if (directConnecting) return
        usingDirect = true
        directStatus = "正在搜索 WLAN 直连仪表…"
        mutableState.update { it.copy(directPeers = emptyList()) }
        refreshYadeaRoute()
        val controller = p2p ?: P2pController(this, object : P2pController.Listener {
            override fun log(message: String) {
                if (usingDirect) record(message)
            }

            override fun peers(peers: List<WifiP2pDevice>) {
                if (!usingDirect) return
                val candidates = peers.mapNotNull { peer ->
                    val name = peer.deviceName?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
                    val address = peer.deviceAddress?.takeUnless { it == "02:00:00:00:00:00" }
                        ?: return@mapNotNull null
                    runCatching { Target(name, address) }.getOrNull()
                }.distinct().sortedBy { it.name() }
                mutableState.update { it.copy(directPeers = candidates) }
            }

            override fun route(route: P2pController.Route?) {
                if (!usingDirect) return
                directRoute = route
                if (route != null) directConnecting = false
                refreshYadeaRoute()
            }

            override fun connectionStatus(message: String, connecting: Boolean) {
                if (!usingDirect) return
                directStatus = message
                directConnecting = connecting
                refreshYadeaRoute()
            }
        }).also { p2p = it }
        controller.scan()
    }

    internal fun connectDirect(target: Target) {
        if (usingDirect && target in state.value.directPeers) p2p?.connect(target)
    }

    private fun stopDirect() {
        if (!usingDirect) return
        usingDirect = false
        directRoute = null
        directConnecting = false
        mutableState.update { it.copy(directPeers = emptyList()) }
        p2p?.disconnect()
    }

    internal fun setInstrumentIp(text: String): Boolean {
        if (output != null) return false
        val value = text.trim()
        val ip = if (value.isEmpty()) "" else YadeaWifi.parseAddress(value)?.hostAddress ?: return false
        settings.edit().putString("yadea_manual_ip", ip).apply()
        mutableState.update { it.copy(instrumentIp = ip) }
        watchYadeaWifi = true
        stopDirect()
        refreshYadeaRoute()
        return true
    }

    private fun refreshYadeaRoute() {
        val candidates = yadeaWifi.localAddresses()
        val previousIp = state.value.browserIp
        browser?.let {
            if (it.address !in candidates) stopBrowser("Wi-Fi 已变更")
        }
        val browserIp = (browser?.address ?: candidates.firstOrNull())?.hostAddress
        if (browserIp != previousIp) mutableState.update { it.copy(browserIp = browserIp) }
        if (state.value.destination == OutputDestination.BROWSER &&
            browser == null && browserIp != null && browserIp != previousIp) {
            if (dashboardRequested) startBrowser(BrowserPicture.RIDE)
            else if (autoOutput && source != null) startBrowser(BrowserPicture.CARLIFE)
        }
        val ip = state.value.instrumentIp
        val next = when {
            usingDirect -> directRoute
            watchYadeaWifi -> yadeaWifi.route(ip)
            else -> null
        }
        if (next != route) {
            stopOutput(if (next == null && autoOutput) "等待仪表连接恢复" else "等待投屏")
            route = next
            if (next == null) {
                mutableState.update { it.copy(yadeaGateConfirmed = false) }
                record("仪表连接已断开")
            } else {
                val mode = if (usingDirect) "WLAN 直连" else "仪表 Wi-Fi"
                record("$mode 已选择路线 · ${next.remote().hostAddress}（等待仪表应答）")
            }
        }
        val snap = yadeaWifi.snapshot()
        mutableState.update {
            it.copy(
                connected = next != null,
                connecting = directConnecting,
                wifiSsid = snap.ssid.orEmpty(),
                hasWifi = snap.hasWifi,
                yadeaWifiDetected = snap.isYadeaCandidate,
                usingDirect = usingDirect,
                connection = when {
                    next != null && usingDirect -> "WLAN 直连已就绪 · ${next.remote().hostAddress}"
                    usingDirect -> directStatus
                    next != null -> "仪表网段已就绪 · ${next.remote().hostAddress}"
                    watchYadeaWifi && ip.isBlank() && yadeaWifi.hasConfirmedWifi() -> "未识别到雅迪热点，请先用雅迪智行连上仪表 Wi-Fi 或使用备用直连"
                    watchYadeaWifi && ip.isBlank() && snap.isYadeaCandidate -> "已检测到雅迪仪表 Wi-Fi，点「一键连接仪表」完成握手"
                    watchYadeaWifi && ip.isBlank() -> "请先在「雅迪智行」开启投屏连上仪表 Wi-Fi"
                    watchYadeaWifi -> "请在系统设置中加入雅迪仪表 Wi-Fi"
                    else -> "已断开仪表连接"
                },
            )
        }
        if (state.value.destination == OutputDestination.INSTRUMENT && next != null && output == null) {
            if (dashboardRequested) startOutput(false, dashboard = true)
            else if (autoOutput && source?.hasPicture == true) startOutput(false)
        }
        updateVideoDecoder()
    }

    internal fun selectFps(fps: Int) {
        if (source != null || output != null || fps !in listOf(20, 25, 30)) return
        mutableState.update { it.copy(fps = fps) }
        settings.edit().putInt("fps", fps).apply()
    }

    internal fun displayArea(model: InstrumentModel, defaultArea: OutputDisplayArea = model.defaultDisplayArea) =
        OutputDisplayArea.decode(settings.getString("output_area_${model.name}", null), defaultArea)
            .bounded(model.profile.width(), model.profile.height())

    internal fun previewDisplayArea(model: InstrumentModel, area: OutputDisplayArea) {
        if (state.value.model != model || !state.value.testPattern) return
        output?.previewCalibration(area.bounded(model.profile.width(), model.profile.height()))
    }

    internal fun saveDisplayArea(model: InstrumentModel, area: OutputDisplayArea) {
        if (state.value.model != model || output != null && !state.value.testPattern) return
        val bounded = area.bounded(model.profile.width(), model.profile.height())
        settings.edit().putString("output_area_${model.name}", bounded.encode()).apply()
        previewDisplayArea(model, bounded)
    }

    internal fun selectModel(model: InstrumentModel) {
        if (source != null || output != null || state.value.model == model) return
        settings.edit().putString("instrument_model", model.name).apply()
        mutableState.update { it.copy(model = model) }
        record("已切换仪表型号 · ${model.title}（${model.profile.width()}×${model.profile.height()}）")
    }

    internal fun selectDestination(destination: OutputDestination) {
        val previous = state.value
        if (previous.destination == destination || previous.outputSelectionLocked) return
        val picture = browser?.picture ?: when {
            previous.rideDashboard || dashboardRequested -> BrowserPicture.RIDE
            source != null && (autoOutput || (previous.outputRunning && !previous.testPattern)) -> BrowserPicture.CARLIFE
            else -> null
        }
        settings.edit().putString("output_destination", destination.name).apply()
        retainDashboard = picture == BrowserPicture.RIDE
        try {
            pauseOutput()
            mutableState.update { it.copy(destination = destination, browserStatus = "") }
            when (picture) {
                BrowserPicture.RIDE -> startRideDashboard()
                BrowserPicture.CARLIFE -> showCarLifeOutput()
                null -> Unit
            }
        } finally {
            retainDashboard = false
            releaseDashboardIfIdle()
        }
    }

    internal val currentCarLifeHost get() = source?.host

    internal fun startCarLife(host: LocalCarLifeHost, withOutput: Boolean = false): Boolean {
        if (source != null) return false
        if (state.value.testPattern) stopOutput()
        keepRunning(state.value.rideDashboard || browser?.picture == BrowserPicture.RIDE)
        autoOutput = withOutput && browser?.picture != BrowserPicture.RIDE && !state.value.rideDashboard
        val samsungBaidu = host == LocalCarLifeHost.BAIDU_CARLIFE && Build.MANUFACTURER.equals("samsung", ignoreCase = true)
        val model = state.value.model.takeIf { state.value.destination == OutputDestination.INSTRUMENT }
        val (width, height) = model?.let { it.carLifeCanvas(displayArea(it)) }
            ?: (InstrumentOutput.WIDTH to InstrumentOutput.HEIGHT)
        connectCarLifeSource(host, samsungBaidu, width, height)
        if (autoOutput) showCarLifeOutput()
        return true
    }

    private fun connectCarLifeSource(
        host: LocalCarLifeHost,
        retryStarterRestart: Boolean,
        requestedWidth: Int,
        requestedHeight: Int,
    ) {
        val session = CarLifeSession(state.value.fps, host, retryStarterRestart, requestedWidth, requestedHeight)
        source = session
        val connectTimeout = if (host == LocalCarLifeHost.VIVO_JOVI) 60_000L else 45_000L
        session.attach(previewSurface)
        mutableState.update { it.copy(carLifeRunning = true, carLifePictureReady = false,
            source = "等待 ${host.title} 启动 CarLife") }
        receiver.execute { session.link.connect(connectTimeout) }
        main.postDelayed({
            if (source === session && !session.hasPicture) {
                receiver.execute { session.link.requestKeyframe() }
            }
        }, connectTimeout + 5_000)
        main.postDelayed({
            if (source === session && !session.hasPicture) {
                finishSource(session, "等待 CarLife 首帧超时，请检查 ${host.title} 版本和连接界面")
            }
        }, connectTimeout + 30_000)
    }

    internal fun stopCarLife() {
        source?.let { finishSource(it, "CarLife 已停止") }
    }

    internal fun carLifeLaunchStatus(message: String) {
        if (source == null || state.value.carLifePictureReady) return
        mutableState.update { it.copy(source = message) }
        record(message)
    }

    private fun finishSource(session: CarLifeSession, message: String) {
        if (source !== session) return
        source = null
        autoOutput = false
        if (browser?.picture == BrowserPicture.CARLIFE) stopBrowser()
        if (!state.value.testPattern && !state.value.rideDashboard) {
            stopOutput()
            mutableState.update { it.copy(output = "投屏已停止") }
        }
        session.close()
        mutableState.update { it.copy(carLifeRunning = false, carLifePictureReady = false, source = message) }
        record(message)
        releaseForegroundIfIdle()
    }

    internal fun startRideDashboard() {
        autoOutput = false
        dashboardRequested = true
        if (state.value.destination == OutputDestination.BROWSER) {
            if (browser?.picture == BrowserPicture.RIDE) return
            if (browser != null) stopBrowser()
            startBrowser(BrowserPicture.RIDE)
        } else {
            stopOutput()
            if (route == null) {
                mutableState.update { it.copy(output = "等待连接雅迪仪表") }
            } else {
                startOutput(false, dashboard = true)
            }
        }
    }

    internal fun changeRideSettings(value: RideDashboardSettings) {
        val editor = settings.edit()
            .putString("ride_appearance", value.appearance.name)
            .putString("ride_font", value.dialFont.name)
            .putString("ride_layout", value.layout.name)
            .putString("ride_fusion", value.fusion.name)
            .putBoolean("ride_music", value.showMusic)
            .putBoolean("ride_auto_bms", value.autoBms)
        editor.putString("ride_theme", value.theme.name)
        value.nav.save(editor)
        value.track.save(editor)
        value.left.save(editor, "left")
        value.right.save(editor, "right")
        editor.apply()
        mutableState.update { it.copy(rideSettings = value) }
        dashboardFrame?.refreshSettings()
    }

    internal fun openRidePreview() {
        previewingDashboard = true
        rideDashboard().ensureLocation()
    }

    internal fun closeRidePreview() {
        previewingDashboard = false
        releaseDashboardIfIdle()
    }

    internal fun refreshRideLocation() {
        dashboardFrame?.ensureLocation()
    }

    internal fun drawRidePreview(canvas: Canvas) {
        dashboardFrame?.draw(canvas, phoneModel = state.value.model)
    }

    private fun rideDashboard(): YadeaRideDashboard =
        dashboardFrame ?: YadeaRideDashboard(this, { state.value.rideSettings },
            rideNavigation::onFix, rideNavigation::display,
            { if (bmsClient.isInitialized()) battery.freshReading() else null }).also {
            dashboardFrame = it
            it.refreshSettings()
        }

    private fun releaseDashboardIfIdle() {
        if (retainDashboard || previewingDashboard || state.value.rideDashboard || browser?.picture == BrowserPicture.RIDE) return
        dashboardFrame?.close()
        dashboardFrame = null
    }

    private fun startBrowser(picture: BrowserPicture) {
        if (state.value.destination != OutputDestination.BROWSER || browser != null ||
            (picture == BrowserPicture.CARLIFE && source == null)) return
        val address = yadeaWifi.localAddresses().firstOrNull()
        if (address == null) {
            mutableState.update { it.copy(browserStatus = "将手机和浏览器设备连接到同一 Wi-Fi") }
            return
        }
        val ride = picture == BrowserPicture.RIDE
        val model = state.value.model
        val profile = model.profile
        val frames = if (ride) rideDashboard().also { it.ensureLocation() }.asFrameSource(instrument = false)
            else preview.source(profile, displayArea(model, defaultArea = OutputDisplayArea()))
        try {
            val session = BrowserProjection(address, picture, frames, browserPath) { failed, message ->
                main.post {
                    if (browser === failed) stopBrowser(message)
                }
            }
            browser = session
            keepRunning(ride || state.value.rideDashboard)
            browserWakeLock = getSystemService(PowerManager::class.java)
                ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "YadaFlow:BrowserProjection")
                ?.apply { setReferenceCounted(false) }
            mutableState.update { it.copy(browserUrl = session.url, browserIp = address.hostAddress, browserPort = session.port,
                browserStatus = if (ride) "正在准备骑行表盘" else "等待 CarLife 画面",
                browserPicture = picture, browserViewers = 0) }
            updateVideoDecoder()
            session.start()
            browserTick.run()
            if (session.port != BrowserFrameServer.DEFAULT_PORT) {
                record("HTTP ${BrowserFrameServer.DEFAULT_PORT} 端口已占用 · 改用 ${session.port}")
            }
            record("浏览器投屏已启动 · ${picture.label} · HTTP ${session.port}")
        } catch (failure: Exception) {
            stopBrowser(if (failure is BindException) "无法绑定浏览器 HTTP 端口 · ${failure.message.orEmpty()}"
                else "无法启动浏览器输出 · ${failure.message.orEmpty()}")
        }
    }

    private fun closeBrowserResources() {
        main.removeCallbacks(browserTick)
        browser?.close()
        browser = null
        browserWakeLock?.takeIf { it.isHeld }?.release()
        browserWakeLock = null
        renewBrowserWakeAt = 0L
    }

    private fun stopBrowser(message: String = "") {
        closeBrowserResources()
        mutableState.update { it.copy(browserUrl = null, browserPort = null, browserStatus = message, browserPicture = null, browserViewers = 0) }
        if (message.isNotBlank()) record(message)
        updateVideoDecoder()
        releaseDashboardIfIdle()
        releaseForegroundIfIdle()
    }

    private fun updateVideoDecoder() {
        val current = state.value
        val instrumentNeedsVideo = current.destination == OutputDestination.INSTRUMENT &&
            !current.testPattern && !current.rideDashboard && (output != null || (autoOutput && route != null))
        source?.enableInstrument(instrumentNeedsVideo || browser?.picture == BrowserPicture.CARLIFE)
    }

    internal fun showCarLifeOutput() {
        if (source == null) return
        dashboardRequested = false
        autoOutput = true
        if (state.value.destination == OutputDestination.BROWSER) {
            if (browser?.picture == BrowserPicture.CARLIFE) return
            if (browser != null) stopBrowser()
            startBrowser(BrowserPicture.CARLIFE)
        } else {
            if (state.value.outputRunning && !state.value.rideDashboard && !state.value.testPattern) return
            stopOutput()
            watchYadeaWifi = true
            refreshYadeaRoute()
            if (output == null) {
                val status = if (route == null) "等待连接雅迪仪表" else "等待 CarLife 画面"
                mutableState.update { it.copy(output = status) }
            }
        }
    }

    internal fun startOutput(testPattern: Boolean, dashboard: Boolean = false) {
        val target = route ?: return
        if (state.value.destination != OutputDestination.INSTRUMENT ||
            (!testPattern && !dashboard && source?.hasPicture != true) || output != null) return
        if (testPattern) {
            autoOutput = false
            dashboardRequested = false
        }
        keepRunning(dashboard || browser?.picture == BrowserPicture.RIDE)
        lateinit var session: InstrumentOutput
        val model = state.value.model
        val profile = model.profile
        val area = displayArea(model)
        val sixInch = model == InstrumentModel.YADEA_6
        val insetCanvas = area.contentWidth(profile.width()) != profile.width() ||
            area.contentHeight(profile.height()) != profile.height()
        val videoScale = if (sixInch || insetCanvas) StreamProfile.Scale.FIT else profile.scale()
        var failed: String? = null
        val ride = if (dashboard) {
            val renderer = rideDashboard().also { it.ensureLocation() }
            val models = setOf(model, InstrumentModel.YADEA_6, InstrumentModel.YADEA_7)
            InstrumentRideFrameSource(model, models.associateWith { outputModel ->
                renderer.asFrameSource(
                    instrument = true,
                    outputModel = outputModel,
                    targetWidth = outputModel.profile.width(),
                    targetHeight = outputModel.profile.height(),
                    displayArea = displayArea(outputModel),
                )
            })
        } else null
        session = InstrumentOutput(
            target, profile, if (testPattern || dashboard) null else preview, area, videoScale, ride,
            onStatus = { status ->
                main.post {
                    if (output === session) mutableState.update { it.copy(output = status) }
                }
            },
            onLog = { message ->
                main.post {
                    if (output === session) {
                        if (message.contains("失败")) failed = message
                        record(message)
                    }
                }
            },
            onFinished = { reason ->
                main.post {
                    if (output === session) {
                        if (dashboard) dashboardRequested = false
                        if (reason != null || failed != null) autoOutput = false
                        val isConflict = reason?.contains("仪表已结束投屏") == true
                        if (isConflict) {
                            mutableState.update { it.copy(conflictMessage = reason, yadeaGateConfirmed = false) }
                        }
                        stopOutput(reason ?: failed ?: "仪表投屏会话已结束")
                    }
                }
            },
        )
        output = session
        mutableState.update { it.copy(
            outputRunning = true,
            testPattern = testPattern,
            rideDashboard = dashboard,
            conflictMessage = null,
            output = when {
                testPattern -> "正在发送动态测试图"
                dashboard -> "正在发送骑行表盘"
                else -> "等待 CarLife 画面"
            },
        ) }
        updateVideoDecoder()
        sender.execute { session.run() }
    }

    internal fun pauseOutput() {
        autoOutput = false
        dashboardRequested = false
        stopOutput()
        if (browser != null || state.value.browserStatus.isNotBlank()) stopBrowser()
        updateVideoDecoder()
    }

    private fun stopOutput(message: String = "投屏已停止") {
        val session = output ?: return
        output = null
        session.stop()
        mutableState.update { it.copy(outputRunning = false, testPattern = false, rideDashboard = false, output = message) }
        updateVideoDecoder()
        releaseDashboardIfIdle()
        releaseForegroundIfIdle()
    }

    internal fun attachPreview(surface: Surface) {
        previewSurface = surface
        source?.let { session ->
            session.attach(surface)
            receiver.execute { session.requestFrame() }
        }
    }

    internal fun detachPreview(surface: Surface) {
        if (previewSurface !== surface) return
        previewSurface = null
        source?.attach(null)
    }

    internal fun touch(action: Int, x: Float, y: Float): Boolean {
        val session = source ?: return false
        val width = session.link.canvasWidth
        val height = session.link.canvasHeight
        if (!session.hasPicture || width <= 0 || height <= 0) return false
        return session.link.touch(action, (x * width).toInt(), (y * height).toInt())
    }

    internal fun record(message: String) {
        if (message.isBlank()) return
        android.util.Log.i("CarWithin", message)
        val now = LocalDateTime.now()
        val line = ConnectionLogs.format(now, message)
        connectionLogs.append(now, line)
        mutableState.update { it.copy(logs = (listOf(line) + it.logs).take(30)) }
    }

    private fun keepRunning(dashboard: Boolean = false) {
        val location = dashboard && checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        if (foreground && foregroundLocation == location) return
        if (!foreground) startService(Intent(this, ProjectionService::class.java))
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 0, Intent(this, ProjectionService::class.java).setAction(STOP), PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_menu_slideshow)
            .setContentTitle("YadaFlow")
            .setContentText(if (browser != null) "浏览器投屏正在后台运行" else "车联会话运行中")
            .setContentIntent(open)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, "停止", stop).build())
            .build()
        if (Build.VERSION.SDK_INT >= 29) {
            val base = if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0
            val type = base or if (location) ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION else 0
            startForeground(1, notification, type)
        } else startForeground(1, notification)
        foreground = true
        foregroundLocation = location
    }

    private fun releaseForegroundIfIdle() {
        if (source == null && output == null && browser == null && !dashboardRequested && foreground) {
            foreground = false
            foregroundLocation = false
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    override fun onDestroy() {
        rideScope.cancel()
        if (bmsClient.isInitialized()) battery.close()
        closeBrowserResources()
        dashboardFrame?.close()
        output?.stop()
        output = null
        val session = source
        source = null
        session?.close()
        usingDirect = false
        p2p?.close()
        yadeaWifi.close()
        receiver.shutdownNow()
        sender.shutdown()
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private inner class CarLifeSession(
        fps: Int,
        val host: LocalCarLifeHost,
        private val retryStarterRestart: Boolean,
        private val requestedWidth: Int,
        private val requestedHeight: Int,
    ) : CarLifeLink.Callback, H264Decoder.Listener {
        private var width = requestedWidth
        private var height = requestedHeight
        val link = CarLifeLink(this, width, height, fps)
        private val surfaceDecoder = SurfaceAvcDecoder(main)
        private var instrumentDecoder: H264Decoder? = null
        private var instrumentWaitingForKey = false
        @Volatile private var videoRecoveryStarted: Long? = null
        private var lastVideoErrorLog: Long? = null
        private var sps: ByteArray? = null
        private var pps: ByteArray? = null
        private var received = 0L
        private var lastReceived = 0L
        private var lastRendered = 0L
        private var lastRequested = 0L
        private var lastPts = 0L
        private var lastReport = 0L
        private var closed = false
        @Volatile var hasPicture = false
            private set

        override fun onState(message: String) = dispatch {
            if (!message.startsWith("等待手机端监听（")) {
                mutableState.update { it.copy(source = message) }
            }
            record(message)
        }

        @Synchronized
        override fun onVideoInit(width: Int, height: Int, fps: Int) {
            if (width !in 16..3840 || height !in 16..2160) {
                dispatch { finishSource(this, "收到不支持的 CarLife 画布 " + width + "×" + height) }
                return
            }
            this.width = width
            this.height = height
            dispatch { mutableState.update { it.copy(width = width, height = height) } }
            onState("CarLife 已协商 " + width + "×" + height + " · " + fps + " FPS，等待画面")
        }

        @Synchronized
        override fun onVideoFrame(data: ByteArray, timestampSec: Long) {
            if (closed) return
            val bytes = try {
                Avc.annexB(data)
            } catch (error: IllegalArgumentException) {
                recoverVideo(error.message.orEmpty(), data.size)
                return
            }
            if (bytes.isEmpty()) return
            try {
                lastPts = maxOf(lastPts + 1, SystemClock.elapsedRealtimeNanos() / 1000)
                received++
                val key = Avc.hasNal(bytes, 5)
                sps = Avc.parameterSet(bytes, 7) ?: sps
                pps = Avc.parameterSet(bytes, 8) ?: pps
                val completeKey = key && sps != null && pps != null
                if (videoRecoveryStarted != null) {
                    if (!completeKey) {
                        requestRecoveryKeyframe(SystemClock.elapsedRealtime())
                        return
                    }
                    videoRecoveryStarted = null
                    dispatch { record("CarLife 视频已恢复 · 收到完整关键帧") }
                }
                if (completeKey && !hasPicture) {
                    hasPicture = true
                    dispatch {
                        mutableState.update { it.copy(carLifePictureReady = true) }
                        record("CarLife 已接收首个完整关键帧")
                        if (autoOutput && state.value.destination == OutputDestination.INSTRUMENT) startOutput(false)
                    }
                }
                surfaceDecoder.feed(bytes, key, sps, pps, lastPts, width, height)
                feedInstrument(bytes, key)
                report()
            } catch (error: Exception) {
                dispatch { finishSource(this, "CarLife 视频解码失败 · " + error.message) }
            }
        }

        private fun recoverVideo(message: String, size: Int) {
            val now = SystemClock.elapsedRealtime()
            if (videoRecoveryStarted == null) {
                videoRecoveryStarted = now
                runCatching { surfaceDecoder.closeCodec() }
                instrumentWaitingForKey = instrumentDecoder != null
                dispatch { mutableState.update { it.copy(source = "正在等待 CarLife 关键帧") } }
                main.postDelayed({
                    if (source === this && videoRecoveryStarted == now) {
                        finishSource(this, "CarLife 视频恢复超时，未收到完整关键帧")
                    }
                }, 12_000L)
            }
            val previous = lastVideoErrorLog
            if (previous == null || now - previous >= 3000) {
                lastVideoErrorLog = now
                dispatch { record("CarLife 已跳过异常视频帧 · $message · ${size}B · 正在请求关键帧") }
            }
            requestRecoveryKeyframe(now)
        }

        private fun requestRecoveryKeyframe(now: Long) {
            if (lastRequested == 0L || now - lastRequested >= 3000) {
                lastRequested = now
                receiver.execute { requestFrame() }
            }
        }

        private val startedAt = SystemClock.elapsedRealtime()

        override fun onClosed(reason: String) = dispatch {
            if (retryStarterRestart && !hasPicture && SystemClock.elapsedRealtime() - startedAt < 15_000 &&
                reason.startsWith("视频通道断开")) {
                record("百度 CarLife+ 启动后重置连接，正在重连一次")
                close()
                connectCarLifeSource(host, false, requestedWidth, requestedHeight)
            } else {
                finishSource(this, reason)
            }
        }
        override fun onDecoderReady(width: Int, height: Int) = Unit
        override fun onDecoderError(message: String) = dispatch {
            stopOutput("仪表转码失败 · " + message)
            record(message)
        }

        override fun onBitmap(bitmap: Bitmap) = preview.update(bitmap)
        override fun onFrameRendered(totalFrames: Long, luminance: Int) = Unit

        @Synchronized
        fun attach(surface: Surface?) {
            if (!closed) surfaceDecoder.attach(surface)
        }

        fun requestFrame() {
            if (!link.isClosed) link.requestKeyframe()
        }

        @Synchronized
        fun enableInstrument(enabled: Boolean) {
            if ((instrumentDecoder != null) == enabled) return
            instrumentDecoder?.release()
            instrumentDecoder = if (enabled) H264Decoder(this) else null
            instrumentWaitingForKey = enabled
            preview.clear()
            if (enabled) receiver.execute { requestFrame() }
        }

        private fun feedInstrument(bytes: ByteArray, key: Boolean) {
            val decoder = instrumentDecoder ?: return
            var frame = bytes
            if (instrumentWaitingForKey) {
                if (!key) return
                val serial = sps ?: return
                val picture = pps ?: return
                frame = Avc.join(Avc.join(serial, picture), bytes)
                instrumentWaitingForKey = false
            }
            decoder.feed(frame, 0, frame.size, lastPts, width, height)
        }

        private fun report() {
            val now = SystemClock.elapsedRealtime()
            if (lastReport == 0L) {
                lastReport = now
                return
            }
            val duration = now - lastReport
            if (duration < 1000) return
            val rendered = surfaceDecoder.framesRendered
            val actualWidth = surfaceDecoder.width.takeIf { it > 0 } ?: width
            val actualHeight = surfaceDecoder.height.takeIf { it > 0 } ?: height
            val description = String.format(
                java.util.Locale.ROOT,
                "CarLife %d×%d · 接收 %.1f / 预览 %.1f FPS",
                actualWidth, actualHeight,
                (received - lastReceived) * 1000.0 / duration,
                (rendered - lastRendered) * 1000.0 / duration,
            )
            lastReport = now
            lastReceived = received
            lastRendered = rendered
            android.util.Log.i("CarWithinPreview", description + " · 解码输入丢帧 " + surfaceDecoder.dropped)
            dispatch { mutableState.update { it.copy(source = description, width = actualWidth, height = actualHeight) } }
            if (surfaceDecoder.needsKeyFrame && now - lastRequested >= 3000) {
                lastRequested = now
                receiver.execute { requestFrame() }
            }
        }

        private fun dispatch(block: () -> Unit) {
            main.post { if (source === this) block() }
        }

        @Synchronized
        fun close() {
            closed = true
            link.stop()
            surfaceDecoder.closeCodec()
            instrumentDecoder?.release()
            instrumentDecoder = null
            preview.clear()
        }
    }

    companion object {
        private const val CHANNEL = "projection"
        private const val STOP = "com.example.carwithin.STOP_PROJECTION"
    }
}
