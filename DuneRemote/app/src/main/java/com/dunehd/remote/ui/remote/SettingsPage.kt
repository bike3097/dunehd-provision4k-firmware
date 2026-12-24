package com.dunehd.remote.ui.remote

import android.text.format.Formatter
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.BuildConfig
import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.LogExport
import com.dunehd.remote.core.LogReader
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.HapticStrength
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.PvrUiAction
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.ui.theme.DuneColors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
@Suppress("LongParameterList")
fun SettingsPage(
    state: RemoteUiState,
    onOpenConnection: () -> Unit,
    onOpenDevices: () -> Unit,
    onStartDiscovery: () -> Unit,
    onDisconnect: () -> Unit,
    onOpenTinyPpi: () -> Unit,
    onEmbyAction: (EmbyUiAction) -> Unit,
    onPvrAction: (PvrUiAction) -> Unit,
    onThemeModeChange: (ThemeMode) -> Unit,
    onThemeStyleChange: (ThemeStyle) -> Unit,
    onInputPreferencesChange: (InputPreferences) -> Unit,
    onSecurityPreferencesChange: (SecurityPreferences) -> Unit
) {
    val connected = state.connectionStatus == ConnectionStatus.CONNECTED
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var logText by remember { mutableStateOf<String?>(null) }
    var showQuickLayout by remember { mutableStateOf(false) }
    var showAllowlistDialog by remember { mutableStateOf(false) }
    var allowlistDraft by remember { mutableStateOf("") }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SettingsGroup(title = stringResource(R.string.settings_group_connection)) {
            SettingsRow(
                icon = Icons.Default.Home,
                title = stringResource(R.string.settings_connect_title),
                subtitle = if (connected) {
                    stringResource(R.string.settings_connect_connected, state.config.displayAddress)
                } else {
                    stringResource(R.string.settings_connect_disconnected)
                },
                onClick = onOpenConnection
            )
            SettingsDivider()
            SettingsRow(
                icon = Icons.AutoMirrored.Filled.List,
                title = stringResource(R.string.device_manager_title),
                subtitle = stringResource(R.string.settings_devices_subtitle, state.savedDevices.size),
                onClick = onOpenDevices
            )
            SettingsDivider()
            SettingsRow(
                icon = Icons.Default.Search,
                title = stringResource(R.string.action_discover_devices),
                subtitle = stringResource(R.string.settings_scan_subtitle),
                onClick = onStartDiscovery
            )
            if (connected) {
                SettingsDivider()
                SettingsRow(
                    icon = Icons.Default.Close,
                    title = stringResource(R.string.settings_disconnect_title),
                    subtitle = stringResource(R.string.settings_disconnect_subtitle, state.config.displayAddress),
                    onClick = onDisconnect,
                    danger = true
                )
            }
        }

        SettingsGroup(title = stringResource(R.string.settings_group_emby)) {
            val emby = state.emby
            SettingsRow(
                icon = Icons.Default.PlayArrow,
                title = stringResource(R.string.settings_emby_title),
                subtitle = if (emby.connected) {
                    stringResource(
                        R.string.settings_emby_desc_connected,
                        emby.config.serverName.ifBlank { emby.config.baseUrl },
                        emby.config.username
                    )
                } else {
                    stringResource(R.string.settings_emby_desc_disconnected)
                },
                trailingText = stringResource(
                    if (emby.connected) R.string.settings_emby_status_connected
                    else R.string.settings_emby_status_disconnected
                ),
                onClick = { onEmbyAction(EmbyUiAction.OpenLogin) }
            )
        }

        SettingsGroup(title = stringResource(R.string.settings_group_pvr)) {
            SettingsRow(
                icon = Icons.Default.PlayArrow,
                title = stringResource(R.string.pvr_guide_title),
                subtitle = stringResource(R.string.pvr_guide_subtitle),
                onClick = { onPvrAction(PvrUiAction.Open) }
            )
        }

        SettingsGroup(title = stringResource(R.string.settings_group_monitor)) {
            SettingsRow(
                icon = Icons.Default.Settings,
                title = stringResource(R.string.settings_tinyppi_title),
                subtitle = if (state.tinyPpiConfig.enabled) {
                    stringResource(R.string.settings_tinyppi_enabled_subtitle, state.tinyPpiConfig.port)
                } else {
                    stringResource(R.string.settings_tinyppi_disabled_subtitle)
                },
                trailingText = stringResource(
                    if (state.tinyPpiConfig.enabled) R.string.settings_tinyppi_trailing_on
                    else R.string.settings_tinyppi_trailing_off
                ),
                onClick = onOpenTinyPpi
            )
            SettingsDivider()
            TinyPpiUsageGuide()
        }

        SettingsGroup(title = stringResource(R.string.settings_group_appearance)) {
            ThemeModeSelector(
                selected = state.themeMode,
                onSelect = onThemeModeChange
            )
            SettingsDivider()
            ThemeStyleSelector(
                selected = state.themeStyle,
                onSelect = onThemeStyleChange
            )
            SettingsDivider()
            InputSettingsSection(
                preferences = state.inputPreferences,
                onChange = onInputPreferencesChange,
                onOpenQuickLayout = { showQuickLayout = true }
            )
        }

        SettingsGroup(title = stringResource(R.string.settings_group_security)) {
            SecuritySettingsSection(
                preferences = state.securityPreferences,
                onChange = onSecurityPreferencesChange,
                onOpenAllowlist = {
                    allowlistDraft = state.securityPreferences.allowedHosts.joinToString(", ")
                    showAllowlistDialog = true
                }
            )
        }

        SettingsGroup(title = stringResource(R.string.settings_group_logs)) {
            SettingsRow(
                icon = Icons.Default.Info,
                title = stringResource(R.string.settings_log_view_title),
                subtitle = stringResource(R.string.settings_log_view_subtitle),
                trailingText = stringResource(R.string.action_view),
                onClick = {
                    scope.launch {
                        withContext(Dispatchers.IO) {
                            DuneLog.flush()
                            LogReader.readTail()
                        }.let { logText = it }
                    }
                }
            )
            SettingsDivider()
            SettingsRow(
                icon = Icons.Default.Info,
                title = stringResource(R.string.settings_log_export_title),
                subtitle = stringResource(R.string.settings_log_export_subtitle, LogExport.displayPath()),
                trailingText = Formatter.formatShortFileSize(context, DuneLog.currentLogFile()?.length() ?: 0L),
                onClick = {
                    if (!LogExport.share(context)) {
                        Toast.makeText(context, R.string.log_export_empty, Toast.LENGTH_SHORT).show()
                    }
                }
            )
        }

        SettingsGroup(title = stringResource(R.string.settings_group_about)) {
            SettingsRow(
                icon = Icons.Default.Info,
                title = stringResource(R.string.settings_version_title),
                subtitle = null,
                trailingText = stringResource(R.string.settings_version_value, BuildConfig.VERSION_NAME),
                onClick = null
            )
        }
    }
    logText?.let { content ->
        LogViewerDialog(text = content, onDismiss = { logText = null })
    }
    if (showQuickLayout) {
        QuickLayoutDialog(
            preferences = state.inputPreferences,
            onChange = onInputPreferencesChange,
            onDismiss = { showQuickLayout = false }
        )
    }
    if (showAllowlistDialog) {
        AllowlistDialog(
            draft = allowlistDraft,
            onDraftChange = { allowlistDraft = it },
            onConfirm = {
                onSecurityPreferencesChange(
                    state.securityPreferences.copy(
                        allowedHosts = SecurityPreferences.parseHosts(allowlistDraft)
                    )
                )
                showAllowlistDialog = false
            },
            onDismiss = { showAllowlistDialog = false }
        )
    }
}

