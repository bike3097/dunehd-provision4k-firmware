package com.dunehd.remote.ui.remote

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.R
import com.dunehd.remote.data.model.TinyPpiSnapshot
import com.dunehd.remote.data.model.TinyPpiStatus
import com.dunehd.remote.ui.theme.DuneColors

@Composable
fun TinyPpiMonitorCard(snapshot: TinyPpiSnapshot?, status: TinyPpiStatus) {
    if (status == TinyPpiStatus.DISABLED) return
    val connected = status == TinyPpiStatus.CONNECTED && snapshot != null
    MonitorCard {
        MonitorCardTitle(
            title = stringResource(R.string.monitor_tinyppi_title),
            badge = stringResource(
                if (connected) R.string.monitor_tinyppi_badge_connected else R.string.monitor_tinyppi_badge_fallback
            ),
            badgeColor = if (connected) DuneColors.Success else DuneColors.Warning
        )
        Spacer(Modifier.height(8.dp))
        if (status != TinyPpiStatus.CONNECTED || snapshot == null) {
            Text(
                text = stringResource(R.string.monitor_tinyppi_fallback_hint),
                color = DuneColors.TextSecondary,
                fontSize = 12.sp,
                lineHeight = 17.sp
            )
            return@MonitorCard
        }
        if (!snapshot.playing) {
            Text(
                text = stringResource(R.string.monitor_tinyppi_idle),
                color = DuneColors.TextSecondary,
                fontSize = 12.sp
            )
            return@MonitorCard
        }
        val headerRows = buildTinyPpiHeaderRows(snapshot)
        headerRows.forEach { (label, value) ->
            MonitorInfoRow(label = label, value = value)
        }
        if (snapshot.groups.isEmpty()) {
            Text(
                text = stringResource(R.string.monitor_tinyppi_groups_empty),
                color = DuneColors.TextSecondary,
                fontSize = 12.sp
            )
        }
        snapshot.groups.forEach { group ->
            TinyPpiGroupTitle(group.title)
            group.rows.forEach { row ->
                val value = listOf(row.value, row.detail)
                    .map(String::trim)
                    .filter(String::isNotBlank)
                    .joinToString(" · ")
                MonitorInfoRow(label = row.label, value = value)
            }
        }
        if (snapshot.metadata.isNotEmpty()) {
            TinyPpiGroupTitle(stringResource(R.string.monitor_tinyppi_metadata_title))
            snapshot.metadata.forEach { row ->
                MonitorInfoRow(label = row.label, value = row.value)
            }
        }
        Spacer(Modifier.height(4.dp))
        Text(
            text = stringResource(R.string.monitor_tinyppi_source_hint),
            color = DuneColors.TextMuted,
            fontSize = 9.sp,
            lineHeight = 13.sp
        )
    }
}

@Composable
private fun buildTinyPpiHeaderRows(snapshot: TinyPpiSnapshot): List<Pair<String, String>> {
    val rows = ArrayList<Pair<String, String>>()
    if (snapshot.hdrType.isNotBlank()) {
        rows.add(stringResource(R.string.monitor_tinyppi_field_hdr_source) to snapshot.hdrType)
    }
    if (snapshot.effectiveHdr.isNotBlank()) {
        rows.add(stringResource(R.string.monitor_tinyppi_field_hdr_effective) to snapshot.effectiveHdr)
    }
    if (snapshot.outputType.isNotBlank()) {
        rows.add(stringResource(R.string.monitor_tinyppi_field_hdr_output) to snapshot.outputType)
    }
    if (snapshot.vs10Output.isNotBlank()) {
        rows.add(stringResource(R.string.monitor_tinyppi_field_vs10) to snapshot.vs10Output)
    }
    val metrics = snapshot.metrics
    if (listOf(metrics.fpsIn, metrics.fpsOut, metrics.fpsDrop).any(String::isNotBlank)) {
        val unknown = stringResource(R.string.monitor_unknown)
        val value = listOf(metrics.fpsIn, metrics.fpsOut, metrics.fpsDrop)
            .map { it.ifBlank { unknown } }
            .joinToString(" / ")
        rows.add(stringResource(R.string.monitor_tinyppi_field_fps) to value)
    }
    return rows
}

@Composable
private fun TinyPpiGroupTitle(title: String) {
    if (title.isBlank()) return
    Text(
        text = title,
        color = DuneColors.GoldLight,
        fontSize = 12.sp,
        fontWeight = FontWeight.SemiBold,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 8.dp, bottom = 2.dp)
    )
}
