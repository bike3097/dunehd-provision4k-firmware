package com.dunehd.remote.ui.remote

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.dunehd.remote.R
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.PlaybackTracks
import com.dunehd.remote.data.model.PlaylistSelection
import com.dunehd.remote.data.model.TrackKind
import com.dunehd.remote.data.model.MediaTrack
import com.dunehd.remote.data.model.PlaylistItem
import com.dunehd.remote.ui.theme.DuneColors

@Composable
internal fun DuneDialogScaffold(
    title: String,
    subtitle: String? = null,
    maxWidth: Dp = 440.dp,
    borderColor: Color = DuneColors.Gold.copy(alpha = 0.55f),
    onDismiss: () -> Unit,
    content: @Composable ColumnScope.() -> Unit
) {
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .imePadding()
                .padding(horizontal = 20.dp, vertical = 20.dp),
            contentAlignment = Alignment.Center
        ) {
            Surface(
                modifier = Modifier
                    .fillMaxWidth()
                    .widthIn(max = maxWidth),
                shape = RoundedCornerShape(24.dp),
                color = DuneColors.NightMid,
                border = BorderStroke(1.dp, borderColor),
                tonalElevation = 0.dp
            ) {
                Column(modifier = Modifier.padding(20.dp)) {
                    Text(
                        text = title,
                        style = MaterialTheme.typography.titleLarge,
                        color = DuneColors.GoldLight
                    )
                    if (!subtitle.isNullOrBlank()) {
                        Spacer(Modifier.height(3.dp))
                        Text(text = subtitle, color = DuneColors.TextSecondary, fontSize = 12.sp)
                    }
                    Spacer(Modifier.height(12.dp))
                    content()
                }
            }
        }
    }
}

@Composable
fun TextInputDialog(
    text: String,
    error: UiText?,
    isSending: Boolean,
    onTextChange: (String) -> Unit,
    onSend: () -> Unit,
    onDismiss: () -> Unit
) {
    DuneDialogScaffold(
        title = stringResource(R.string.text_dialog_title),
        subtitle = stringResource(R.string.text_dialog_subtitle),
        onDismiss = onDismiss
    ) {
        DuneTextField(
            label = stringResource(R.string.label_text_input),
            value = text,
            onValueChange = onTextChange,
            placeholder = stringResource(R.string.placeholder_text_input),
            enabled = !isSending,
            modifier = Modifier.fillMaxWidth()
        )
        val errorText = error?.asString()
        if (!errorText.isNullOrBlank()) {
            Spacer(Modifier.height(8.dp))
            Text(text = errorText, color = DuneColors.Danger, fontSize = 12.sp)
        }
        Spacer(Modifier.height(14.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            TextButton(onClick = onDismiss, enabled = !isSending) {
                Text(stringResource(R.string.action_cancel), color = DuneColors.TextSecondary)
            }
            Spacer(Modifier.weight(1f))
            Button(
                onClick = onSend,
                enabled = !isSending,
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = DuneColors.Gold,
                    contentColor = DuneColors.NightDeep
                )
            ) {
                if (isSending) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(14.dp),
                        color = DuneColors.NightDeep,
                        strokeWidth = 2.dp
                    )
                    Spacer(Modifier.width(8.dp))
                }
                Text(stringResource(R.string.action_send_text), fontWeight = FontWeight.Bold)
            }
        }
    }
}

@Composable
private fun TrackRow(label: String, selected: Boolean, onClick: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .background(if (selected) DuneColors.Gold.copy(alpha = 0.18f) else DuneColors.Panel.copy(alpha = 0.65f))
            .border(
                1.dp,
                if (selected) DuneColors.Gold.copy(alpha = 0.7f) else DuneColors.Divider,
                RoundedCornerShape(10.dp)
            )
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = label,
            color = if (selected) DuneColors.GoldLight else DuneColors.TextPrimary,
            fontSize = 13.sp,
            modifier = Modifier.weight(1f),
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )
        if (selected) {
            Spacer(Modifier.width(8.dp))
            Text(
                text = stringResource(R.string.track_selected),
                color = DuneColors.Gold,
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium
            )
        }
    }
}

