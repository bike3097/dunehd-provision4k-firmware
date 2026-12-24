package com.dunehd.remote

import com.dunehd.remote.core.security.NetworkPolicyViolation
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.data.model.HapticStrength
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.data.settings.InputPreferencesCodec
import com.dunehd.remote.data.settings.SecurityPreferencesCodec
import com.dunehd.remote.ui.remote.hapticFeedbackConstant
import com.dunehd.remote.ui.remote.isDualPaneLayout
import com.dunehd.remote.ui.remote.isRepeatableQuickAction
import com.dunehd.remote.ui.theme.paletteFor
import com.dunehd.remote.ui.theme.resolveDarkTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PreferencesFeatureTest {

    @Test
    fun themeStyleSelectionCoversFourDistinctPalettes() {
        assertEquals(4, ThemeStyle.entries.size)
        val palettes = ThemeStyle.entries.map { style ->
            paletteFor(style, darkTheme = true).gold
        }
        assertEquals(palettes.size, palettes.toSet().size)
        ThemeStyle.entries.forEach { style ->
            assertNotEquals(paletteFor(style, true), paletteFor(style, false))
        }
        assertEquals(ThemeStyle.CHINA_RED, ThemeStyle.fromStorage("china_red"))
        assertEquals(ThemeStyle.CLASSIC_GOLD, ThemeStyle.fromStorage("unknown"))
    }

    @Test
    fun themeResolutionKeepsAutoDayNightBoundaries() {
        assertTrue(resolveDarkTheme(ThemeMode.AUTO, hour = 23))
        assertFalse(resolveDarkTheme(ThemeMode.AUTO, hour = 6))
        assertTrue(resolveDarkTheme(ThemeMode.DARK, hour = 12))
        assertFalse(resolveDarkTheme(ThemeMode.LIGHT, hour = 23))
    }

    @Test
    fun inputPreferencesSanitizeAndRoundTrip() {
        val prefs = InputPreferences(
            hapticStrength = HapticStrength.STRONG,
            keySound = false,
            quickActions = listOf(RemoteAction.NEXT, RemoteAction.NEXT, RemoteAction.INFO)
        ).sanitized()
        assertEquals(4, prefs.quickActions.size)
        assertEquals(4, prefs.quickActions.distinct().size)
        assertEquals(RemoteAction.NEXT, prefs.quickActions[0])
        assertTrue(prefs.quickActions.all { it in InputPreferences.QUICK_ACTION_CHOICES })

        val encoded = InputPreferencesCodec.encode(prefs)
        val decoded = InputPreferencesCodec.decode(encoded)
        assertEquals(prefs, decoded)
        assertEquals(InputPreferences(), InputPreferencesCodec.decode("broken"))
        assertEquals(InputPreferences(), InputPreferencesCodec.decode(null))
    }

    @Test
    fun quickActionCycleSkipsUsedSlotsAndWraps() {
        var prefs = InputPreferences()
        val first = prefs.quickActions[0]
        val used = prefs.quickActions.toSet()
        prefs = prefs.cycleQuickAction(0, forward = true)
        assertNotEquals(first, prefs.quickActions[0])
        assertEquals(4, prefs.quickActions.distinct().size)
        assertEquals(4, prefs.quickActions.size)
        assertTrue(prefs.quickActions[0] !in (used - first))
        repeat(InputPreferences.QUICK_ACTION_CHOICES.size) {
            prefs = prefs.cycleQuickAction(0, forward = false)
        }
        assertEquals(4, prefs.quickActions.distinct().size)
        assertEquals(prefs, prefs.cycleQuickAction(99))
        assertTrue(isRepeatableQuickAction(RemoteAction.REWIND))
        assertFalse(isRepeatableQuickAction(RemoteAction.INFO))
    }

    @Test
    fun securityPreferencesCodecAndPolicy() {
        val prefs = SecurityPreferences(
            httpsOnly = true,
            allowedHosts = listOf(
                " 192.168.1.10 ",
                "Kodi.Local",
                "http://192.168.1.10:8080/jsonrpc",
                "[::1]",
                "192.168.1.10"
            )
        ).normalized()
        assertEquals(listOf("192.168.1.10", "kodi.local", "::1"), prefs.allowedHosts)
        assertEquals(prefs, SecurityPreferencesCodec.decode(SecurityPreferencesCodec.encode(prefs)))
        assertEquals(SecurityPreferences(), SecurityPreferencesCodec.decode(""))

        assertEquals(
            NetworkPolicyViolation.HTTPS_REQUIRED,
            NetworkSecurityPolicy.violation("http", "192.168.1.10", prefs)
        )
        assertNull(NetworkSecurityPolicy.violation("https", "kodi.local:8080", prefs))
        assertNull(NetworkSecurityPolicy.violation("https", "[::1]:8080", prefs))
        assertEquals(
            NetworkPolicyViolation.HOST_NOT_ALLOWED,
            NetworkSecurityPolicy.violation("https", "example.com", prefs)
        )
        assertNull(NetworkSecurityPolicy.violation("http", "anything.local", SecurityPreferences()))
    }

    @Test
    fun hapticMappingAndDualPaneThreshold() {
        assertEquals(
            android.view.HapticFeedbackConstants.VIRTUAL_KEY,
            hapticFeedbackConstant(HapticStrength.MEDIUM)
        )
        assertEquals(
            android.view.HapticFeedbackConstants.LONG_PRESS,
            hapticFeedbackConstant(HapticStrength.LIGHT, confirm = true)
        )
        assertEquals(
            android.view.HapticFeedbackConstants.CLOCK_TICK,
            hapticFeedbackConstant(HapticStrength.LIGHT)
        )
        assertTrue(isDualPaneLayout(widthDp = 1280f, heightDp = 800f))
        assertFalse(isDualPaneLayout(widthDp = 800f, heightDp = 1280f))
        assertTrue(isDualPaneLayout(widthDp = 900f, heightDp = 600f))
        assertTrue(isDualPaneLayout(widthDp = 1000f, heightDp = 600f))
        assertTrue(isDualPaneLayout(widthDp = 780f, heightDp = 360f))
        assertFalse(isDualPaneLayout(widthDp = 584f, heightDp = 320f))
        assertFalse(isDualPaneLayout(widthDp = 600f, heightDp = 600f))
        assertEquals(4, InputPreferences.QUICK_SLOT_COUNT)
    }
}
