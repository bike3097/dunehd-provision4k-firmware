package com.dunehd.remote.ui.remote

import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.domain.repository.DeviceDiscovery
import com.dunehd.remote.domain.repository.DeviceWaker
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/** 设备发现与 Wake-on-LAN 操作，独立于 ViewModel 控制类体积。 */
@Suppress("TooGenericExceptionCaught") // UI 边界统一兜底发现/唤醒的异常
class RemoteDiscoveryController(
    private val discovery: DeviceDiscovery,
    private val waker: DeviceWaker,
    private val scope: CoroutineScope,
    private val getState: () -> RemoteUiState,
    private val updateState: ((RemoteUiState) -> RemoteUiState) -> Unit,
    private val emitEvent: (RemoteUiEvent) -> Unit
) {
    private var discoveryJob: Job? = null

    fun wakeDevice(id: String) {
        val device = getState().savedDevices.firstOrNull { it.id == id } ?: return
        wakeMac(device)
    }

    fun wakeActiveDevice() {
        wakeMac(getState().config)
    }

    private fun wakeMac(device: DeviceConfig) {
        if (device.macAddress.isBlank()) {
            DuneLog.w("ViewModel", "Wake-on-LAN skipped: no MAC for ${device.displayName}")
            emitEvent(RemoteUiEvent.Message(UiText.Resource(R.string.toast_wol_mac_required)))
            return
        }
        DuneLog.i("ViewModel", "Wake-on-LAN: ${device.displayName}")
        scope.launch {
            try {
                val sent = waker.wake(device.macAddress)
                DuneLog.i("ViewModel", "Wake-on-LAN sent=$sent")
                val messageRes = if (sent) R.string.toast_wol_sent else R.string.toast_wol_invalid_mac
                emitEvent(RemoteUiEvent.Message(UiText.Resource(messageRes, listOf(device.displayName))))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Wake-on-LAN failed", e)
                emitEvent(
                    RemoteUiEvent.Message(UiText.Resource(R.string.toast_wol_failed, listOf(e.userMessage())))
                )
            }
        }
    }

    fun startDiscovery() {
        if (getState().isDiscovering) return
        discoveryJob?.cancel()
        DuneLog.i("ViewModel", "Device discovery started")
        updateState { it.copy(isDiscovering = true, discoveredDevices = emptyList()) }
        discoveryJob = scope.launch {
            try {
                val found = discovery.discover()
                DuneLog.i("ViewModel", "Device discovery finished: ${found.size} device(s)")
                updateState { it.copy(isDiscovering = false, discoveredDevices = found) }
                if (found.isEmpty()) {
                    emitEvent(RemoteUiEvent.Message(UiText.Resource(R.string.toast_discovery_empty)))
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Device discovery failed", e)
                updateState { it.copy(isDiscovering = false) }
                emitEvent(
                    RemoteUiEvent.Message(UiText.Resource(R.string.toast_discovery_failed, listOf(e.userMessage())))
                )
            }
        }
    }

    fun selectDiscoveredDevice(device: DiscoveredDevice) {
        updateState { current ->
            val draft = current.draft
            current.copy(
                draft = draft.copy(
                    name = draft.name.ifBlank { device.name },
                    host = device.host,
                    port = device.port,
                    useHttps = device.useHttps
                ),
                dialogError = null
            )
        }
    }

    fun cancelDiscovery() {
        discoveryJob?.cancel()
        discoveryJob = null
        if (getState().isDiscovering) {
            updateState { it.copy(isDiscovering = false) }
        }
    }
}