@Composable
fun TrackDialog(
    kind: TrackKind,
    tracks: PlaybackTracks?,
    loading: Boolean,
    error: UiText?,
    onSelectAudio: (Int) -> Unit,
    onSelectSubtitle: (Int?) -> Unit,
    onDismiss: () -> Unit
) {
    val titleRes = if (kind == TrackKind.AUDIO) R.string.track_dialog_title_audio else R.string.track_dialog_title_subtitle
    DuneDialogScaffold(
        title = stringResource(titleRes),
        subtitle = stringResource(R.string.track_dialog_subtitle),
        onDismiss = onDismiss
    ) {
        val errorText = error?.asString()
        when {
            loading -> {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(vertical = 18.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(16.dp),
                        color = DuneColors.Gold,
                        strokeWidth = 2.dp
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.track_loading), color = DuneColors.GoldLight, fontSize = 12.sp)
                }
            }
            !errorText.isNullOrBlank() -> {
                Text(text = errorText, color = DuneColors.Danger, fontSize = 12.sp)
            }
            tracks == null -> Unit
            kind == TrackKind.AUDIO -> AudioTrackList(tracks, onSelectAudio)
            else -> SubtitleTrackList(tracks, onSelectSubtitle)
        }
        Spacer(Modifier.height(10.dp))
        TextButton(
            onClick = onDismiss,
            modifier = Modifier.align(Alignment.End)
        ) {
            Text(stringResource(R.string.action_close), color = DuneColors.TextSecondary)
        }
    }
}

@Composable
private fun AudioTrackList(tracks: PlaybackTracks, onSelect: (Int) -> Unit) {
    if (tracks.audioTracks.isEmpty()) {
        Text(stringResource(R.string.track_empty), color = DuneColors.TextSecondary, fontSize = 12.sp)
        return
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(max = 340.dp)
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        tracks.audioTracks.forEach { track ->
            TrackRow(
                label = track.displayLabel(),
                selected = tracks.currentAudioIndex == track.index,
                onClick = { onSelect(track.index) }
            )
        }
    }
}

@Composable
private fun SubtitleTrackList(tracks: PlaybackTracks, onSelect: (Int?) -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(max = 340.dp)
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        val offSelected = !tracks.subtitleEnabled || tracks.currentSubtitleIndex == null
        TrackRow(
            label = stringResource(R.string.track_subtitle_off),
            selected = offSelected,
            onClick = { onSelect(null) }
        )
        if (tracks.subtitleTracks.isEmpty()) {
            Spacer(Modifier.height(2.dp))
            Text(stringResource(R.string.track_empty), color = DuneColors.TextSecondary, fontSize = 12.sp)
        } else {
            tracks.subtitleTracks.forEach { track ->
                TrackRow(
                    label = track.displayLabel(),
                    selected = tracks.subtitleEnabled && tracks.currentSubtitleIndex == track.index,
                    onClick = { onSelect(track.index) }
                )
            }
        }
    }
}

@Composable
private fun MediaTrack.displayLabel(): String =
    label.ifBlank { stringResource(R.string.track_fallback, index) }

@Composable
private fun PlaylistRow(item: PlaylistItem, onClick: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .background(DuneColors.Panel.copy(alpha = 0.65f))
            .border(1.dp, DuneColors.Divider, RoundedCornerShape(10.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 9.dp)
    ) {
        Text(
            text = if (item.title.isBlank()) stringResource(R.string.playlist_unknown_item) else item.title,
            color = DuneColors.TextPrimary,
            fontSize = 13.sp,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )
        if (item.subtitle.isNotBlank()) {
            Text(
                text = item.subtitle,
                color = DuneColors.TextSecondary,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
fun PlaylistDialog(
    playlist: PlaylistSelection?,
    loading: Boolean,
    error: UiText?,
    onSelect: (Int) -> Unit,
    onDismiss: () -> Unit
) {
    DuneDialogScaffold(
        title = stringResource(R.string.playlist_dialog_title),
        subtitle = stringResource(R.string.playlist_dialog_subtitle),
        onDismiss = onDismiss
    ) {
        val errorText = error?.asString()
        when {
            loading -> {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(vertical = 18.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(16.dp),
                        color = DuneColors.Gold,
                        strokeWidth = 2.dp
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.playlist_loading), color = DuneColors.GoldLight, fontSize = 12.sp)
                }
            }
            !errorText.isNullOrBlank() -> {
                Text(text = errorText, color = DuneColors.Danger, fontSize = 12.sp)
            }
            playlist != null && playlist.items.isEmpty() -> {
                Text(stringResource(R.string.playlist_empty), color = DuneColors.TextSecondary, fontSize = 12.sp)
            }
            playlist != null -> {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 360.dp)
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    playlist.items.forEach { item ->
                        PlaylistRow(item = item, onClick = { onSelect(item.index) })
                    }
                }
            }
            else -> Unit
        }
        Spacer(Modifier.height(10.dp))
        TextButton(
            onClick = onDismiss,
            modifier = Modifier.align(Alignment.End)
        ) {
            Text(stringResource(R.string.action_close), color = DuneColors.TextSecondary)
        }
    }
}

