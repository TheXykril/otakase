package com.xyverion.otakase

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
import android.net.Uri
import android.os.Build
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/// Notifications from Otakase and new versions. About once an hour Android
/// runs this job, which asks the account server for the list; the open app
/// hands over the list it got too. Both go through [show], which remembers
/// what it handled, so each one pops up once at most. No sign-in, no push
/// service.
class Notices : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        Thread {
            try {
                check(this)
            } catch (_: Exception) {
                // Tried again at the next run.
            }
            jobFinished(params, false)
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = true

    companion object {
        private const val jobId = 47615
        private const val prefsName = "otakase_notices"
        private const val channelId = "news"
        private const val hour = 60 * 60 * 1000L

        // The same ages as in app/lib/data/notices.dart: old news never pops
        // up, and right after an install or update only the last day counts.
        private const val popupAge = 72 * hour
        private const val freshAge = 24 * hour
        private const val atOnce = 3
        private val hosts = listOf("https://account.otakase.com", "https://otakase.xyverion.com/account")

        /// The open app's settings and the list it got.
        fun update(context: Context, on: Boolean, updates: Boolean, dev: Boolean, list: String) {
            context.getSharedPreferences(prefsName, Context.MODE_PRIVATE).edit()
                .putBoolean("on", on).putBoolean("updates", updates).putBoolean("dev", dev).apply()
            show(context, JSONObject(list))
            val jobs = context.getSystemService(JobScheduler::class.java) ?: return
            if (!on) {
                jobs.cancel(jobId)
                return
            }
            if (jobs.getPendingJob(jobId) != null) return
            jobs.schedule(
                JobInfo.Builder(jobId, ComponentName(context, Notices::class.java))
                    .setPeriodic(hour)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPersisted(true)
                    .build()
            )
        }

        private fun version(context: Context): String = try {
            context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: ""
        } catch (_: Exception) { "" }

        private fun check(context: Context) {
            val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            if (!prefs.getBoolean("on", false)) return
            var query = "os=android&v=" + Uri.encode(version(context))
            if (prefs.getBoolean("updates", false)) query += "&updates=1"
            if (prefs.getBoolean("dev", false)) query += "&dev=1"
            for (host in hosts) {
                val body = try {
                    val connection = URL("$host/v1/notices?$query").openConnection() as HttpURLConnection
                    connection.connectTimeout = 15000
                    connection.readTimeout = 15000
                    connection.setRequestProperty("Accept", "application/json")
                    try {
                        if (connection.responseCode != 200) return
                        connection.inputStream.bufferedReader().use { it.readText() }
                    } finally {
                        connection.disconnect()
                    }
                } catch (_: java.io.IOException) {
                    continue
                }
                show(context, JSONObject(body))
                return
            }
        }

        /// Pops up what is new and recent, oldest first. Everything listed
        /// counts as handled from then on, shown or not.
        @Synchronized
        private fun show(context: Context, answer: JSONObject) {
            val list = answer.optJSONArray("notices") ?: return
            val now = answer.optLong("now", 0).takeIf { it > 0 } ?: System.currentTimeMillis()
            val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            val version = version(context)
            val age = if (prefs.getString("version", null) == version) popupAge else freshAge
            val handled = prefs.getStringSet("handled", null) ?: emptySet()
            val fresh = mutableListOf<JSONObject>()
            val seen = LinkedHashSet(handled)
            for (i in list.length() - 1 downTo 0) {
                val n = list.optJSONObject(i) ?: continue
                val id = n.optString("id")
                if (id.isEmpty() || !seen.add(id)) continue
                if (now - n.optLong("at") <= age && n.optLong("expires") > now) fresh.add(n)
            }
            // Saved before anything shows, and at once: being closed in
            // between may lose one, never repeat one.
            if (!prefs.edit().putStringSet("handled", seen).putString("version", version).commit()) return
            if (!prefs.getBoolean("on", false)) return
            for (n in fresh.takeLast(atOnce)) notify(context, n)
        }

        private fun notify(context: Context, n: JSONObject) {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                // High, so it drops down over what is on the screen.
                manager.createNotificationChannel(
                    NotificationChannel(channelId, context.say(R.string.news_channel), NotificationManager.IMPORTANCE_HIGH).apply {
                        description = context.say(R.string.news_channel_about)
                    }
                )
                Notification.Builder(context, channelId)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
            }
            val id = n.optString("id")
            val open = PendingIntent.getActivity(
                context, id.hashCode(),
                Intent(context, MainActivity::class.java)
                    .setAction("com.xyverion.otakase.NOTICE")
                    // A new version goes straight to its own page.
                    .putExtra("page", if (n.optJSONObject("action")?.optString("kind") == "update") "update" else "notices")
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val text = n.optString("text")
            try {
                manager.notify(
                    "notice", id.hashCode(),
                    builder
                        .setSmallIcon(R.drawable.ic_launcher_monochrome)
                        .setContentTitle(n.optString("title"))
                        .setContentText(text)
                        .setStyle(Notification.BigTextStyle().bigText(text))
                        .setContentIntent(open)
                        .setAutoCancel(true)
                        .build()
                )
            } catch (_: SecurityException) {
                // Notifications are not allowed.
            }
        }
    }
}
