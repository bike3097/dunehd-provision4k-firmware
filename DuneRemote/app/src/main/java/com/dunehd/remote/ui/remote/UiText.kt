package com.dunehd.remote.ui.remote

import android.content.Context
import androidx.annotation.StringRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext

/** 可延迟到 UI 层解析的文本，避免 ViewModel/数据层硬编码中文。 */
sealed interface UiText {
    data class Resource(
        @StringRes val id: Int,
        val args: List<Any> = emptyList()
    ) : UiText

    data class Raw(val text: String) : UiText

    @Suppress("SpreadOperator") // Android getString 仅提供 vararg 重载，参数数量很少，拷贝开销可忽略
    fun resolve(context: Context): String = when (this) {
        is Resource -> {
            val resolvedArgs = args.map { arg ->
                if (arg is UiText) arg.resolve(context) else arg
            }.toTypedArray()
            context.getString(id, *resolvedArgs)
        }
        is Raw -> text
    }
}

@Composable
fun UiText.asString(): String {
    val context = LocalContext.current
    return resolve(context)
}
