package com.dunehd.remote.domain.repository

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryPage
import com.dunehd.remote.data.model.LibraryRequest

/** 影视库浏览与选片播放（Kodi VideoLibrary 与 Emby Next Gen 同步条目）。 */
interface LibraryRepository {
    suspend fun fetchLibraryPage(config: DeviceConfig, request: LibraryRequest): LibraryPage
    suspend fun playLibraryItem(config: DeviceConfig, item: LibraryItem)
}
