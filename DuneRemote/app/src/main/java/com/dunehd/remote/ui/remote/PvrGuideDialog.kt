package com.dunehd.remote.ui.remote

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.R
import com.dunehd.remote.data.model.PvrBroadcast
import com.dunehd.remote.data.model.PvrChannel
import com.dunehd.remote.data.model.PvrParser
import com.dunehd.remote.data.model.PvrTimer
import com.dunehd.remote.data.model.PvrUiAction
import com.dunehd.remote.ui.theme.DuneColors

@Composable
fun PvrGuideDialog(state: PvrUiState, onAction: (PvrUiAction) -> Unit) {
    if (!state.visible) return
    DuneDialogScaffold(
        title = stringResource(R.string.pvr_guide_title),
        subtitle = stringResource(R.string.pvr_guide_subtitle),
        maxWidth = 520.dp,
        onDismiss = { onAction(PvrUiAction.Dismiss) }
    ) {
        val errorText = state.error?.asString()
        if (!errorText.isNullOrBlank()) {
            Text(text = errorText, color = DuneColors.Danger, fontSize = 12.sp)
            Spacer(Modifier.height(8.dp))
        }
        if (state.loading) {
            Box(modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = DuneColors.Gold, strokeWidth = 2.dp)
            }
        }
        if (state.channels.isNotEmpty()) {
            ChannelChips(channels = state.channels, selectedId = state.selectedChannelId, onSelect = {
                onAction(PvrUiAction.SelectChannel(it))
            })
            Spacer(Modifier.height(10.dp))
        } else if (!state.loading) {
            Text(
                text = stringResource(R.string.pvr_empty_channels),
                color = DuneColors.TextSecondary,
                fontSize = 12.sp
            )
        }
        if (state.channels.isNotEmpty() && !state.loading) {
            BroadcastList(
                broadcasts = state.broadcasts,
                busy = state.busy,
                onAddTimer = { onAction(PvrUiAction.AddTimer(it)) }
            )
        }
        Spacer(Modifier.height(12.dp))
        Text(
            text = stringResource(R.string.pvr_section_timers),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium
        )
        Spacer(Modifier.height(6.dp))
        if (state.timers.isEmpty()) {
            Text(
                text = stringResource(R.string.pvr_empty_timers),
                color = DuneColors.TextMuted,
                fontSize = 12.sp
            )
        } else {
            TimerList(timers = state.timers, busy = state.busy, onDelete = {
                onAction(PvrUiAction.DeleteTimer(it))
            })
        }
        Spacer(Modifier.height(10.dp))
        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { onAction(PvrUiAction.Refresh) }, enabled = !state.busy) {
                Text(stringResource(R.string.pvr_action_refresh), color = DuneColors.GoldLight)
            }
            Spacer(Modifier.weight(1f))
            TextButton(onClick = { onAction(PvrUiAction.Dismiss) }) {
                Text(stringResource(R.string.action_close), color = DuneColors.TextSecondary)
            }
        }
    }
}

@Composable
private fun ChannelChips(channels: List<PvrChannel>, selectedId: Int?, onSelect: (Int) -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        channels.forEach { channel ->
            val selected = channel.channelId == selectedId
            val shape = RoundedCornerShape(10.dp)
            val label = if (channel.channelNumber.isBlank()) channel.label
            else "${channel.channelNumber} ${channel.label}"
            Box(
                modifier = Modifier
                    .clip(shape)
                    .background(if (selected) DuneColors.Gold.copy(alpha = 0.22f) else DuneColors.PanelSoft)
                    .border(1.dp, if (selected) DuneColors.Gold else DuneColors.Divider, shape)
                    .clickable(role = Role.Button) { onSelect(channel.channelId) }
                    .padding(horizontal = 10.dp, vertical = 7.dp)
            ) {
                Text(
                    text = label,
                    color = if (selected) DuneColors.GoldLight else DuneColors.TextSecondary,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}

@Composable
private fun BroadcastList(broadcasts: List<PvrBroadcast>, busy: Boolean, onAddTimer: (Int) -> Unit) {
    if (broadcasts.isEmpty()) {
        Text(
            text = stringResource(R.string.pvr_empty_broadcasts),
            color = DuneColors.TextMuted,
            fontSize = 12.sp
        )
        return
    }
    Column(
        modifier = Modifier.fillMaxWidth().heightIn(max = 250.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        broadcasts.forEach { item ->
            val shape = RoundedCornerShape(12.dp)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(shape)
                    .background(DuneColors.PanelSoft)
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(text = item.title, color = DuneColors.TextPrimary, fontSize = 13.sp)
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = stringResource(
                            R.string.pvr_time_range,
                            PvrParser.formatTime(item.startTime),
                            PvrParser.formatTime(item.endTime)
                        ),
                        color = DuneColors.TextMuted,
                        fontSize = 11.sp
                    )
                }
                val actionShape = RoundedCornerShape(9.dp)
                val recorded = item.hasTimer
                Box(
                    modifier = Modifier
                        .clip(actionShape)
                        .background(
                            if (recorded) DuneColors.Panel.copy(alpha = 0.9f)
                            else DuneColors.Gold.copy(alpha = 0.18f)
                        )
                        .border(
                            1.dp,
                            if (recorded) DuneColors.Divider else DuneColors.Gold.copy(alpha = 0.75f),
                            actionShape
                        )
                        .clickable(enabled = !recorded && !busy, role = Role.Button) { onAddTimer(item.broadcastId) }
                        .padding(horizontal = 10.dp, vertical = 6.dp)
                ) {
                    Text(
                        text = stringResource(
                            if (recorded) R.string.pvr_action_recorded else R.string.pvr_action_record
                        ),
                        color = if (recorded) DuneColors.TextMuted else DuneColors.GoldLight,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium
                    )
                }
            }
        }
    }
}

@Composable
private fun TimerList(timers: List<PvrTimer>, busy: Boolean, onDelete: (Int) -> Unit) {
    Column(
        modifier = Modifier.fillMaxWidth().heightIn(max = 120.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        timers.forEach { timer ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "${timer.title} · ${PvrParser.formatTime(timer.startTime)}",
                    color = DuneColors.TextSecondary,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                TextButton(onClick = { onDelete(timer.timerId) }, enabled = !busy) {
                    Text(stringResource(R.string.pvr_action_cancel_record), color = DuneColors.Danger, fontSize = 11.sp)
                }
            }
        }
    }
}
