package com.dunehd.remote.ui.remote

import androidx.compose.foundation.Image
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
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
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
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.LibraryCategory
import com.dunehd.remote.data.model.LibraryFolder
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryItemType
import com.dunehd.remote.data.remote.KodiArtworkLoader
import com.dunehd.remote.ui.theme.DuneColors

@Composable
@Suppress("LongParameterList")
fun LibraryBrowser(
    state: RemoteUiState,
    onEnsureLoaded: () -> Unit,
    onOpenCategory: (LibraryCategory) -> Unit,
    onOpenItem: (LibraryItem) -> Unit,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onLoadMore: () -> Unit,
    onUpdateSearch: (String) -> Unit,
    onSubmitSearch: () -> Unit,
    onLoadMoreSearch: () -> Unit,
    onOpenSettings: () -> Unit
) {
    val library = state.library
    val connected = state.connectionStatus == ConnectionStatus.CONNECTED
    LaunchedEffect(connected) {
        if (connected) onEnsureLoaded()
    }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        LibrarySearchBar(
            query = library.searchQuery,
            enabled = connected,
            onQueryChange = onUpdateSearch,
            onSubmit = onSubmitSearch
        )
        if (!connected) {
            MonitorCard {
                Text(
                    text = stringResource(R.string.library_connect_hint),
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
            return@Column
        }
        if (library.searchActive) {
            SearchResultsContent(
                state = state,
                onOpenItem = onOpenItem,
                onBack = onBack,
                onLoadMore = onLoadMoreSearch
            )
        } else {
            LibraryCategoryTabs(
                selected = library.path.lastOrNull()?.category ?: LibraryCategory.ALL,
                onSelect = onOpenCategory
            )
            LibraryFolderContent(
                state = state,
                onOpenItem = onOpenItem,
                onBack = onBack,
                onRefresh = onRefresh,
                onLoadMore = onLoadMore
            )
        }
    }
}

@Composable
private fun LibrarySearchBar(
    query: String,
    enabled: Boolean,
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
            enabled = enabled,
            singleLine = true,
            placeholder = {
                Text(
                    text = stringResource(R.string.library_search_placeholder),
                    color = DuneColors.TextMuted,
                    fontSize = 13.sp
                )
            },
            trailingIcon = {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (query.isNotBlank()) {
                        IconButton(onClick = { onQueryChange("") }, enabled = enabled) {
                            Icon(
                                imageVector = Icons.Default.Close,
                                contentDescription = stringResource(R.string.library_search_clear),
                                tint = DuneColors.TextSecondary
                            )
                        }
                    }
                    IconButton(onClick = onSubmit, enabled = enabled) {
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
                disabledBorderColor = DuneColors.Divider.copy(alpha = 0.45f),
                focusedContainerColor = DuneColors.Panel.copy(alpha = 0.55f),
                unfocusedContainerColor = DuneColors.Panel.copy(alpha = 0.4f),
                disabledContainerColor = DuneColors.Panel.copy(alpha = 0.25f),
                cursorColor = DuneColors.Gold,
                focusedTextColor = DuneColors.TextPrimary,
                unfocusedTextColor = DuneColors.TextPrimary,
                disabledTextColor = DuneColors.TextSecondary
            )
        )
    }
}

