package com.dunehd.remote.ui.remote

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.R
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyItem
import com.dunehd.remote.data.model.EmbyItemDetail
import com.dunehd.remote.data.model.EmbyMediaSource
import com.dunehd.remote.ui.theme.DuneColors
import java.util.Locale

@Composable
fun EmbyDetailContent(
    state: RemoteUiState,
    onAction: (EmbyUiAction) -> Unit
) {
    val emby = state.emby
    val detail = emby.detail
    val error = emby.detailError
    when {
        emby.detailLoading && detail == null -> EmbyDetailLoading(onBack = { onAction(EmbyUiAction.Back) })
        error != null && detail == null -> EmbyDetailError(
            error = error,
            onBack = { onAction(EmbyUiAction.Back) },
            onRetry = { onAction(EmbyUiAction.Refresh) }
        )
        detail != null -> EmbyDetailView(
            detail = detail,
            config = emby.config,
            favoriteUpdating = emby.detailFavoriteUpdating,
            playing = emby.detailPlaying,
            onAction = onAction
        )
        else -> EmbyDetailLoading(onBack = { onAction(EmbyUiAction.Back) })
    }
}

@Composable
private fun EmbyDetailLoading(onBack: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        TextButton(
            onClick = onBack,
            contentPadding = PaddingValues(horizontal = 4.dp, vertical = 2.dp)
        ) {
            Text(stringResource(R.string.emby_back), color = DuneColors.GoldLight, fontSize = 13.sp)
        }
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
                Text(
                    text = stringResource(R.string.emby_detail_loading),
                    color = DuneColors.TextSecondary,
                    fontSize = 12.sp
                )
            }
        }
    }
}

@Composable
private fun EmbyDetailError(error: UiText, onBack: () -> Unit, onRetry: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        TextButton(
            onClick = onBack,
            contentPadding = PaddingValues(horizontal = 4.dp, vertical = 2.dp)
        ) {
            Text(stringResource(R.string.emby_back), color = DuneColors.GoldLight, fontSize = 13.sp)
        }
        MonitorCard {
            Text(
                text = stringResource(R.string.emby_detail_error, error.resolve(LocalContext.current)),
                color = DuneColors.Danger,
                fontSize = 12.sp,
                lineHeight = 18.sp
            )
            Spacer(Modifier.height(8.dp))
            OutlinedButton(
                onClick = onRetry,
                shape = RoundedCornerShape(10.dp),
                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 6.dp)
            ) {
                Text(stringResource(R.string.emby_retry), fontSize = 12.sp)
            }
        }
    }
}

@Composable
private fun EmbyDetailView(
    detail: EmbyItemDetail,
    config: EmbyConfig,
    favoriteUpdating: Boolean,
    playing: Boolean,
    onAction: (EmbyUiAction) -> Unit
) {
    val item = detail.item
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        EmbyDetailHero(detail = detail, config = config, onBack = { onAction(EmbyUiAction.Back) })
        EmbyDetailActions(
            item = item,
            favoriteUpdating = favoriteUpdating,
            playing = playing,
            onAction = onAction
        )
        EmbyOverviewSection(overview = item.overview)
        EmbyMediaInfoSection(detail = detail)
        val path = detail.displayPath
        if (path.isNotBlank()) {
            EmbyDetailSection(title = stringResource(R.string.emby_detail_file_path)) {
                SelectionContainer {
                    Text(
                        text = path,
                        color = DuneColors.TextSecondary,
                        fontSize = 11.sp,
                        lineHeight = 17.sp,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }
        if (detail.cast.isNotEmpty()) {
            EmbyCastSection(detail = detail, config = config)
        }
    }
}

@Composable
private fun EmbyDetailHero(
    detail: EmbyItemDetail,
    config: EmbyConfig,
    onBack: () -> Unit
) {
    val item = detail.item
    val shape = RoundedCornerShape(18.dp)
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .aspectRatio(16f / 9f)
            .clip(shape)
            .background(DuneColors.PanelSoft)
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.35f), shape)
    ) {
        EmbyArtwork(
            config = config,
            url = item.backdropUrl.ifBlank { item.posterUrl },
            title = item.title,
            placeholder = "🎞",
            maxDimension = 1280,
            modifier = Modifier.fillMaxSize()
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        listOf(
                            DuneColors.Scrim.copy(alpha = 0.32f),
                            Color.Transparent,
                            DuneColors.Scrim.copy(alpha = 0.94f)
                        )
                    )
                )
        )
        Box(
            modifier = Modifier
                .align(Alignment.TopStart)
                .padding(10.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(DuneColors.Scrim.copy(alpha = 0.66f))
                .clickable(role = Role.Button, onClick = onBack)
                .padding(horizontal = 10.dp, vertical = 6.dp)
        ) {
            Text(
                text = stringResource(R.string.emby_back),
                color = Color.White,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium
            )
        }
        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 12.dp)
        ) {
            if (item.originalTitle.isNotBlank() && !item.originalTitle.equals(item.title, ignoreCase = true)) {
                Text(
                    text = item.originalTitle,
                    color = DuneColors.GoldLight,
                    fontSize = 11.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Text(
                text = item.title,
                color = DuneColors.TextPrimary,
                fontSize = 22.sp,
                fontWeight = FontWeight.Bold,
                lineHeight = 27.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            Spacer(Modifier.height(6.dp))
            EmbyMetaRow(item = item)
        }
    }
}

@Composable
private fun EmbyMetaRow(item: EmbyItem) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState()),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        item.rating?.let { rating ->
            Text(
                text = "★ ${String.format(Locale.US, "%.1f", rating)}",
                color = DuneColors.GoldLight,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold
            )
        }
        item.year?.let { year ->
            Text(text = year.toString(), color = DuneColors.TextSecondary, fontSize = 12.sp)
        }
        item.runtimeMinutes?.let { minutes ->
            Text(text = embyDurationText(minutes), color = DuneColors.TextSecondary, fontSize = 12.sp)
        }
        if (item.officialRating.isNotBlank()) {
            Text(
                text = item.officialRating,
                color = DuneColors.TextPrimary,
                fontSize = 10.sp,
                fontWeight = FontWeight.Medium,
                modifier = Modifier
                    .clip(RoundedCornerShape(5.dp))
                    .background(DuneColors.Gold.copy(alpha = 0.22f))
                    .border(0.6.dp, DuneColors.Gold.copy(alpha = 0.55f), RoundedCornerShape(5.dp))
                    .padding(horizontal = 6.dp, vertical = 2.dp)
            )
        }
        item.genres.take(3).forEach { genre ->
            Text(text = genre, color = DuneColors.TextSecondary, fontSize = 12.sp)
        }
    }
}

