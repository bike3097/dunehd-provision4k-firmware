package com.dunehd.remote

import android.app.Application
import android.content.Context
import java.io.File
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.data.discovery.AndroidDeviceDiscovery
import com.dunehd.remote.data.discovery.WakeOnLanSender
import com.dunehd.remote.data.remote.KodiJsonRpcClient
import com.dunehd.remote.data.remote.KodiRemoteRepository
import com.dunehd.remote.data.settings.DeviceSettingsStore
import com.dunehd.remote.domain.repository.DeviceDiscovery
import com.dunehd.remote.domain.repository.DeviceWaker
import com.dunehd.remote.domain.repository.RemoteRepository
import com.dunehd.remote.domain.repository.SettingsStore

class DuneRemoteApp : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        val logDir = (getExternalFilesDir("logs") ?: File(filesDir, "logs")).apply { mkdirs() }
        System.setProperty("dune.log.dir", logDir.absolutePath)
        DuneLog.i(
            "App",
            "Application created, version=${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}), logs=${logDir.absolutePath}"
        )
        container = AppContainer(this)
    }
}

/** 轻量手工依赖容器：项目规模较小时避免引入 Hilt/Koin，保持构建链简单。 */
class AppContainer(context: Context) {
    val settingsStore: SettingsStore = DeviceSettingsStore(context)
    private val rpcClient: KodiJsonRpcClient = KodiJsonRpcClient()
    val remoteRepository: RemoteRepository = KodiRemoteRepository(rpcClient)
    val deviceDiscovery: DeviceDiscovery = AndroidDeviceDiscovery(context)
    val deviceWaker: DeviceWaker = WakeOnLanSender()
}
