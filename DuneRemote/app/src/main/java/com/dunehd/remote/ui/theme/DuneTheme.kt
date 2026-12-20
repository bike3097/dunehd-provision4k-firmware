package com.dunehd.remote.ui.theme

import android.app.Activity
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import com.dunehd.remote.data.model.ThemeMode
import java.time.LocalTime
import kotlinx.coroutines.delay

/** 影视放映主题调色板：夜间为深蓝金放映厅，日间为暖象牙胶片色。 */
@Suppress("LongParameterList")
@Immutable
class DunePalette(
    val backdropTop: Color,
    val backdropMid: Color,
    val backdropBottom: Color,
    val backdropGrid: Color,
    val backdropGlow: Color,
    val navBackground: Color,
    val nightDeep: Color,
    val nightMid: Color,
    val panel: Color,
    val panelSoft: Color,
    val panelRaised: Color,
    val gold: Color,
    val goldLight: Color,
    val goldDim: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val textMuted: Color,
    val divider: Color,
    val danger: Color,
    val dangerSoft: Color,
    val success: Color,
    val warning: Color,
    val scrim: Color,
    val onPrimary: Color,
    val dangerContent: Color,
    val progressTrack: Color,
    val consoleTop: Color,
    val consoleBottom: Color,
    val dpadCenter: Color,
    val dpadRing: Color
)

/** 夜间放映厅：深蓝黑 + 金色幕布，适合熄灯观影。 */
val DarkDunePalette = DunePalette(
    backdropTop = Color(0xFF07111C),
    backdropMid = Color(0xFF0D2033),
    backdropBottom = Color(0xFF07111C),
    backdropGrid = Color(0x0FFFFFFF),
    backdropGlow = Color(0x1CC9A45C),
    navBackground = Color(0xFF0D2033),
    nightDeep = Color(0xFF07111C),
    nightMid = Color(0xFF0D2033),
    panel = Color(0xFF10263D),
    panelSoft = Color(0xFF152F48),
    panelRaised = Color(0xFF1A3854),
    gold = Color(0xFFC9A45C),
    goldLight = Color(0xFFE8CE9B),
    goldDim = Color(0xFF8C7448),
    textPrimary = Color(0xFFF3F0E8),
    textSecondary = Color(0xFF9DB0C4),
    textMuted = Color(0xFF6F8499),
    divider = Color(0xFF2B4258),
    danger = Color(0xFFD95A5A),
    dangerSoft = Color(0xFF8F3B3B),
    success = Color(0xFF57B894),
    warning = Color(0xFFE2A84A),
    scrim = Color(0xCC030A12),
    onPrimary = Color(0xFF1A1408),
    dangerContent = Color(0xFFFFD8D8),
    progressTrack = Color(0xFF1D3850),
    consoleTop = Color(0xFF10263C),
    consoleBottom = Color(0xFF0A1828),
    dpadCenter = Color(0xFF0A1725),
    dpadRing = Color(0xFF24435F)
)

/** 日间胶片：暖象牙底 + 深琥珀字，像修复版胶片书册与老影院海报。 */
val LightDunePalette = DunePalette(
    backdropTop = Color(0xFFFBF6EC),
    backdropMid = Color(0xFFF2E8D8),
    backdropBottom = Color(0xFFE9DCC7),
    backdropGrid = Color(0x1A2A1F12),
    backdropGlow = Color(0x26D99A3E),
    navBackground = Color(0xFFFFFBF3),
    nightDeep = Color(0xFFF7F0E4),
    nightMid = Color(0xFFEFE4D2),
    panel = Color(0xFFFFFCF6),
    panelSoft = Color(0xFFF8F0E3),
    panelRaised = Color(0xFFF0E2CC),
    gold = Color(0xFF8A5A12),
    goldLight = Color(0xFF6E430B),
    goldDim = Color(0xFFB28A52),
    textPrimary = Color(0xFF231B12),
    textSecondary = Color(0xFF5E5346),
    textMuted = Color(0xFF74685A),
    divider = Color(0xFFD8CAB4),
    danger = Color(0xFFB23A3A),
    dangerSoft = Color(0xFFE7B8B4),
    success = Color(0xFF1E7A5C),
    warning = Color(0xFF965A08),
    scrim = Color(0x990D0905),
    onPrimary = Color(0xFFFFF8EA),
    dangerContent = Color(0xFF781A1A),
    progressTrack = Color(0xFFE2D4BE),
    consoleTop = Color(0xFFFFFCF6),
    consoleBottom = Color(0xFFF1E5D2),
    dpadCenter = Color(0xFFE8DAC3),
    dpadRing = Color(0xFFB9A27F)
)

val LocalDuneColors = staticCompositionLocalOf { DarkDunePalette }

