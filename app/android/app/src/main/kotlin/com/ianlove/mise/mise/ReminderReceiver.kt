package com.ianlove.mise.mise

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat

/** Local reminders (no Firebase): "time to start cooking", cook-mode timers. */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val quiet = intent.getBooleanExtra("quiet", false)
        val channel = if (quiet) QUIET else CHANNEL
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Cooking reminders", NotificationManager.IMPORTANCE_HIGH))
        }
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(QUIET) == null) {
            nm.createNotificationChannel(NotificationChannel(QUIET, "Recaps (quiet)", NotificationManager.IMPORTANCE_LOW))
        }
        val open = PendingIntent.getActivity(
            context, intent.getIntExtra("id", 0),
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP).apply {
                intent.getStringExtra("route")?.let { putExtra("route", it) } // e.g. recipe:<id>
                when (intent.getIntExtra("id", 0)) { // Wrapped notifications open the recap
                    9100 -> putExtra("route", "wrapped:week")
                    9101 -> putExtra("route", "wrapped:year")
                }
            },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val n = NotificationCompat.Builder(context, channel)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(intent.getStringExtra("title") ?: "Mise")
            .setContentText(intent.getStringExtra("body") ?: "")
            .setPriority(if (quiet) NotificationCompat.PRIORITY_LOW else NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        try { nm.notify(intent.getIntExtra("id", 0), n) } catch (_: SecurityException) {}
    }

    companion object {
        const val CHANNEL = "mise_reminders"
        const val QUIET = "mise_quiet"
    }
}
