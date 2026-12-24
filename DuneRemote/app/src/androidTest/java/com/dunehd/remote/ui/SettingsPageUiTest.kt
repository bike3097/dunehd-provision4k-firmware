package com.dunehd.remote.ui

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.ui.remote.SettingsPage
import com.dunehd.remote.ui.remote.RemoteUiState
import com.dunehd.remote.ui.theme.DuneRemoteTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** P3 Compose UI Test：验证 P2/P3 设置入口在真实 Compose 语义树中可见且可点击。 */
@RunWith(AndroidJUnit4::class)
class SettingsPageUiTest {
    @get:Rule
    val composeRule = createComposeRule()

    @Test
    fun settingsPageShowsThemeStyleInputAndSecuritySections() {
        var selectedStyle: ThemeStyle? = null
        composeRule.setContent {
            DuneRemoteTheme {
                SettingsPage(
                    state = RemoteUiState(),
                    onOpenConnection = {},
                    onOpenDevices = {},
                    onStartDiscovery = {},
                    onDisconnect = {},
                    onOpenTinyPpi = {},
                    onEmbyAction = {},
                    onPvrAction = {},
                    onThemeModeChange = {},
                    onThemeStyleChange = { selectedStyle = it },
                    onInputPreferencesChange = {},
                    onSecurityPreferencesChange = {}
                )
            }
        }
        composeRule.onNodeWithText("主题风格").assertIsDisplayed()
        composeRule.onNodeWithText("中国红").assertIsDisplayed().performClick()
        assertEquals(ThemeStyle.CHINA_RED, selectedStyle)
        composeRule.onNodeWithText("按键与反馈").assertIsDisplayed()
        composeRule.onNodeWithText("网络安全").assertIsDisplayed()
    }
}
