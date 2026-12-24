package com.dunehd.remote.ui.remote

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.core.net.toUri
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.R
import com.dunehd.remote.data.model.TinyPpiUiAction
import com.dunehd.remote.data.remote.TinyPpiClient
import com.dunehd.remote.ui.theme.DuneColors

@Composable
fun TinyPpiConfigDialog(
    state: RemoteUiState,
    onAction: (TinyPpiUiAction) -> Unit
) {
    val draft = state.tinyPpiDraft
    val enabled = !state.isTestingTinyPpi
    val hostText = state.config.host.ifBlank { stringResource(R.string.tinyppi_dialog_host_unset) }
    DuneDialogScaffold(
        title = stringResource(R.string.tinyppi_dialog_title),
        subtitle = stringResource(R.string.tinyppi_dialog_subtitle, hostText),
        onDismiss = { onAction(TinyPpiUiAction.Dismiss) }
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 520.dp)
                .verticalScroll(rememberScrollState())
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(DuneColors.Panel.copy(alpha = 0.45f))
                    .padding(horizontal = 12.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = stringResource(R.string.label_tinyppi_enabled),
                        color = DuneColors.TextPrimary,
                        fontSize = 13.sp
                    )
                    Text(
                        text = stringResource(R.string.hint_tinyppi_enabled),
                        color = DuneColors.TextMuted,
                        fontSize = 10.sp,
                        lineHeight = 14.sp
                    )
                }
                Switch(
                    checked = draft.enabled,
                    onCheckedChange = { onAction(TinyPpiUiAction.UpdateDraft(draft.copy(enabled = it))) },
                    enabled = enabled,
                    colors = SwitchDefaults.colors(
                        checkedThumbColor = DuneColors.OnPrimary,
                        checkedTrackColor = DuneColors.Gold,
                        uncheckedThumbColor = DuneColors.TextSecondary,
                        uncheckedTrackColor = DuneColors.PanelRaised,
                        uncheckedBorderColor = DuneColors.Divider
                    )
                )
            }
            Spacer(Modifier.height(12.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DuneTextField(
                    label = stringResource(R.string.label_tinyppi_port),
                    value = if (draft.port > 0) draft.port.toString() else "",
                    onValueChange = { raw ->
                        val digits = raw.filter(Char::isDigit).take(MAX_PORT_DIGITS)
                        onAction(
                            TinyPpiUiAction.UpdateDraft(
                                draft.copy(port = digits.toIntOrNull() ?: 0)
                            )
                        )
                    },
                    placeholder = stringResource(R.string.placeholder_tinyppi_port),
                    keyboardType = KeyboardType.Number,
                    enabled = enabled,
                    modifier = Modifier.weight(1f)
                )
                Spacer(Modifier.width(10.dp))
                DuneTextField(
                    label = stringResource(R.string.label_tinyppi_token),
                    value = draft.token,
                    onValueChange = { onAction(TinyPpiUiAction.UpdateDraft(draft.copy(token = it.take(MAX_TOKEN_LENGTH)))) },
                    placeholder = stringResource(R.string.placeholder_tinyppi_token),
                    isPassword = true,
                    enabled = enabled,
                    modifier = Modifier.weight(1.6f)
                )
            }
            val webUrl = TinyPpiClient.dashboardUrl(state.config.host, draft.port)
            val context = LocalContext.current
            if (webUrl.isNotBlank() && !state.securityPreferences.httpsOnly) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = stringResource(R.string.tinyppi_dialog_web_hint, webUrl),
                        color = DuneColors.TextMuted,
                        fontSize = 10.sp,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(
                        onClick = {
                            try {
                                context.startActivity(Intent(Intent.ACTION_VIEW, webUrl.toUri()))
                            } catch (_: ActivityNotFoundException) {
                                // 设备未安装浏览器时忽略，用户仍可手动复制地址访问。
                            }
                        },
                        enabled = enabled
                    ) {
                        Text(stringResource(R.string.action_open_tinyppi_web), color = DuneColors.GoldLight)
                    }
                }
            }
            val errorText = state.tinyPpiDialogError?.asString()
            if (!errorText.isNullOrBlank()) {
                Spacer(Modifier.height(8.dp))
                Text(text = errorText, color = DuneColors.Danger, fontSize = 12.sp)
            }
            val successText = state.tinyPpiTestMessage?.asString()
            if (!successText.isNullOrBlank()) {
                Spacer(Modifier.height(8.dp))
                Text(text = successText, color = DuneColors.Success, fontSize = 12.sp)
            }
            Spacer(Modifier.height(12.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                TextButton(
                    onClick = { onAction(TinyPpiUiAction.Dismiss) },
                    enabled = enabled
                ) {
                    Text(stringResource(R.string.action_cancel), color = DuneColors.TextSecondary)
                }
                Spacer(Modifier.weight(1f))
                OutlinedButton(
                    onClick = { onAction(TinyPpiUiAction.Test) },
                    enabled = enabled,
                    shape = RoundedCornerShape(12.dp),
                    border = BorderStroke(1.dp, DuneColors.Gold.copy(alpha = 0.6f)),
                    colors = ButtonDefaults.outlinedButtonColors(contentColor = DuneColors.GoldLight)
                ) {
                    if (state.isTestingTinyPpi) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(13.dp),
                            color = DuneColors.Gold,
                            strokeWidth = 2.dp
                        )
                        Spacer(Modifier.width(6.dp))
                    }
                    Text(stringResource(R.string.action_test_tinyppi), fontSize = 12.sp)
                }
                Spacer(Modifier.width(8.dp))
                Button(
                    onClick = { onAction(TinyPpiUiAction.Save) },
                    enabled = enabled,
                    shape = RoundedCornerShape(12.dp),
                    colors = ButtonDefaults.buttonColors(
                        containerColor = DuneColors.Gold,
                        contentColor = DuneColors.OnPrimary
                    )
                ) {
                    Text(stringResource(R.string.action_save_tinyppi), fontSize = 12.sp, fontWeight = FontWeight.Bold)
                }
            }
            Box(
                modifier = Modifier
                    .padding(vertical = 12.dp)
                    .fillMaxWidth()
                    .height(0.6.dp)
                    .background(DuneColors.Divider.copy(alpha = 0.65f))
            )
            TinyPpiUsageGuide()
        }
    }
}

