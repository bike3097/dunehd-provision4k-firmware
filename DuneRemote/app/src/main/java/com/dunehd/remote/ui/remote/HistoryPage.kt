package com.dunehd.remote.ui.remote

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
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
import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.PlaybackHistoryFilter
import com.dunehd.remote.data.model.PlaybackHistoryKind
import com.dunehd.remote.data.model.PlaybackHistorySource
import com.dunehd.remote.ui.theme.DuneColors

@Composable
fun HistoryPage(
    state: RemoteUiState,
    onAction: (HistoryUiAction) -> Unit,
    onOpenSettings: () -> Unit
) {
    val history = state.history
    val connected = state.connectionStatus == ConnectionStatus.CONNECTED
    LaunchedEffect(connected) {
        onAction(HistoryUiAction.EnsureLoaded)
    }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (!connected) {
            MonitorCard {
                Text(
                    text = stringResource(R.string.history_connect_hint),
                    color = DuneColors.TextSecondary,
                    fontSize = 12.sp,
                    lineHeight = 18.sp
                )
                Spacer(Modifier.height(10.dp))
                OutlinedButton(
                    onClick = onOpenSettings,
                    shape = RoundedCornerShape(12.dp),
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 14.dp, vertical = 8.dp)
                ) {
                    Text(stringResource(R.string.action_connect_device), fontSize = 12.sp)
                }
            }
        }
        HistoryHeader(
            total = history.entries.size,
            syncing = history.syncing,
            connected = connected,
            onRefresh = { onAction(HistoryUiAction.Refresh) }
        )
        HistoryFilterTabs(
            selected = history.filter,
            onSelect = { onAction(HistoryUiAction.SelectFilter(it)) }
        )
        history.error?.let { error ->
            HistoryErrorCard(error = error, onRetry = { onAction(HistoryUiAction.Refresh) })
        }
        val items = history.filteredEntries
        when {
            history.syncing && items.isEmpty() -> HistoryLoadingCard()
            items.isEmpty() -> HistoryEmptyCard()
            else -> HistoryGrid(
                items = items,
                state = state,
                playingKey = history.playingKey,
                onPlay = { onAction(HistoryUiAction.Play(it)) }
            )
        }
    }
}

@Composable
private fun HistoryHeader(
    total: Int,
    syncing: Boolean,
    connected: Boolean,
    onRefresh: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = stringResource(R.string.history_title),
                color = DuneColors.TextPrimary,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = if (total > 0) {
                    pluralStringResource(R.plurals.history_total_count, total, total)
                } else {
                    stringResource(R.string.history_subtitle)
                },
                color = DuneColors.TextSecondary,
                fontSize = 10.sp,
                lineHeight = 15.sp
            )
        }
        if (syncing) {
            CircularProgressIndicator(
                modifier = Modifier.size(16.dp),
                strokeWidth = 2.dp,
                color = DuneColors.GoldLight
            )
            Spacer(Modifier.width(8.dp))
        }
        TextButton(
            onClick = onRefresh,
            enabled = connected && !syncing,
            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 6.dp, vertical = 2.dp)
        ) {
            Text(
                text = stringResource(if (syncing) R.string.history_syncing else R.string.library_refresh),
                color = if (connected) DuneColors.GoldLight else DuneColors.TextMuted,
                fontSize = 12.sp
            )
        }
    }
}

