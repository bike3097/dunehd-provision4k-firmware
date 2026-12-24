package com.dunehd.remote.data.model

import org.json.JSONObject

data class PvrChannel(
    val channelId: Int,
    val label: String,
    val channelNumber: String = ""
)

data class PvrBroadcast(
    val broadcastId: Int,
    val channelId: Int,
    val title: String,
    val startTime: String,
    val endTime: String,
    val hasTimer: Boolean
)

data class PvrTimer(
    val timerId: Int,
    val title: String,
    val startTime: String,
    val endTime: String,
    val state: String = ""
)

data class PvrGuideData(
    val channels: List<PvrChannel>,
    val timers: List<PvrTimer>
)

sealed interface PvrUiAction {
    data object Open : PvrUiAction
    data object Dismiss : PvrUiAction
    data object Refresh : PvrUiAction
    data class SelectChannel(val channelId: Int) : PvrUiAction
    data class AddTimer(val broadcastId: Int) : PvrUiAction
    data class DeleteTimer(val timerId: Int) : PvrUiAction
}

object PvrParser {
    fun parseChannels(root: JSONObject): List<PvrChannel> {
        val array = root.optJSONObject("result")?.optJSONArray("channels") ?: return emptyList()
        return (0 until array.length()).mapNotNull { index ->
            val item = array.optJSONObject(index) ?: return@mapNotNull null
            val id = item.optInt("channelid", -1)
            if (id < 0) return@mapNotNull null
            val label = item.optString("label", "").ifBlank { "Channel $id" }
            PvrChannel(id, label, item.optString("channelnumber", ""))
        }
    }

    fun parseBroadcasts(root: JSONObject, channelId: Int): List<PvrBroadcast> {
        val array = root.optJSONObject("result")?.optJSONArray("broadcasts") ?: return emptyList()
        return (0 until array.length()).mapNotNull { index ->
            val item = array.optJSONObject(index) ?: return@mapNotNull null
            val id = item.optInt("broadcastid", -1)
            if (id < 0) return@mapNotNull null
            PvrBroadcast(
                broadcastId = id,
                channelId = channelId,
                title = item.optString("title", "").ifBlank { "—" },
                startTime = item.optString("starttime", ""),
                endTime = item.optString("endtime", ""),
                hasTimer = item.optBoolean("hastimer", false)
            )
        }
    }

    fun parseTimers(root: JSONObject): List<PvrTimer> {
        val array = root.optJSONObject("result")?.optJSONArray("timers") ?: return emptyList()
        return (0 until array.length()).mapNotNull { index ->
            val item = array.optJSONObject(index) ?: return@mapNotNull null
            val id = item.optInt("timerid", -1)
            if (id < 0) return@mapNotNull null
            PvrTimer(
                timerId = id,
                title = item.optString("title", "").ifBlank { "—" },
                startTime = item.optString("starttime", ""),
                endTime = item.optString("endtime", ""),
                state = item.optString("state", "")
            )
        }
    }

    fun formatTime(raw: String): String {
        val text = raw.trim()
        if (text.length >= 16 && text.contains('T')) {
            return text.substring(5, 16).replace('T', ' ')
        }
        return text
    }
}
