package com.dunehd.remote.ui.remote

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.R
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyFolder
import com.dunehd.remote.data.model.EmbyFolderKind
import com.dunehd.remote.data.model.EmbyItem
import com.dunehd.remote.data.model.EmbyLibraryView
import com.dunehd.remote.data.remote.EmbyArtworkLoader
import com.dunehd.remote.ui.theme.DuneColors

@Composable
fun EmbyPage(
    state: RemoteUiState,
    onAction: (EmbyUiAction) -> Unit
) {
    val emby = state.emby
    LaunchedEffect(emby.connected, emby.config.accessToken) {
        if (emby.connected) onAction(EmbyUiAction.EnsureLoaded)
    }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (!emby.connected) {
            EmbyNotConfiguredCard(onLogin = { onAction(EmbyUiAction.OpenLogin) })
            return@Column
        }
        val detailVisible = emby.detailItemId.isNotBlank() || emby.detailLoading || emby.detailError != null
        if (!detailVisible) {
            EmbySearchBar(
                query = emby.searchQuery,
                onQueryChange = { onAction(EmbyUiAction.UpdateSearch(it)) },
                onSubmit = { onAction(EmbyUiAction.SubmitSearch) }
            )
        }
        when {
            detailVisible -> EmbyDetailContent(state = state, onAction = onAction)
            emby.searchActive -> EmbySearchResults(state = state, onAction = onAction)
            emby.path.isEmpty() -> EmbyRootContent(state = state, onAction = onAction)
            else -> EmbyFolderContent(state = state, onAction = onAction)
        }
    }
}

@Composable
private fun EmbyNotConfiguredCard(onLogin: () -> Unit) {
    MonitorCard {
        Text(
            text = stringResource(R.string.emby_not_configured),
            color = DuneColors.GoldLight,
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold
        )
        Spacer(Modifier.height(4.dp))
        Text(
            text = stringResource(R.string.emby_not_configured_hint),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            lineHeight = 16.sp
        )
        Spacer(Modifier.height(12.dp))
        Button(
            onClick = onLogin,
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.buttonColors(
                containerColor = DuneColors.Gold,
                contentColor = DuneColors.OnPrimary
            )
        ) {
            Text(stringResource(R.string.emby_login_button), fontWeight = FontWeight.Bold, fontSize = 13.sp)
        }
    }
}

@Composable
private fun EmbySearchBar(
    query: String,
    onQueryChange: (String) -> Unit,
    onSubmit: () -> Unit
) {
    val shape = RoundedCornerShape(18.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.92f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.3f), shape)
            .padding(horizontal = 12.dp, vertical = 10.dp)
    ) {
        OutlinedTextField(
            value = query,
            onValueChange = onQueryChange,
            modifier = Modifier.fillMaxWidth(),
            singleLine = true,
            placeholder = {
                Text(
                    text = stringResource(R.string.emby_search_placeholder),
                    color = DuneColors.TextMuted,
                    fontSize = 13.sp
                )
            },
            trailingIcon = {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (query.isNotBlank()) {
                        IconButton(onClick = { onQueryChange("") }) {
                            Icon(
                                imageVector = Icons.Default.Close,
                                contentDescription = stringResource(R.string.library_search_clear),
                                tint = DuneColors.TextSecondary
                            )
                        }
                    }
                    IconButton(onClick = onSubmit) {
                        Icon(
                            imageVector = Icons.Default.Search,
                            contentDescription = stringResource(R.string.library_search_action),
                            tint = DuneColors.GoldLight
                        )
                    }
                }
            },
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { onSubmit() }),
            textStyle = TextStyle(color = DuneColors.TextPrimary, fontSize = 14.sp),
            shape = RoundedCornerShape(12.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedBorderColor = DuneColors.Gold,
                unfocusedBorderColor = DuneColors.Divider,
                focusedContainerColor = DuneColors.Panel.copy(alpha = 0.55f),
                unfocusedContainerColor = DuneColors.Panel.copy(alpha = 0.4f),
                cursorColor = DuneColors.Gold,
                focusedTextColor = DuneColors.TextPrimary,
                unfocusedTextColor = DuneColors.TextPrimary
            )
        )
    }
}

