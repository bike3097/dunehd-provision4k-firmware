package com.dunehd.remote.ui.remote

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.R
import com.dunehd.remote.ui.theme.DuneColors

@Composable
fun EmbyLoginDialog(
    state: EmbyUiState,
    onAction: (EmbyUiAction) -> Unit
) {
    val draft = state.draft
    val busy = state.loggingIn
    DuneDialogScaffold(
        title = stringResource(R.string.emby_login_title),
        subtitle = stringResource(R.string.emby_root_hint),
        onDismiss = { onAction(EmbyUiAction.DismissLogin) }
    ) {
        DuneTextField(
            label = stringResource(R.string.emby_server_url_label),
            value = draft.serverUrl,
            onValueChange = { onAction(EmbyUiAction.UpdateDraft(draft.copy(serverUrl = it))) },
            placeholder = stringResource(R.string.emby_server_url_hint),
            keyboardType = KeyboardType.Uri,
            enabled = !busy,
            modifier = Modifier.fillMaxWidth()
        )
        Spacer(Modifier.height(10.dp))
        DuneTextField(
            label = stringResource(R.string.emby_username_label),
            value = draft.username,
            onValueChange = { onAction(EmbyUiAction.UpdateDraft(draft.copy(username = it))) },
            keyboardType = KeyboardType.Email,
            enabled = !busy,
            modifier = Modifier.fillMaxWidth()
        )
        Spacer(Modifier.height(10.dp))
        DuneTextField(
            label = stringResource(R.string.emby_password_label),
            value = draft.password,
            onValueChange = { onAction(EmbyUiAction.UpdateDraft(draft.copy(password = it))) },
            isPassword = true,
            keyboardType = KeyboardType.Password,
            enabled = !busy,
            modifier = Modifier.fillMaxWidth()
        )
        val errorText = state.dialogError?.asString()
        if (!errorText.isNullOrBlank()) {
            Spacer(Modifier.height(8.dp))
            Text(text = errorText, color = DuneColors.Danger, fontSize = 12.sp, lineHeight = 17.sp)
        }
        Spacer(Modifier.height(14.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            if (state.connected) {
                TextButton(
                    onClick = { onAction(EmbyUiAction.Logout) },
                    enabled = !busy
                ) {
                    Text(stringResource(R.string.emby_logout), color = DuneColors.Danger, fontSize = 12.sp)
                }
            }
            Spacer(Modifier.weight(1f))
            TextButton(
                onClick = { onAction(EmbyUiAction.DismissLogin) },
                enabled = !busy
            ) {
                Text(stringResource(R.string.action_cancel), color = DuneColors.TextSecondary)
            }
            Button(
                onClick = { onAction(EmbyUiAction.Login) },
                enabled = !busy,
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = DuneColors.Gold,
                    contentColor = DuneColors.OnPrimary
                )
            ) {
                if (busy) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(14.dp),
                        color = DuneColors.OnPrimary,
                        strokeWidth = 2.dp
                    )
                    Spacer(Modifier.width(8.dp))
                }
                Text(
                    text = stringResource(if (busy) R.string.emby_logging_in else R.string.emby_login_action),
                    fontWeight = FontWeight.Bold,
                    fontSize = 13.sp
                )
            }
        }
    }
}
