package com.dunehd.remote.data.model

/** 影视库浏览层级；对应 Kodi VideoLibrary JSON-RPC 和 Emby Next Gen 同步进 Kodi 的条目。 */
enum class LibraryCategory {
    ALL,
    MOVIES,
    TV_SHOWS,
    SEASONS,
    EPISODES,
    SEARCH
}

/** 当前打开的影视库文件夹（空 path 表示影视库根目录）。 */
data class LibraryFolder(
    val category: LibraryCategory,
    val title: String,
    val tvShowId: Int? = null,
    val seasonNumber: Int? = null
)

enum class LibraryItemType {
    MOVIE,
    TV_SHOW,
    SEASON,
    EPISODE
}

data class LibraryItem(
    val type: LibraryItemType,
    val id: Int,
    val title: String,
    val subtitle: String = "",
    /** Kodi 返回的原始海报/缩略图地址（可能是 image:// 或远程 URL），由 App 通过 Kodi /image/ 代理加载。 */
    val poster: String = "",
    val wide: Boolean = false,
    val tvShowId: Int? = null,
    val seasonNumber: Int? = null
)

data class LibraryPage(
    val items: List<LibraryItem> = emptyList(),
    val total: Int = 0,
    val hasMore: Boolean = false
)

/** Kodi VideoLibrary 请求参数，集中在一个数据类里由客户端构造 JSON-RPC。 */
data class LibraryRequest(
    val category: LibraryCategory,
    val start: Int = 0,
    val limit: Int = DEFAULT_LIMIT,
    val query: String = "",
    val tvShowId: Int? = null,
    val seasonNumber: Int? = null
) {
    companion object {
        const val DEFAULT_LIMIT = 30
    }
}