@Composable
private fun LibraryCategoryTabs(
    selected: LibraryCategory,
    onSelect: (LibraryCategory) -> Unit
) {
    val tabs = listOf(
        LibraryCategory.ALL to R.string.library_category_all,
        LibraryCategory.MOVIES to R.string.library_category_movies,
        LibraryCategory.TV_SHOWS to R.string.library_category_tvshows
    )
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        tabs.forEach { (category, labelRes) ->
            val isSelected = category == selected
            val shape = RoundedCornerShape(12.dp)
            Box(
                modifier = Modifier
                    .weight(1f)
                    .clip(shape)
                    .background(if (isSelected) DuneColors.Gold.copy(alpha = 0.18f) else DuneColors.Panel.copy(alpha = 0.92f))
                    .border(0.8.dp, if (isSelected) DuneColors.Gold else DuneColors.Gold.copy(alpha = 0.25f), shape)
                    .clickable(role = Role.Button) { onSelect(category) }
                    .padding(horizontal = 8.dp, vertical = 9.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = stringResource(labelRes),
                    color = if (isSelected) DuneColors.GoldLight else DuneColors.TextSecondary,
                    fontSize = 12.sp,
                    fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}

@Composable
private fun LibraryFolderContent(
    state: RemoteUiState,
    onOpenItem: (LibraryItem) -> Unit,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onLoadMore: () -> Unit
) {
    val library = state.library
    val folder = library.path.lastOrNull()
    LibrarySectionHeader(
        title = libraryFolderTitle(folder),
        loading = library.loading,
        onBack = if (folder == null) null else onBack,
        onRefresh = onRefresh
    )
    if (folder == null) {
        Text(
            text = stringResource(R.string.library_root_hint),
            color = DuneColors.TextMuted,
            fontSize = 10.sp,
            lineHeight = 15.sp
        )
    }
    val error = library.error
    when {
        error != null -> LibraryErrorCard(error = error, onRetry = onRefresh)
        library.loading && library.items.isEmpty() -> LibraryLoadingCard()
        library.items.isEmpty() -> LibraryEmptyCard(text = stringResource(R.string.library_empty))
        else -> {
            LibraryPosterGrid(
                items = library.items,
                config = state.config,
                onOpenItem = onOpenItem
            )
            LibraryLoadMoreFooter(
                shown = library.items.size,
                total = library.total,
                hasMore = library.hasMore,
                loading = library.loadingMore,
                onLoadMore = onLoadMore
            )
        }
    }
}

@Composable
private fun SearchResultsContent(
    state: RemoteUiState,
    onOpenItem: (LibraryItem) -> Unit,
    onBack: () -> Unit,
    onLoadMore: () -> Unit
) {
    val library = state.library
    LibrarySectionHeader(
        title = stringResource(R.string.library_search_results_title, library.searchQuery.trim()),
        loading = library.searchLoading,
        onBack = onBack,
        onRefresh = null
    )
    val error = library.searchError
    when {
        error != null -> LibraryErrorCard(error = error, onRetry = null)
        library.searchLoading && library.searchItems.isEmpty() -> LibraryLoadingCard()
        library.searchItems.isEmpty() -> LibraryEmptyCard(text = stringResource(R.string.library_search_empty))
        else -> {
            LibraryPosterGrid(items = library.searchItems, config = state.config, onOpenItem = onOpenItem)
            LibraryLoadMoreFooter(
                shown = library.searchItems.size,
                total = library.searchTotal,
                hasMore = library.searchHasMore,
                loading = library.searchLoadingMore,
                onLoadMore = onLoadMore
            )
        }
    }
}

@Composable
private fun LibrarySectionHeader(
    title: String,
    loading: Boolean,
    onBack: (() -> Unit)?,
    onRefresh: (() -> Unit)?
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.weight(1f)) {
            if (onBack != null) {
                TextButton(
                    onClick = onBack,
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 4.dp, vertical = 2.dp)
                ) {
                    Text(text = stringResource(R.string.library_back), color = DuneColors.GoldLight, fontSize = 13.sp)
                }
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
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 4.dp, vertical = 2.dp)
            ) {
                Text(text = stringResource(R.string.library_refresh), color = DuneColors.TextSecondary, fontSize = 12.sp)
            }
        }
    }
}

@Composable
private fun LibraryLoadingCard() {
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
            Text(text = stringResource(R.string.library_loading), color = DuneColors.TextSecondary, fontSize = 12.sp)
        }
    }
}