@Composable
fun DeviceManagerDialog(
    devices: List<DeviceConfig>,
    activeId: String,
    connected: Boolean,
    onSelect: (String) -> Unit,
    onDelete: (String) -> Unit,
    onWake: (String) -> Unit,
    onAdd: () -> Unit,
    onDismiss: () -> Unit
) {
    DuneDialogScaffold(
        title = stringResource(R.string.device_manager_title),
        subtitle = stringResource(R.string.device_manager_subtitle),
        onDismiss = onDismiss
    ) {
        DeviceManagerBody(
            devices = devices,
            activeId = activeId,
            connected = connected,
            onSelect = onSelect,
            onDelete = onDelete,
            onWake = onWake,
            maxListHeight = 380.dp
        )
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            TextButton(onClick = onDismiss) {
                Text(stringResource(R.string.action_close), color = DuneColors.TextSecondary)
            }
            Spacer(Modifier.weight(1f))
            AddDeviceButton(onAdd = onAdd)
        }
    }
}

@Composable
@Suppress("LongParameterList")
private fun DeviceManagerBody(
    devices: List<DeviceConfig>,
    activeId: String,
    connected: Boolean,
    onSelect: (String) -> Unit,
    onDelete: (String) -> Unit,
    onWake: (String) -> Unit,
    maxListHeight: Dp?
) {
    if (devices.isEmpty()) {
        Text(
            text = stringResource(R.string.device_manager_empty),
            color = DuneColors.TextSecondary,
            fontSize = 12.sp,
            lineHeight = 18.sp
        )
        return
    }
    val listModifier = if (maxListHeight != null) {
        Modifier.fillMaxWidth().heightIn(max = maxListHeight).verticalScroll(rememberScrollState())
    } else {
        Modifier.fillMaxWidth()
    }
    Column(
        modifier = listModifier,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        devices.forEach { device ->
            DeviceManagerRow(
                device = device,
                active = device.id == activeId,
                connected = connected && device.id == activeId,
                onSelect = { onSelect(device.id) },
                onDelete = { onDelete(device.id) },
                onWake = { onWake(device.id) }
            )
        }
    }
}

@Composable
private fun AddDeviceButton(onAdd: () -> Unit) {
    Button(
        onClick = onAdd,
        shape = RoundedCornerShape(12.dp),
        colors = ButtonDefaults.buttonColors(
            containerColor = DuneColors.Gold,
            contentColor = DuneColors.NightDeep
        )
    ) {
        Text(stringResource(R.string.action_add_device), fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun DeviceManagerRow(
    device: DeviceConfig,
    active: Boolean,
    connected: Boolean,
    onSelect: () -> Unit,
    onDelete: () -> Unit,
    onWake: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(DuneColors.Panel.copy(alpha = 0.75f))
            .border(
                1.dp,
                if (active) DuneColors.Gold.copy(alpha = 0.6f) else DuneColors.Divider,
                RoundedCornerShape(14.dp)
            )
            .padding(horizontal = 12.dp, vertical = 10.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = device.displayName.ifBlank { stringResource(R.string.device_unnamed) },
                    color = DuneColors.TextPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = device.displayAddress,
                    color = DuneColors.TextSecondary,
                    fontSize = 11.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (device.macAddress.isNotBlank()) {
                    Text(
                        text = stringResource(R.string.device_mac_summary, device.macAddress),
                        color = DuneColors.TextMuted,
                        fontSize = 10.sp
                    )
                }
            }
            if (active) {
                Text(
                    text = stringResource(if (connected) R.string.device_connected_badge else R.string.device_active_badge),
                    color = DuneColors.Gold,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            OutlinedButton(
                onClick = onSelect,
                shape = RoundedCornerShape(10.dp),
                border = BorderStroke(1.dp, DuneColors.Gold.copy(alpha = 0.65f)),
                colors = ButtonDefaults.outlinedButtonColors(contentColor = DuneColors.GoldLight),
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 4.dp)
            ) {
                Text(stringResource(R.string.action_connect_device), fontSize = 11.sp)
            }
            if (device.macAddress.isNotBlank()) {
                OutlinedButton(
                    onClick = onWake,
                    shape = RoundedCornerShape(10.dp),
                    border = BorderStroke(1.dp, DuneColors.Gold.copy(alpha = 0.4f)),
                    colors = ButtonDefaults.outlinedButtonColors(contentColor = DuneColors.TextPrimary),
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 4.dp)
                ) {
                    Text(stringResource(R.string.action_wake), fontSize = 11.sp)
                }
            }
            Spacer(Modifier.weight(1f))
            TextButton(
                onClick = onDelete,
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 8.dp, vertical = 4.dp)
            ) {
                Text(stringResource(R.string.action_delete), color = DuneColors.Danger, fontSize = 11.sp)
            }
        }
    }
}
