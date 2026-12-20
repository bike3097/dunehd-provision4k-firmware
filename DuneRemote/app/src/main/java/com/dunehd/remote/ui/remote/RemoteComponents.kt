package com.dunehd.remote.ui.remote

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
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
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.dunehd.remote.R
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.MediaType
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.ServerInfo
import com.dunehd.remote.ui.theme.DuneColors
import com.dunehd.remote.ui.theme.LocalDuneColors
import java.util.Locale

enum class RemoteButtonStyle {
    Default,
    Primary,
    Danger
}

@Composable
fun DuneGridBackground(modifier: Modifier = Modifier) {
    val colors = LocalDuneColors.current
    Canvas(modifier = modifier) {
        val glowCenter = androidx.compose.ui.geometry.Offset(size.width * 0.86f, size.height * 0.04f)
        val glowRadius = size.width * 0.9f
        drawCircle(
            brush = Brush.radialGradient(
                colors = listOf(colors.backdropGlow, Color.Transparent),
                center = glowCenter,
                radius = glowRadius
            ),
            radius = glowRadius,
            center = glowCenter
        )
        // 放映机镜头光晕：极淡同心圆，呼应胶片放映主题
        drawCircle(
            color = colors.gold.copy(alpha = 0.06f),
            radius = size.width * 0.30f,
            center = glowCenter,
            style = Stroke(width = 1.dp.toPx())
        )
        drawCircle(
            color = colors.gold.copy(alpha = 0.04f),
            radius = size.width * 0.22f,
            center = glowCenter,
            style = Stroke(width = 1.dp.toPx())
        )
        // 35mm 胶片齿孔：贴合两侧边缘的极淡圆角孔，增强影视发烧友主题识别
        val holeWidth = 6.dp.toPx()
        val holeHeight = 10.dp.toPx()
        val holeGap = 28.dp.toPx()
        val holeInset = 4.dp.toPx()
        val holeRadius = androidx.compose.ui.geometry.CornerRadius(2.dp.toPx())
        val holeColor = colors.gold.copy(alpha = 0.11f)
        var holeY = holeGap / 2f
        while (holeY < size.height) {
            drawRoundRect(
                color = holeColor,
                topLeft = androidx.compose.ui.geometry.Offset(holeInset, holeY),
                size = androidx.compose.ui.geometry.Size(holeWidth, holeHeight),
                cornerRadius = holeRadius
            )
            drawRoundRect(
                color = holeColor,
                topLeft = androidx.compose.ui.geometry.Offset(size.width - holeInset - holeWidth, holeY),
                size = androidx.compose.ui.geometry.Size(holeWidth, holeHeight),
                cornerRadius = holeRadius
            )
            holeY += holeGap
        }
        // 柔和网格底纹
        val step = 34.dp.toPx()
        val lineColor = colors.backdropGrid
        var x = 0f
        while (x <= size.width) {
            drawLine(lineColor, androidx.compose.ui.geometry.Offset(x, 0f), androidx.compose.ui.geometry.Offset(x, size.height), 1f)
            x += step
        }
        var y = 0f
        while (y <= size.height) {
            drawLine(lineColor, androidx.compose.ui.geometry.Offset(0f, y), androidx.compose.ui.geometry.Offset(size.width, y), 1f)
            y += step
        }
    }
}

@Composable
fun RemoteHeader(
    state: RemoteUiState,
    onOpenSettings: () -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = stringResource(R.string.remote_brand_tag),
                style = MaterialTheme.typography.labelSmall,
                color = DuneColors.Gold,
                letterSpacing = 2.2.sp
            )
            StatusPill(status = state.connectionStatus, onClick = onOpenSettings)
        }
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = stringResource(R.string.app_name),
                    style = MaterialTheme.typography.headlineMedium,
                    color = DuneColors.TextPrimary
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = stringResource(R.string.remote_subtitle),
                    style = MaterialTheme.typography.bodyMedium,
                    color = DuneColors.TextSecondary
                )
            }
        }
        Spacer(Modifier.height(6.dp))
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(1.dp)
                .background(
                    Brush.horizontalGradient(
                        listOf(
                            DuneColors.Gold.copy(alpha = 0.9f),
                            DuneColors.Gold.copy(alpha = 0.25f),
                            Color.Transparent
                        )
                    )
                )
        )
    }
}

@Composable
fun CompactPageHeader(
    title: String,
    state: RemoteUiState,
    onOpenSettings: () -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(44.dp)
        ) {
            Text(
                text = title,
                style = MaterialTheme.typography.titleLarge,
                color = DuneColors.TextPrimary,
                modifier = Modifier.align(Alignment.Center)
            )
            StatusPill(
                status = state.connectionStatus,
                onClick = onOpenSettings,
                modifier = Modifier.align(Alignment.CenterEnd)
            )
        }
        Spacer(Modifier.height(4.dp))
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(1.dp)
                .background(
                    Brush.horizontalGradient(
                        listOf(
                            DuneColors.Gold.copy(alpha = 0.75f),
                            DuneColors.Gold.copy(alpha = 0.2f),
                            Color.Transparent
                        )
                    )
                )
        )
    }
}