/** 与旧代码保持同一访问方式：DuneColors.Gold，但在不同主题下读取当前调色板。 */
object DuneColors {
    val BackdropTop: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.backdropTop
    val BackdropMid: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.backdropMid
    val BackdropBottom: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.backdropBottom
    val BackdropGrid: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.backdropGrid
    val BackdropGlow: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.backdropGlow
    val NavBackground: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.navBackground
    val NightDeep: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.nightDeep
    val NightMid: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.nightMid
    val Panel: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.panel
    val PanelSoft: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.panelSoft
    val PanelRaised: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.panelRaised
    val Gold: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.gold
    val GoldLight: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.goldLight
    val GoldDim: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.goldDim
    val TextPrimary: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.textPrimary
    val TextSecondary: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.textSecondary
    val TextMuted: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.textMuted
    val Divider: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.divider
    val Danger: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.danger
    val DangerSoft: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.dangerSoft
    val Success: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.success
    val Warning: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.warning
    val Scrim: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.scrim
    val OnPrimary: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.onPrimary
    val DangerContent: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.dangerContent
    val ProgressTrack: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.progressTrack
    val ConsoleTop: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.consoleTop
    val ConsoleBottom: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.consoleBottom
    val DpadCenter: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.dpadCenter
    val DpadRing: Color
        @Composable
        @ReadOnlyComposable
        get() = LocalDuneColors.current.dpadRing
}

private val DuneDarkColorScheme = darkColorScheme(
    primary = DarkDunePalette.gold,
    onPrimary = DarkDunePalette.onPrimary,
    secondary = DarkDunePalette.goldLight,
    onSecondary = DarkDunePalette.nightDeep,
    background = DarkDunePalette.backdropTop,
    onBackground = DarkDunePalette.textPrimary,
    surface = DarkDunePalette.panel,
    onSurface = DarkDunePalette.textPrimary,
    surfaceVariant = DarkDunePalette.panelSoft,
    onSurfaceVariant = DarkDunePalette.textSecondary,
    outline = DarkDunePalette.divider,
    error = DarkDunePalette.danger,
    onError = Color.White,
    scrim = DarkDunePalette.scrim
)

private val DuneLightColorScheme = lightColorScheme(
    primary = LightDunePalette.gold,
    onPrimary = LightDunePalette.onPrimary,
    secondary = LightDunePalette.goldLight,
    onSecondary = Color.White,
    background = LightDunePalette.backdropTop,
    onBackground = LightDunePalette.textPrimary,
    surface = LightDunePalette.panel,
    onSurface = LightDunePalette.textPrimary,
    surfaceVariant = LightDunePalette.panelSoft,
    onSurfaceVariant = LightDunePalette.textSecondary,
    outline = LightDunePalette.divider,
    error = LightDunePalette.danger,
    onError = Color.White,
    scrim = LightDunePalette.scrim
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

/** 日间时段 06:00–17:59；夜间时段 18:00–05:59（本地时间）。 */
fun isNightHour(hour: Int): Boolean = hour !in DAY_START_HOUR until NIGHT_START_HOUR

/** 主题模式解析；AUTO 按本地时间在日间胶片与夜间放映厅间自动切换。 */
fun resolveDarkTheme(mode: ThemeMode, hour: Int = LocalTime.now().hour): Boolean = when (mode) {
    ThemeMode.AUTO -> isNightHour(hour)
    ThemeMode.LIGHT -> false
    ThemeMode.DARK -> true
}

@Composable
private fun rememberDarkTheme(mode: ThemeMode): Boolean {
    if (mode != ThemeMode.AUTO) return mode == ThemeMode.DARK
    var hour by remember { mutableIntStateOf(LocalTime.now().hour) }
    LaunchedEffect(Unit) {
        while (true) {
            hour = LocalTime.now().hour
            delay(THEME_CLOCK_TICK_MS)
        }
    }
    return isNightHour(hour)
}

@Composable
fun DuneRemoteTheme(
    themeMode: ThemeMode = ThemeMode.AUTO,
    content: @Composable () -> Unit
) {
    val darkTheme = rememberDarkTheme(themeMode)
    val palette = if (darkTheme) DarkDunePalette else LightDunePalette
    val colorScheme = if (darkTheme) DuneDarkColorScheme else DuneLightColorScheme
    val view = LocalView.current
    if (!view.isInEditMode) {
        SideEffect {
            val window = (view.context as? Activity)?.window ?: return@SideEffect
            WindowCompat.getInsetsController(window, view).apply {
                isAppearanceLightStatusBars = !darkTheme
                isAppearanceLightNavigationBars = !darkTheme
            }
        }
    }
    CompositionLocalProvider(LocalDuneColors provides palette) {
        MaterialTheme(
            colorScheme = colorScheme,
            typography = DuneTypography,
            content = content
        )
    }
}

private const val DAY_START_HOUR = 6
private const val NIGHT_START_HOUR = 18
private const val THEME_CLOCK_TICK_MS = 30_000L