@Composable
private fun EmbyRootContent(
    state: RemoteUiState,
    onAction: (EmbyUiAction) -> Unit
) {
    val emby = state.emby
    val serverName = emby.config.serverName.ifBlank { "Emby" }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        MonitorCard {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = stringResource(R.string.emby_connected_server, serverName),
                        color = DuneColors.GoldLight,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = stringResource(
                            R.string.emby_server_user,
                            emby.config.baseUrl,
                            emby.config.username
                        ),
                        color = DuneColors.TextSecondary,
                        fontSize = 10.sp,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                TextButton(
                    onClick = { onAction(EmbyUiAction.OpenLogin) },
                    contentPadding = PaddingValues(horizontal = 6.dp, vertical = 2.dp)
                ) {
                    Text(
                        text = stringResource(R.string.emby_account_settings),
                        color = DuneColors.TextSecondary,
                        fontSize = 11.sp
                    )
                }
            }
            Spacer(Modifier.height(10.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Button(
                    onClick = { onAction(EmbyUiAction.ScanLibrary) },
                    enabled = !emby.scanRunning,
                    shape = RoundedCornerShape(12.dp),
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 8.dp),
                    colors = ButtonDefaults.buttonColors(
                        containerColor = DuneColors.Gold,
                        contentColor = DuneColors.OnPrimary
                    )
                ) {
                    if (emby.scanRunning) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(14.dp),
                            color = DuneColors.OnPrimary,
                            strokeWidth = 2.dp
                        )
                        Spacer(Modifier.width(7.dp))
                    }
                    Text(
                        text = if (emby.scanRunning && emby.scanProgress != null) {
                            "${emby.scanProgress}%"
                        } else {
                            stringResource(R.string.emby_scan_library)
                        },
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
                OutlinedButton(
                    onClick = { onAction(EmbyUiAction.RefreshLibraries) },
                    enabled = !emby.librariesLoading && !emby.scanRunning,
                    shape = RoundedCornerShape(12.dp),
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 8.dp)
                ) {
                    Text(stringResource(R.string.emby_refresh), fontSize = 12.sp)
                }
                Spacer(Modifier.weight(1f))
                if (emby.scanRunning) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(16.dp),
                        strokeWidth = 2.dp,
                        color = DuneColors.GoldLight
                    )
                }
            }
            val scanMessage = emby.scanMessage
            if (scanMessage != null) {
                Spacer(Modifier.height(8.dp))
                Text(
                    text = scanMessage.resolve(LocalContext.current),
                    color = if (emby.scanRunning) DuneColors.GoldLight else DuneColors.TextSecondary,
                    fontSize = 11.sp,
                    lineHeight = 16.sp
                )
            }
        }
        val error = emby.librariesError
        when {
            error != null -> EmbyErrorCard(error = error, onRetry = { onAction(EmbyUiAction.RefreshLibraries) })
            emby.librariesLoading && emby.libraries.isEmpty() -> EmbyLoadingCard(R.string.emby_loading_libraries)
            emby.libraries.isEmpty() -> EmbyEmptyCard(stringResource(R.string.emby_no_libraries))
            else -> EmbyLibraryGrid(
                libraries = emby.libraries,
                config = emby.config,
                onOpenLibrary = { onAction(EmbyUiAction.OpenLibrary(it)) }
            )
        }
    }
}