@Composable
private fun ThemeStyleSelector(
    selected: ThemeStyle,
    onSelect: (ThemeStyle) -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth().padding(12.dp)) {
        Text(
            text = stringResource(R.string.theme_style_title),
            color = DuneColors.TextPrimary,
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium
        )
        Spacer(Modifier.height(3.dp))
        Text(
            text = stringResource(R.string.theme_style_subtitle),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            lineHeight = 15.sp
        )
        Spacer(Modifier.height(10.dp))
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ThemeStyle.entries.chunked(2).forEach { rowItems ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    rowItems.forEach { style ->
                        val active = style == selected
                        val shape = RoundedCornerShape(10.dp)
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clip(shape)
                                .background(if (active) DuneColors.Gold.copy(alpha = 0.18f) else DuneColors.PanelSoft)
                                .border(1.dp, if (active) DuneColors.Gold.copy(alpha = 0.75f) else DuneColors.Divider, shape)
                                .selectable(selected = active, role = Role.RadioButton) { onSelect(style) }
                                .padding(vertical = 9.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = stringResource(themeStyleLabelRes(style)),
                                color = if (active) DuneColors.GoldLight else DuneColors.TextSecondary,
                                fontSize = 12.sp,
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal
                            )
                        }
                    }
                }
            }
        }
    }
}

private fun themeStyleLabelRes(style: ThemeStyle): Int = when (style) {
    ThemeStyle.CLASSIC_GOLD -> R.string.theme_style_classic_gold
    ThemeStyle.OPPO_BLUE -> R.string.theme_style_oppo_blue
    ThemeStyle.ELEGANT_SILVER -> R.string.theme_style_silver
    ThemeStyle.CHINA_RED -> R.string.theme_style_china_red
}

