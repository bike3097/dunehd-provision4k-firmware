package com.dunehd.remote.ui.remote

import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.TinyPpiStatus
import com.dunehd.remote.data.model.TinyPpiUiAction
import com.dunehd.remote.domain.repository.RemoteRepository
import com.dunehd.remote.domain.repository.SettingsStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** 设置页 TinyPPI 配置弹窗的状态流转与保存/测试请求，独立于 ViewModel 控制类体积。 */
@Suppress("LongParameterList", "TooGenericExceptionCaught") // 构造函数注入 UI 回调；UI 边界统一兜底网络/解析异常
class TinyPpiSettingsController(
    private val repository: RemoteRepository,
    private val settingsStore: SettingsStore,
    private val probe: TinyPpiMonitorProbe,
    private val scope: CoroutineScope,
    private val getState: () -> RemoteUiState,
    private val updateState: ((RemoteUiState) -> RemoteUiState) -> Unit,
    private val emitEvent: (RemoteUiEvent) -> Unit,
    private val refresh: suspend () -> Unit
) {
    fun handle(action: TinyPpiUiAction) {
        when (action) {
            TinyPpiUiAction.Open -> updateState {
                it.copy(
                    showTinyPpiDialog = true,
                    tinyPpiDraft = it.tinyPpiConfig,
                    tinyPpiDialogError = null,
                    tinyPpiTestMessage = null,
                    isTestingTinyPpi = false
                )
            }
            TinyPpiUiAction.Dismiss -> dismiss()
            is TinyPpiUiAction.UpdateDraft -> updateState {
                it.copy(tinyPpiDraft = action.config, tinyPpiDialogError = null, tinyPpiTestMessage = null)
            }
            TinyPpiUiAction.Test -> test()
            TinyPpiUiAction.Save -> save()
        }
    }

    private fun dismiss() {
        if (getState().isTestingTinyPpi) return
        updateState { it.copy(showTinyPpiDialog = false, tinyPpiDialogError = null, tinyPpiTestMessage = null) }
    }

    private fun test() {
        val state = getState()
        if (state.isTestingTinyPpi) return
        val draft = state.tinyPpiDraft.normalizedTinyPpi()
        val error = validateTinyPpiConfig(draft.copy(enabled = true), state.config.host)
        if (error != null) {
            updateState { it.copy(tinyPpiDialogError = error) }
            return
        }
        updateState { it.copy(isTestingTinyPpi = true, tinyPpiDialogError = null, tinyPpiTestMessage = null) }
        scope.launch {
            try {
                val hello = repository.testTinyPpi(state.config, draft)
                val version = hello.version.ifBlank { "TinyPPI" }
                updateState {
                    it.copy(
                        isTestingTinyPpi = false,
                        tinyPpiTestMessage = UiText.Resource(R.string.toast_tinyppi_connected, listOf(version))
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                val firstLine = e.message?.lineSequence()?.firstOrNull()?.takeIf(String::isNotBlank)
                val summary = if (firstLine == null) {
                    e.javaClass.simpleName
                } else {
                    "${e.javaClass.simpleName}: $firstLine"
                }
                DuneLog.w(
                    "ViewModel",
                    "TinyPPI test failed: ${state.config.host}:${draft.port} ($summary)"
                )
                updateState { it.copy(isTestingTinyPpi = false, tinyPpiDialogError = e.userMessage()) }
            }
        }
    }

    private fun save() {
        val state = getState()
        if (state.isTestingTinyPpi) return
        val draft = state.tinyPpiDraft.normalizedTinyPpi()
        val error = validateTinyPpiConfig(draft, state.config.host)
        if (error != null) {
            updateState { it.copy(tinyPpiDialogError = error) }
            return
        }
        updateState { it.copy(isTestingTinyPpi = true, tinyPpiDialogError = null, tinyPpiTestMessage = null) }
        scope.launch {
            try {
                settingsStore.saveTinyPpiConfig(draft)
                probe.reset()
                updateState { current ->
                    current.copy(
                        tinyPpiConfig = draft,
                        tinyPpiDraft = draft,
                        tinyPpiInfo = null,
                        tinyPpiStatus = if (draft.enabled) TinyPpiStatus.UNAVAILABLE else TinyPpiStatus.DISABLED,
                        showTinyPpiDialog = false,
                        isTestingTinyPpi = false,
                        tinyPpiDialogError = null,
                        tinyPpiTestMessage = null
                    )
                }
                if (getState().connectionStatus == ConnectionStatus.CONNECTED) refresh()
                emitEvent(RemoteUiEvent.Message(UiText.Resource(R.string.toast_tinyppi_saved)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Save TinyPPI config failed", e)
                updateState { it.copy(isTestingTinyPpi = false, tinyPpiDialogError = e.userMessage()) }
            }
        }
    }
}
