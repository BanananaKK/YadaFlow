package com.example.carwithin

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
internal fun HomeCard(content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(20.dp)
    Column(
        Modifier.fillMaxWidth().clip(shape).background(MaterialTheme.colorScheme.surface)
            .border(0.5.dp, MaterialTheme.colorScheme.outlineVariant, shape)
            .padding(horizontal = 16.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
        content = content,
    )
}

@Composable
internal fun StatusBadge(label: String, dotColor: Color, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(999.dp)
    Row(
        modifier.clip(shape).background(dotColor.copy(alpha = 0.13f))
            .padding(horizontal = 10.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(7.dp).background(dotColor, CircleShape))
        Text(label, color = dotColor, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, lineHeight = 15.sp)
    }
}

@Composable
internal fun ConflictAlertBanner(
    onOpenYadeaInfo: (() -> Unit)?,
    onDismiss: () -> Unit,
) {
    val dark = isSystemInDarkTheme()
    val accent = if (dark) Color(0xFFFBBF24) else Color(0xFFD97706)
    val bg = if (dark) Color(0xFF2B2010) else Color(0xFFFFFBEB)
    val border = accent.copy(alpha = if (dark) 0.45f else 0.35f)
    val shape = RoundedCornerShape(18.dp)
    Column(
        Modifier.fillMaxWidth().clip(shape).background(bg).border(1.dp, border, shape)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Warning, null, Modifier.size(18.dp), tint = accent)
            Text("仪表主动断开 · 疑似雅迪智行占用", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = accent)
        }
        Text(
            "为防止仪表反复闪屏，已停止自动重连。请先退出「雅迪智行」的导航或投屏（或上滑关闭其后台），再重新启动。",
            fontSize = 12.5.sp,
            lineHeight = 18.sp,
            color = MaterialTheme.colorScheme.onSurface,
        )
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)) {
            if (onOpenYadeaInfo != null) {
                TextButton(onClick = onOpenYadeaInfo) {
                    Text("去强行停止雅迪智行", color = accent, fontWeight = FontWeight.SemiBold, fontSize = 12.5.sp)
                }
            }
            TextButton(onClick = onDismiss) {
                Text("我知道了", fontSize = 12.5.sp)
            }
        }
    }
}

@Composable
internal fun YadaAction(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier.fillMaxWidth(),
    icon: ImageVector? = null,
    strong: Boolean = false,
    homePrimary: Boolean = false,
    destructive: Boolean = false,
    compact: Boolean = false,
    enabled: Boolean = true,
) {
    val colors = MaterialTheme.colorScheme
    val dark = isSystemInDarkTheme()
    val danger = Color(0xFFEF4444)
    val foreground = when {
        destructive -> Color.White
        homePrimary -> if (dark) Color(0xFF0A0D12) else Color.White
        strong -> Color.White
        else -> colors.primary
    }
    val background = when {
        destructive -> danger
        homePrimary -> if (dark) Color(0xFFF8FAFC) else Color(0xFF0F172A)
        strong -> colors.primary
        else -> colors.primary.copy(alpha = if (dark) 0.18f else 0.10f)
    }
    val shape = RoundedCornerShape(if (compact) 10.dp else if (strong || homePrimary || destructive) 14.dp else 12.dp)
    Row(
        modifier.alpha(if (enabled) 1f else 0.45f).clip(shape).background(background)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .heightIn(min = if (compact) 34.dp else if (strong || homePrimary || destructive) 50.dp else 44.dp)
            .padding(horizontal = if (compact) 12.dp else 16.dp, vertical = if (compact) 6.dp else 9.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) Icon(icon, null, Modifier.size(17.dp), tint = foreground)
        Text(label, color = foreground, fontSize = if (compact) 12.5.sp else if (strong || homePrimary || destructive) 15.5.sp else 14.5.sp,
            fontWeight = if (homePrimary || destructive || strong) FontWeight.Bold else FontWeight.SemiBold,
            lineHeight = if (compact) 16.sp else 20.sp, textAlign = TextAlign.Center)
    }
}

@Composable
internal fun <T> YadaSegments(
    items: List<T>,
    selection: T,
    label: (T) -> String,
    enabled: Boolean = true,
    itemEnabled: (T) -> Boolean = { true },
    onSelect: (T) -> Unit,
) {
    val dark = isSystemInDarkTheme()
    val track = if (dark) Color(0xFF1C2331) else Color(0xFFE8EDF5)
    val active = if (dark) Color(0xFF2D3748) else Color.White
    Row(
        Modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.45f)
            .clip(RoundedCornerShape(12.dp)).background(track).padding(3.dp).selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        items.forEach { item ->
            val selected = selection == item
            val shape = RoundedCornerShape(9.dp)
            val background = if (selected) Modifier.shadow(if (dark) 0.dp else 1.dp, shape)
                .background(active, shape) else Modifier
            Box(
                Modifier.weight(1f).heightIn(min = 36.dp).then(background).clip(shape)
                    .selectable(selected, enabled = enabled && itemEnabled(item), role = Role.Tab) { onSelect(item) }
                    .padding(horizontal = 6.dp, vertical = 7.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(label(item), fontSize = 13.sp, lineHeight = 17.sp, textAlign = TextAlign.Center,
                    color = if (selected) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                    modifier = Modifier.alpha(if (itemEnabled(item)) 1f else 0.42f))
            }
        }
    }
}