@Composable
private fun HistoryFilterTabs(
    selected: PlaybackHistoryFilter,
    onSelect: (PlaybackHistoryFilter) -> Unit
) {
    val tabs = listOf(
        PlaybackHistoryFilter.ALL to R.string.history_filter_all,
        PlaybackHistoryFilter.MOVIE to R.string.history_filter_movies,
        PlaybackHistoryFilter.EPISODE to R.string.history_filter_episodes,
        PlaybackHistoryFilter.OTHER to R.string.history_filter_other
    )
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        tabs.forEach { (filter, labelRes) ->
            val isSelected = filter == selected
            val shape = RoundedCornerShape(12.dp)
            Box(
                modifier = Modifier
                    .weight(1f)
                    .clip(shape)
                    .background(if (isSelected) DuneColors.Gold.copy(alpha = 0.18f) else DuneColors.Panel.copy(alpha = 0.92f))
                    .border(0.8.dp, if (isSelected) DuneColors.Gold else DuneColors.Gold.copy(alpha = 0.25f), shape)
                    .clickable(role = Role.Tab) { onSelect(filter) }
                    .padding(horizontal = 6.dp, vertical = 9.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = stringResource(labelRes),
                    color = if (isSelected) DuneColors.GoldLight else DuneColors.TextSecondary,
                    fontSize = 11.sp,
                    fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}

@Composable
private fun HistoryGrid(
    items: List<PlaybackHistoryEntry>,
    state: RemoteUiState,
    playingKey: String?,
    onPlay: (String) -> Unit
) {
    val columns = historyColumns()
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items.chunked(columns).forEach { rowItems ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                rowItems.forEach { item ->
                    HistoryItemCard(
                        item = item,
                        state = state,
                        playingKey = playingKey,
                        onClick = { onPlay(item.key) },
                        modifier = Modifier.weight(1f)
                    )
                }
                repeat(columns - rowItems.size) {
                    Spacer(Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun HistoryItemCard(
    item: PlaybackHistoryEntry,
    state: RemoteUiState,
    playingKey: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val isPlaying = playingKey == item.key
    val anyPlaying = playingKey != null
    val shape = RoundedCornerShape(14.dp)
    Column(
        modifier = modifier
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.92f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.3f), shape)
            .clickable(role = Role.Button, enabled = !anyPlaying, onClick = onClick)
            .padding(8.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(if (item.wide) 16f / 9f else 2f / 3f)
                .clip(RoundedCornerShape(10.dp))
                .background(DuneColors.PanelSoft)
        ) {
            HistoryPoster(state = state, entry = item, modifier = Modifier.fillMaxSize())
            HistoryKindBadge(
                kind = item.kind,
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(6.dp)
            )
            if (item.source == PlaybackHistorySource.EMBY) {
                Text(
                    text = stringResource(R.string.history_source_emby),
                    color = DuneColors.TextPrimary,
                    fontSize = 9.sp,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(6.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(DuneColors.Scrim.copy(alpha = 0.75f))
                        .padding(horizontal = 5.dp, vertical = 2.dp)
                )
            }
            if (isPlaying) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(DuneColors.Scrim.copy(alpha = 0.55f)),
                    contentAlignment = Alignment.Center
                ) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(22.dp),
                        strokeWidth = 2.dp,
                        color = DuneColors.GoldLight
                    )
                }
            } else {
                val fraction = item.progressFraction
                if (item.hasResume && fraction != null) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.BottomStart)
                            .fillMaxWidth()
                            .height(4.dp)
                            .background(DuneColors.Scrim.copy(alpha = 0.6f))
                    ) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth(fraction)
                                .height(4.dp)
                                .background(DuneColors.Gold)
                        )
                    }
                }
            }
        }
        Spacer(Modifier.height(6.dp))
        Text(
            text = item.title,
            color = DuneColors.TextPrimary,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )
        if (item.subtitle.isNotBlank()) {
            Text(
                text = item.subtitle,
                color = DuneColors.TextSecondary,
                fontSize = 10.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        if (item.hasResume) {
            Text(
                text = stringResource(R.string.history_resume_position, formatTime(item.resumeSeconds)),
                color = DuneColors.GoldLight,
                fontSize = 10.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun HistoryKindBadge(kind: PlaybackHistoryKind, modifier: Modifier = Modifier) {
    Text(
        text = stringResource(
            when (kind) {
                PlaybackHistoryKind.MOVIE -> R.string.history_filter_movies
                PlaybackHistoryKind.EPISODE -> R.string.history_filter_episodes
                PlaybackHistoryKind.OTHER -> R.string.history_filter_other
            }
        ),
        color = DuneColors.TextPrimary,
        fontSize = 9.sp,
        modifier = modifier
            .clip(RoundedCornerShape(6.dp))
            .background(DuneColors.Scrim.copy(alpha = 0.75f))
            .padding(horizontal = 5.dp, vertical = 2.dp)
    )
}

@Composable
private fun HistoryPoster(
    state: RemoteUiState,
    entry: PlaybackHistoryEntry,
    modifier: Modifier = Modifier
) {
    when (entry.source) {
        PlaybackHistorySource.EMBY -> EmbyArtwork(
            config = state.emby.config,
            url = entry.poster,
            title = entry.title,
            placeholder = "🎬",
            maxDimension = if (entry.wide) 640 else 560,
            modifier = modifier
        )
        PlaybackHistorySource.KODI -> KodiPoster(
            config = state.config,
            art = entry.poster,
            title = entry.title,
            modifier = modifier
        )
    }
}

@Composable
private fun HistoryLoadingCard() {
    MonitorCard {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically
        ) {
            CircularProgressIndicator(
                modifier = Modifier.size(18.dp),
                strokeWidth = 2.dp,
                color = DuneColors.GoldLight
            )
            Spacer(Modifier.width(10.dp))
            Text(text = stringResource(R.string.history_loading), color = DuneColors.TextSecondary, fontSize = 12.sp)
        }
    }
}

@Composable
private fun HistoryEmptyCard() {
    MonitorCard {
        Text(
            text = stringResource(R.string.history_empty),
            color = DuneColors.TextSecondary,
            fontSize = 12.sp,
            lineHeight = 18.sp,
            modifier = Modifier.fillMaxWidth(),
            textAlign = TextAlign.Center
        )
    }
}

@Composable
private fun HistoryErrorCard(error: UiText, onRetry: () -> Unit) {
    MonitorCard {
        Text(
            text = stringResource(R.string.library_error, error.resolve(LocalContext.current)),
            color = DuneColors.Danger,
            fontSize = 12.sp,
            lineHeight = 18.sp
        )
        Spacer(Modifier.height(8.dp))
        OutlinedButton(
            onClick = onRetry,
            shape = RoundedCornerShape(10.dp),
            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 14.dp, vertical = 6.dp)
        ) {
            Text(stringResource(R.string.library_retry), fontSize = 12.sp)
        }
    }
}

@Composable
private fun historyColumns(): Int {
    val containerWidth = LocalWindowInfo.current.containerSize.width
    val widthDp = with(LocalDensity.current) { containerWidth.toDp() }
    return if (widthDp >= 600.dp) 3 else 2
}
