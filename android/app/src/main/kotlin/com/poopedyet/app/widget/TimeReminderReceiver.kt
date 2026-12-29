package com.poopedyet.app.widget

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import com.poopedyet.app.R

/**
 * 时光手帐本地精准提醒通知接收器。
 *
 * 收到 AlarmManager 广播后发出暖心提醒通知，点击通知直达对应时光手帐详情页。
 */
class TimeReminderReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        ensureChannel(nm)

        val notifId = intent.getIntExtra("notif_id", (System.currentTimeMillis() and 0x7FFFFFFF).toInt())
        val entryId = intent.getStringExtra("entry_id").orEmpty()
        val title = intent.getStringExtra("title") ?: "时光手帐提醒"
        val body = intent.getStringExtra("body") ?: "有一个重要的日子要来啦"

        val deepUri = if (entryId.isNotEmpty()) {
            Uri.parse("poopedyet://time_entry?id=$entryId")
        } else {
            Uri.parse("poopedyet://time_journal")
        }
        val openIntent = Intent(Intent.ACTION_VIEW, deepUri).apply {
            setPackage(context.packageName)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPi = PendingIntent.getActivity(
            context,
            notifId,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_live_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(contentPi)
            .build()

        runCatching { nm.notify(notifId, notification) }
    }

    private fun ensureChannel(nm: NotificationManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val existing = nm.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "时光手帐提醒",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "重要日子、农历生日、里程碑与见面重逢提醒"
                    enableVibration(true)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    companion object {
        const val CHANNEL_ID = "time_journal_reminders"
    }
}
