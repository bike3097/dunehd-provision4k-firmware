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
import com.dunehd.remote.data.model.ThemeStyle
import java.time.LocalTime
import kotlinx.coroutines.delay

/** 影视放映主题调色板：夜间为深蓝金放映厅，日间为暖象牙胶片色。 */
@Suppress("LongParameterList")
@Immutable
data class DunePalette(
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

private val OppoBlueDarkPalette = DarkDunePalette.copy(
    backdropTop = Color(0xFF040B17),
    backdropMid = Color(0xFF08203B),
    backdropBottom = Color(0xFF030914),
    navBackground = Color(0xFF071B32),
    nightDeep = Color(0xFF040B17),
    nightMid = Color(0xFF08203B),
    panel = Color(0xFF0B2542),
    panelSoft = Color(0xFF103354),
    panelRaised = Color(0xFF16446C),
    gold = Color(0xFF3FA9FF),
    goldLight = Color(0xFF8FD2FF),
    goldDim = Color(0xFF2B6EA8),
    divider = Color(0xFF234B6E),
    progressTrack = Color(0xFF123552),
    consoleTop = Color(0xFF0B2542),
    consoleBottom = Color(0xFF051426),
    dpadCenter = Color(0xFF061524),
    dpadRing = Color(0xFF1E4C76)
)

private val OppoBlueLightPalette = LightDunePalette.copy(
    backdropTop = Color(0xFFF2F7FD),
    backdropMid = Color(0xFFE4F0FC),
    backdropBottom = Color(0xFFD6E7F8),
    navBackground = Color(0xFFF8FBFF),
    panel = Color(0xFFFFFFFF),
    panelSoft = Color(0xFFEDF5FD),
    panelRaised = Color(0xFFDCECFB),
    gold = Color(0xFF0B63C5),
    goldLight = Color(0xFF084C99),
    goldDim = Color(0xFF6F9DCE),
    divider = Color(0xFFBED4EA),
    textPrimary = Color(0xFF0B1E33),
    textSecondary = Color(0xFF47627D),
    textMuted = Color(0xFF607A94),
    progressTrack = Color(0xFFCFE2F5),
    consoleTop = Color(0xFFFFFFFF),
    consoleBottom = Color(0xFFE7F1FB),
    dpadCenter = Color(0xFFD5E4F4),
    dpadRing = Color(0xFF7FA6CE)
)

private val SilverDarkPalette = DarkDunePalette.copy(
    backdropTop = Color(0xFF0E1014),
    backdropMid = Color(0xFF1B1F26),
    backdropBottom = Color(0xFF0C0E12),
    navBackground = Color(0xFF181C22),
    nightDeep = Color(0xFF0E1014),
    nightMid = Color(0xFF1B1F26),
    panel = Color(0xFF20252D),
    panelSoft = Color(0xFF2A303A),
    panelRaised = Color(0xFF353D49),
    gold = Color(0xFFC3CBD6),
    goldLight = Color(0xFFF0F3F7),
    goldDim = Color(0xFF8893A2),
    divider = Color(0xFF3D4653),
    progressTrack = Color(0xFF323A46),
    consoleTop = Color(0xFF232932),
    consoleBottom = Color(0xFF15191F),
    dpadCenter = Color(0xFF15191F),
    dpadRing = Color(0xFF4A5566)
)

private val SilverLightPalette = LightDunePalette.copy(
    backdropTop = Color(0xFFF7F8FA),
    backdropMid = Color(0xFFECEEF2),
    backdropBottom = Color(0xFFE0E3E8),
    navBackground = Color(0xFFFCFDFE),
    panel = Color(0xFFFFFFFF),
    panelSoft = Color(0xFFF1F3F6),
    panelRaised = Color(0xFFE3E7ED),
    gold = Color(0xFF536174),
    goldLight = Color(0xFF374252),
    goldDim = Color(0xFF97A3B2),
    divider = Color(0xFFCED4DC),
    textPrimary = Color(0xFF1C222B),
    textSecondary = Color(0xFF55606E),
    textMuted = Color(0xFF6D7886),
    progressTrack = Color(0xFFD8DDE5),
    consoleTop = Color(0xFFFFFFFF),
    consoleBottom = Color(0xFFE9ECF1),
    dpadCenter = Color(0xFFDDE2E9),
    dpadRing = Color(0xFFA4AFBD)
)

private val ChinaRedDarkPalette = DarkDunePalette.copy(
    backdropTop = Color(0xFF160707),
    backdropMid = Color(0xFF2A0D0D),
    backdropBottom = Color(0xFF100404),
    navBackground = Color(0xFF220A0A),
    nightDeep = Color(0xFF160707),
    nightMid = Color(0xFF2A0D0D),
    panel = Color(0xFF2E1111),
    panelSoft = Color(0xFF3D1717),
    panelRaised = Color(0xFF4D1E1E),
    gold = Color(0xFFD4A04C),
    goldLight = Color(0xFFF0CC88),
    goldDim = Color(0xFF966B31),
    divider = Color(0xFF5A2B2B),
    danger = Color(0xFFFF6B6B),
    progressTrack = Color(0xFF442020),
    consoleTop = Color(0xFF331313),
    consoleBottom = Color(0xFF1C0808),
    dpadCenter = Color(0xFF1C0808),
    dpadRing = Color(0xFF5E2A2A)
)

private val ChinaRedLightPalette = LightDunePalette.copy(
    backdropTop = Color(0xFFFFF7F2),
    backdropMid = Color(0xFFFCECE4),
    backdropBottom = Color(0xFFF5DDD2),
    navBackground = Color(0xFFFFFBF7),
    panel = Color(0xFFFFFDFB),
    panelSoft = Color(0xFFFBEEE7),
    panelRaised = Color(0xFFF3DDD3),
    gold = Color(0xFFA61B1B),
    goldLight = Color(0xFF7F1010),
    goldDim = Color(0xFFC98276),
    divider = Color(0xFFE4C6BA),
    textPrimary = Color(0xFF2A1410),
    textSecondary = Color(0xFF6A453D),
    textMuted = Color(0xFF7C5B53),
    progressTrack = Color(0xFFEBD3C8),
    consoleTop = Color(0xFFFFFDFB),
    consoleBottom = Color(0xFFF7E5DC),
    dpadCenter = Color(0xFFF0DACE),
    dpadRing = Color(0xFFC99F90)
)

/** 按主题风格与日夜模式选择调色板。 */
fun paletteFor(style: ThemeStyle, darkTheme: Boolean): DunePalette = when (style) {
    ThemeStyle.CLASSIC_GOLD -> if (darkTheme) DarkDunePalette else LightDunePalette
    ThemeStyle.OPPO_BLUE -> if (darkTheme) OppoBlueDarkPalette else OppoBlueLightPalette
    ThemeStyle.ELEGANT_SILVER -> if (darkTheme) SilverDarkPalette else SilverLightPalette
    ThemeStyle.CHINA_RED -> if (darkTheme) ChinaRedDarkPalette else ChinaRedLightPalette
}

private fun colorSchemeFor(palette: DunePalette, darkTheme: Boolean) = if (darkTheme) {
    darkColorScheme(
        primary = palette.gold,
        onPrimary = palette.onPrimary,
        secondary = palette.goldLight,
        onSecondary = palette.nightDeep,
        background = palette.backdropTop,
        onBackground = palette.textPrimary,
        surface = palette.panel,
        onSurface = palette.textPrimary,
        surfaceVariant = palette.panelSoft,
        onSurfaceVariant = palette.textSecondary,
        outline = palette.divider,
        error = palette.danger,
        onError = Color.White,
        scrim = palette.scrim
    )
} else {
    lightColorScheme(
        primary = palette.gold,
        onPrimary = palette.onPrimary,
        secondary = palette.goldLight,
        onSecondary = Color.White,
        background = palette.backdropTop,
        onBackground = palette.textPrimary,
        surface = palette.panel,
        onSurface = palette.textPrimary,
        surfaceVariant = palette.panelSoft,
        onSurfaceVariant = palette.textSecondary,
        outline = palette.divider,
        error = palette.danger,
        onError = Color.White,
        scrim = palette.scrim
    )
}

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
    themeStyle: ThemeStyle = ThemeStyle.CLASSIC_GOLD,
    content: @Composable () -> Unit
) {
    val darkTheme = rememberDarkTheme(themeMode)
    val palette = paletteFor(themeStyle, darkTheme)
    val colorScheme = colorSchemeFor(palette, darkTheme)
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
