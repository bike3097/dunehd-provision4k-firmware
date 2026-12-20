package com.dunehd.remote.core

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import com.dunehd.remote.R

/** 日志导出：通过系统分享面板把本地日志发给 IM/邮件，或由用户选择“保存到文件”。 */
object LogExport {
    fun share(context: Context): Boolean {
        DuneLog.flush()
        val files = DuneLog.allLogFiles().filter { it.exists() && it.length() > 0 }
        if (files.isEmpty()) return false
        val uris = ArrayList<Uri>(files.size)
        for (file in files) {
            try {
                uris.add(FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file))
            } catch (_: IllegalArgumentException) {
                files.firstOrNull()?.let { first ->
                    uris.clear()
                    uris.add(FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", first))
                }
                break
            }
        }
        if (uris.isEmpty()) return false
        val send = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
            type = "text/plain"
            putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            putExtra(Intent.EXTRA_SUBJECT, context.getString(R.string.log_export_subject))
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
