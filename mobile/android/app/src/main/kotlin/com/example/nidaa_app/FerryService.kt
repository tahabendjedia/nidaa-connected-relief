package com.example.nidaa_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Ferry Mode (M8): a foreground service that keeps the app's process running
 * with the screen off or the app in the background, so this phone goes on
 * carrying SOS and receipts between the phones it passes.
 *
 * It holds no logic of its own: the Bluetooth mesh (BluetoothP2pManager) and
 * the Dart queue keep working because Android no longer pauses or kills the
 * process. The ongoing notification is how the person knows it is on.
 * Started with the mesh, stopped with it. Swiping the app away from recent
 * apps still ends it (the Flutter engine lives with the screen).
 */
class FerryService : Service() {

    companion object {
        private const val CHANNEL_ID = "ferry"
        private const val NOTIFICATION_ID = 4201
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"

        @Volatile
        var running = false
            private set

        private var title = "نداء يعمل"
        private var text = "يمرّر النداءات عبر الهواتف القريبة"

        /** Starts (or refreshes) the service. Call while the app is on screen. */
        fun start(context: Context) {
            val intent = Intent(context, FerryService::class.java)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_TEXT, text)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (_: Exception) {
                // Android 12+ refuses a start from the background; the next
                // start from the screen succeeds. The mesh runs either way.
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, FerryService::class.java))
        }

        /** New notification text, e.g. how many SOS this phone carries. */
        fun update(context: Context, newTitle: String, newText: String) {
            title = newTitle
            text = newText
            if (!running) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            try {
                nm.notify(NOTIFICATION_ID, build(context))
            } catch (_: SecurityException) {
                // Notifications not allowed (Android 13+): the service still runs.
            }
        }

        private fun build(context: Context): Notification {
            val open = PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context).setPriority(Notification.PRIORITY_LOW)
            }
            return builder
                .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(open)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .build()
        }

        private fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) != null) return
            val channel = NotificationChannel(CHANNEL_ID, "وضع الناقل", NotificationManager.IMPORTANCE_LOW)
            channel.description = "يبقي نداء يعمل لتمرير النداءات عبر الهواتف القريبة"
            channel.setShowBadge(false)
            nm.createNotificationChannel(channel)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        intent?.getStringExtra(EXTRA_TITLE)?.let { title = it }
        intent?.getStringExtra(EXTRA_TEXT)?.let { text = it }
        ensureChannel(this)
        val notification = build(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            running = true
        } catch (_: Exception) {
            // Not allowed right now (background start, missing type permission):
            // give up quietly rather than crash the app.
            running = false
            stopSelf()
            return START_NOT_STICKY
        }
        // Not restarted by itself after the process dies: the Dart side that
        // does the relaying would not be there.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }
}
