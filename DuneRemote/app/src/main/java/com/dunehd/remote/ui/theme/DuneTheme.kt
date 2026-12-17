package com.dunehd.remote.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

object DuneColors {
    val NightDeep = Color(0xFF07111C)
    val NightMid = Color(0xFF0D2033)
    val Panel = Color(0xFF10263D)
    val PanelSoft = Color(0xFF152F48)
    val PanelRaised = Color(0xFF1A3854)
    val Gold = Color(0xFFC9A45C)
    val GoldLight = Color(0xFFE8CE9B)
    val GoldDim = Color(0xFF8C7448)
    val TextPrimary = Color(0xFFF3F0E8)
    val TextSecondary = Color(0xFF9DB0C4)
    val TextMuted = Color(0xFF6F8499)
    val Divider = Color(0xFF2B4258)
    val Danger = Color(0xFFD95A5A)
    val DangerSoft = Color(0xFF8F3B3B)
    val Success = Color(0xFF57B894)
    val Warning = Color(0xFFE2A84A)
    val Scrim = Color(0xCC030A12)
    val OnPrimary = Color(0xFF1A1408)
    val DangerContent = Color(0xFFFFD8D8)
    val ProgressTrack = Color(0xFF1D3850)
    val ConsoleTop = Color(0xFF10263C)
    val ConsoleBottom = Color(0xFF0A1828)
    val DpadCenter = Color(0xFF0A1725)
    val DpadRing = Color(0xFF24435F)
}

private val DuneColorScheme = darkColorScheme(
    primary = DuneColors.Gold,
    onPrimary = DuneColors.OnPrimary,
    secondary = DuneColors.GoldLight,
    onSecondary = DuneColors.NightDeep,
    background = DuneColors.NightDeep,
    onBackground = DuneColors.TextPrimary,
    surface = DuneColors.Panel,
    onSurface = DuneColors.TextPrimary,
    surfaceVariant = DuneColors.PanelSoft,
    onSurfaceVariant = DuneColors.TextSecondary,
    outline = DuneColors.Divider,
    error = DuneColors.Danger,
    onError = Color.White,
    scrim = DuneColors.Scrim
)

private val DuneTypography = Typography(
    headlineMedium = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = FontWeight.SemiBold,
        fontSize = 28.sp,
        letterSpacing = 0.5.sp
    ),
    titleLarge = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = FontWeight.SemiBold,
        fontSize = 20.sp
    ),
    titleMedium = TextStyle(
        fontWeight = FontWeight.SemiBold,
        fontSize = 16.sp
    ),
    bodyLarge = TextStyle(fontSize = 14.sp, lineHeight = 20.sp),
    bodyMedium = TextStyle(fontSize = 13.sp, lineHeight = 18.sp),
    labelLarge = TextStyle(fontWeight = FontWeight.Medium, fontSize = 13.sp),
    labelSmall = TextStyle(fontWeight = FontWeight.Medium, fontSize = 10.sp, letterSpacing = 1.4.sp)
)

@Composable
fun DuneRemoteTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = DuneColorScheme,
        typography = DuneTypography,
        content = content
    )
}
