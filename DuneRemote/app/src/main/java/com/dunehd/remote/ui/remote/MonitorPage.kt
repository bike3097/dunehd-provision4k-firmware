package com.dunehd.remote.ui.remote

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.R
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.MediaType
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.ServerInfo
import com.dunehd.remote.data.model.resolveVideoCodec
import com.dunehd.remote.data.model.resolveVideoFps
import com.dunehd.remote.data.model.resolveVideoResolution
import com.dunehd.remote.data.remote.withTinyPpiFallback
import com.dunehd.remote.ui.theme.DuneColors
import java.util.Locale

@Composable
fun PlaybackMonitorPage(state: RemoteUiState, onScreenshot: () -> Unit = {}) {
    val connected = state.connectionStatus == ConnectionStatus.CONNECTED
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (!connected) {
            MonitorCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        modifier = Modifier
                            .size(8.dp)
                            .clip(CircleShape)
                            .background(DuneColors.TextMuted)
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(
                        text = stringResource(R.string.monitor_not_connected),
                        color = DuneColors.TextSecondary,
                        fontSize = 13.sp,
                        lineHeight = 19.sp
                    )
                }
            }
        } else {
            val monitor = state.monitorInfo.withTinyPpiFallback(state.tinyPpiInfo)
            PlaybackStatusCard(state.player)
            if (state.player.active) {
                MediaInfoCard(state.player, monitor)
                CoreElecProcessCard(monitor)
            }
            if (state.tinyPpiConfig.enabled) {
                TinyPpiMonitorCard(state.tinyPpiInfo, state.tinyPpiStatus)
            }
            SystemLoadCard(monitor)
            DeviceInfoCard(state.config, state.serverInfo)
            ScreenshotCard(onScreenshot = onScreenshot)
        }
        Text(
            text = stringResource(R.string.monitor_refresh_hint),
            color = DuneColors.TextMuted,
            fontSize = 10.sp,
            modifier = Modifier.fillMaxWidth(),
            textAlign = TextAlign.Center
        )
    }
}

@Composable
internal fun MonitorCard(content: @Composable () -> Unit) {
    val shape = RoundedCornerShape(20.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.92f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.3f), shape)
            .padding(horizontal = 15.dp, vertical = 14.dp)
    ) {
        content()
    }
}

@Composable
internal fun MonitorCardTitle(
    title: String,
    badge: String? = null,
    badgeColor: Color = DuneColors.TextMuted
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = title,
            color = DuneColors.GoldLight,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold
        )
        if (badge != null) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(badgeColor)
                )
                Spacer(Modifier.width(5.dp))
                Text(text = badge, color = badgeColor, fontSize = 11.sp, fontWeight = FontWeight.Medium)
            }
        }
    }
}

