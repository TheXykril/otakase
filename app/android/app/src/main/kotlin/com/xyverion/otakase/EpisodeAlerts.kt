package com.xyverion.otakase

import android.app.Notification
import android.app.NotificationManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/// New episode alerts. The app hands over the shows being watched that have
/// an episode coming; a few times a day Android runs this job, which asks
/// AniList's public API which of those episodes came out. No sign-in, no
/// push service: the list never leaves the phone except as AniList ids.
class EpisodeAlerts : JobService() {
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
        private const val jobId = 47614
        private const val prefsName = "otakase_episode_alerts"
        private const val channelId = "episodes"
        /// AniList's largest page.
        private const val pageSize = 50
        private const val query =
            "query(\$ids:[Int]){Page(perPage:$pageSize){media(id_in:\$ids){id status episodes nextAiringEpisode{episode} " +
                "streamingEpisodes{title thumbnail} bannerImage coverImage{extraLarge}}}}"
        private val numbered = Regex("^(?:Episode|Ep\\.?) (\\d+)\\b", RegexOption.IGNORE_CASE)

        /// Saves the shows to follow and starts or stops the checks. With [tv]
        /// there is another screen to play on; with [stills] a picture of an
        /// episode nobody watched yet may be shown.
        @Synchronized
        fun update(context: Context, on: Boolean, tv: Boolean, stills: Boolean, shows: List<Map<String, Any?>>) {
            val list = JSONArray()
            for (s in shows) {
                val id = (s["id"] as? Number)?.toInt() ?: continue
                list.put(
                    JSONObject()
                        .put("id", id)
                        .put("title", s["title"] as? String ?: "")
                        .put("episode", (s["episode"] as? Number)?.toInt() ?: 0)
                        .put("adult", s["adult"] == true)
                )
            }
            val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            // Keep what was already counted as out, so an episode isn't
            // announced twice when the app hands over an older number.
            val known = known(prefs.getString("shows", null))
            for (i in 0 until list.length()) {
                val s = list.getJSONObject(i)
                val before = known[s.getInt("id")] ?: continue
                if (before > s.getInt("episode")) s.put("episode", before)
            }
            prefs.edit()
                .putString("shows", list.toString())
                .putBoolean("on", on)
                .putBoolean("tv", tv)
                .putBoolean("stills", stills)
                .apply()
            val jobs = context.getSystemService(JobScheduler::class.java) ?: return
            if (!on || list.length() == 0) {
                jobs.cancel(jobId)
                return
            }
            if (jobs.getPendingJob(jobId) != null) return
            jobs.schedule(
                JobInfo.Builder(jobId, ComponentName(context, EpisodeAlerts::class.java))
                    .setPeriodic(3 * 60 * 60 * 1000L)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPersisted(true)
                    .build()
            )
        }

        /// The app showed these episodes of these shows to the viewer, so they
        /// are not announced again once it is closed.
        @Synchronized
        fun shown(context: Context, episodes: Map<Int, Int>) {
            val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            val shows = JSONArray(prefs.getString("shows", "[]"))
            var changed = false
            for (i in 0 until shows.length()) {
                val s = shows.getJSONObject(i)
                val episode = episodes[s.getInt("id")] ?: continue
                if (episode < s.getInt("episode")) continue
                s.put("episode", episode + 1)
                changed = true
            }
            if (changed) prefs.edit().putString("shows", shows.toString()).apply()
        }

        private fun known(text: String?): Map<Int, Int> {
            if (text == null) return emptyMap()
            return try {
                val list = JSONArray(text)
                (0 until list.length()).associate {
                    val s = list.getJSONObject(it)
                    s.getInt("id") to s.getInt("episode")
                }
            } catch (_: Exception) {
                emptyMap()
            }
        }

        private fun check(context: Context) {
            val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            if (!prefs.getBoolean("on", false)) return
            val onTV = CoreChannel.isTV(context)
            if (onTV && !OverOtherApps.ready(context)) return
            val ids = known(prefs.getString("shows", null)).keys
            val media = mutableMapOf<Int, JSONObject>()
            for (some in ids.chunked(pageSize)) media += ask(some) ?: return
            // The open app shows them itself. What it missed waits for the
            // next run.
            if (MainActivity.inFront || onTV && !OverOtherApps.ready(context)) return
            if (onTV) {
                card(context, unannounced(prefs, media.mapValues { latest(it.value) }), media, prefs.getBoolean("stills", true))
                return
            }
            for ((show, episode) in unannounced(prefs, media.mapValues { latest(it.value) })) {
                // What is for adults shows no picture where anyone can see it.
                val picture = if (show.optBoolean("adult")) null
                else pictures(media.getValue(show.getInt("id")), episode, prefs.getBoolean("stills", true))
                    .firstNotNullOfOrNull { NoteParts.picture(it, 960) }
                notify(context, show.getInt("id"), show.optString("title"), episode, picture, prefs.getBoolean("tv", false))
            }
        }

