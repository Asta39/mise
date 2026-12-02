package com.ianlove.mise.mise

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * Keeps the process (and the cached Flutter engine doing the import) alive while
 * recipes are being saved, with a quiet "Saving 2 of 3" notification. Started and
 * stopped from Dart via the `importService` method; no Firebase, no server.
 */
class ImportService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = build(this, intent?.getStringExtra("text") ?: "Saving a recipe…")
        if (Build.VERSION.SDK_INT >= 29) startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        else startForeground(ID, n)
        running = true
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }

    override fun onTimeout(startId: Int, fgsType: Int) { // Android 15 dataSync time limit
        stopSelf()
    }

    companion object {
        const val CHANNEL = "mise_imports"
        const val ID = 4242
        @Volatile var running = false

        fun build(c: Context, text: String): android.app.Notification {
            val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
                nm.createNotificationChannel(NotificationChannel(CHANNEL, "Saving recipes", NotificationManager.IMPORTANCE_LOW))
            }
            val open = PendingIntent.getActivity(
                c, 1, Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            return NotificationCompat.Builder(c, CHANNEL)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("Mise")
                .setContentText(text)
                .setProgress(0, 0, true)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setContentIntent(open)
                .build()
        }

        /** on: start or update the notification; off: stop. */
        fun set(c: Context, on: Boolean, text: String) {
            val app = c.applicationContext
            if (!on) {
                app.stopService(Intent(app, ImportService::class.java))
                return
            }
            if (running) { // just refresh the text; no new foreground start from the background
                val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                try { nm.notify(ID, build(app, text)) } catch (_: SecurityException) {}
                return
            }
            try {
                val i = Intent(app, ImportService::class.java).putExtra("text", text)
                if (Build.VERSION.SDK_INT >= 26) app.startForegroundService(i) else app.startService(i)
            } catch (_: Exception) {} // not allowed right now: the import still runs while the app is open
        }
    }
}