@Composable
private fun PlaybackStatusCard(player: PlayerSnapshot) {
    val badgeRes = when {
        !player.active -> R.string.badge_idle
        player.isPlaying -> R.string.badge_playing
        else -> R.string.badge_paused
    }
    val badgeColor = when {
        !player.active -> DuneColors.TextMuted
        player.isPlaying -> DuneColors.Success
        else -> DuneColors.Warning
    }
    MonitorCard {
        MonitorCardTitle(
            title = stringResource(R.string.monitor_status_title),
            badge = stringResource(badgeRes),
            badgeColor = badgeColor
        )
        Spacer(Modifier.height(10.dp))
        if (!player.active) {
            Text(
                text = stringResource(R.string.monitor_idle),
                color = DuneColors.TextSecondary,
                fontSize = 13.sp
            )
        } else {
            val title = player.title.ifBlank { stringResource(R.string.now_playing_unknown) }
            val mediaLabel = when (player.mediaType) {
                MediaType.VIDEO -> stringResource(R.string.media_video)
                MediaType.AUDIO -> stringResource(R.string.media_audio)
                MediaType.PICTURE -> stringResource(R.string.media_picture)
                else -> ""
            }
            Text(
                text = title,
                color = DuneColors.TextPrimary,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            val subtitle = listOf(player.subtitle, mediaLabel)
                .filter(String::isNotBlank)
                .joinToString(" · ")
            if (subtitle.isNotBlank()) {
                Spacer(Modifier.height(2.dp))
                Text(
                    text = subtitle,
                    color = DuneColors.TextSecondary,
                    fontSize = 12.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
            if (player.filePath.isNotBlank()) {
                Spacer(Modifier.height(4.dp))
                Text(
                    text = "${stringResource(R.string.monitor_field_path)} · ${player.filePath}",
                    color = DuneColors.TextMuted,
                    fontSize = 10.sp,
                    lineHeight = 14.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Spacer(Modifier.height(12.dp))
            val fraction = (player.percentage / 100f).coerceIn(0f, 1f)
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(5.dp)
                    .clip(RoundedCornerShape(3.dp))
                    .background(DuneColors.ProgressTrack)
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth(fraction)
                        .height(5.dp)
                        .clip(RoundedCornerShape(3.dp))
                        .background(DuneColors.GoldLight)
                )
            }
            Spacer(Modifier.height(6.dp))
            val remaining = (player.totalSeconds - player.elapsedSeconds).coerceAtLeast(0)
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    text = stringResource(R.string.monitor_elapsed, formatTime(player.elapsedSeconds)),
                    color = DuneColors.TextSecondary,
                    fontSize = 10.sp
                )
                Text(
                    text = stringResource(R.string.monitor_remaining, formatTime(remaining)),
                    color = DuneColors.TextSecondary,
                    fontSize = 10.sp
                )
            }
            Spacer(Modifier.height(2.dp))
            Text(
                text = stringResource(R.string.monitor_total, formatTime(player.totalSeconds)),
                color = DuneColors.TextMuted,
                fontSize = 10.sp
            )
        }
    }
}

@Composable
private fun MediaInfoCard(player: PlayerSnapshot, monitor: MonitorInfo) {
    val info = player.streamInfo
    val unknown = stringResource(R.string.monitor_unknown)
    val subtitleEnabled = info.subtitleEnabled || monitor.subtitleEnabled
    val subtitleLanguage = monitor.subtitleLanguage.ifBlank { info.subtitleLanguage }
    val subtitleText = if (!subtitleEnabled) {
        stringResource(R.string.monitor_subtitle_off)
    } else {
        subtitleLanguage.ifBlank { stringResource(R.string.track_selected) }
    }
    val audioLanguage = monitor.audioLanguage
        .ifBlank { info.audioLanguage }
        .ifBlank { info.audioTitle }
    val videoCodec = resolveVideoCodec(info, monitor)
    val resolution = resolveVideoResolution(info, monitor)
    val videoFps = resolveVideoFps(info, monitor)
    val audioCodec = info.audioCodec.ifBlank { monitor.audioDecoder.uppercase(Locale.US) }
    MonitorCard {
        MonitorCardTitle(title = stringResource(R.string.monitor_info_title))
        Spacer(Modifier.height(8.dp))
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_video_codec),
            value = videoCodec.ifBlank { unknown }
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_resolution),
            value = resolution.ifBlank { unknown }
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_fps),
            value = if (videoFps > 0.0) {
                stringResource(R.string.monitor_fps_value, videoFps)
            } else {
                unknown
            }
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_audio_codec),
            value = audioCodec.ifBlank { unknown }
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_channels),
            value = if (info.audioChannels > 0) {
                pluralStringResource(R.plurals.monitor_channels_value, info.audioChannels, info.audioChannels)
            } else {
                unknown
            }
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_audio_language),
            value = audioLanguage.ifBlank { unknown }
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_subtitle),
            value = subtitleText,
            showDivider = false
        )
    }
}

