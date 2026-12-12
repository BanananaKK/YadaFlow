package com.example.carwithin.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

private val Light = lightColorScheme(
    primary = Color(0xFF0066FF),
    onPrimary = Color.White,
    tertiary = Color(0xFF06B6D4),
    primaryContainer = Color(0xFFE5F0FF),
    onPrimaryContainer = Color(0xFF0055D4),
    background = Color(0xFFF4F6F9),
    surface = Color.White,
    surfaceVariant = Color(0xFFEDF1F7),
    onSurface = Color(0xFF0F172A),
    onSurfaceVariant = Color(0xFF64748B),
    outlineVariant = Color(0xFFE2E8F0),
)

private val Dark = darkColorScheme(
    primary = Color(0xFF2589FF),
    onPrimary = Color(0xFFFFFFFF),
    tertiary = Color(0xFF38BDF8),
    primaryContainer = Color(0xFF132642),
    onPrimaryContainer = Color(0xFF7CC0FF),
    background = Color(0xFF0A0D12),
    surface = Color(0xFF131822),
    surfaceVariant = Color(0xFF1C2331),
    onSurface = Color(0xFFF8FAFC),
    onSurfaceVariant = Color(0xFF94A3B8),
    outlineVariant = Color(0xFF242E40),
)

@Composable
fun CarWithinTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = if (isSystemInDarkTheme()) Dark else Light,
        typography = Typography,
        content = content,
    )
}