private fun hapticLabelRes(strength: HapticStrength): Int = when (strength) {
    HapticStrength.LIGHT -> R.string.haptic_light
    HapticStrength.MEDIUM -> R.string.haptic_medium
    HapticStrength.STRONG -> R.string.haptic_strong
}

@Composable
private fun InputSettingsSection(
    preferences: InputPreferences,
    onChange: (InputPreferences) -> Unit,
    onOpenQuickLayout: () -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth().padding(12.dp)) {
        Text(
            text = stringResource(R.string.input_settings_title),
            color = DuneColors.TextPrimary,
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium
        )
        Spacer(Modifier.height(3.dp))
        Text(
            text = stringResource(R.string.input_settings_subtitle),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            lineHeight = 15.sp
        )
        Spacer(Modifier.height(10.dp))
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            HapticStrength.entries.forEach { strength ->
                val active = strength == preferences.hapticStrength
                val shape = RoundedCornerShape(10.dp)
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .clip(shape)
                        .background(if (active) DuneColors.Gold.copy(alpha = 0.18f) else DuneColors.PanelSoft)
                        .border(1.dp, if (active) DuneColors.Gold.copy(alpha = 0.75f) else DuneColors.Divider, shape)
                        .selectable(selected = active, role = Role.RadioButton) {
                            onChange(preferences.copy(hapticStrength = strength))
                        }
                        .padding(vertical = 9.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = stringResource(hapticLabelRes(strength)),
                        color = if (active) DuneColors.GoldLight else DuneColors.TextSecondary,
                        fontSize = 12.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal
                    )
                }
            }
        }
        Spacer(Modifier.height(10.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = stringResource(R.string.key_sound_title),
                    color = DuneColors.TextPrimary,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium
                )
                Text(
                    text = stringResource(R.string.key_sound_subtitle),
                    color = DuneColors.TextSecondary,
                    fontSize = 11.sp
                )
            }
            Switch(
                checked = preferences.keySound,
                onCheckedChange = { onChange(preferences.copy(keySound = it)) }
            )
        }
        Spacer(Modifier.height(6.dp))
        OutlinedButton(
            onClick = onOpenQuickLayout,
            shape = RoundedCornerShape(10.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Text(
                text = stringResource(R.string.quick_layout_button, preferences.sanitized().quickActions.size),
                fontSize = 12.sp
            )
        }
    }
}

@Composable
private fun SecuritySettingsSection(
    preferences: SecurityPreferences,
    onChange: (SecurityPreferences) -> Unit,
    onOpenAllowlist: () -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth().padding(12.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = stringResource(R.string.security_https_only_title),
                    color = DuneColors.TextPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium
                )
                Text(
                    text = stringResource(R.string.security_https_only_subtitle),
                    color = DuneColors.TextSecondary,
                    fontSize = 11.sp,
                    lineHeight = 15.sp
                )
            }
            Switch(
                checked = preferences.httpsOnly,
                onCheckedChange = { onChange(preferences.copy(httpsOnly = it)) }
            )
        }
        SettingsDivider()
        SettingsRow(
            icon = Icons.Default.Search,
            title = stringResource(R.string.security_allowlist_title),
            subtitle = if (preferences.allowedHosts.isEmpty()) {
                stringResource(R.string.security_allowlist_empty)
            } else {
                stringResource(
                    R.string.security_allowlist_summary,
                    preferences.allowedHosts.size,
                    preferences.allowedHosts.joinToString(", ")
                )
            },
            trailingText = stringResource(R.string.action_edit),
            onClick = onOpenAllowlist
        )
        SettingsDivider()
        Text(
            text = stringResource(R.string.security_trust_note),
            color = DuneColors.TextMuted,
            fontSize = 10.sp,
            lineHeight = 14.sp,
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp)
        )
    }
}

@Composable
private fun QuickLayoutDialog(
    preferences: InputPreferences,
    onChange: (InputPreferences) -> Unit,
    onDismiss: () -> Unit
) {
    val safe = preferences.sanitized()
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.quick_layout_dialog_title)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = stringResource(R.string.quick_layout_dialog_hint),
                    color = DuneColors.TextSecondary,
                    fontSize = 12.sp
                )
                safe.quickActions.forEachIndexed { index, action ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = stringResource(R.string.quick_layout_slot, index + 1),
                            color = DuneColors.TextMuted,
                            fontSize = 12.sp,
                            modifier = Modifier.weight(0.7f)
                        )
                        TextButton(onClick = { onChange(safe.cycleQuickAction(index, forward = false)) }) {
                            Text("◀")
                        }
                        Text(
                            text = stringResource(remoteActionLabelRes(action)),
                            color = DuneColors.GoldLight,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.weight(1.2f)
                        )
                        TextButton(onClick = { onChange(safe.cycleQuickAction(index, forward = true)) }) {
                            Text("▶")
                        }
                    }
                }
                TextButton(onClick = { onChange(InputPreferences()) }) {
                    Text(stringResource(R.string.quick_layout_reset))
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.action_done)) }
        }
    )
}

