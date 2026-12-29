package com.xyverion.otakase

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import java.io.File

/// Whether an update that has just finished opens the app again: the viewer was
/// in it when the update started, a moment ago, and the screen is still on.
internal fun opensAgain(wasInFront: Boolean, age: Long, screenOn: Boolean): Boolean =
    wasInFront && screenOn && age in 0..10 * 60 * 1000L

/// Runs once in the new version after an update. Android closes the app to
/// replace it. The app opens itself again where it may ([OverOthers]), and a
/// notification offers the way back in where it may not.
class UpdateDone : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val prefs = prefs(context)
        val expected = prefs.getString("version", null) ?: return
        val again = opensAgain(
            prefs.getBoolean("front", false),
            System.currentTimeMillis() - prefs.getLong("at", 0),
            context.getSystemService(PowerManager::class.java)?.isInteractive == true,
        )
        forget(context)
        val version = context.packageManager.getPackageInfo(context.packageName, 0).versionName
        if (version != expected) return
        File(context.cacheDir, "updates").listFiles()?.forEach { it.delete() }
        if (!again || !open(context)) {
            offer(context)
            return
        }
        // Some makers block this without a word, so the notification comes
        // when the app is not there after a while.
        val waiting = goAsync()
        Handler(Looper.getMainLooper()).postDelayed({
            if (!opened) offer(context)
            waiting.finish()
        }, 6000)
    }

    private fun open(context: Context): Boolean {
        if (OverOthers.opens(context) != Allowed.YES) return false
        return try {
            context.startActivity(OverOthers.door(context))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun offer(context: Context) {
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

        @Volatile private var opened = false

        private fun prefs(context: Context) =
            context.getSharedPreferences("otakase_update", Context.MODE_PRIVATE)

        /// Written at once: Android may close the app right after this.
        fun expect(context: Context, version: String) {
            prefs(context).edit()
                .putString("version", version)
                .putBoolean("front", MainActivity.inFront)
                .putLong("at", System.currentTimeMillis())
                .commit()
        }

        fun forget(context: Context) {
            prefs(context).edit().clear().commit()
        }

        /// The app is open again, so the notification has done its job.
        fun clear(context: Context) {
            opened = true
            context.getSystemService(NotificationManager::class.java)?.cancel(notificationId)
        }
    }
}
