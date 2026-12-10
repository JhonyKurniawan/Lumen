package com.lumen.lumen_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build

object EpisodeNotifications {
    const val CHANNEL_ID = "lumen_episodes"
    private const val JOB_ID = 7101

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        val ch = NotificationChannel(
            CHANNEL_ID,
            "Episode baru",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Notifikasi saat episode baru benar-benar terdeteksi"
        }
        nm.createNotificationChannel(ch)
    }

    fun show(context: Context, id: Int, title: String, body: String) {
        ensureChannel(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val pendingIntent = PendingIntent.getActivity(context, id, launchIntent, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val notif = builder
            .setSmallIcon(android.R.drawable.stat_notify_more)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()
        nm.notify(id, notif)
    }

    fun schedulePeriodicCheck(context: Context, enabled: Boolean, intervalMinutes: Long) {
        val js = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler
            ?: return
        if (!enabled) {
            js.cancel(JOB_ID)
            return
        }
        val periodMs = intervalMinutes.coerceAtLeast(15L) * 60_000L
        val info = JobInfo.Builder(
            JOB_ID,
            ComponentName(context, ScheduleCheckJobService::class.java),
        )
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPeriodic(periodMs)
            .setPersisted(false)
            .build()
        js.schedule(info)
    }
}

class ScheduleCheckJobService : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        MainActivity.notifyScheduleTick()
        jobFinished(params, false)
        return false
    }

    override fun onStopJob(params: JobParameters?): Boolean = false
}