@Composable
fun TinyPpiUsageGuide(modifier: Modifier = Modifier) {
    val steps = listOf(
        stringResource(R.string.settings_tinyppi_guide_step1),
        stringResource(R.string.settings_tinyppi_guide_step2),
        stringResource(R.string.settings_tinyppi_guide_step3),
        stringResource(R.string.settings_tinyppi_guide_step4)
    )
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 12.dp)
    ) {
        Text(
            text = stringResource(R.string.settings_tinyppi_guide_title),
            color = DuneColors.GoldLight,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold
        )
        Spacer(Modifier.height(6.dp))
        Text(
            text = stringResource(R.string.settings_tinyppi_guide_intro),
            color = DuneColors.TextSecondary,
            fontSize = 11.sp,
            lineHeight = 16.sp
        )
        Spacer(Modifier.height(8.dp))
        steps.forEachIndexed { index, step ->
            Row(modifier = Modifier.fillMaxWidth()) {
                Text(
                    text = "${index + 1}.",
                    color = DuneColors.Gold,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Spacer(Modifier.width(6.dp))
                Text(
                    text = step,
                    color = DuneColors.TextSecondary,
                    fontSize = 11.sp,
                    lineHeight = 16.sp
                )
            }
            if (index != steps.lastIndex) Spacer(Modifier.height(5.dp))
        }
        Spacer(Modifier.height(8.dp))
        Text(
            text = stringResource(R.string.settings_tinyppi_guide_note),
            color = DuneColors.TextMuted,
            fontSize = 10.sp,
            lineHeight = 15.sp
        )
    }
}

private const val MAX_PORT_DIGITS = 5
private const val MAX_TOKEN_LENGTH = 16