@Composable
private fun EmbyLibraryGrid(
    libraries: List<EmbyLibraryView>,
    config: EmbyConfig,
    onOpenLibrary: (EmbyLibraryView) -> Unit
) {
    val columns = adaptiveColumns()
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        libraries.chunked(columns).forEach { rowItems ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                rowItems.forEach { library ->
                    EmbyLibraryCard(
                        library = library,
                        config = config,
                        onClick = { onOpenLibrary(library) },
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
private fun EmbyLibraryCard(
    library: EmbyLibraryView,
    config: EmbyConfig,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val shape = RoundedCornerShape(16.dp)
    Column(
        modifier = modifier
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.92f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.3f), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(8.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(16f / 9f)
                .clip(RoundedCornerShape(11.dp))
                .background(DuneColors.PanelSoft)
        ) {
            EmbyArtwork(
                config = config,
                url = library.backdropUrl.ifBlank { library.posterUrl },
                title = library.name,
                placeholder = "🎞",
                maxDimension = 640,
                modifier = Modifier.fillMaxSize()
            )
            Text(
                text = embyLibraryTypeLabel(library.collectionType),
                color = DuneColors.TextPrimary,
                fontSize = 9.sp,
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(6.dp)
                    .clip(RoundedCornerShape(6.dp))
                    .background(DuneColors.Scrim.copy(alpha = 0.75f))
                    .padding(horizontal = 6.dp, vertical = 2.dp)
            )
        }
        Spacer(Modifier.height(7.dp))
        Text(
            text = library.name,
            color = DuneColors.TextPrimary,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun EmbyFolderContent(
    state: RemoteUiState,
    onAction: (EmbyUiAction) -> Unit
) {
    val emby = state.emby
    val folder = emby.path.lastOrNull()
    EmbySectionHeader(
        title = embyFolderTitle(folder),
        loading = emby.loading,
        onBack = { onAction(EmbyUiAction.Back) },
        onRefresh = { onAction(EmbyUiAction.Refresh) }
    )
    val error = emby.error
    when {
        error != null -> EmbyErrorCard(error = error, onRetry = { onAction(EmbyUiAction.Refresh) })
        emby.loading && emby.items.isEmpty() -> EmbyLoadingCard(R.string.library_loading)
        emby.items.isEmpty() -> EmbyEmptyCard(stringResource(R.string.emby_library_empty))
        else -> {
            EmbyPosterGrid(
                items = emby.items,
                config = emby.config,
                onOpenItem = { onAction(EmbyUiAction.OpenItem(it)) }
            )
            EmbyLoadMoreFooter(
                shown = emby.items.size,
                total = emby.total,
                hasMore = emby.hasMore,
                loading = emby.loadingMore,
                onLoadMore = { onAction(EmbyUiAction.LoadMore) }
            )
        }
    }
}

@Composable
private fun EmbySearchResults(
    state: RemoteUiState,
    onAction: (EmbyUiAction) -> Unit
) {
    val emby = state.emby
    EmbySectionHeader(
        title = stringResource(R.string.library_search_results_title, emby.searchQuery.trim()),
        loading = emby.searchLoading,
        onBack = { onAction(EmbyUiAction.Back) },
        onRefresh = null
    )
    val error = emby.searchError
    when {
        error != null -> EmbyErrorCard(error = error, onRetry = null)
        emby.searchLoading && emby.searchItems.isEmpty() -> EmbyLoadingCard(R.string.library_loading)
        emby.searchItems.isEmpty() -> EmbyEmptyCard(stringResource(R.string.emby_search_empty))
        else -> {
            EmbyPosterGrid(
                items = emby.searchItems,
                config = emby.config,
                onOpenItem = { onAction(EmbyUiAction.OpenItem(it)) }
            )
            EmbyLoadMoreFooter(
                shown = emby.searchItems.size,
                total = emby.searchTotal,
                hasMore = emby.searchHasMore,
                loading = emby.searchLoadingMore,
                onLoadMore = { onAction(EmbyUiAction.LoadMoreSearch) }
            )
        }
    }
}

@Composable
private fun EmbySectionHeader(
    title: String,
    loading: Boolean,
    onBack: () -> Unit,
    onRefresh: (() -> Unit)?
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.weight(1f)) {
            TextButton(
                onClick = onBack,
                contentPadding = PaddingValues(horizontal = 4.dp, vertical = 2.dp)
            ) {
                Text(text = stringResource(R.string.emby_back), color = DuneColors.GoldLight, fontSize = 13.sp)
            }
            Text(
                text = title,
                color = DuneColors.TextPrimary,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
        }
        if (loading) {
            CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp, color = DuneColors.GoldLight)
            Spacer(Modifier.width(8.dp))
        }
        if (onRefresh != null) {
            TextButton(
                onClick = onRefresh,
                contentPadding = PaddingValues(horizontal = 4.dp, vertical = 2.dp)
            ) {
                Text(text = stringResource(R.string.emby_refresh), color = DuneColors.TextSecondary, fontSize = 12.sp)
            }
        }
    }
}

@Composable
private fun EmbyPosterGrid(
    items: List<EmbyItem>,
    config: EmbyConfig,
    onOpenItem: (EmbyItem) -> Unit
) {
    val columns = adaptiveColumns()
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items.chunked(columns).forEach { rowItems ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                rowItems.forEach { item ->
                    EmbyItemCard(
                        item = item,
                        config = config,
                        onClick = { onOpenItem(item) },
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
private fun EmbyItemCard(
    item: EmbyItem,
    config: EmbyConfig,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val shape = RoundedCornerShape(14.dp)
    val wide = item.isEpisode
    Column(
        modifier = modifier
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.92f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.3f), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(8.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(if (wide) 16f / 9f else 2f / 3f)
                .clip(RoundedCornerShape(10.dp))
                .background(DuneColors.PanelSoft)
        ) {
            EmbyArtwork(
                config = config,
                url = if (wide) item.backdropUrl.ifBlank { item.posterUrl } else item.posterUrl.ifBlank { item.backdropUrl },
                title = item.title,
                placeholder = "🎬",
                maxDimension = if (wide) 640 else 560,
                modifier = Modifier.fillMaxSize()
            )
            if (item.isSeries || item.isSeason) {
                Text(
                    text = stringResource(
                        if (item.isSeries) R.string.emby_badge_series else R.string.emby_badge_season
                    ),
                    color = DuneColors.TextPrimary,
                    fontSize = 9.sp,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(6.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(DuneColors.Scrim.copy(alpha = 0.75f))
                        .padding(horizontal = 5.dp, vertical = 2.dp)
                )
            }
            if (item.played) {
                Text(
                    text = "✓",
                    color = DuneColors.TextPrimary,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(6.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(DuneColors.Gold.copy(alpha = 0.85f))
                        .padding(horizontal = 5.dp, vertical = 2.dp)
                )
            }
            val progress = resumeFraction(item)
            if (progress != null) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .fillMaxWidth()
                        .height(3.dp)
                        .background(DuneColors.Scrim.copy(alpha = 0.55f))
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth(progress)
                            .height(3.dp)
                            .background(DuneColors.Gold)
                    )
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
    }
}

private fun resumeFraction(item: EmbyItem): Float? {
    val total = item.runtimeMinutes ?: return null
    if (!item.hasResume || total <= 0) return null
    val playedMinutes = item.playbackPositionTicks / 600_000_000f
    return (playedMinutes / total).coerceIn(0f, 1f).takeIf { it > 0.01f }
}

@Composable
private fun EmbyLoadMoreFooter(
    shown: Int,
    total: Int,
    hasMore: Boolean,
    loading: Boolean,
    onLoadMore: () -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        if (total > 0) {
            Text(
                text = if (hasMore) {
                    pluralStringResource(R.plurals.emby_total_items_partial, total, total, shown)
                } else {
                    pluralStringResource(R.plurals.emby_total_items, total, total)
                },
                color = DuneColors.TextMuted,
                fontSize = 10.sp
            )
        }
        if (hasMore) {
            Spacer(Modifier.height(8.dp))
            OutlinedButton(
                onClick = onLoadMore,
                enabled = !loading,
                shape = RoundedCornerShape(12.dp),
                contentPadding = PaddingValues(horizontal = 18.dp, vertical = 8.dp)
            ) {
                if (loading) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(14.dp),
                        strokeWidth = 2.dp,
                        color = DuneColors.GoldLight
                    )
                    Spacer(Modifier.width(8.dp))
                }
                Text(stringResource(R.string.emby_load_more), fontSize = 12.sp)
            }
        }
    }
}

@Composable
private fun EmbyLoadingCard(messageRes: Int) {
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
            Text(text = stringResource(messageRes), color = DuneColors.TextSecondary, fontSize = 12.sp)
        }
    }
}

@Composable
private fun EmbyEmptyCard(text: String) {
    MonitorCard {
        Text(
            text = text,
            color = DuneColors.TextSecondary,
            fontSize = 12.sp,
            modifier = Modifier.fillMaxWidth(),
            textAlign = TextAlign.Center
        )
    }
}

@Composable
private fun EmbyErrorCard(error: UiText, onRetry: (() -> Unit)?) {
    MonitorCard {
        Text(
            text = stringResource(R.string.library_error, error.resolve(LocalContext.current)),
            color = DuneColors.Danger,
            fontSize = 12.sp,
            lineHeight = 18.sp
        )
        if (onRetry != null) {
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
internal fun EmbyArtwork(
    config: EmbyConfig,
    url: String,
    title: String,
    modifier: Modifier = Modifier,
    placeholder: String = "🎬",
    maxDimension: Int = 720
) {
    val bitmap by produceState<ImageBitmap?>(
        initialValue = null,
        config.baseUrl,
        config.accessToken,
        url,
        maxDimension
    ) {
        value = if (url.isBlank()) null else EmbyArtworkLoader.load(config, url, maxDimension)
    }
    Box(modifier = modifier, contentAlignment = Alignment.Center) {
        val image = bitmap
        if (image != null) {
            Image(
                bitmap = image,
                contentDescription = title,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Text(text = placeholder, fontSize = 26.sp, color = DuneColors.Gold.copy(alpha = 0.55f))
        }
    }
}

@Composable
private fun adaptiveColumns(): Int {
    val containerWidth = LocalWindowInfo.current.containerSize.width
    val widthDp = with(LocalDensity.current) { containerWidth.toDp() }
    return if (widthDp >= 600.dp) 3 else 2
}

@Composable
private fun embyLibraryTypeLabel(collectionType: String): String = stringResource(
    when (collectionType.lowercase()) {
        "movies" -> R.string.emby_type_movies
        "tvshows" -> R.string.emby_type_tvshows
        "music" -> R.string.emby_type_music
        "homevideos" -> R.string.emby_type_homevideos
        "boxsets" -> R.string.emby_type_boxsets
        "playlists" -> R.string.emby_type_playlists
        else -> R.string.emby_type_library
    }
)

@Composable
private fun embyFolderTitle(folder: EmbyFolder?): String {
    if (folder == null) return stringResource(R.string.emby_title)
    if (folder.title.isNotBlank()) return folder.title
    return when (folder.kind) {
        EmbyFolderKind.LIBRARY -> stringResource(R.string.emby_type_library)
        EmbyFolderKind.SERIES -> stringResource(R.string.emby_badge_series)
        EmbyFolderKind.SEASON -> stringResource(R.string.emby_badge_season)
    }
}
