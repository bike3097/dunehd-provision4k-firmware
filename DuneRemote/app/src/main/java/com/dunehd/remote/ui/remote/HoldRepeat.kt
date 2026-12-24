package com.dunehd.remote.ui.remote

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.input.pointer.pointerInput
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * 按下即触发；repeat=true 时按住超过初始延迟后按固定间隔连续触发，抬指/取消立即停止。
 * 覆盖 Compose clickable 的按压状态，由调用方负责无障碍 semantics onClick。
 */
internal fun Modifier.keyPress(
    enabled: Boolean = true,
    repeat: Boolean = false,
    onPressedChange: (Boolean) -> Unit = {},
    onClick: () -> Unit
): Modifier = composed {
    val currentOnClick by rememberUpdatedState(onClick)
    val currentPressed by rememberUpdatedState(onPressedChange)
    pointerInput(enabled, repeat) {
        if (!enabled) return@pointerInput
        coroutineScope {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                down.consume()
                currentPressed(true)
                var repeatJob: Job? = null
                try {
                    currentOnClick()
                    repeatJob = if (repeat) {
                        launch {
                            delay(REPEAT_INITIAL_DELAY_MS)
                            while (isActive) {
                                currentOnClick()
                                delay(REPEAT_INTERVAL_MS)
                            }
                        }
                    } else {
                        null
                    }
                    waitForUpOrCancellation()?.consume()
                } finally {
                    repeatJob?.cancel()
                    currentPressed(false)
                }
            }
        }
    }
}

private const val REPEAT_INITIAL_DELAY_MS = 450L
private const val REPEAT_INTERVAL_MS = 130L
