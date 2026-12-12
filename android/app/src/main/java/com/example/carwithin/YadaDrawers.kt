package com.example.carwithin

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.KeyboardArrowUp
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

internal enum class CastMode(val title: String, val subtitle: String) {
    CARLIFE("本机 CarLife", "高德/百度导航与音乐"),
    RIDE("M Power 表盘", "大字时速与运动仪表"),
}

internal enum class HomeStage(val badge: String) {
    DISCONNECTED("未连接"),
    READY_TO_HANDSHAKE("待握手"),
    CONNECTED("已连接仪表"),
    CASTING("投屏中"),
}

internal fun resolveHomeStage(state: ProjectionState): HomeStage {
    if (state.destination == OutputDestination.BROWSER) {
        return when {
            state.browserUrl != null -> HomeStage.CASTING
            state.browserIp != null -> HomeStage.CONNECTED
            else -> HomeStage.DISCONNECTED
        }
    }
    return when {
        state.outputRunning -> HomeStage.CASTING
        state.connected -> HomeStage.CONNECTED
        state.yadeaWifiDetected -> HomeStage.READY_TO_HANDSHAKE
        else -> HomeStage.DISCONNECTED
    }
}

internal data class AmapKeyValidation(val normalized: String, val error: String? = null) {
    val valid: Boolean get() = error == null
}

private val AMAP_KEY_REGEX = Regex("^[a-fA-F0-9]{32}$")

internal fun validateAmapWebKey(raw: String): AmapKeyValidation {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) {
        return AmapKeyValidation("", "请输入 32 位高德 Web 服务 Key")
    }
    if (trimmed.length != 32) {
        return AmapKeyValidation(trimmed, "长度应为 32 位，当前为 ${trimmed.length} 位（请确认是否多复制了空格或漏字）")
    }
    if (!AMAP_KEY_REGEX.matches(trimmed)) {
        return AmapKeyValidation(trimmed, "Key 仅包含数字 0-9 和字母 a-f，请检查是否复制错误")
    }
    return AmapKeyValidation(trimmed, null)
}

@Composable
internal fun Stage4ExitHintBanner(
    onOpenYadeaInfo: (() -> Unit)?,
    onDismiss: () -> Unit,
) {
    val dark = isSystemInDarkTheme()
    val accent = if (dark) Color(0xFF34D399) else Color(0xFF059669)
    val bg = if (dark) Color(0xFF0D2820) else Color(0xFFECFDF5)
    val border = accent.copy(alpha = if (dark) 0.45f else 0.32f)
    val shape = RoundedCornerShape(18.dp)
    Column(
        Modifier.fillMaxWidth().clip(shape).background(bg).border(1.dp, border, shape)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.CheckCircle, null, Modifier.size(18.dp), tint = accent)
            Text(
                "画面已上屏，现在可以划掉雅迪智行后台",
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
                color = accent,
            )
        }
        Text(
            "投屏成功后彻底关闭「雅迪智行」后台，可防止两个 App 抢占仪表导致闪屏回退。",
            fontSize = 12.5.sp,
            lineHeight = 18.sp,
            color = MaterialTheme.colorScheme.onSurface,
        )
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)) {
            if (onOpenYadeaInfo != null) {
                TextButton(onClick = onOpenYadeaInfo) {
                    Text("打开应用信息去强行停止", color = accent, fontWeight = FontWeight.SemiBold, fontSize = 12.5.sp)
                }
            }
            TextButton(onClick = onDismiss) {
                Text("我知道了", fontSize = 12.5.sp)
            }
        }
    }
}