@Composable
private fun LibraryEmptyCard(text: String) {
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
private fun LibraryErrorCard(error: UiText, onRetry: (() -> Unit)?) {
    MonitorCard {
        Text(
            text = stringResource(R.string.library_error, error.resolve(androidx.compose.ui.platform.LocalContext.current)),
            color = DuneColors.Danger,
            fontSize = 12.sp,
            lineHeight = 18.sp
        )
        if (onRetry != null) {
            Spacer(Modifier.height(8.dp))
            OutlinedButton(onClick = onRetry, shape = RoundedCornerShape(10.dp)) {
                Text(stringResource(R.string.library_retry), fontSize = 12.sp)
            }
        }
    }
}

@Composable
private fun LibraryPosterGrid(
    items: List<LibraryItem>,
    config: DeviceConfig,
    onOpenItem: (LibraryItem) -> Unit
) {
    val containerWidth = LocalWindowInfo.current.containerSize.width
    val widthDp = with(LocalDensity.current) { containerWidth.toDp() }
    val columns = if (widthDp >= 600.dp) 3 else 2
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items.chunked(columns).forEach { rowItems ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                rowItems.forEach { item ->
                    LibraryItemCard(item = item, config = config, onClick = { onOpenItem(item) }, modifier = Modifier.weight(1f))
                }
                repeat(columns - rowItems.size) {
                    Spacer(modifier = Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun LibraryItemCard(
    item: LibraryItem,
    config: DeviceConfig,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val displayTitle = libraryItemDisplayTitle(item)
    val shape = RoundedCornerShape(14.dp)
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
                .aspectRatio(if (item.wide) 16f / 9f else 2f / 3f)
                .clip(RoundedCornerShape(10.dp))
                .background(DuneColors.PanelSoft)
        ) {
            KodiPoster(config = config, art = item.poster, title = displayTitle, modifier = Modifier.fillMaxSize())
            if (item.type == LibraryItemType.TV_SHOW || item.type == LibraryItemType.SEASON) {
                Text(
                    text = stringResource(
                        if (item.type == LibraryItemType.TV_SHOW) R.string.library_badge_series else R.string.library_badge_season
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
        }
        Spacer(Modifier.height(6.dp))
        Text(
            text = displayTitle,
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

@Composable
internal fun KodiPoster(config: DeviceConfig, art: String, title: String, modifier: Modifier = Modifier) {
    val bitmap by produceState<ImageBitmap?>(initialValue = null, config.displayAddress, art) {
        value = if (art.isBlank()) null else KodiArtworkLoader.load(config, art)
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
            Text(text = "🎬", fontSize = 24.sp, color = DuneColors.Gold.copy(alpha = 0.55f))
        }
    }
}

@Composable
private fun LibraryLoadMoreFooter(
    shown: Int,
    total: Int,
    hasMore: Boolean,
    loading: Boolean,
    onLoadMore: () -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        if (total > 0) {
            Text(
                text = if (hasMore) stringResource(R.string.library_progress_partial, shown, total)
                else pluralStringResource(R.plurals.library_progress_all, shown, shown),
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
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 18.dp, vertical = 8.dp)
            ) {
                if (loading) {
                    CircularProgressIndicator(modifier = Modifier.size(14.dp), strokeWidth = 2.dp, color = DuneColors.GoldLight)
                    Spacer(Modifier.width(8.dp))
                }
                Text(stringResource(R.string.library_load_more), fontSize = 12.sp)
            }
        }
    }
}

@Composable
private fun libraryItemDisplayTitle(item: LibraryItem): String {
    if (item.title.isNotBlank()) return item.title
    if (item.type == LibraryItemType.SEASON) {
        return seasonDisplayTitle(item.seasonNumber ?: item.id)
    }
    return ""
}

@Composable
private fun seasonDisplayTitle(seasonNumber: Int): String =
    if (seasonNumber == 0) stringResource(R.string.library_season_specials)
    else stringResource(R.string.library_season_number, seasonNumber)

@Composable
private fun libraryFolderTitle(folder: LibraryFolder?): String {
    if (folder == null) return stringResource(R.string.library_root_title)
    if (folder.title.isNotBlank()) return folder.title
    return when (folder.category) {
        LibraryCategory.ALL -> stringResource(R.string.library_root_title)
        LibraryCategory.MOVIES -> stringResource(R.string.library_category_movies)
        LibraryCategory.TV_SHOWS -> stringResource(R.string.library_category_tvshows)
        LibraryCategory.SEASONS -> stringResource(R.string.library_category_seasons)
        LibraryCategory.EPISODES -> folder.seasonNumber?.let { seasonDisplayTitle(it) }
            ?: stringResource(R.string.library_category_episodes)
        LibraryCategory.SEARCH -> stringResource(R.string.library_title)
    }
}
