package com.dunehd.remote.domain.repository

import com.dunehd.remote.data.model.EmbyAuthResult
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyItemDetail
import com.dunehd.remote.data.model.EmbyItemsRequest
import com.dunehd.remote.data.model.EmbyLibraryView
import com.dunehd.remote.data.model.EmbyPage
import com.dunehd.remote.data.model.EmbyScanState

/** 原生 Emby REST API 仓库接口。 */
interface EmbyRepository {
    suspend fun authenticate(config: EmbyConfig): EmbyAuthResult
    suspend fun fetchViews(config: EmbyConfig): List<EmbyLibraryView>
    suspend fun fetchItems(config: EmbyConfig, request: EmbyItemsRequest): EmbyPage
    suspend fun fetchItemDetail(config: EmbyConfig, itemId: String): EmbyItemDetail
    suspend fun setFavorite(config: EmbyConfig, itemId: String, favorite: Boolean)
    suspend fun refreshLibrary(config: EmbyConfig)
    suspend fun fetchScanState(config: EmbyConfig): EmbyScanState
    suspend fun resolveStreamUrl(config: EmbyConfig, itemId: String): String
}