        /// One card for all of them, so a TV is never full of cards.
        private fun card(context: Context, new: List<Pair<JSONObject, Int>>, media: Map<Int, JSONObject>, stills: Boolean) {
            val (show, episode) = new.firstOrNull() ?: return
            val adult = new.any { it.first.optBoolean("adult") }
            val title = show.optString("title")
            val words = when {
                adult || title.isEmpty() -> context.say(R.string.episode_new)
                new.size == 1 -> title
                else -> context.say(R.string.episode_and_more, title, new.size - 1)
            }
            val picture = if (adult) null
            else pictures(media.getValue(show.getInt("id")), episode, stills).firstNotNullOfOrNull { NoteParts.picture(it, 480) }
            OverOtherApps.show(
                context, words,
                if (new.size == 1 && !adult) context.say(R.string.episode_out, episode) else context.say(R.string.episode_open),
                picture,
            )
        }

        /// What AniList has about each show, or null when it did not answer.
        private fun ask(ids: List<Int>): Map<Int, JSONObject>? {
            val variables = JSONObject().put("ids", JSONArray(ids))
            val request = JSONObject().put("query", query).put("variables", variables).toString()
            val connection = URL("https://graphql.anilist.co").openConnection() as HttpURLConnection
            connection.connectTimeout = 15000
            connection.readTimeout = 15000
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("Accept", "application/json")
            val body = try {
                connection.outputStream.use { it.write(request.toByteArray()) }
                if (connection.responseCode != 200) return null
                connection.inputStream.bufferedReader().use { it.readText() }
            } finally {
                connection.disconnect()
            }
            val media = JSONObject(body).getJSONObject("data").getJSONObject("Page").getJSONArray("media")
            return (0 until media.length()).map { media.getJSONObject(it) }.associateBy { it.getInt("id") }
        }

        /// The newest episode out of a show.
        private fun latest(media: JSONObject): Int {
            val next = media.optJSONObject("nextAiringEpisode")
            return when {
                next != null -> next.getInt("episode") - 1
                media.optString("status") == "FINISHED" -> media.optInt("episodes", 0)
                else -> 0
            }
        }

        /// The still of [episode] where there is one, then the show's own
        /// wide picture, then its cover.
        private fun pictures(media: JSONObject, episode: Int, stills: Boolean): List<String> {
            val found = mutableListOf<String>()
            val episodes = media.optJSONArray("streamingEpisodes")
            if (stills && episodes != null) {
                for (i in 0 until episodes.length()) {
                    val one = episodes.getJSONObject(i)
                    if (numbered.find(one.optString("title"))?.groupValues?.get(1)?.toIntOrNull() == episode) {
                        found += one.optString("thumbnail")
                        break
                    }
                }
            }
            found += media.optString("bannerImage")
            found += media.optJSONObject("coverImage")?.optString("extraLarge") ?: ""
            return found.filter { it.startsWith("https://") }
        }

        /// The followed shows with an episode out that was not announced,
        /// counted as announced from then on. Reads the list again, since the
        /// app may have handed over a new one while AniList was asked.
        @Synchronized
        private fun unannounced(prefs: SharedPreferences, aired: Map<Int, Int>): List<Pair<JSONObject, Int>> {
            if (!prefs.getBoolean("on", false)) return emptyList()
            val shows = JSONArray(prefs.getString("shows", "[]"))
            val new = mutableListOf<Pair<JSONObject, Int>>()
            for (i in 0 until shows.length()) {
                val s = shows.getJSONObject(i)
                val episode = s.getInt("episode")
                val latest = aired[s.getInt("id")] ?: continue
                if (episode <= 0 || latest < episode) continue
                s.put("episode", latest + 1)
                new += s to latest
            }
            if (new.isNotEmpty()) prefs.edit().putString("shows", shows.toString()).apply()
            return new
        }

        private fun notify(context: Context, id: Int, title: String, episode: Int, picture: Bitmap?, tv: Boolean) {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            fun page(what: String) = NoteParts.open(context, "episode:$what:$id:$episode")
            fun button(icon: Int, label: Int, what: String) = Notification.Action.Builder(
                Icon.createWithResource(context, icon), context.say(label), page(what),
            ).build()
            val builder = NoteParts.builder(
                context, channelId, R.string.episodes_channel, R.string.episodes_channel_about,
                NotificationManager.IMPORTANCE_DEFAULT,
            )
                .setContentTitle(
                    if (title.isEmpty()) context.say(R.string.episode_out, episode)
                    else context.say(R.string.episode_out_of, title, episode)
                )
                .setContentIntent(page("show"))
                .setAutoCancel(true)
            if (picture != null) {
                builder.setLargeIcon(picture)
                    .setStyle(Notification.BigPictureStyle().bigPicture(picture).bigLargeIcon(null as Bitmap?))
            }
            if (tv) builder.addAction(button(R.drawable.player_play, R.string.episode_play_tv, "tv"))
            builder.addAction(
                button(R.drawable.player_play, if (tv) R.string.episode_play_here else R.string.player_play, "here")
            )
            builder.addAction(button(R.drawable.player_save, R.string.episode_save, "save"))
            try {
                manager.notify("episode", id, builder.build())
            } catch (_: SecurityException) {
                // Notifications are not allowed.
            }
        }

        /// A button of the notification about show [id] was pressed, which
        /// does not take the notification away by itself.
        fun clear(context: Context, id: Int) {
            context.getSystemService(NotificationManager::class.java)?.cancel("episode", id)
        }
    }
}