@Composable
private fun AllowlistDialog(
    draft: String,
    onDraftChange: (String) -> Unit,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.security_allowlist_dialog_title)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = stringResource(R.string.security_allowlist_dialog_hint),
                    color = DuneColors.TextSecondary,
                    fontSize = 12.sp
                )
                OutlinedTextField(
                    value = draft,
                    onValueChange = onDraftChange,
                    modifier = Modifier.fillMaxWidth(),
                    placeholder = { Text(stringResource(R.string.security_allowlist_placeholder)) },
                    singleLine = true
                )
            }
        },
        confirmButton = {
            TextButton(onClick = onConfirm) { Text(stringResource(R.string.action_save)) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.action_cancel)) }
        }
    )
}

@Composable
private fun SettingsGroup(
    title: String,
    content: @Composable () -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Text(
            text = title,
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            modifier = Modifier.padding(start = 6.dp, bottom = 6.dp)
        )
        val shape = RoundedCornerShape(18.dp)
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(shape)
                .background(DuneColors.Panel.copy(alpha = 0.92f))
                .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.26f), shape)
        ) {
            content()
        }
    }
}

@Composable
private fun ThemeModeSelector(
    selected: ThemeMode,
    onSelect: (ThemeMode) -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth().padding(12.dp)) {
        Text(
            text = stringResource(R.string.theme_mode_title),
            color = DuneColors.TextPrimary,
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium
        )
        Spacer(Modifier.height(3.dp))
        Text(
            text = stringResource(R.string.theme_mode_subtitle_auto),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            lineHeight = 15.sp
        )
        Spacer(Modifier.height(10.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            ThemeMode.entries.forEach { mode ->
                val active = mode == selected
                val shape = RoundedCornerShape(10.dp)
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .clip(shape)
                        .background(if (active) DuneColors.Gold.copy(alpha = 0.18f) else DuneColors.PanelSoft)
                        .border(1.dp, if (active) DuneColors.Gold.copy(alpha = 0.75f) else DuneColors.Divider, shape)
                        .selectable(selected = active, role = Role.RadioButton) { onSelect(mode) }
                        .padding(vertical = 9.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = stringResource(themeModeLabelRes(mode)),
                        color = if (active) DuneColors.GoldLight else DuneColors.TextSecondary,
                        fontSize = 12.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal
                    )
                }
            }
        }
    }
}

private fun themeModeLabelRes(mode: ThemeMode): Int = when (mode) {
    ThemeMode.AUTO -> R.string.theme_mode_auto
    ThemeMode.LIGHT -> R.string.theme_mode_light
    ThemeMode.DARK -> R.string.theme_mode_dark
}

@Composable
private fun SettingsDivider() {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 62.dp)
            .height(0.6.dp)
            .background(DuneColors.Divider.copy(alpha = 0.65f))
    )
}

@Composable
@Suppress("LongParameterList")
private fun SettingsRow(
    icon: ImageVector,
    title: String,
    subtitle: String?,
    onClick: (() -> Unit)?,
    danger: Boolean = false,
    trailingText: String? = null
) {
    val titleColor = if (danger) DuneColors.Danger else DuneColors.TextPrimary
    val iconColor = if (danger) DuneColors.Danger else DuneColors.GoldLight
    val iconBg = if (danger) DuneColors.Danger.copy(alpha = 0.14f) else DuneColors.Gold.copy(alpha = 0.14f)
    val rowModifier = if (onClick != null) {
        Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
    } else {
        Modifier.fillMaxWidth()
    }
    Row(
        modifier = rowModifier.padding(horizontal = 14.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(36.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(iconBg),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = iconColor,
                modifier = Modifier.size(20.dp)
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                color = titleColor,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium
            )
            if (!subtitle.isNullOrBlank()) {
                Spacer(Modifier.height(2.dp))
                Text(
                    text = subtitle,
                    color = DuneColors.TextSecondary,
                    fontSize = 11.sp,
                    lineHeight = 15.sp
                )
            }
        }
        if (!trailingText.isNullOrBlank()) {
            Spacer(Modifier.width(8.dp))
            Text(
                text = trailingText,
                color = DuneColors.TextMuted,
                fontSize = 12.sp
            )
        }
        if (onClick != null) {
            Spacer(Modifier.width(4.dp))
            Icon(
                imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = DuneColors.TextMuted,
                modifier = Modifier.size(20.dp)
            )
        }
    }
}
