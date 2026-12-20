package com.dunehd.remote.data.model

import java.net.MalformedURLException
import java.net.URL

/** 原生 Emby 连接配置；密码与访问令牌只在存储层加密保存。 */
data class EmbyConfig(
    val serverUrl: String = "",
    val username: String = "",
    val password: String = "",
    val accessToken: String = "",
    val userId: String = "",
    val serverName: String = "",
    val serverVersion: String = "",
    val deviceId: String = ""
) {
    val baseUrl: String
        get() = normalizeServerUrl(serverUrl)

    val isValid: Boolean
        get() = baseUrl.isNotBlank() && isValidServerUrl(serverUrl) && username.trim().isNotBlank()

    val isLoggedIn: Boolean
        get() = isValid && userId.isNotBlank() && accessToken.isNotBlank()

    val displayAddress: String
        get() = baseUrl

    companion object {
        fun normalizeServerUrl(raw: String): String {
            var value = raw.trim()
            if (value.isBlank()) return ""
            if (!value.startsWith("http://", ignoreCase = true) && !value.startsWith("https://", ignoreCase = true)) {
                value = "http://$value"
            }
            return value.trimEnd('/')
        }

        fun isValidServerUrl(raw: String): Boolean {
            val trimmed = raw.trim()
            if (trimmed.isBlank() || trimmed.any { it.isWhitespace() }) return false
            val lower = trimmed.lowercase()
            if (trimmed.contains("://") && !lower.startsWith("http://") && !lower.startsWith("https://")) {
                return false
            }
            val normalized = normalizeServerUrl(trimmed)
            return try {
                val parsed = URL(normalized)
                val host = parsed.host.orEmpty()
                host.isNotBlank() &&
                    parsed.protocol.lowercase() in setOf("http", "https") &&
                    (parsed.port == -1 || parsed.port in 1..65535)
            } catch (e: MalformedURLException) {
                false
            }
        }
    }
}

data class EmbySession(
    val accessToken: String,
    val userId: String,
    val userName: String,
    val serverId: String = "",
    val serverName: String = "",
    val serverVersion: String = "",
    val deviceId: String = ""
)

data class EmbyAuthResult(
    val session: EmbySession,
    val config: EmbyConfig
)

data class EmbyLibraryView(
    val id: String,
    val name: String,
    val collectionType: String = "",
    val posterUrl: String = "",
    val backdropUrl: String = ""
)

enum class EmbyFolderKind {
    LIBRARY,
    SERIES,
    SEASON
}

/** Emby 浏览层级：媒体库 → 剧集 → 季（或直接媒体库 → 影片/分集）。 */
data class EmbyFolder(
    val id: String,
    val title: String,
    val kind: EmbyFolderKind,
    val collectionType: String = ""
) {
    val includeItemTypes: String
        get() = when (kind) {
            EmbyFolderKind.LIBRARY -> when (collectionType.lowercase()) {
                "movies" -> "Movie"
                "tvshows" -> "Series"
                else -> "Movie,Series"
            }
            EmbyFolderKind.SERIES -> "Season"
            EmbyFolderKind.SEASON -> "Episode"
        }

    val recursive: Boolean
        get() = kind == EmbyFolderKind.LIBRARY

    val sortBy: String
        get() = when (kind) {
            EmbyFolderKind.SERIES, EmbyFolderKind.SEASON -> "IndexNumber"
            EmbyFolderKind.LIBRARY -> "SortName"
        }
}

data class EmbyItemsRequest(
    val parentId: String = "",
    val includeItemTypes: String = "Movie,Series",
    val recursive: Boolean = true,
    val searchTerm: String = "",
    val start: Int = 0,
    val limit: Int = DEFAULT_LIMIT,
    val sortBy: String = "SortName",
    val sortOrder: String = "Ascending"
) {
    companion object {
        const val DEFAULT_LIMIT = 30
    }
}

data class EmbyItem(
    val id: String,
    val type: String,
    val title: String,
    val originalTitle: String = "",
    val subtitle: String = "",
    val year: Int? = null,
    val overview: String = "",
    val rating: Double? = null,
    val officialRating: String = "",
    val runtimeMinutes: Int? = null,
    val genres: List<String> = emptyList(),
    val posterUrl: String = "",
    val backdropUrl: String = "",
    val played: Boolean = false,
    val favorite: Boolean = false,
    val playbackPositionTicks: Long = 0L,
    val seriesName: String = "",
    val seriesId: String = "",
    val seasonNumber: Int? = null,
    val episodeNumber: Int? = null,
    val path: String = "",
    val container: String = ""
) {
    val isSeries: Boolean get() = type.equals("Series", ignoreCase = true)
    val isSeason: Boolean get() = type.equals("Season", ignoreCase = true)
    val isEpisode: Boolean get() = type.equals("Episode", ignoreCase = true)
    val isMovie: Boolean get() = type.equals("Movie", ignoreCase = true)
    val isPlayable: Boolean get() = isMovie || isEpisode || type.equals("Video", ignoreCase = true)
    val hasResume: Boolean get() = playbackPositionTicks > 0L
    val hasChildren: Boolean get() = isSeries || isSeason
}

data class EmbyPage(
    val items: List<EmbyItem> = emptyList(),
    val total: Int = 0,
    val hasMore: Boolean = false
)

data class EmbyPerson(
    val id: String = "",
    val name: String,
    val role: String = "",
    val type: String = "",
    val imageUrl: String = ""
)

data class EmbyMediaSource(
    val id: String = "",
    val name: String = "",
    val path: String = "",
    val container: String = "",
    val bitrate: Long = 0L,
    val sizeBytes: Long = 0L,
    val runtimeMinutes: Int? = null,
    val videoCodec: String = "",
    val videoWidth: Int = 0,
    val videoHeight: Int = 0,
    val audioCodec: String = "",
    val audioChannels: Int = 0
) {
    val resolution: String
        get() = when {
            videoWidth >= 3840 -> "4K"
            videoWidth >= 1920 -> "1080P"
            videoWidth >= 1280 -> "720P"
            videoWidth > 0 && videoHeight > 0 -> "${videoWidth}×${videoHeight}"
            else -> ""
        }
}

data class EmbyItemDetail(
    val item: EmbyItem,
    val taglines: List<String> = emptyList(),
    val cast: List<EmbyPerson> = emptyList(),
    val directors: List<String> = emptyList(),
    val writers: List<String> = emptyList(),
    val studios: List<String> = emptyList(),
    val countries: List<String> = emptyList(),
    val mediaSources: List<EmbyMediaSource> = emptyList()
) {
    val primarySource: EmbyMediaSource?
        get() = mediaSources.firstOrNull()

    val displayPath: String
        get() = primarySource?.path?.takeIf(String::isNotBlank) ?: item.path
}

data class EmbyScanState(
    val state: String = "Idle",
    val progress: Int? = null,
    val lastEndTime: String = ""
) {
    val isRunning: Boolean
        get() = state.equals("Running", ignoreCase = true) ||
            state.equals("Cancelling", ignoreCase = true)
}
