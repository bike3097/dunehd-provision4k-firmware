package com.dunehd.remote.data.settings

import android.content.Context
import android.content.SharedPreferences
import androidx.core.content.edit
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.security.AndroidKeystoreCredentialCipher
import com.dunehd.remote.data.security.CredentialCipher
import com.dunehd.remote.domain.repository.SettingsStore
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * 多设备配置本地存储。
 * 密码经 Android Keystore AES-GCM 加密后写入应用私有 SharedPreferences；
 * 旧版单设备明文配置会在首次访问时自动迁移为加密的多设备记录。
 */
class DeviceSettingsStore(
    context: Context,
    private val cipher: CredentialCipher = AndroidKeystoreCredentialCipher()
) : SettingsStore {

    private val appContext = context.applicationContext
    private val prefs: SharedPreferences by lazy {
        appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    }
    private val mutex = Mutex()

    override suspend fun loadDevices(): List<DeviceConfig> = withContext(Dispatchers.IO) {
        mutex.withLock {
            migrateLegacyIfNeeded()
            val devices = readStoredDevices().map(::decryptDevice)
            DuneLog.d("Settings", "Loaded ${devices.size} device(s)")
            devices
        }
    }

    override suspend fun loadActiveDevice(): DeviceConfig? = withContext(Dispatchers.IO) {
        mutex.withLock {
            migrateLegacyIfNeeded()
            val devices = readStoredDevices().map(::decryptDevice)
            val activeId = prefs.getString(KEY_ACTIVE_DEVICE_ID, "").orEmpty()
            devices.firstOrNull { it.id == activeId } ?: devices.firstOrNull()
        }
    }

    override suspend fun saveDevice(config: DeviceConfig): DeviceConfig = withContext(Dispatchers.IO) {
        mutex.withLock {
            migrateLegacyIfNeeded()
            val normalized = config.copy(
                id = config.id.ifBlank { UUID.randomUUID().toString() },
                host = config.host.trim(),
                name = config.name.trim(),
                username = config.username.trim(),
                macAddress = config.macAddress.trim()
            )
            val stored = readStoredDevices().toMutableList()
            val encrypted = normalized.copy(password = encryptPassword(normalized.password))
            val index = stored.indexOfFirst { it.id == normalized.id }
            if (index >= 0) stored[index] = encrypted else stored.add(encrypted)
            DuneLog.i("Settings", "Save device: ${normalized.displayName} (${normalized.displayAddress})")
            prefs.edit {
                putString(KEY_DEVICES, DeviceCodec.encodeAll(stored))
                if (prefs.getString(KEY_ACTIVE_DEVICE_ID, "").isNullOrBlank()) {
                    putString(KEY_ACTIVE_DEVICE_ID, normalized.id)
                }
            }
            normalized
        }
    }

    override suspend fun deleteDevice(id: String) {
        DuneLog.i("Settings", "Delete device: id=$id")
        withContext(Dispatchers.IO) {
            mutex.withLock {
                val stored = readStoredDevices().filterNot { it.id == id }
                prefs.edit {
                    putString(KEY_DEVICES, DeviceCodec.encodeAll(stored))
                    if (prefs.getString(KEY_ACTIVE_DEVICE_ID, "").orEmpty() == id) {
                        putString(KEY_ACTIVE_DEVICE_ID, stored.firstOrNull()?.id.orEmpty())
                    }
                }
            }
        }
    }

    override suspend fun setActiveDevice(id: String) {
        withContext(Dispatchers.IO) {
            mutex.withLock {
                migrateLegacyIfNeeded()
                DuneLog.d("Settings", "Set active device: id=$id")
                prefs.edit { putString(KEY_ACTIVE_DEVICE_ID, id) }
            }
        }
    }

    override suspend fun loadTinyPpiConfig(): TinyPpiConfig = withContext(Dispatchers.IO) {
        mutex.withLock {
            val port = prefs.getInt(KEY_TINYPPI_PORT, TinyPpiConfig.DEFAULT_PORT)
                .takeIf(DeviceConfig::isValidPort) ?: TinyPpiConfig.DEFAULT_PORT
            val storedToken = prefs.getString(KEY_TINYPPI_TOKEN, "").orEmpty()
            TinyPpiConfig(
                enabled = prefs.getBoolean(KEY_TINYPPI_ENABLED, false),
                port = port,
                token = if (storedToken.isBlank()) "" else cipher.decrypt(storedToken)
            )
        }
    }

    override suspend fun saveTinyPpiConfig(config: TinyPpiConfig) {
        withContext(Dispatchers.IO) {
            mutex.withLock {
                val normalized = config.copy(
                    port = config.port.takeIf(DeviceConfig::isValidPort) ?: TinyPpiConfig.DEFAULT_PORT,
                    token = config.token.trim()
                )
                DuneLog.i(
                    "Settings",
                    "Save TinyPPI config: enabled=${normalized.enabled}, port=${normalized.port}, token=${normalized.token.isNotBlank()}"
                )
                prefs.edit {
                    putBoolean(KEY_TINYPPI_ENABLED, normalized.enabled)
                    putInt(KEY_TINYPPI_PORT, normalized.port)
                    putString(KEY_TINYPPI_TOKEN, encryptPassword(normalized.token))
                }
            }
        }
    }

    override suspend fun loadEmbyConfig(): EmbyConfig = withContext(Dispatchers.IO) {
        mutex.withLock {
            val decoded = EmbyConfigCodec.decode(prefs.getString(KEY_EMBY_CONFIG, "").orEmpty()) ?: EmbyConfig()
            decoded.copy(
                password = decryptStored(decoded.password),
                accessToken = decryptStored(decoded.accessToken)
            )
        }
    }

    override suspend fun saveEmbyConfig(config: EmbyConfig) {
        val normalized = config.copy(
            serverUrl = EmbyConfig.normalizeServerUrl(config.serverUrl),
            username = config.username.trim(),
            password = config.password,
            accessToken = config.accessToken.trim(),
            userId = config.userId.trim(),
            serverName = config.serverName.trim(),
            serverVersion = config.serverVersion.trim(),
            deviceId = config.deviceId.trim()
        )
        DuneLog.i(
            "Settings",
            "Save Emby config: server=${normalized.baseUrl.ifBlank { "(empty)" }}, " +
                "user=${normalized.username}, loggedIn=${normalized.isLoggedIn}"
        )
        withContext(Dispatchers.IO) {
            mutex.withLock {
                val encrypted = normalized.copy(
                    password = encryptPassword(normalized.password),
                    accessToken = encryptPassword(normalized.accessToken)
                )
                prefs.edit { putString(KEY_EMBY_CONFIG, EmbyConfigCodec.encode(encrypted)) }
            }
        }
    }

    private fun decryptStored(value: String): String =
        if (value.isBlank()) "" else cipher.decrypt(value)

    override suspend fun loadThemeMode(): ThemeMode = withContext(Dispatchers.IO) {
        mutex.withLock {
            ThemeMode.fromStorage(prefs.getString(KEY_THEME_MODE, ThemeMode.AUTO.storageValue))
        }
    }

    override suspend fun saveThemeMode(mode: ThemeMode) {
        DuneLog.i("Settings", "Save theme mode: ${mode.storageValue}")
        withContext(Dispatchers.IO) {
            mutex.withLock {
                prefs.edit { putString(KEY_THEME_MODE, mode.storageValue) }
            }
        }
    }

    override suspend fun loadThemeStyle(): ThemeStyle = withContext(Dispatchers.IO) {
        mutex.withLock {
            ThemeStyle.fromStorage(prefs.getString(KEY_THEME_STYLE, ThemeStyle.CLASSIC_GOLD.storageValue))
        }
    }

    override suspend fun saveThemeStyle(style: ThemeStyle) {
        DuneLog.i("Settings", "Save theme style: ${style.storageValue}")
        withContext(Dispatchers.IO) {
            mutex.withLock {
                prefs.edit { putString(KEY_THEME_STYLE, style.storageValue) }
            }
        }
    }

    override suspend fun loadInputPreferences(): InputPreferences = withContext(Dispatchers.IO) {
        mutex.withLock {
            InputPreferencesCodec.decode(prefs.getString(KEY_INPUT_PREFS, ""))
        }
    }

    override suspend fun saveInputPreferences(preferences: InputPreferences) {
        val safe = preferences.sanitized()
        DuneLog.i(
            "Settings",
            "Save input preferences: haptic=${safe.hapticStrength.storageValue}, sound=${safe.keySound}, " +
                "quick=${safe.quickActions.joinToString(",") { it.name }}"
        )
        withContext(Dispatchers.IO) {
            mutex.withLock {
                prefs.edit { putString(KEY_INPUT_PREFS, InputPreferencesCodec.encode(safe)) }
            }
        }
    }

    override suspend fun loadSecurityPreferences(): SecurityPreferences = withContext(Dispatchers.IO) {
        mutex.withLock {
            SecurityPreferencesCodec.decode(prefs.getString(KEY_SECURITY_PREFS, ""))
        }
    }

    override suspend fun saveSecurityPreferences(preferences: SecurityPreferences) {
        val safe = preferences.normalized()
        DuneLog.i(
            "Settings",
            "Save security preferences: httpsOnly=${safe.httpsOnly}, allowlist=${safe.allowedHosts.size}"
        )
        withContext(Dispatchers.IO) {
            mutex.withLock {
                prefs.edit { putString(KEY_SECURITY_PREFS, SecurityPreferencesCodec.encode(safe)) }
            }
        }
    }

    override suspend fun loadPlaybackHistory(): List<PlaybackHistoryEntry> = withContext(Dispatchers.IO) {
        mutex.withLock {
            PlaybackHistoryCodec.decode(prefs.getString(KEY_PLAYBACK_HISTORY, "").orEmpty())
        }
    }

    override suspend fun savePlaybackHistory(entries: List<PlaybackHistoryEntry>) {
        val encoded = PlaybackHistoryCodec.encode(entries)
        withContext(Dispatchers.IO) {
            mutex.withLock {
                prefs.edit { putString(KEY_PLAYBACK_HISTORY, encoded) }
            }
        }
    }

    private fun readStoredDevices(): List<DeviceConfig> =
        DeviceCodec.decodeAll(prefs.getString(KEY_DEVICES, "").orEmpty())

    private fun encryptPassword(plain: String): String =
        if (plain.isBlank()) "" else cipher.encrypt(plain)

    private fun decryptDevice(device: DeviceConfig): DeviceConfig =
        device.copy(password = if (device.password.isBlank()) "" else cipher.decrypt(device.password))

    private fun migrateLegacyIfNeeded() {
        if (prefs.contains(KEY_DEVICES)) return
        val host = prefs.getString(KEY_HOST, "").orEmpty().trim()
        if (host.isBlank()) return
        val legacy = DeviceConfig(
            id = UUID.randomUUID().toString(),
            host = host,
            port = prefs.getInt(KEY_PORT, DeviceConfig.DEFAULT_PORT)
                .takeIf(DeviceConfig::isValidPort) ?: DeviceConfig.DEFAULT_PORT,
            username = prefs.getString(KEY_USERNAME, "").orEmpty(),
            password = prefs.getString(KEY_PASSWORD, "").orEmpty(),
            useHttps = prefs.getBoolean(KEY_USE_HTTPS, false)
        )
        val encrypted = legacy.copy(password = encryptPassword(legacy.password))
        DuneLog.i("Settings", "Migrate legacy device config to encrypted multi-device storage")
        prefs.edit {
            putString(KEY_DEVICES, DeviceCodec.encode(encrypted))
            putString(KEY_ACTIVE_DEVICE_ID, legacy.id)
            remove(KEY_HOST)
            remove(KEY_PORT)
            remove(KEY_USERNAME)
            remove(KEY_PASSWORD)
            remove(KEY_USE_HTTPS)
        }
    }

    private companion object {
        const val PREFS_NAME = "dune_remote_settings"
        const val KEY_DEVICES = "devices_v2"
        const val KEY_ACTIVE_DEVICE_ID = "active_device_id"
        const val KEY_HOST = "host"
        const val KEY_PORT = "port"
        const val KEY_USERNAME = "username"
        const val KEY_PASSWORD = "password"
        const val KEY_USE_HTTPS = "use_https"
        const val KEY_TINYPPI_ENABLED = "tinyppi_enabled"
        const val KEY_TINYPPI_PORT = "tinyppi_port"
        const val KEY_TINYPPI_TOKEN = "tinyppi_token"
        const val KEY_THEME_MODE = "theme_mode"
        const val KEY_THEME_STYLE = "theme_style"
        const val KEY_INPUT_PREFS = "input_preferences_v1"
        const val KEY_SECURITY_PREFS = "security_preferences_v1"
        const val KEY_EMBY_CONFIG = "emby_config_v1"
        const val KEY_PLAYBACK_HISTORY = "playback_history_v1"
    }
}