@Composable
private fun EmbyDetailActions(
    item: EmbyItem,
    favoriteUpdating: Boolean,
    playing: Boolean,
    onAction: (EmbyUiAction) -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        if (item.isPlayable || item.hasChildren) {
            Button(
                onClick = { onAction(EmbyUiAction.PlayDetail) },
                enabled = !playing,
                shape = RoundedCornerShape(12.dp),
                contentPadding = PaddingValues(horizontal = 18.dp, vertical = 11.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = DuneColors.Gold,
                    contentColor = DuneColors.OnPrimary
                )
            ) {
                if (playing) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(14.dp),
                        color = DuneColors.OnPrimary,
                        strokeWidth = 2.dp
                    )
                    Spacer(Modifier.width(8.dp))
                }
                Text(
                    text = stringResource(
                        when {
                            playing -> R.string.emby_detail_playing
                            item.hasResume -> R.string.emby_detail_resume
                            else -> R.string.emby_detail_play
                        }
                    ),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold
                )
            }
        }
        if (item.hasChildren) {
            OutlinedButton(
                onClick = { onAction(EmbyUiAction.OpenChildren) },
                shape = RoundedCornerShape(12.dp),
                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 11.dp)
            ) {
                Text(
                    text = stringResource(
                        if (item.isSeries) R.string.emby_detail_browse_episodes else R.string.emby_detail_browse_seasons
                    ),
                    fontSize = 12.sp
                )
            }
        }
        Spacer(Modifier.weight(1f))
        val favoriteShape = RoundedCornerShape(12.dp)
        Box(
            modifier = Modifier
                .size(44.dp)
                .clip(favoriteShape)
                .background(DuneColors.Panel)
                .border(
                    1.dp,
                    if (item.favorite) DuneColors.Gold else DuneColors.Divider,
                    favoriteShape
                )
                .clickable(role = Role.Button, enabled = !favoriteUpdating) {
                    onAction(EmbyUiAction.ToggleFavorite)
                },
            contentAlignment = Alignment.Center
        ) {
            if (favoriteUpdating) {
                CircularProgressIndicator(
                    modifier = Modifier.size(16.dp),
                    strokeWidth = 2.dp,
                    color = DuneColors.GoldLight
                )
            } else {
                Icon(
                    imageVector = if (item.favorite) Icons.Default.Favorite else Icons.Default.FavoriteBorder,
                    contentDescription = stringResource(
                        if (item.favorite) R.string.emby_detail_favorite_remove
                        else R.string.emby_detail_favorite_add
                    ),
                    tint = if (item.favorite) DuneColors.Gold else DuneColors.TextPrimary,
                    modifier = Modifier.size(21.dp)
                )
            }
        }
    }
}

@Composable
private fun EmbyOverviewSection(overview: String) {
    EmbyDetailSection(title = stringResource(R.string.emby_detail_overview)) {
        Text(
            text = overview.ifBlank { stringResource(R.string.emby_detail_no_overview) },
            color = if (overview.isBlank()) DuneColors.TextMuted else DuneColors.TextSecondary,
            fontSize = 13.sp,
            lineHeight = 20.sp
        )
    }
}

