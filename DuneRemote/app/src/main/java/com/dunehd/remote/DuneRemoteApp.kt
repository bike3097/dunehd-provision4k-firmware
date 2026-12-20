package com.dunehd.remote

import android.app.Application
import android.content.Context
import java.io.File
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.data.discovery.AndroidDeviceDiscovery
import com.dunehd.remote.data.discovery.WakeOnLanSender
import com.dunehd.remote.data.remote.EmbyApiClient
import com.dunehd.remote.data.remote.KodiJsonRpcClient
import com.dunehd.remote.data.remote.KodiRemoteRepository
import com.dunehd.remote.data.settings.DeviceSettingsStore
import com.dunehd.remote.domain.repository.DeviceDiscovery
import com.dunehd.remote.domain.repository.DeviceWaker
import com.dunehd.remote.domain.repository.EmbyRepository
import com.dunehd.remote.domain.repository.RemoteRepository
import com.dunehd.remote.domain.repository.SettingsStore

class DuneRemoteApp : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        // 仅解析日志目录路径；目录创建与文件 IO 交给 LocalLogWriter 的写线程，避免主线程启动时阻塞
        val logDir = getExternalFilesDir("logs") ?: File(filesDir, "logs")
        DuneLog.init(logDir)
        installCrashHandler()
        DuneLog.i(
            "App",
            "Application created, version=${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}), logs=${logDir.absolutePath}"
        )
        container = AppContainer(this)
    }

    /** 未捕获异常同步写入本地日志并尽量刷盘，再交回系统默认处理。 */
    private fun installCrashHandler() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        if (previous is CrashLoggingHandler) return
        Thread.setDefaultUncaughtExceptionHandler(CrashLoggingHandler(previous))
    }

    private class CrashLoggingHandler(
        private val previous: Thread.UncaughtExceptionHandler?
    ) : Thread.UncaughtExceptionHandler {
        override fun uncaughtException(thread: Thread, error: Throwable) {
            try {
                DuneLog.e("Crash", "Uncaught exception in thread ${thread.name}", error)
                DuneLog.flush(2000)
            } catch (_: Throwable) {
                // 崩溃处理过程中禁止再次抛异常
            }
            previous?.uncaughtException(thread, error)
        }
    }
}

/** 轻量手工依赖容器：项目规模较小时避免引入 Hilt/Koin，保持构建链简单。 */
class AppContainer(context: Context) {
    val settingsStore: SettingsStore = DeviceSettingsStore(context)
    private val rpcClient: KodiJsonRpcClient = KodiJsonRpcClient()
    val remoteRepository: RemoteRepository = KodiRemoteRepository(rpcClient)
    val deviceDiscovery: DeviceDiscovery = AndroidDeviceDiscovery(context)
    val deviceWaker: DeviceWaker = WakeOnLanSender()
    val embyRepository: EmbyRepository = EmbyApiClient()
}