@Composable
private fun StatusPill(
    status: ConnectionStatus,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val (label, dotColor) = when (status) {
        ConnectionStatus.DISCONNECTED -> stringResource(R.string.status_disconnected) to DuneColors.TextMuted
        ConnectionStatus.CONNECTING -> stringResource(R.string.status_connecting) to DuneColors.Warning
        ConnectionStatus.CONNECTED -> stringResource(R.string.status_connected) to DuneColors.Success
        ConnectionStatus.RECONNECTING -> stringResource(R.string.status_reconnecting) to DuneColors.Warning
        ConnectionStatus.ERROR -> stringResource(R.string.status_error) to DuneColors.Danger
    }
    val shape = RoundedCornerShape(50)
    Row(
        modifier = modifier
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.86f))
            .border(1.dp, DuneColors.Gold.copy(alpha = 0.32f), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(7.dp)
                .clip(CircleShape)
                .background(dotColor)
        )
        Spacer(Modifier.width(6.dp))
        Text(
            text = label,
            color = DuneColors.TextPrimary,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium
        )
    }
}

@Composable
fun NowPlayingCard(
    state: RemoteUiState,
    onOpenSettings: () -> Unit,
    onWake: () -> Unit,
    showConnectAction: Boolean = true
) {
    val player = state.player
    val connected = state.connectionStatus == ConnectionStatus.CONNECTED
    val shape = RoundedCornerShape(18.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.92f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.3f), shape)
            .padding(horizontal = 15.dp, vertical = 12.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = stringResource(R.string.now_playing_title),
                color = DuneColors.Gold,
                fontSize = 9.sp,
                letterSpacing = 2.sp,
                fontWeight = FontWeight.Medium
            )
            val (badgeText, badgeColor) = when {
                !connected -> stringResource(R.string.badge_standby) to DuneColors.TextMuted
                player.active && player.isPlaying -> stringResource(R.string.badge_playing) to DuneColors.Success
                player.active -> stringResource(R.string.badge_paused) to DuneColors.Warning
                else -> stringResource(R.string.badge_idle) to DuneColors.TextMuted
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(6.dp)
                        .clip(CircleShape)
                        .background(badgeColor)
                )
                Spacer(Modifier.width(5.dp))
                Text(text = badgeText, color = badgeColor, fontSize = 11.sp, fontWeight = FontWeight.Medium)
            }
        }
        Spacer(Modifier.height(8.dp))

        if (player.active) {
            val displayTitle = player.title.ifBlank { stringResource(R.string.now_playing_unknown) }
            val mediaLabel = when (player.mediaType) {
                MediaType.VIDEO -> stringResource(R.string.media_video)
                MediaType.AUDIO -> stringResource(R.string.media_audio)
                MediaType.PICTURE -> stringResource(R.string.media_picture)
                else -> ""
            }
            val displaySubtitle = player.subtitle.ifBlank { mediaLabel }
            Text(
                text = displayTitle,
                color = DuneColors.TextPrimary,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            if (displaySubtitle.isNotBlank()) {
                Spacer(Modifier.height(2.dp))
                Text(
                    text = displaySubtitle,
                    color = DuneColors.TextSecondary,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            val streamInfo = player.streamInfo
            val audioMeta = listOf(streamInfo.audioCodec, streamInfo.audioLanguage)
                .filter(String::isNotBlank)
                .joinToString(" ")
            val mediaMeta = listOf(streamInfo.resolution, streamInfo.videoCodec, audioMeta)
                .filter(String::isNotBlank)
                .joinToString(" · ")
            if (mediaMeta.isNotBlank()) {
                Spacer(Modifier.height(2.dp))
                Text(
                    text = mediaMeta,
                    color = DuneColors.GoldLight.copy(alpha = 0.85f),
                    fontSize = 10.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            if (player.totalSeconds > 0) {
                Spacer(Modifier.height(10.dp))
                PlayerProgressBar(
                    progress = player.percentage / 100f,
                    contentDescription = stringResource(R.string.cd_playback_progress)
                )
                Spacer(Modifier.height(5.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(
                        text = formatTime(player.elapsedSeconds),
                        color = DuneColors.TextSecondary,
                        fontSize = 10.sp
                    )
                    Text(
                        text = formatTime(player.totalSeconds),
                        color = DuneColors.TextSecondary,
                        fontSize = 10.sp
                    )
                }
            } else if (player.elapsedSeconds > 0) {
                Spacer(Modifier.height(8.dp))
                Text(
                    text = formatTime(player.elapsedSeconds),
                    color = DuneColors.TextSecondary,
                    fontSize = 10.sp
                )
            }
        } else {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = stringResource(if (connected) R.string.now_playing_none else R.string.now_playing_not_connected),
                        color = DuneColors.TextPrimary,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = stringResource(
                            if (connected) R.string.now_playing_connected_hint else R.string.now_playing_connect_hint
                        ),
                        color = DuneColors.TextSecondary,
                        fontSize = 11.sp,
                        lineHeight = 16.sp
                    )
                }
                if (!connected && showConnectAction) {
                    Spacer(Modifier.width(8.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        OutlinedButton(
                            onClick = onOpenSettings,
                            shape = RoundedCornerShape(10.dp),
                            border = BorderStroke(1.dp, DuneColors.Gold.copy(alpha = 0.65f)),
                            colors = ButtonDefaults.outlinedButtonColors(contentColor = DuneColors.GoldLight),
                            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 5.dp)
                        ) {
                            Text(stringResource(R.string.action_connect_device), fontSize = 11.sp)
                        }
                        if (state.config.macAddress.isNotBlank()) {
                            OutlinedButton(
                                onClick = onWake,
                                shape = RoundedCornerShape(10.dp),
                                border = BorderStroke(1.dp, DuneColors.Gold.copy(alpha = 0.45f)),
                                colors = ButtonDefaults.outlinedButtonColors(contentColor = DuneColors.TextPrimary),
                                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 5.dp)
                            ) {
                                Text(stringResource(R.string.action_wake), fontSize = 11.sp)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PlayerProgressBar(progress: Float, contentDescription: String) {
    val fraction = progress.coerceIn(0f, 1f)
    val colors = LocalDuneColors.current
    Canvas(
        modifier = Modifier
            .fillMaxWidth()
            .height(5.dp)
            .semantics {
                this.contentDescription = contentDescription
                progressBarRangeInfo = ProgressBarRangeInfo(fraction, 0f..1f)
            }
    ) {
        drawRoundRect(
            color = colors.progressTrack,
            cornerRadius = androidx.compose.ui.geometry.CornerRadius(size.height / 2f)
        )
        if (fraction > 0f) {
            drawRoundRect(
                brush = Brush.horizontalGradient(listOf(colors.goldDim, colors.goldLight)),
                size = androidx.compose.ui.geometry.Size(width = size.width * fraction, height = size.height),
                cornerRadius = androidx.compose.ui.geometry.CornerRadius(size.height / 2f)
            )
        }
    }
}

@Composable
fun RemoteConsole(
    connected: Boolean,
    onAction: (RemoteAction) -> Unit,
    onPower: () -> Unit
) {
    val shape = RoundedCornerShape(28.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(
                Brush.verticalGradient(
                    listOf(DuneColors.ConsoleTop, DuneColors.ConsoleBottom)
                )
            )
            .border(1.dp, DuneColors.Gold.copy(alpha = 0.5f), shape)
            .padding(horizontal = 15.dp, vertical = 14.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            RemoteKeyButton(
                label = stringResource(R.string.key_power),
                onClick = onPower,
                style = RemoteButtonStyle.Danger,
                dotColor = DuneColors.Danger,
                modifier = Modifier.weight(1f)
            )
            RemoteKeyButton(
                label = stringResource(R.string.key_mute),
                onClick = { onAction(RemoteAction.MUTE) },
                modifier = Modifier.weight(1f)
            )
        }
        Spacer(Modifier.height(14.dp))
        Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            DPad(onAction = onAction)
        }
        Spacer(Modifier.height(14.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            RemoteKeyButton(stringResource(R.string.key_back), onClick = { onAction(RemoteAction.BACK) }, modifier = Modifier.weight(1f))
            RemoteKeyButton(stringResource(R.string.key_home), onClick = { onAction(RemoteAction.HOME) }, modifier = Modifier.weight(1f))
        }
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            RemoteKeyButton(stringResource(R.string.key_menu), onClick = { onAction(RemoteAction.MENU) }, modifier = Modifier.weight(1f))
            RemoteKeyButton(stringResource(R.string.key_info), onClick = { onAction(RemoteAction.INFO) }, modifier = Modifier.weight(1f))
            RemoteKeyButton(
                label = stringResource(R.string.key_codec_info),
                onClick = { onAction(RemoteAction.CODEC_INFO) },
                modifier = Modifier.weight(1f)
            )
        }
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            RemoteKeyButton(
                label = stringResource(R.string.key_play_pause),
                onClick = { onAction(RemoteAction.PLAY_PAUSE) },
                style = RemoteButtonStyle.Primary,
                modifier = Modifier.weight(1.35f)
            )
            RemoteKeyButton(stringResource(R.string.key_stop), onClick = { onAction(RemoteAction.STOP) }, modifier = Modifier.weight(0.85f))
        }
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            RemoteKeyButton(
                label = stringResource(R.string.key_previous),
                onClick = { onAction(RemoteAction.PREVIOUS) },
                modifier = Modifier.weight(1f)
            )
            RemoteKeyButton(
                label = stringResource(R.string.key_next),
                onClick = { onAction(RemoteAction.NEXT) },
                modifier = Modifier.weight(1f)
            )
        }
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            RemoteKeyButton(
                label = stringResource(R.string.key_rewind),
                onClick = { onAction(RemoteAction.REWIND) },
                compact = true,
                repeat = true,
                modifier = Modifier.weight(1f)
            )
            RemoteKeyButton(
                label = stringResource(R.string.key_fast_forward),
                onClick = { onAction(RemoteAction.FAST_FORWARD) },
                compact = true,
                repeat = true,
                modifier = Modifier.weight(1f)
            )
            RemoteKeyButton(
                label = stringResource(R.string.key_volume_down),
                onClick = { onAction(RemoteAction.VOLUME_DOWN) },
                compact = true,
                repeat = true,
                modifier = Modifier.weight(1f)
            )
            RemoteKeyButton(
                label = stringResource(R.string.key_volume_up),
                onClick = { onAction(RemoteAction.VOLUME_UP) },
                compact = true,
                repeat = true,
                modifier = Modifier.weight(1f)
            )
        }
        Spacer(Modifier.height(9.dp))
        Text(
            text = stringResource(if (connected) R.string.console_connected_hint else R.string.console_disconnected_hint),
            color = DuneColors.TextMuted,
            fontSize = 10.sp,
            modifier = Modifier.fillMaxWidth(),
            textAlign = TextAlign.Center
        )
        Spacer(Modifier.height(3.dp))
        Text(
            text = stringResource(R.string.console_long_press_hint),
            color = DuneColors.TextMuted,
            fontSize = 9.sp,
            modifier = Modifier.fillMaxWidth(),
            textAlign = TextAlign.Center
        )
    }
}

@Composable
fun MediaToolsPanel(
    connected: Boolean,
    onOpenText: () -> Unit,
    onOpenSubtitles: () -> Unit,
    onOpenAudio: () -> Unit,
    onOpenPlaylist: () -> Unit
) {
    val shape = RoundedCornerShape(20.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.92f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.3f), shape)
            .padding(horizontal = 14.dp, vertical = 14.dp)
    ) {
        Text(
            text = stringResource(R.string.media_tools_title),
            color = DuneColors.GoldLight,
            style = MaterialTheme.typography.titleMedium
        )
        Spacer(Modifier.height(3.dp))
        Text(
            text = stringResource(R.string.media_tools_subtitle),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            lineHeight = 16.sp
        )
        Spacer(Modifier.height(10.dp))
        Text(
            text = stringResource(if (connected) R.string.console_connected_hint else R.string.console_disconnected_hint),
            color = DuneColors.TextMuted,
            fontSize = 10.sp
        )
        Spacer(Modifier.height(10.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            MediaToolCard(
                label = stringResource(R.string.tool_text),
                description = stringResource(R.string.tool_text_desc),
                onClick = onOpenText,
                modifier = Modifier.weight(1f)
            )
            MediaToolCard(
                label = stringResource(R.string.tool_subtitles),
                description = stringResource(R.string.tool_subtitles_desc),
                onClick = onOpenSubtitles,
                modifier = Modifier.weight(1f)
            )
        }
        Spacer(Modifier.height(10.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            MediaToolCard(
                label = stringResource(R.string.tool_audio),
                description = stringResource(R.string.tool_audio_desc),
                onClick = onOpenAudio,
                modifier = Modifier.weight(1f)
            )
            MediaToolCard(
                label = stringResource(R.string.tool_playlist),
                description = stringResource(R.string.tool_playlist_desc),
                onClick = onOpenPlaylist,
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@Composable
private fun MediaToolCard(
    label: String,
    description: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val shape = RoundedCornerShape(14.dp)
    Column(
        modifier = modifier
            .clip(shape)
            .background(DuneColors.PanelSoft.copy(alpha = 0.9f))
            .border(1.dp, DuneColors.Gold.copy(alpha = 0.35f), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 12.dp)
    ) {
        Text(
            text = label,
            color = DuneColors.GoldLight,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold
        )
        Spacer(Modifier.height(4.dp))
        Text(
            text = description,
            color = DuneColors.TextSecondary,
            fontSize = 10.sp,
            lineHeight = 15.sp
        )
    }
}

@Composable
private fun RemoteKeyButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    style: RemoteButtonStyle = RemoteButtonStyle.Default,
    compact: Boolean = false,
    dotColor: Color? = null,
    repeat: Boolean = false
) {
    var pressed by remember { mutableStateOf(false) }
    val haptic = LocalHapticFeedback.current
    val scale by animateFloatAsState(if (pressed) 0.955f else 1f, label = "remoteKeyScale")
    val shape = RoundedCornerShape(12.dp)

    val baseColor = when (style) {
        RemoteButtonStyle.Default -> DuneColors.PanelSoft
        RemoteButtonStyle.Primary -> DuneColors.PanelRaised
        RemoteButtonStyle.Danger -> DuneColors.Danger.copy(alpha = 0.2f)
    }
    val pressedColor = when (style) {
        RemoteButtonStyle.Default -> DuneColors.PanelRaised
        RemoteButtonStyle.Primary -> DuneColors.Gold.copy(alpha = 0.28f)
        RemoteButtonStyle.Danger -> DuneColors.Danger.copy(alpha = 0.38f)
    }
    val bg by animateColorAsState(if (pressed) pressedColor else baseColor, label = "remoteKeyBg")
    val borderColor = when (style) {
        RemoteButtonStyle.Default -> DuneColors.Divider
        RemoteButtonStyle.Primary -> DuneColors.Gold.copy(alpha = 0.8f)
        RemoteButtonStyle.Danger -> DuneColors.Danger.copy(alpha = 0.75f)
    }
    val textColor = when (style) {
        RemoteButtonStyle.Default -> DuneColors.TextPrimary
        RemoteButtonStyle.Primary -> DuneColors.GoldLight
        RemoteButtonStyle.Danger -> DuneColors.DangerContent
    }

    Row(
        modifier = modifier
            .height(if (compact) 40.dp else 44.dp)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(shape)
            .background(bg)
            .border(1.dp, borderColor, shape)
            .keyPress(repeat = repeat, onPressedChange = { pressed = it }) {
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                onClick()
            }
            .semantics {
                role = Role.Button
                onClick {
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    onClick()
                    true
                }
            }
            .padding(horizontal = 4.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (dotColor != null) {
            Box(
                modifier = Modifier
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(dotColor)
            )
            Spacer(Modifier.width(6.dp))
        }
        Text(
            text = label,
            color = textColor,
            fontSize = if (compact) 11.5.sp else 13.sp,
            fontWeight = if (style == RemoteButtonStyle.Primary) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun DPad(onAction: (RemoteAction) -> Unit) {
    val haptic = LocalHapticFeedback.current
    var okPressed by remember { mutableStateOf(false) }
    val okScale by animateFloatAsState(if (okPressed) 0.94f else 1f, label = "okScale")
    val upLabel = stringResource(R.string.key_direction_up)
    val downLabel = stringResource(R.string.key_direction_down)
    val leftLabel = stringResource(R.string.key_direction_left)
    val rightLabel = stringResource(R.string.key_direction_right)
    val okLabel = stringResource(R.string.key_ok)
    val colors = LocalDuneColors.current

    fun press(action: RemoteAction) {
        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        onAction(action)
    }

    Box(
        modifier = Modifier
            .size(194.dp)
            .clip(CircleShape)
            .background(
                Brush.radialGradient(
                    colors = listOf(colors.panelRaised, colors.panel, colors.dpadCenter)
                )
            )
            .border(1.dp, colors.gold.copy(alpha = 0.48f), CircleShape)
    ) {
        Canvas(modifier = Modifier.matchParentSize()) {
            val c = center
            val r = size.minDimension / 2f
            drawCircle(
                color = colors.dpadRing,
                radius = r * 0.93f,
                center = c,
                style = Stroke(width = 2.dp.toPx())
            )
            drawCircle(
                color = colors.gold.copy(alpha = 0.16f),
                radius = r * 0.69f,
                center = c,
                style = Stroke(width = 1.dp.toPx())
            )
            val arrowColor = colors.goldLight.copy(alpha = 0.88f)
            val tipOffset = r * 0.82f
            val baseOffset = r * 0.69f
            val halfWidth = r * 0.085f
            // 上
            drawPath(
                Path().apply {
                    moveTo(c.x, c.y - tipOffset)
                    lineTo(c.x - halfWidth, c.y - baseOffset)
                    lineTo(c.x + halfWidth, c.y - baseOffset)
                    close()
                },
                arrowColor
            )
            // 下
            drawPath(
                Path().apply {
                    moveTo(c.x, c.y + tipOffset)
                    lineTo(c.x - halfWidth, c.y + baseOffset)
                    lineTo(c.x + halfWidth, c.y + baseOffset)
                    close()
                },
                arrowColor
            )
            // 左
            drawPath(
                Path().apply {
                    moveTo(c.x - tipOffset, c.y)
                    lineTo(c.x - baseOffset, c.y - halfWidth)
                    lineTo(c.x - baseOffset, c.y + halfWidth)
                    close()
                },
                arrowColor
            )
            // 右
            drawPath(
                Path().apply {
                    moveTo(c.x + tipOffset, c.y)
                    lineTo(c.x + baseOffset, c.y - halfWidth)
                    lineTo(c.x + baseOffset, c.y + halfWidth)
                    close()
                },
                arrowColor
            )
        }

        // 四向触控区域（位于中心 OK 之下）
        Box(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .size(width = 128.dp, height = 58.dp)
                .semantics {
                    contentDescription = upLabel
                    role = Role.Button
                    onClick { press(RemoteAction.UP); true }
                }
                .keyPress(repeat = true) { press(RemoteAction.UP) }
        )
        Box(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .size(width = 128.dp, height = 58.dp)
                .semantics {
                    contentDescription = downLabel
                    role = Role.Button
                    onClick { press(RemoteAction.DOWN); true }
                }
                .keyPress(repeat = true) { press(RemoteAction.DOWN) }
        )
        Box(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .size(width = 58.dp, height = 128.dp)
                .semantics {
                    contentDescription = leftLabel
                    role = Role.Button
                    onClick { press(RemoteAction.LEFT); true }
                }
                .keyPress(repeat = true) { press(RemoteAction.LEFT) }
        )
        Box(
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .size(width = 58.dp, height = 128.dp)
                .semantics {
                    contentDescription = rightLabel
                    role = Role.Button
                    onClick { press(RemoteAction.RIGHT); true }
                }
                .keyPress(repeat = true) { press(RemoteAction.RIGHT) }
        )

        // 中心 OK
        Box(
            modifier = Modifier
                .align(Alignment.Center)
                .size(70.dp)
                .graphicsLayer {
                    scaleX = okScale
                    scaleY = okScale
                }
                .clip(CircleShape)
                .background(Brush.verticalGradient(listOf(colors.goldLight, colors.gold)))
                .border(1.dp, colors.goldLight.copy(alpha = 0.9f), CircleShape)
                .keyPress(onPressedChange = { okPressed = it }) {
                    haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                    onAction(RemoteAction.SELECT)
                }
                .semantics {
                    contentDescription = okLabel
                    role = Role.Button
                    onClick {
                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        onAction(RemoteAction.SELECT)
                        true
                    }
                },
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = stringResource(R.string.key_ok),
                color = colors.onPrimary,
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold,
                letterSpacing = 1.sp
            )
        }
    }
}

@Composable
fun ConnectionDialog(
    state: RemoteUiState,
    onDismiss: () -> Unit,
    onUpdateDraft: (DeviceConfig) -> Unit,
    onTest: () -> Unit,
    onSaveAndConnect: () -> Unit,
    onDisconnect: () -> Unit,
    onStartDiscovery: () -> Unit,
    onSelectDiscovered: (com.dunehd.remote.data.model.DiscoveredDevice) -> Unit
) {
    Dialog(
        onDismissRequest = { if (!state.isTesting) onDismiss() },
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
                    .widthIn(max = 440.dp),
                shape = RoundedCornerShape(24.dp),
                color = DuneColors.Panel,
                border = BorderStroke(1.dp, DuneColors.Gold.copy(alpha = 0.55f)),
                tonalElevation = 0.dp
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(20.dp)
                ) {
                    ConnectionSettingsBody(
                        state = state,
                        onDismiss = onDismiss,
                        onUpdateDraft = onUpdateDraft,
                        onTest = onTest,
                        onSaveAndConnect = onSaveAndConnect,
                        onDisconnect = onDisconnect,
                        onStartDiscovery = onStartDiscovery,
                        onSelectDiscovered = onSelectDiscovered
                    )
                }
            }
        }
    }
}

@Composable
@Suppress("LongParameterList")
private fun ColumnScope.ConnectionSettingsBody(
    state: RemoteUiState,
    onDismiss: () -> Unit,
    onUpdateDraft: (DeviceConfig) -> Unit,
    onTest: () -> Unit,
    onSaveAndConnect: () -> Unit,
    onDisconnect: () -> Unit,
    onStartDiscovery: () -> Unit,
    onSelectDiscovered: (com.dunehd.remote.data.model.DiscoveredDevice) -> Unit
) {
    val draft = state.draft
    val enabled = !state.isTesting
    Text(
        text = stringResource(R.string.dialog_title),
        style = MaterialTheme.typography.titleLarge,
        color = DuneColors.GoldLight
    )
    Spacer(Modifier.height(3.dp))
    Text(
        text = stringResource(R.string.dialog_subtitle),
        color = DuneColors.TextSecondary,
        fontSize = 12.sp
    )
    Spacer(Modifier.height(14.dp))

    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        DuneTextField(
            label = stringResource(R.string.label_host),
            value = draft.host,
            onValueChange = { onUpdateDraft(draft.copy(host = it)) },
            placeholder = stringResource(R.string.placeholder_host),
            keyboardType = KeyboardType.Uri,
            enabled = enabled,
            modifier = Modifier.weight(1.65f)
        )
        DuneTextField(
            label = stringResource(R.string.label_port),
            value = if (draft.port == 0) "" else draft.port.toString(),
            onValueChange = { value ->
                val digits = value.filter { it.isDigit() }.take(5)
                onUpdateDraft(draft.copy(port = digits.toIntOrNull() ?: 0))
            },
            placeholder = stringResource(R.string.placeholder_port, DeviceConfig.DEFAULT_PORT),
            keyboardType = KeyboardType.Number,
            enabled = enabled,
            modifier = Modifier.weight(0.85f)
        )
    }
    Spacer(Modifier.height(10.dp))
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        DuneTextField(
            label = stringResource(R.string.label_username),
            value = draft.username,
            onValueChange = { onUpdateDraft(draft.copy(username = it)) },
            placeholder = stringResource(R.string.placeholder_username),
            enabled = enabled,
            modifier = Modifier.weight(1f)
        )
        DuneTextField(
            label = stringResource(R.string.label_password),
            value = draft.password,
            onValueChange = { onUpdateDraft(draft.copy(password = it)) },
            placeholder = stringResource(R.string.placeholder_password),
            isPassword = true,
            enabled = enabled,
            modifier = Modifier.weight(1f)
        )
    }
    Spacer(Modifier.height(10.dp))
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        DuneTextField(
            label = stringResource(R.string.label_device_name),
            value = draft.name,
            onValueChange = { onUpdateDraft(draft.copy(name = it)) },
            placeholder = stringResource(R.string.placeholder_device_name),
            enabled = enabled,
            modifier = Modifier.weight(1f)
        )
        DuneTextField(
            label = stringResource(R.string.label_mac_address),
            value = draft.macAddress,
            onValueChange = { onUpdateDraft(draft.copy(macAddress = it)) },
            placeholder = stringResource(R.string.placeholder_mac_address),
            enabled = enabled,
            modifier = Modifier.weight(1f)
        )
    }
    Spacer(Modifier.height(10.dp))
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(DuneColors.Panel.copy(alpha = 0.45f))
            .padding(horizontal = 12.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(stringResource(R.string.label_use_https), color = DuneColors.TextPrimary, fontSize = 13.sp)
            Text(stringResource(R.string.hint_use_https), color = DuneColors.TextMuted, fontSize = 10.sp)
        }
        Switch(
            checked = draft.useHttps,
            onCheckedChange = { onUpdateDraft(draft.copy(useHttps = it)) },
            enabled = enabled,
            colors = SwitchDefaults.colors(
                checkedThumbColor = DuneColors.OnPrimary,
                checkedTrackColor = DuneColors.Gold,
                uncheckedThumbColor = DuneColors.TextSecondary,
                uncheckedTrackColor = DuneColors.PanelRaised,
                uncheckedBorderColor = DuneColors.Divider
            )
        )
    }
    Spacer(Modifier.height(10.dp))
    OutlinedButton(
        onClick = onStartDiscovery,
        enabled = enabled && !state.isDiscovering,
        shape = RoundedCornerShape(12.dp),
        border = BorderStroke(1.dp, DuneColors.Gold.copy(alpha = 0.55f)),
        colors = ButtonDefaults.outlinedButtonColors(contentColor = DuneColors.GoldLight),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 12.dp, vertical = 8.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        if (state.isDiscovering) {
            CircularProgressIndicator(
                modifier = Modifier.size(14.dp),
                color = DuneColors.Gold,
                strokeWidth = 2.dp
            )
            Spacer(Modifier.width(8.dp))
        }
        Text(
            text = stringResource(
                if (state.isDiscovering) R.string.discovery_scanning else R.string.action_discover_devices
            ),
            fontSize = 12.sp
        )
    }
    if (state.discoveredDevices.isNotEmpty()) {
        Spacer(Modifier.height(8.dp))
        Text(
            text = stringResource(R.string.discovery_results_title),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp
        )
        Spacer(Modifier.height(4.dp))
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            state.discoveredDevices.forEach { device ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(DuneColors.Panel.copy(alpha = 0.7f))
                        .clickable(role = Role.Button) { onSelectDiscovered(device) }
                        .padding(horizontal = 10.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(text = device.name, color = DuneColors.TextPrimary, fontSize = 13.sp)
                        Text(
                            text = "${device.host}:${device.port}",
                            color = DuneColors.TextSecondary,
                            fontSize = 11.sp
                        )
                    }
                    Text(
                        text = stringResource(R.string.action_use_device),
                        color = DuneColors.GoldLight,
                        fontSize = 11.sp
                    )
                }
            }
        }
    }
    Spacer(Modifier.height(12.dp))
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(DuneColors.Gold.copy(alpha = 0.08f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.25f), RoundedCornerShape(12.dp))
            .padding(horizontal = 12.dp, vertical = 9.dp)
    ) {
        Text(
            text = stringResource(R.string.hint_kodi_http, DeviceConfig.DEFAULT_PORT),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            lineHeight = 16.sp
        )
    }

    val dialogError = state.dialogError?.asString()
    if (!dialogError.isNullOrBlank()) {
        Spacer(Modifier.height(10.dp))
        Text(
            text = dialogError,
            color = DuneColors.Danger,
            fontSize = 12.sp,
            lineHeight = 17.sp
        )
    }

    if (state.isTesting) {
        Spacer(Modifier.height(12.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically
        ) {
            CircularProgressIndicator(
                modifier = Modifier.size(15.dp),
                color = DuneColors.Gold,
                strokeWidth = 2.dp
            )
            Spacer(Modifier.width(8.dp))
            Text(stringResource(R.string.dialog_testing), color = DuneColors.GoldLight, fontSize = 12.sp)
        }
    }

    Spacer(Modifier.height(16.dp))
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically
    ) {
        TextButton(onClick = onDismiss, enabled = enabled) {
            Text(stringResource(R.string.action_cancel), color = DuneColors.TextSecondary)
        }
        Spacer(Modifier.weight(1f))
        OutlinedButton(
            onClick = onTest,
            enabled = enabled,
            shape = RoundedCornerShape(12.dp),
            border = BorderStroke(1.dp, DuneColors.GoldDim),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = DuneColors.GoldLight),
            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 12.dp, vertical = 8.dp)
        ) {
            Text(stringResource(R.string.action_test_connection), fontSize = 12.sp)
        }
        Spacer(Modifier.width(8.dp))
        Button(
            onClick = onSaveAndConnect,
            enabled = enabled,
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.buttonColors(
                containerColor = DuneColors.Gold,
                contentColor = DuneColors.OnPrimary,
                disabledContainerColor = DuneColors.Gold.copy(alpha = 0.35f),
                disabledContentColor = DuneColors.OnPrimary.copy(alpha = 0.65f)
            ),
            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 13.dp, vertical = 8.dp)
        ) {
            Text(stringResource(R.string.action_save_connect), fontSize = 12.sp, fontWeight = FontWeight.Bold)
        }
    }

    if (state.connectionStatus == ConnectionStatus.CONNECTED) {
        TextButton(
            onClick = onDisconnect,
            enabled = enabled,
            modifier = Modifier.align(Alignment.CenterHorizontally)
        ) {
            Text(stringResource(R.string.action_disconnect), color = DuneColors.Danger, fontSize = 12.sp)
        }
    }
}

