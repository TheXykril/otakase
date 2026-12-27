package com.xyverion.otakase

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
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
            notify(context)
        } catch (_: Exception) {
            // Only a convenience; the update itself is in place.
        }
    }

    private fun notify(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.notify(
            notificationId,
            NoteParts.builder(
                context, channelId, R.string.updates_channel, R.string.updates_channel_about,
                NotificationManager.IMPORTANCE_HIGH, badge = false,
            )
                .setContentTitle(context.say(R.string.updated))
                .setContentText(context.say(R.string.updated_open))
                .setContentIntent(NoteParts.open(context, "update"))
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