@Composable
private fun CoreElecProcessCard(info: MonitorInfo) {
    val unknown = stringResource(R.string.monitor_unknown)
    val rows = buildList {
        if (info.videoDecoder.isNotBlank()) {
            val mode = stringResource(
                if (info.videoHardwareDecoder) R.string.monitor_decoder_hardware else R.string.monitor_decoder_software
            )
            add(
                stringResource(R.string.monitor_field_video_decoder) to
                    "${info.videoDecoder.uppercase(Locale.US)} · $mode"
            )
        }
        if (info.resolution.isNotBlank()) {
            add(stringResource(R.string.monitor_field_resolution) to info.resolution)
        }
        if (info.pixelFormat.isNotBlank()) {
            add(stringResource(R.string.monitor_field_pixel_format) to info.pixelFormat)
        }
        if (info.deinterlaceMethod.isNotBlank()) {
            add(stringResource(R.string.monitor_field_deinterlace) to info.deinterlaceMethod)
        }
        if (info.systemFps.isNotBlank()) {
            add(stringResource(R.string.monitor_field_render_fps) to unitValue(info.systemFps, R.string.monitor_fps_text))
        }
        if (info.videoBitrate.isNotBlank()) {
            add(stringResource(R.string.monitor_field_video_bitrate) to unitValue(info.videoBitrate, R.string.monitor_bitrate_text))
        }
        val hdr = listOf(info.eoftGamut, info.videoHdrType, info.videoSourceHdrType)
            .map(String::trim)
            .filter(String::isNotBlank)
            .distinctBy(String::lowercase)
            .joinToString(" · ")
        if (hdr.isNotBlank()) {
            add(stringResource(R.string.monitor_field_hdr) to hdr)
        }
        if (info.hasDoviData) {
            val dovi = buildList {
                if (info.doviVersion.isNotBlank()) add(stringResource(R.string.monitor_dovi_version, info.doviVersion))
                if (info.doviProfile.isNotBlank()) add(stringResource(R.string.monitor_dovi_profile, info.doviProfile))
                if (info.doviLevel.isNotBlank()) add(stringResource(R.string.monitor_dovi_level, info.doviLevel))
            }.joinToString(" · ")
            add(stringResource(R.string.monitor_field_dovi) to dovi)
        }
        val audioParts = listOf(
            info.audioDecoder.uppercase(Locale.US),
            if (info.audioBitsPerSample.isNotBlank()) {
                unitValue(info.audioBitsPerSample, R.string.monitor_bitdepth_text)
            } else {
                ""
            },
            if (info.audioSampleRate.isNotBlank()) {
                unitValue(info.audioSampleRate, R.string.monitor_samplerate_text)
            } else {
                ""
            },
            if (info.audioBitrate.isNotBlank()) {
                unitValue(info.audioBitrate, R.string.monitor_audio_bitrate_text)
            } else {
                ""
            }
        ).filter(String::isNotBlank)
        if (audioParts.isNotEmpty()) {
            add(stringResource(R.string.monitor_field_audio_process) to audioParts.joinToString(" · "))
        }
        if (info.cacheLevel.isNotBlank()) {
            add(stringResource(R.string.monitor_field_cache) to unitValue(info.cacheLevel, R.string.monitor_percent_text))
        }
        if (info.videoQueueLevel.isNotBlank() || info.audioQueueLevel.isNotBlank()) {
            val videoQueue = info.videoQueueLevel
                .takeIf(String::isNotBlank)
                ?.let { unitValue(it, R.string.monitor_percent_text) }
                .orEmpty()
                .ifBlank { unknown }
            val audioQueue = info.audioQueueLevel
                .takeIf(String::isNotBlank)
                ?.let { unitValue(it, R.string.monitor_percent_text) }
                .orEmpty()
                .ifBlank { unknown }
            add(
                stringResource(R.string.monitor_field_queues) to
                    stringResource(R.string.monitor_queue_value, videoQueue, audioQueue)
            )
        }
    }
    MonitorCard {
        MonitorCardTitle(title = stringResource(R.string.monitor_process_title))
        Spacer(Modifier.height(8.dp))
        if (rows.isEmpty()) {
            Text(
                text = stringResource(R.string.monitor_process_empty),
                color = DuneColors.TextSecondary,
                fontSize = 12.sp
            )
        } else {
            rows.forEachIndexed { index, (label, value) ->
                MonitorInfoRow(label = label, value = value, showDivider = index != rows.lastIndex)
            }
            Spacer(Modifier.height(6.dp))
            Text(
                text = stringResource(R.string.monitor_process_source_hint),
                color = DuneColors.TextMuted,
                fontSize = 9.sp,
                lineHeight = 13.sp
            )
        }
    }
}

@Composable
private fun SystemLoadCard(info: MonitorInfo) {
    val unknown = stringResource(R.string.monitor_unknown)
    val cpuValue = formatPercent(info.cpuUsage)
    val memoryPercentValue = formatPercent(info.memoryUsedPercent)
    val memory = when {
        info.memoryUsed.isNotBlank() && info.memoryTotal.isNotBlank() -> "${info.memoryUsed} / ${info.memoryTotal}"
        info.memoryUsed.isNotBlank() -> info.memoryUsed
        info.memoryTotal.isNotBlank() -> info.memoryTotal
        else -> unknown
    }
    MonitorCard {
        MonitorCardTitle(title = stringResource(R.string.monitor_system_title))
        Spacer(Modifier.height(8.dp))
        MonitorMeterRow(
            label = stringResource(R.string.monitor_field_cpu),
            value = cpuValue.ifBlank { unknown },
            fraction = parsePercent(info.cpuUsage)
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_cpu_freq),
            value = info.cpuFrequency.ifBlank { unknown }
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_cpu_temp),
            value = info.cpuTemperature.ifBlank { unknown }
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_memory),
            value = memory
        )
        MonitorMeterRow(
            label = stringResource(R.string.monitor_field_memory_percent),
            value = memoryPercentValue.ifBlank { unknown },
            fraction = parsePercent(info.memoryUsedPercent),
            showDivider = false
        )
    }
}

