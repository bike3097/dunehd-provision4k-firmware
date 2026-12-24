package com.dunehd.remote.ui.remote

import android.view.HapticFeedbackConstants
import android.view.SoundEffectConstants
import android.view.View
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalView
import com.dunehd.remote.R
import com.dunehd.remote.data.model.HapticStrength
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.RemoteAction

/** 当前按键与反馈设置；由根界面提供，默认值为标准布局、中等触感、按键音开启。 */
val LocalInputPreferences = compositionLocalOf { InputPreferences() }

/** 将触感强度映射到 API 26 起可用的系统 HapticFeedbackConstants。 */
fun hapticFeedbackConstant(strength: HapticStrength, confirm: Boolean = false): Int = when {
    confirm -> HapticFeedbackConstants.LONG_PRESS
    strength == HapticStrength.LIGHT -> HapticFeedbackConstants.CLOCK_TICK
    strength == HapticStrength.MEDIUM -> HapticFeedbackConstants.VIRTUAL_KEY
    else -> HapticFeedbackConstants.LONG_PRESS
}

/** 按键统一反馈入口：按用户设置触发触感与系统按键音。 */
class KeyFeedback(
    private val view: View,
    private val preferences: InputPreferences
) {
    fun tap(confirm: Boolean = false) {
        if (preferences.keySound) {
            view.playSoundEffect(SoundEffectConstants.CLICK)
        }
        view.performHapticFeedback(hapticFeedbackConstant(preferences.hapticStrength, confirm))
    }
}

@Composable
fun rememberKeyFeedback(): KeyFeedback {
    val view = LocalView.current
    val preferences = LocalInputPreferences.current
    return remember(view, preferences) { KeyFeedback(view, preferences) }
}

fun remoteActionLabelRes(action: RemoteAction): Int = when (action) {
    RemoteAction.REWIND -> R.string.key_rewind
    RemoteAction.FAST_FORWARD -> R.string.key_fast_forward
    RemoteAction.VOLUME_DOWN -> R.string.key_volume_down
    RemoteAction.VOLUME_UP -> R.string.key_volume_up
    RemoteAction.PREVIOUS -> R.string.key_previous
    RemoteAction.NEXT -> R.string.key_next
    RemoteAction.STOP -> R.string.key_stop
    RemoteAction.INFO -> R.string.key_info
    RemoteAction.CODEC_INFO -> R.string.key_codec_info
    else -> R.string.key_info
}

fun isRepeatableQuickAction(action: RemoteAction): Boolean = action in setOf(
    RemoteAction.REWIND,
    RemoteAction.FAST_FORWARD,
    RemoteAction.VOLUME_DOWN,
    RemoteAction.VOLUME_UP
)