@Composable
internal fun QuickStepsDialog(onDismiss: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val steps = listOf(
        "1. 优先扫描 WLAN 直连仪表" to "打开仪表投屏等待界面，在 YadaFlow 首页直接点击「扫描 WLAN 直连」并选择搜到的仪表。",
        "2. 备用：使用已加入的仪表 Wi-Fi" to "若直连搜不到，可先用「雅迪智行」开启投屏连上仪表 Wi-Fi（此时不划掉智行），再点「使用已加入 Wi-Fi」握手。",
        "3. 二选一启动投屏画面" to "在「本机 CarLife」和「M Power 表盘」中任选其一，点击底部主按钮开始投屏。",
        "4. 上屏后再划掉雅迪智行" to "确认仪表出现画面后，若此前打开过「雅迪智行」，上滑彻底划掉其后台，避免抢连闪屏。",
    )
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("4 步快速上手", fontSize = 18.sp, fontWeight = FontWeight.Bold) },
        text = {
            Column(
                Modifier.heightIn(max = 380.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                steps.forEach { (title, body) ->
                    Column(
                        Modifier.fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(colors.surfaceVariant)
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Text(title, fontSize = 13.5.sp, fontWeight = FontWeight.Bold, color = colors.onSurface)
                        Text(body, fontSize = 12.5.sp, lineHeight = 18.sp, color = colors.onSurfaceVariant)
                    }
                }
            }
        },
        confirmButton = {
            YadaAction("我知道了", onDismiss, strong = true)
        },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ConnectionMethodSheet(
    state: ProjectionState,
    hasNetworkPermission: Boolean,
    onDismiss: () -> Unit,
    onOpenWifiSettings: () -> Unit,
    onUseJoinedWifi: () -> Unit,
    onDisconnect: () -> Unit,
    onScanDirect: () -> Unit,
    onConnectPeer: (Target) -> Unit,
    onSaveInstrumentIp: (String) -> Boolean,
) {
    val colors = MaterialTheme.colorScheme
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var fallbackExpanded by remember {
        mutableStateOf((state.connected && !state.usingDirect) || state.yadeaWifiDetected || state.instrumentIp.isNotBlank())
    }
    var ipInput by remember(state.instrumentIp) { mutableStateOf(state.instrumentIp) }
    var ipError by remember { mutableStateOf(false) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.background,
        shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
    ) {
        Column(
            Modifier.fillMaxWidth().navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("连接仪表方式", fontSize = 19.sp, fontWeight = FontWeight.Bold)
                StatusBadge(
                    label = when {
                        state.connected -> "已连接"
                        state.connecting -> "连接中"
                        state.yadeaWifiDetected -> "待握手"
                        else -> "未连接"
                    },
                    dotColor = when {
                        state.connected -> Color(0xFF10B981)
                        state.connecting || state.yadeaWifiDetected -> Color(0xFFF59E0B)
                        else -> Color(0xFF64748B)
                    },
                )
            }

            // 1. Top Network Diagnostic Bar
            HomeCard {
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("实时网络诊断", fontSize = 14.sp, fontWeight = FontWeight.Bold)
                    YadaAction("系统 Wi-Fi 设置", onOpenWifiSettings, modifier = Modifier, compact = true)
                }
                DiagnosticLine(
                    label = "当前 Wi-Fi",
                    value = when {
                        state.wifiSsid.isNotBlank() -> state.wifiSsid
                        state.hasWifi && !hasNetworkPermission -> "已连 Wi-Fi（未授定位，无法读取名称）"
                        state.hasWifi -> "已连接 Wi-Fi"
                        else -> "未连接 Wi-Fi"
                    },
                    ok = state.hasWifi,
                )
                DiagnosticLine(
                    label = "雅迪网段识别",
                    value = if (state.yadeaWifiDetected) "已识别仪表热点/网段" else "未识别到雅迪网段",
                    ok = state.yadeaWifiDetected,
                )
                DiagnosticLine(
                    label = "定位 / 附近 Wi-Fi 权限",
                    value = if (hasNetworkPermission) "已授予" else "未授予（仅直连与名称识别需要）",
                    ok = hasNetworkPermission,
                )
            }

            // 2. Priority 1 (Expanded by default): Scan WLAN Direct
            HomeCard {
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("扫描 WLAN 直连", fontSize = 16.sp, fontWeight = FontWeight.Bold)
                    PillTag("推荐 · 优先", Color(0xFF10B981))
                }
                Text(
                    "直接搜索附近的雅迪仪表并建立直连，无需反复切换系统 Wi-Fi。",
                    fontSize = 12.5.sp,
                    lineHeight = 18.sp,
                    color = colors.onSurfaceVariant,
                )
                if (state.connected && state.usingDirect) {
                    YadaAction("断开当前 WLAN 直连", onDisconnect, icon = Icons.Outlined.Close, destructive = true)
                } else {
                    YadaAction(
                        label = if (state.connecting) "正在搜索 WLAN 直连仪表…" else "扫描 WLAN 直连",
                        onClick = onScanDirect,
                        icon = Icons.Outlined.Search,
                        strong = true,
                        enabled = !state.connecting,
                    )
                    if (state.directPeers.isNotEmpty()) {
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text("点击下方设备立即连接：", fontSize = 12.sp, color = colors.onSurfaceVariant)
                            state.directPeers.forEach { peer ->
                                Row(
                                    Modifier.fillMaxWidth()
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(colors.surfaceVariant)
                                        .clickable {
                                            onConnectPeer(peer)
                                            onDismiss()
                                        }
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
                }
            }

            // 3. Priority 2 (Collapsed by default): Joined Yadea Wi-Fi / Manual IP
            HomeCard {
                Row(
                    Modifier.fillMaxWidth().clickable { fallbackExpanded = !fallbackExpanded },
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text("使用已加入的仪表 Wi-Fi / 手动 IP", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                            PillTag("备用", Color(0xFF64748B))
                        }
                        Text(
                            "通过雅迪智行连上仪表 Wi-Fi 或需手动指定 IP 时使用",
                            fontSize = 12.sp,
                            color = colors.onSurfaceVariant,
                        )
                    }
                    Icon(
                        if (fallbackExpanded) Icons.Outlined.KeyboardArrowUp else Icons.Outlined.KeyboardArrowDown,
                        contentDescription = null,
                        tint = colors.onSurfaceVariant,
                    )
                }
                AnimatedVisibility(visible = fallbackExpanded) {
                    Column(
                        Modifier.fillMaxWidth().padding(top = 6.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        HorizontalDivider(thickness = 0.5.dp, color = colors.outlineVariant)
                        Column(
                            Modifier.fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(colors.surfaceVariant)
                                .padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Text("1. 先打开「雅迪智行」投屏连上车机 Wi-Fi（暂不划掉智行）。", fontSize = 12.5.sp, lineHeight = 18.sp)
                            Text("2. 点击下方按钮一键握手；投屏上屏后再划掉雅迪智行。", fontSize = 12.5.sp, lineHeight = 18.sp)
                        }
                        if (state.connected && !state.usingDirect) {
                            YadaAction("断开当前仪表连接", onDisconnect, icon = Icons.Outlined.Close, destructive = true)
                        } else {
                            YadaAction(
                                label = if (state.yadeaWifiDetected) "使用已加入的仪表 Wi-Fi（已检测到热点）" else "使用已加入的仪表 Wi-Fi 连接",
                                onClick = {
                                    onUseJoinedWifi()
                                    onDismiss()
                                },
                            )
                        }
                        HorizontalDivider(thickness = 0.5.dp, color = colors.outlineVariant)
                        Text("手动指定仪表 IP（留空则自动识别网关）", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        OutlinedTextField(
                            value = ipInput,
                            onValueChange = { ipInput = it; ipError = false },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            enabled = !state.outputRunning,
                            isError = ipError,
                            label = { Text("IPv4 地址，例如 192.168.7.1") },
                            supportingText = {
                                Text(
                                    when {
                                        ipError -> "请输入有效的 IPv4 地址"
                                        state.outputRunning -> "投屏进行中，需先停止投屏再修改 IP"
                                        else -> "留空并保存即恢复自动网关识别"
                                    },
                                )
                            },
                        )
                        YadaAction(
                            label = "保存仪表 IP",
                            onClick = {
                                if (onSaveInstrumentIp(ipInput)) {
                                    ipError = false
                                    onDismiss()
                                } else {
                                    ipError = true
                                }
                            },
                            enabled = !state.outputRunning,
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AmapKeySheet(
    hasKey: Boolean,
    onDismiss: () -> Unit,
    onCopyConsoleUrl: () -> Unit,
    onSaveKey: (String) -> Unit,
    onDeleteKey: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var rawKey by remember { mutableStateOf("") }
    var errorText by remember { mutableStateOf<String?>(null) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.background,
        shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
    ) {
        Column(
            Modifier.fillMaxWidth().navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("高德骑行导航 Web 服务 Key", fontSize = 18.sp, fontWeight = FontWeight.Bold)
                StatusBadge(
                    label = if (hasKey) "已配置" else "未配置",
                    dotColor = if (hasKey) Color(0xFF10B981) else Color(0xFFF59E0B),
                )
            }

            // Dual-device tip + One-tap copy URL
            HomeCard {
                Text("建议用电脑浏览器打开，手机对着看步骤操作最快", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = colors.primary)
                Row(
                    Modifier.fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(colors.surfaceVariant)
                        .padding(horizontal = 12.dp, vertical = 9.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        "https://console.amap.com",
                        Modifier.weight(1f),
                        fontSize = 13.5.sp,
                        fontFamily = FontFamily.Monospace,
                        fontWeight = FontWeight.SemiBold,
                    )
                    YadaAction("复制网址", onCopyConsoleUrl, modifier = Modifier, compact = true)
                }
            }

            // 5-step anti-pitfall guide
            HomeCard {
                Text("5 步免费申请教程", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                StepItem(1, "电脑打开高德开放平台，登录并免费注册认证为「个人开发者」。", highlight = false)
                StepItem(2, "左侧菜单点击「应用管理」→「我的应用」。", highlight = false)
                StepItem(3, "点击右上角蓝色按钮「创建新应用」，应用名称随便填（如 YadaFlow）。", highlight = false)
                StepItem(
                    4,
                    "点击右上角「添加 Key」，服务平台务必选择「Web 服务」（切勿选 Android 平台或 Web 端 JS API）。",
                    highlight = true,
                )
                StepItem(5, "创建后在列表 Key 一栏复制 32 位字符串，粘贴到下方输入框保存。", highlight = false)
            }

            // Input & Validation
            HomeCard {
                OutlinedTextField(
                    value = rawKey,
                    onValueChange = {
                        rawKey = it
                        errorText = null
                    },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    isError = errorText != null,
                    label = { Text(if (hasKey) "输入新的 32 位 Key（覆盖现有）" else "粘贴 32 位 Web 服务 Key") },
                    supportingText = {
                        Text(errorText ?: "仅保存在本机，自动去除首尾空格并校验 32 位十六进制格式")
                    },
                )
                YadaAction(
                    label = "保存 Key",
                    onClick = {
                        val checked = validateAmapWebKey(rawKey)
                        if (checked.valid) {
                            onSaveKey(checked.normalized)
                            onDismiss()
                        } else {
                            errorText = checked.error
                        }
                    },
                    strong = true,
                )
                if (hasKey) {
                    TextButton(
                        onClick = {
                            onDeleteKey()
                            onDismiss()
                        },
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Text("删除当前已保存的 Key", color = Color(0xFFEF4444), fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun MusicPermissionSheet(
    showMusicEnabled: Boolean,
    hasNotificationAccess: Boolean,
    onToggleShowMusic: (Boolean) -> Unit,
    onOpenNotificationSettings: () -> Unit,
    onOpenAppDetails: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val dark = isSystemInDarkTheme()
    val warnAccent = if (dark) Color(0xFFFBBF24) else Color(0xFFD97706)
    val warnBg = if (dark) Color(0xFF2B2010) else Color(0xFFFFFBEB)

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.background,
        shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp),
    ) {
        Column(
            Modifier.fillMaxWidth().navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text("表盘音乐显示 · 3 项权限自检", fontSize = 18.sp, fontWeight = FontWeight.Bold)

            // Check 1: App toggle
            HomeCard {
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("1. 开启「在表盘显示歌曲」", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                        Text("开启后才会在 M Power 仪表盘同步曲名与歌手", fontSize = 12.5.sp, color = colors.onSurfaceVariant)
                    }
                    Switch(checked = showMusicEnabled, onCheckedChange = onToggleShowMusic)
                }
            }

            // Check 2: Notification Listener Permission
            HomeCard {
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("2. 授予「通知访问权限」", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                    StatusBadge(
                        label = if (hasNotificationAccess) "已开启" else "未开启",
                        dotColor = if (hasNotificationAccess) Color(0xFF10B981) else Color(0xFFEF4444),
                    )
                }
                Text(
                    if (hasNotificationAccess) "系统通知使用权已就绪，可读取正在播放的媒体会话。"
                    else "未授予此权限时，表盘无法获取任何播放器歌名。请在跳转后的列表中找到 YadaFlow 并打开开关。",
                    fontSize = 12.5.sp,
                    lineHeight = 18.sp,
                    color = colors.onSurfaceVariant,
                )
                if (!hasNotificationAccess) {
                    YadaAction("去开启通知访问权限", onOpenNotificationSettings, icon = Icons.Outlined.Settings, strong = true)
                } else {
                    YadaAction("检查系统通知访问设置", onOpenNotificationSettings, icon = Icons.Outlined.Settings)
                }
            }

            // Check 3: Chinese OEM "Read Installed Apps" highlight
            Column(
                Modifier.fillMaxWidth()
                    .clip(RoundedCornerShape(20.dp))
                    .background(warnBg)
                    .border(1.dp, warnAccent.copy(alpha = 0.42f), RoundedCornerShape(20.dp))
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Outlined.Warning, null, Modifier.size(18.dp), tint = warnAccent)
                    Text("3. 开启「读取应用列表」权限（国产机型必看）", fontSize = 14.5.sp, fontWeight = FontWeight.Bold, color = warnAccent)
                }
                Text(
                    "小米 / 红米 / OPPO / vivo 默认禁止此权限，会导致表盘一直不显示歌名或歌词。",
                    fontSize = 12.5.sp,
                    lineHeight = 18.sp,
                    color = colors.onSurface,
                )
                Box(
                    Modifier.fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(colors.surface.copy(alpha = 0.72f))
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                ) {
                    Text(
                        "路径：应用信息 → 权限管理 → 读取应用列表 → 始终允许",
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = colors.onSurface,
                    )
                }
                YadaAction("打开本应用系统详情页", onOpenAppDetails, icon = Icons.Outlined.Settings, strong = true)
            }

            // Footer player hint
            Row(
                Modifier.fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(colors.surfaceVariant)
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.Top,
            ) {
                Icon(Icons.Outlined.Info, null, Modifier.size(16.dp).padding(top = 2.dp), tint = colors.onSurfaceVariant)
                Text(
                    "需使用提供 Android 媒体会话信息的播放器（如 QQ 音乐、网易云音乐、汽水音乐等）。权限开启后，在播放器中切歌一次即可刷新表盘显示。",
                    fontSize = 12.sp,
                    lineHeight = 17.sp,
                    color = colors.onSurfaceVariant,
                )
            }
            Spacer(Modifier.height(4.dp))
        }
    }
}

@Composable
private fun DiagnosticLine(label: String, value: String, ok: Boolean) {
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, fontSize = 13.sp, color = colors.onSurfaceVariant)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(6.dp).background(if (ok) Color(0xFF10B981) else Color(0xFFF59E0B), CircleShape))
            Text(value, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = colors.onSurface)
        }
    }
}

@Composable
private fun PillTag(text: String, color: Color) {
    Box(
        Modifier.clip(RoundedCornerShape(999.dp))
            .background(color.copy(alpha = 0.14f))
            .padding(horizontal = 9.dp, vertical = 3.dp),
    ) {
        Text(text, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = color)
    }
}

@Composable
private fun StepItem(index: Int, text: String, highlight: Boolean) {
    val colors = MaterialTheme.colorScheme
    val dark = isSystemInDarkTheme()
    val highlightBg = if (dark) Color(0xFF2B2010) else Color(0xFFFFFBEB)
    val highlightColor = if (dark) Color(0xFFFBBF24) else Color(0xFFD97706)
    Row(
        Modifier.fillMaxWidth()
            .then(
                if (highlight) Modifier.clip(RoundedCornerShape(12.dp))
                    .background(highlightBg)
                    .border(1.dp, highlightColor.copy(alpha = 0.4f), RoundedCornerShape(12.dp))
                    .padding(10.dp)
                else Modifier.padding(horizontal = 2.dp, vertical = 2.dp),
            ),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.Top,
    ) {
        Box(
            Modifier.size(22.dp)
                .background(if (highlight) highlightColor else colors.primary.copy(alpha = 0.14f), CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                "$index",
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold,
                color = if (highlight) Color.White else colors.primary,
            )
        }
        Text(
            text,
            Modifier.weight(1f),
            fontSize = 13.sp,
            lineHeight = 19.sp,
            fontWeight = if (highlight) FontWeight.SemiBold else FontWeight.Normal,
            color = if (highlight) colors.onSurface else colors.onSurfaceVariant,
        )
    }
}
