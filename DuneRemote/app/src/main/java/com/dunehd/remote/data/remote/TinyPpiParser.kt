package com.dunehd.remote.data.remote

import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.TinyPpiGroup
import com.dunehd.remote.data.model.TinyPpiMetrics
import com.dunehd.remote.data.model.TinyPpiRow
import com.dunehd.remote.data.model.TinyPpiSnapshot
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject

/**
 * TinyPPI `/api/state` 与 `/api/hello` 返回解析。
 * 字段对齐 CE-Repo/script.tinyppi v2.13.0（Dune 2.13.0 补丁保持 /api/state 顶层字段
 * 与 rows label/value/detail 结构，与 2.7.6 兼容）。
 */
object TinyPpiParser {

    fun parseSnapshot(json: JSONObject): TinyPpiSnapshot {
        val vs10 = json.optJSONObject("vs10")
        return TinyPpiSnapshot(
            playing = json.optBoolean("playing", false),
            paused = json.optBoolean("paused", false),
            title = json.optString("title", ""),
            hdrType = json.optString("hdr_type", ""),
            effectiveHdr = json.optString("effective", ""),
            outputType = json.optString("output_type", ""),
            time = json.optString("time", ""),
            duration = json.optString("duration", ""),
            vs10Output = vs10?.optString("output", "").orEmpty(),
            metrics = parseMetrics(json.optJSONObject("metrics")),
            groups = parseGroups(json.optJSONArray("groups")),
            metadata = parseMetadata(json.optJSONArray("metadata"))
        )
    }

    private fun parseMetrics(obj: JSONObject?): TinyPpiMetrics {
        if (obj == null) return TinyPpiMetrics()
        return TinyPpiMetrics(
            cpu = numberText(obj, "cpu"),
            cpuTemp = numberText(obj, "cpu_temp"),
            memory = numberText(obj, "memory"),
            cache = numberText(obj, "cache"),
            fpsIn = numberText(obj, "fps_in"),
            fpsDrop = numberText(obj, "fps_drop"),
            fpsOut = numberText(obj, "fps_out"),
            aspect = numberText(obj, "aspect")
        )
    }

    private fun parseGroups(array: JSONArray?): List<TinyPpiGroup> {
        if (array == null) return emptyList()
        return (0 until array.length())
            .mapNotNull { array.optJSONObject(it) }
            .mapNotNull(::parseGroup)
    }

    private fun parseGroup(group: JSONObject): TinyPpiGroup? {
        val rowArray = group.optJSONArray("rows") ?: return null
        val rows = (0 until rowArray.length())
            .mapNotNull { rowArray.optJSONObject(it) }
            .mapNotNull(::parseRow)
        if (rows.isEmpty()) return null
        return TinyPpiGroup(
            id = group.optString("id", ""),
            title = group.optString("title", ""),
            rows = rows
        )
    }

    private fun parseRow(row: JSONObject): TinyPpiRow? {
        val label = row.optString("label", "").trim()
        val value = row.optString("value", "").trim()
        if (label.isBlank() && value.isBlank()) return null
        return TinyPpiRow(label = label, value = value, detail = row.optString("detail", "").trim())
    }

    private fun parseMetadata(array: JSONArray?): List<TinyPpiRow> {
        if (array == null) return emptyList()
        return (0 until array.length())
            .mapNotNull { array.optJSONObject(it) }
            .mapNotNull(::parseMetadataRow)
    }

    private fun parseMetadataRow(row: JSONObject): TinyPpiRow? {
        val name = row.optString("name", "").trim()
        val value = metadataValue(row)
        if (name.isBlank() && value.isBlank()) return null
        return TinyPpiRow(label = name, value = value)
    }

    private fun metadataValue(row: JSONObject): String {
        val direct = row.optString("value", "").trim()
        if (direct.isNotBlank()) return direct
        val cells = row.optJSONArray("cells") ?: return ""
        return (0 until cells.length())
            .mapNotNull { cells.opt(it)?.toString()?.trim() }
            .filter(String::isNotBlank)
            .joinToString(" / ")
    }

    private fun numberText(obj: JSONObject, key: String): String {
        if (!obj.has(key) || obj.isNull(key)) return ""
        val raw = obj.opt(key)
        val number = when (raw) {
            is Number -> raw.toDouble()
            is String -> raw.trim().toDoubleOrNull()
            else -> null
        } ?: return ""
        if (number.isNaN() || number.isInfinite()) return ""
        return if (number == Math.floor(number) && Math.abs(number) < WHOLE_NUMBER_LIMIT) {
            number.toLong().toString()
        } else {
            String.format(Locale.US, "%.2f", number).trimEnd('0').trimEnd('.')
        }
    }

    private const val WHOLE_NUMBER_LIMIT = 1_000_000_000_000L
}

/**
 * 把 TinyPPI 的 CPU/温度/内存/缓存/渲染帧率合并到 CoreELEC InfoLabels 结果上；
 * TinyPPI 提供值时优先，缺失时保留原 InfoLabels 值。
 */
fun MonitorInfo.withTinyPpiFallback(snapshot: TinyPpiSnapshot?): MonitorInfo {
    if (snapshot == null) return this
    val metrics = snapshot.metrics
    return copy(
        cpuUsage = metrics.cpu.ifBlank { cpuUsage },
        cpuTemperature = formatTemperature(metrics.cpuTemp).ifBlank { cpuTemperature },
        memoryUsedPercent = metrics.memory.ifBlank { memoryUsedPercent },
        cacheLevel = metrics.cache.ifBlank { cacheLevel },
        systemFps = metrics.fpsOut.ifBlank { systemFps }
    )
}

private fun formatTemperature(raw: String): String {
    val value = raw.trim()
    if (value.isBlank()) return ""
    if (value.any(Char::isLetter) || value.contains('°')) return value
    return "$value°C"
}
