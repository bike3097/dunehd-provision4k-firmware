package com.dunehd.remote.core

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import com.dunehd.remote.R

/** 日志导出：通过系统分享面板把本次会话日志发给 IM/邮件，或由用户选择“保存到文件”。 */
object LogExport {
    fun share(context: Context): Boolean {
        DuneLog.flush()
        val file = DuneLog.exportLogFile() ?: return false
        val uri = try {
            FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
        } catch (_: IllegalArgumentException) {
            return false
        }
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, context.getString(R.string.log_export_subject))
            clipData = ClipData.newUri(context.contentResolver, file.name, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(send, context.getString(R.string.log_export_chooser_title)).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return try {
            context.startActivity(chooser)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    fun displayPath(): String {
        val file = DuneLog.currentLogFile()
        return file?.absolutePath ?: "Android/data/com.dunehd.remote/files/logs/${LocalLogWriter.LOG_NAME}"
    }
}
