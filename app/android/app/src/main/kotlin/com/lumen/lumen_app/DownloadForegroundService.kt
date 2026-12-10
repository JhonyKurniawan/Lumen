package com.lumen.lumen_app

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
import android.os.PowerManager

/**
 * Keeps the process alive with a partial WakeLock and low-priority progress notification
 * while Lumen downloads media in the background or with the screen locked.
 */
class DownloadForegroundService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action == ACTION_STOP) {
            releaseWakeLock()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val activeCount = intent?.getIntExtra(EXTRA_ACTIVE_COUNT, 0) ?: 0
        if (activeCount <= 0) {
            releaseWakeLock()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val title = intent?.getStringExtra(EXTRA_TITLE).orEmpty()
        val progress = (intent?.getIntExtra(EXTRA_PROGRESS, -1) ?: -1).coerceIn(-1, 100)
        acquireWakeLock()

        val notification = buildNotification(activeCount, title, progress)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        return START_STICKY
    }

    override fun onDestroy() {
        releaseWakeLock()
        super.onDestroy()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Unduhan Lumen",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Menampilkan progres unduhan video yang berjalan di latar belakang."
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(activeCount: Int, title: String, progress: Int): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val contentIntent = PendingIntent.getActivity(this, 0, openIntent, pendingFlags)

        val contentTitle = if (activeCount == 1) {
            "Mengunduh di HP"
        } else {
            "Mengunduh $activeCount item di HP"
        }
        val contentText = when {
            title.isNotEmpty() && progress >= 0 -> "$title · $progress%"
            title.isNotEmpty() -> title
            progress >= 0 -> "$progress% selesai"
            else -> "Menyiapkan unduhan…"
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(contentTitle)
            .setContentText(contentText)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, progress.coerceAtLeast(0), progress < 0)
            .build()
    }

    private fun acquireWakeLock() {
        val current = wakeLock
        if (current != null && current.isHeld) return
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "lumen:download_wakelock").apply {
            setReferenceCounted(false)
            acquire(WAKE_LOCK_TIMEOUT_MS)
        }
    }

    private fun releaseWakeLock() {
        val current = wakeLock
        if (current != null && current.isHeld) {
            current.release()
        }
        wakeLock = null
    }

    companion object {
        const val CHANNEL_ID = "lumen_downloads"
        const val NOTIFICATION_ID = 4101
        const val ACTION_UPDATE = "com.lumen.lumen_app.DOWNLOAD_UPDATE"
        const val ACTION_STOP = "com.lumen.lumen_app.DOWNLOAD_STOP"
        const val EXTRA_ACTIVE_COUNT = "activeCount"
        const val EXTRA_TITLE = "title"
        const val EXTRA_PROGRESS = "progress"
        private const val WAKE_LOCK_TIMEOUT_MS = 2L * 60L * 60L * 1000L
    }
}