@Composable
private fun EmbyMediaInfoSection(detail: EmbyItemDetail) {
    val source = detail.primarySource
    val hasPeople = detail.directors.isNotEmpty() || detail.writers.isNotEmpty() ||
        detail.studios.isNotEmpty() || detail.countries.isNotEmpty()
    if (source == null && !hasPeople) return
    EmbyDetailSection(title = stringResource(R.string.emby_detail_media_info)) {
        if (source != null) {
            EmbySourceChips(source)
        }
        if (hasPeople) {
            if (source != null) Spacer(Modifier.height(10.dp))
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                EmbyCreditsRow(R.string.emby_detail_director, detail.directors)
                EmbyCreditsRow(R.string.emby_detail_writer, detail.writers)
                EmbyCreditsRow(R.string.emby_detail_studio, detail.studios)
                EmbyCreditsRow(R.string.emby_detail_country, detail.countries)
            }
        }
    }
}

@Composable
private fun EmbySourceChips(source: EmbyMediaSource) {
    Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(7.dp)
    ) {
        if (source.resolution.isNotBlank()) EmbyInfoChip(source.resolution)
        if (source.videoCodec.isNotBlank()) EmbyInfoChip(source.videoCodec.uppercase(Locale.US))
        if (source.audioCodec.isNotBlank()) {
            val channels = if (source.audioChannels > 0) " ${source.audioChannels}CH" else ""
            EmbyInfoChip(source.audioCodec.uppercase(Locale.US) + channels)
        }
        if (source.container.isNotBlank()) EmbyInfoChip(source.container.uppercase(Locale.US))
        if (source.bitrate > 0L) EmbyInfoChip(String.format(Locale.US, "%.1f Mbps", source.bitrate / 1_000_000.0))
        if (source.sizeBytes > 0L) EmbyInfoChip(String.format(Locale.US, "%.1f GB", source.sizeBytes / 1_073_741_824.0))
    }
}

@Composable
private fun EmbyInfoChip(text: String) {
    Text(
        text = text,
        color = DuneColors.GoldLight,
        fontSize = 10.sp,
        fontWeight = FontWeight.Medium,
        modifier = Modifier
            .clip(RoundedCornerShape(7.dp))
            .background(DuneColors.Gold.copy(alpha = 0.14f))
            .border(0.6.dp, DuneColors.Gold.copy(alpha = 0.35f), RoundedCornerShape(7.dp))
            .padding(horizontal = 8.dp, vertical = 4.dp)
    )
}

@Composable
private fun EmbyCreditsRow(labelRes: Int, values: List<String>) {
    if (values.isEmpty()) return
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            text = stringResource(labelRes),
            color = DuneColors.TextMuted,
            fontSize = 11.sp,
            modifier = Modifier.width(52.dp)
        )
        Text(
            text = values.joinToString(" / "),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            lineHeight = 16.sp,
            modifier = Modifier.weight(1f)
        )
    }
}

@Composable
private fun EmbyCastSection(detail: EmbyItemDetail, config: EmbyConfig) {
    EmbyDetailSection(title = stringResource(R.string.emby_detail_cast)) {
        Row(
            modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            detail.cast.take(20).forEach { person ->
                Column(
                    modifier = Modifier.width(66.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Box(
                        modifier = Modifier
                            .size(56.dp)
                            .clip(CircleShape)
                            .background(DuneColors.PanelSoft)
                            .border(1.dp, DuneColors.Gold.copy(alpha = 0.35f), CircleShape)
                    ) {
                        EmbyArtwork(
                            config = config,
                            url = person.imageUrl,
                            title = person.name,
                            placeholder = person.name.take(1),
                            maxDimension = 180,
                            modifier = Modifier.fillMaxSize()
                        )
                    }
                    Spacer(Modifier.height(5.dp))
                    Text(
                        text = person.name,
                        color = DuneColors.TextPrimary,
                        fontSize = 11.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (person.role.isNotBlank()) {
                        Text(
                            text = person.role,
                            color = DuneColors.TextSecondary,
                            fontSize = 9.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun EmbyDetailSection(
    title: String,
    content: @Composable () -> Unit
) {
    val shape = RoundedCornerShape(16.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.92f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.26f), shape)
            .padding(14.dp)
    ) {
        Text(
            text = title,
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium
        )
        Spacer(Modifier.height(7.dp))
        content()
    }
}

@Composable
private fun embyDurationText(minutes: Int): String {
    val hours = minutes / 60
    val rest = minutes % 60
    return if (hours > 0) {
        stringResource(R.string.emby_detail_duration_hours, hours, rest)
    } else {
        stringResource(R.string.emby_detail_duration_minutes, rest)
    }
}
