package com.dunehd.remote.data.model

/** 历史播放条目类型；用于按电影 / 剧集 / 其他分类存储与筛选。 */
enum class PlaybackHistoryKind {
    MOVIE,
    EPISODE,
    OTHER
}

/** 历史播放来源：Kodi 视频资料库或原生 Emby。 */
enum class PlaybackHistorySource {
    KODI,
    EMBY
}

/** 历史播放筛选页签。 */
enum class PlaybackHistoryFilter {
    ALL,
    MOVIE,
    EPISODE,
    OTHER
}

/** 单条持久化的播放历史；不保存访问令牌或带鉴权的播放地址。 */
data class PlaybackHistoryEntry(
    val key: String,
    val source: PlaybackHistorySource,
    val kind: PlaybackHistoryKind,
    val kodiId: Int? = null,
    val embyId: String = "",
    val filePath: String = "",
    val title: String,
    val subtitle: String = "",
    val poster: String = "",
    val wide: Boolean = false,
    val tvShowId: Int? = null,
    val seasonNumber: Int? = null,
    val resumeSeconds: Int = 0,
    val totalSeconds: Int = 0,
    val lastPlayedAtMs: Long = 0L
) {
    /** 有可续播进度；已播放到 95% 以上时视为看完，不再显示续播。 */
    val hasResume: Boolean
        get() = resumeSeconds.coerceAtLeast(0) > 0 &&
            (totalSeconds <= 0 || resumeSeconds < totalSeconds * COMPLETE_RATIO)

    /** 0..1 播放进度，无法计算时返回 null。 */
    val progressFraction: Float?
        get() {
            if (totalSeconds <= 0 || resumeSeconds <= 0) return null
            return (resumeSeconds.toFloat() / totalSeconds.toFloat()).coerceIn(0f, 1f)
        }

    fun matchesFilter(filter: PlaybackHistoryFilter): Boolean = when (filter) {
        PlaybackHistoryFilter.ALL -> true
        PlaybackHistoryFilter.MOVIE -> kind == PlaybackHistoryKind.MOVIE
        PlaybackHistoryFilter.EPISODE -> kind == PlaybackHistoryKind.EPISODE
        PlaybackHistoryFilter.OTHER -> kind == PlaybackHistoryKind.OTHER
    }

    companion object {
        const val COMPLETE_RATIO = 0.95f
    }
}