@Composable
internal fun DuneTextField(
    label: String,
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String = "",
    isPassword: Boolean = false,
    keyboardType: KeyboardType = KeyboardType.Text,
    enabled: Boolean = true
) {
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        modifier = modifier,
        enabled = enabled,
        singleLine = true,
        label = { Text(label, fontSize = 11.sp) },
        placeholder = { Text(placeholder, color = DuneColors.TextMuted, fontSize = 13.sp) },
        visualTransformation = if (isPassword) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = KeyboardOptions(keyboardType = keyboardType, imeAction = ImeAction.Next),
        textStyle = TextStyle(color = DuneColors.TextPrimary, fontSize = 14.sp),
        shape = RoundedCornerShape(12.dp),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = DuneColors.Gold,
            unfocusedBorderColor = DuneColors.Divider,
            disabledBorderColor = DuneColors.Divider.copy(alpha = 0.45f),
            focusedContainerColor = DuneColors.Panel.copy(alpha = 0.6f),
            unfocusedContainerColor = DuneColors.Panel.copy(alpha = 0.45f),
            disabledContainerColor = DuneColors.Panel.copy(alpha = 0.25f),
            cursorColor = DuneColors.Gold,
            focusedLabelColor = DuneColors.Gold,
            unfocusedLabelColor = DuneColors.TextSecondary,
            disabledLabelColor = DuneColors.TextMuted,
            focusedTextColor = DuneColors.TextPrimary,
            unfocusedTextColor = DuneColors.TextPrimary,
            disabledTextColor = DuneColors.TextSecondary,
            focusedPlaceholderColor = DuneColors.TextMuted,
            unfocusedPlaceholderColor = DuneColors.TextMuted
        )
    )
}