@Composable
private fun DeviceInfoCard(config: DeviceConfig, serverInfo: ServerInfo?) {
    val unknown = stringResource(R.string.monitor_unknown)
    val server = serverInfo?.let { listOf(it.name, it.version).filter(String::isNotBlank).joinToString(" ") }
        ?.ifBlank { unknown } ?: unknown
    MonitorCard {
        MonitorCardTitle(title = stringResource(R.string.monitor_device_title))
        Spacer(Modifier.height(8.dp))
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_device),
            value = config.displayName.ifBlank { unknown }
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_address),
            value = config.displayAddress
        )
        MonitorInfoRow(
            label = stringResource(R.string.monitor_field_server),
            value = server,
            showDivider = false
        )
    }
}

@Composable
internal fun MonitorInfoRow(label: String, value: String, showDivider: Boolean = true) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 6.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = label,
                color = DuneColors.TextSecondary,
                fontSize = 12.sp,
                modifier = Modifier.weight(1f)
            )
            Spacer(Modifier.width(10.dp))
            Text(
                text = value,
                color = DuneColors.TextPrimary,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.End,
                modifier = Modifier.weight(1.4f)
            )
        }
        if (showDivider) {
            MonitorDivider()
        }
    }
}

@Composable
private fun MonitorMeterRow(
    label: String,
    value: String,
    fraction: Float?,
    showDivider: Boolean = true
) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 6.dp, bottom = if (fraction != null) 4.dp else 6.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(text = label, color = DuneColors.TextSecondary, fontSize = 12.sp)
            Spacer(Modifier.width(10.dp))
            Text(
                text = value,
                color = DuneColors.TextPrimary,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium
            )
        }
        if (fraction != null) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(4.dp)
                    .clip(RoundedCornerShape(2.dp))
                    .background(DuneColors.ProgressTrack)
            ) {
                if (fraction > 0f) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth(fraction.coerceIn(0f, 1f))
                            .height(4.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(DuneColors.GoldLight)
                    )
                }
            }
            Spacer(Modifier.height(6.dp))
        }
        if (showDivider) {
            MonitorDivider()
        }
    }
}

@Composable
private fun MonitorDivider() {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(0.5.dp)
            .background(DuneColors.Divider.copy(alpha = 0.5f))
    )
}

@Composable
private fun unitValue(raw: String, patternRes: Int): String {
    val value = raw.trim()
    if (value.isBlank()) return ""
    if (value.any { it.isLetter() || it == '%' }) return value
    return stringResource(patternRes, value)
}

@Composable
private fun formatPercent(raw: String): String {
    val value = raw.trim()
    if (value.isBlank()) return ""
    if (value.contains('%')) return value
    if (value.toFloatOrNull() == null) return value
    return stringResource(R.string.monitor_percent_text, value)
}

private fun parsePercent(raw: String): Float? {
    val value = raw.trim()
    if (value.isBlank()) return null
    val number = PERCENT_NUMBER_REGEX.find(value)?.groupValues?.getOrNull(1)?.toFloatOrNull() ?: return null
    val fraction = when {
        value.contains('%') -> number / 100f
        number > 1f -> number / 100f
        else -> number
    }
    return fraction.coerceIn(0f, 1f)
}

private val PERCENT_NUMBER_REGEX = Regex("""([0-9]+(?:\.[0-9]+)?)""")


@Composable
private fun ScreenshotCard(onScreenshot: () -> Unit) {
    MonitorCard {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = stringResource(R.string.monitor_screenshot_title),
                    color = DuneColors.GoldLight,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Spacer(Modifier.height(3.dp))
                Text(
                    text = stringResource(R.string.monitor_screenshot_subtitle),
                    color = DuneColors.TextSecondary,
                    fontSize = 12.sp,
                    lineHeight = 17.sp
                )
            }
            Spacer(Modifier.width(10.dp))
            val shape = RoundedCornerShape(12.dp)
            Box(
                modifier = Modifier
                    .clip(shape)
                    .background(DuneColors.Gold.copy(alpha = 0.18f))
                    .border(1.dp, DuneColors.Gold.copy(alpha = 0.75f), shape)
                    .clickable(role = Role.Button, onClick = onScreenshot)
                    .padding(horizontal = 14.dp, vertical = 9.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = stringResource(R.string.monitor_screenshot_action),
                    color = DuneColors.GoldLight,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}
