package com.example.carwithin

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.vectorResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
internal fun RideDisplayControls(config: RideDashboardSettings, update: (RideDashboardSettings) -> Unit) {
    RidePhoneGroup("表盘设置") {
        RideSegmentRow("外观", R.drawable.ic_yada_appearance, Color(0xFF6366F1)) {
            YadaSegments(RideAppearance.entries, config.appearance, RideAppearance::label) {
                update(config.copy(appearance = it))
            }
        }
        RideHairline()
        RideSegmentRow("测速平滑", R.drawable.ic_yada_dial, Color(0xFF06B6D4)) {
            YadaSegments(RideSpeedFusion.entries, config.fusion, RideSpeedFusion::label) {
                update(config.copy(fusion = it))
            }
        }
        RideHairline()
        RideMenuRow("圆盘字体", R.drawable.ic_yada_type, Color(0xFFA855F7), config.dialFont,
            RideDialFont.entries, RideDialFont::label) { update(config.copy(dialFont = it)) }
    }
    RidePhoneGroup("小组件自定义") {
        RideMenuRow("一键预设", R.drawable.ic_yada_presets, Color(0xFF0066FF), config.layout,
            RideLayout.entries, RideLayout::label) { update(config.withPreset(it)) }
        RideHairline()
        RideSideControls("左", R.drawable.ic_yada_left, Color(0xFF0066FF), config.left) {
            update(config.copy(left = it, layout = RideLayout.CUSTOM))
        }
        RideHairline()
        RideSideControls("右", R.drawable.ic_yada_right, Color(0xFFF59E0B), config.right) {
            update(config.copy(right = it, layout = RideLayout.CUSTOM,
                autoBms = config.autoBms && it.bottom == config.right.bottom))
        }
    }
}

@Composable
private fun RidePhoneGroup(label: String, content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(20.dp)
    Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
        Text(label, Modifier.padding(start = 10.dp), fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        Column(Modifier.fillMaxWidth().clip(shape).background(MaterialTheme.colorScheme.surface)
            .border(0.5.dp, MaterialTheme.colorScheme.outlineVariant, shape),
            content = content)
    }
}

@Composable
private fun RideHairline() {
    HorizontalDivider(Modifier.padding(start = 16.dp), thickness = 0.5.dp,
        color = MaterialTheme.colorScheme.outlineVariant)
}

@Composable
private fun RideSideControls(side: String, layoutIcon: Int, color: Color, slots: RideSide, update: (RideSide) -> Unit) {
    RideSegmentRow("${side}侧布局", layoutIcon, color) {
        YadaSegments(RideSideMode.entries, slots.mode, RideSideMode::label) { update(slots.copy(mode = it)) }
    }
    if (slots.mode == RideSideMode.SINGLE) {
        RideMenuRow("${side}侧组件", R.drawable.ic_yada_tiles, color, slots.large,
            RideLargeWidget.entries, RideLargeWidget::label) { update(slots.copy(large = it)) }
    } else {
        RideMenuRow("${side}上组件", R.drawable.ic_yada_top, color, slots.top,
            RideSmallWidget.entries, RideSmallWidget::label) { update(slots.copy(top = it)) }
        RideHairline()
        RideMenuRow("${side}下组件", R.drawable.ic_yada_bottom, color, slots.bottom,
            RideSmallWidget.entries, RideSmallWidget::label) { update(slots.copy(bottom = it)) }
    }
}

@Composable
private fun RideSegmentRow(label: String, icon: Int, color: Color, content: @Composable () -> Unit) {
    Column(Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            RideBadge(icon, color)
            Text(label, fontSize = 15.sp, fontWeight = FontWeight.Medium)
        }
        content()
    }
}

@Composable
private fun RideBadge(icon: Int, color: Color) {
    Box(Modifier.size(28.dp).background(color, RoundedCornerShape(7.dp)), contentAlignment = Alignment.Center) {
        Icon(ImageVector.vectorResource(icon), null, Modifier.size(16.dp), tint = Color.White)
    }
}

@Composable
private fun <T> RideMenuRow(
    title: String, icon: Int, color: Color, selection: T, items: List<T>, label: (T) -> String, update: (T) -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    Box(Modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
            .clickable(role = Role.Button) { expanded = true }.padding(horizontal = 16.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            RideBadge(icon, color)
            Text(title, fontSize = 15.sp, fontWeight = FontWeight.Medium)
            Box(Modifier.weight(1f))
            Text(label(selection), Modifier.weight(4f, fill = false), color = MaterialTheme.colorScheme.onSurfaceVariant,
                fontSize = 14.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Icon(Icons.Outlined.KeyboardArrowDown, null, Modifier.size(14.dp),
                tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Box(Modifier.align(Alignment.TopEnd).padding(end = 12.dp)) {
            DropdownMenu(expanded, { expanded = false }, modifier = Modifier.widthIn(min = 224.dp),
                shape = RoundedCornerShape(14.dp), containerColor = MaterialTheme.colorScheme.surface, tonalElevation = 0.dp) {
                items.forEachIndexed { index, item ->
                    if (index != 0) RideHairline()
                    DropdownMenuItem(
                        text = { Text(label(item), fontSize = 14.5.sp) },
                        leadingIcon = {
                            if (item == selection) Icon(Icons.Outlined.Check, null, Modifier.size(16.dp),
                                tint = MaterialTheme.colorScheme.primary)
                            else Spacer(Modifier.size(16.dp))
                        },
                        onClick = { expanded = false; update(item) },
                    )
                }
            }
        }
    }
}
