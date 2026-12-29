package com.xyverion.otakase

import android.app.Notification
import android.app.NotificationManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.net.Uri
import android.os.Build
import org.json.JSONObject

/// Notifications from Otakase and new versions. This job asks the account
/// server for the list: at once when a push says that there is news ([Push]),
/// and by itself now and then. The open app hands over the list it got too.
/// All go through [show], which remembers what it handled, so each one pops up
/// once at most. While the app is on the screen it shows them itself and none
/// pops up. No sign-in.
class Notices : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        Thread {
            val done = try {
                check(this)
            } catch (_: Exception) {
                false
            }
            // The one that runs now and then waits for its next turn.
            jobFinished(params, !done && params?.jobId == nowId)
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = true

    companion object {
        private const val jobId = 47615
        private const val nowId = 47617
        private const val prefsName = "otakase_notices"
        private const val channelId = "news"
        private const val hour = 60 * 60 * 1000L

        /// Every run is a request to the account server. A phone that a push
        /// wakes only checks in case one got lost.
        private fun every(context: Context) = (if (Push.works(context)) 24 else 12) * hour

        // The same ages as in app/lib/data/notices.dart: old news never pops
        // up, and right after an install or update only the last day counts.
        private const val popupAge = 72 * hour
        private const val freshAge = 24 * hour
        private const val atOnce = 3

        /// The open app's settings and the list it got. Says why pushes don't
        /// work, if something went wrong.
        fun update(context: Context, on: Boolean, updates: Boolean, dev: Boolean, list: String): String? {
            context.getSharedPreferences(prefsName, Context.MODE_PRIVATE).edit()
                .putBoolean("on", on).putBoolean("updates", updates).putBoolean("dev", dev).apply()
            show(context, JSONObject(list))
            val problem = Push.keep(context, on, updates, dev)
            val jobs = context.getSystemService(JobScheduler::class.java) ?: return problem
            if (!on) {
                jobs.cancel(jobId)
                return problem
            }
            val every = every(context)
            if (jobs.getPendingJob(jobId)?.intervalMillis == every) return problem
            jobs.schedule(
                JobInfo.Builder(jobId, ComponentName(context, Notices::class.java))
                    .setPeriodic(every)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPersisted(true)
                    .build()
            )
            return problem
        }

        /// A push came: asks as soon as there is a connection.
        fun now(context: Context) {
            val job = JobInfo.Builder(nowId, ComponentName(context, Notices::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            if (Build.VERSION.SDK_INT >= 31) job.setExpedited(true)
            context.getSystemService(JobScheduler::class.java)?.schedule(job.build())
        }

        private fun version(context: Context): String = try {
            context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: ""
        } catch (_: Exception) { "" }

        /// False when the server could not be asked.
        private fun check(context: Context): Boolean {
            val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            if (!prefs.getBoolean("on", false)) return true
            // The open app hears of them by itself and shows them.
            if (MainActivity.inFront) return true
            var query = "os=android&v=" + Uri.encode(version(context))
            if (prefs.getBoolean("updates", false)) query += "&updates=1"
            if (prefs.getBoolean("dev", false)) query += "&dev=1"
            val (status, text) = AccountServer.ask("/v1/notices?$query") ?: return false
            if (status != 200) return false
            show(context, JSONObject(text))
            return true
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
            if (!prefs.getBoolean("on", false) || MainActivity.inFront) return
            for (n in fresh.takeLast(atOnce)) notify(context, n)
        }

        private fun notify(context: Context, n: JSONObject) {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            val id = n.optString("id")
            // High, so it drops down over what is on the screen.
            val builder = NoteParts.builder(
                context, channelId, R.string.news_channel, R.string.news_channel_about,
                NotificationManager.IMPORTANCE_HIGH,
            )
            // A new version goes straight to its own page.
            val page = if (n.optJSONObject("action")?.optString("kind") == "update") "update" else "notices"
            val text = n.optString("text")
            try {
                manager.notify(
                    "notice", id.hashCode(),
                    builder
                        .setContentTitle(n.optString("title"))
                        .setContentText(text)
                        .setStyle(Notification.BigTextStyle().bigText(text))
                        .setContentIntent(NoteParts.open(context, page))
                        .setAutoCancel(true)
                        .build()
                )
            } catch (_: SecurityException) {
                // Notifications are not allowed.
            }
        }
    }
}
