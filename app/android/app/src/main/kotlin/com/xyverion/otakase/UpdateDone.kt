package com.xyverion.otakase

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import java.io.File

/// Runs once in the new version after an update. Android closes the app to
/// replace it and does not let it open itself again, so a notification
/// offers the way back in.
class UpdateDone : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val expected = prefs(context).getString("version", null) ?: return
        forget(context)
        val version = context.packageManager.getPackageInfo(context.packageName, 0).versionName
        if (version != expected) return
        File(context.cacheDir, "updates").listFiles()?.forEach { it.delete() }
        try {
            notify(context, version)
        } catch (_: Exception) {
            // Only a convenience; the update itself is in place.
        }
    }

    private fun notify(context: Context, version: String) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(channelId, context.say(R.string.updates_channel), NotificationManager.IMPORTANCE_HIGH).apply {
                    description = context.say(R.string.updates_channel_about)
                    setShowBadge(false)
                }
            )
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        manager.notify(
            notificationId,
            builder.setSmallIcon(R.drawable.ic_launcher_monochrome)
                .setContentTitle(context.say(R.string.updated, version))
                .setContentText(context.say(R.string.updated_open))
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
    }

    companion object {
        private const val channelId = "updates"
        private const val notificationId = 4102

        private fun prefs(context: Context) =
            context.getSharedPreferences("otakase_update", Context.MODE_PRIVATE)

        /// Written at once: Android may close the app right after this.
        fun expect(context: Context, version: String) {
            prefs(context).edit().putString("version", version).commit()
        }

        fun forget(context: Context) {
            prefs(context).edit().remove("version").commit()
        }

        /// The app is open again, so the notification has done its job.
        fun clear(context: Context) {
            context.getSystemService(NotificationManager::class.java)?.cancel(notificationId)
        }
    }
}