@Composable
fun PowerConfirmDialog(
    onDismiss: () -> Unit,
    onConfirm: () -> Unit
) {
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .imePadding()
                .padding(horizontal = 24.dp, vertical = 24.dp),
            contentAlignment = Alignment.Center
        ) {
            Surface(
                modifier = Modifier
                    .fillMaxWidth()
                    .widthIn(max = 380.dp),
                shape = RoundedCornerShape(22.dp),
                color = DuneColors.Panel,
                border = BorderStroke(1.dp, DuneColors.Danger.copy(alpha = 0.6f)),
                tonalElevation = 0.dp
            ) {
                Column(modifier = Modifier.padding(20.dp)) {
                Text(
                    text = stringResource(R.string.power_dialog_title),
                    style = MaterialTheme.typography.titleLarge,
                    color = DuneColors.TextPrimary
                )
                Spacer(Modifier.height(8.dp))
                Text(
                    text = stringResource(R.string.power_dialog_message),
                    color = DuneColors.TextSecondary,
                    fontSize = 12.sp,
                    lineHeight = 18.sp
                )
                Spacer(Modifier.height(16.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    TextButton(onClick = onDismiss) {
                        Text(stringResource(R.string.action_cancel), color = DuneColors.TextSecondary)
                    }
                    Spacer(Modifier.width(8.dp))
                    Button(
                        onClick = onConfirm,
                        shape = RoundedCornerShape(12.dp),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = DuneColors.Danger,
                            contentColor = Color.White
                        )
                    ) {
                        Text(stringResource(R.string.action_confirm_power_off), fontWeight = FontWeight.Bold)
                    }
                }
                }
            }
        }
    }
}

fun formatTime(totalSeconds: Int): String {
    val seconds = totalSeconds.coerceAtLeast(0)
    val h = seconds / 3600
    val m = (seconds % 3600) / 60
    val s = seconds % 60
    return if (h > 0) String.format(Locale.US, "%d:%02d:%02d", h, m, s)
    else String.format(Locale.US, "%02d:%02d", m, s)
}
