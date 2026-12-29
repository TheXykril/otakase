package com.xyverion.otakase

import android.app.WallpaperManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.hardware.display.DisplayManager
import android.util.DisplayMetrics
import android.view.Display
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer

/// The wallpaper of the shows being watched. The app paints the pictures for a
/// week and says from when on each one counts. This puts them up at their time,
/// also while the app is closed, without asking anything on the internet.
class CoverWallpaper : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        Thread {
            turn(applicationContext)
            jobFinished(params, false)
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = true

    companion object {
        private const val jobId = 47640
        private const val prefsName = "otakase_wallpaper"
        private const val planKey = "plan"
        private val screens = mapOf(
            "lock" to WallpaperManager.FLAG_LOCK,
            "home" to WallpaperManager.FLAG_SYSTEM,
        )

        private fun prefs(context: Context): SharedPreferences =
            context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

        private fun folder(context: Context) = File(context.filesDir, "wallpaper")

        private fun allowed(manager: WallpaperManager) =
            manager.isWallpaperSupported && manager.isSetWallpaperAllowed

        /// The size of the screen held upright, the pictures that are here, and
        /// which screens the phone's owner gave another wallpaper since.
        @Synchronized
        fun state(context: Context): Map<String, Any> {
            val metrics = DisplayMetrics()
            val display = context.getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY)
            @Suppress("DEPRECATION")
            display.getRealMetrics(metrics)
            val manager = WallpaperManager.getInstance(context)
            val prefs = prefs(context)
            return mapOf(
                "allowed" to allowed(manager),
                "width" to minOf(metrics.widthPixels, metrics.heightPixels),
                "height" to maxOf(metrics.widthPixels, metrics.heightPixels),
                "files" to (folder(context).list()?.map { it.removeSuffix(".jpg") } ?: emptyList()),
                "lockTaken" to taken(manager, prefs, "lock"),
                "homeTaken" to taken(manager, prefs, "home"),
            )
        }

        private fun taken(manager: WallpaperManager, prefs: SharedPreferences, screen: String): Boolean {
            val ours = prefs.getInt("$screen.id", -1)
            return ours > 0 && manager.getWallpaperId(screens.getValue(screen)) != ours
        }

        /// Keeps a painted picture, four bytes for each of its points.
        fun picture(context: Context, name: String, width: Int, height: Int, pixels: ByteArray) {
            val folder = folder(context).apply { mkdirs() }
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(pixels))
            // Whole or not at all, should the phone run out of space.
            val part = File(folder, "$name.part")
            part.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 94, it) }
            bitmap.recycle()
            if (!part.renameTo(File(folder, "$name.jpg"))) throw java.io.IOException("not kept")
        }

        /// Takes the plan over. With [now] it goes up right away, over whatever
        /// is there. Otherwise once the app is left, as the phone takes its
        /// colours from the wallpaper and stutters when they change.
        @Synchronized
        fun plan(context: Context, turns: List<Map<String, Any?>>, now: Boolean): Boolean {
            val list = JSONArray()
            for (t in turns) list.put(JSONObject(t.filterValues { it != null }))
            val edit = prefs(context).edit().putString(planKey, list.toString())
            for (screen in screens.keys) {
                val used = turns.any { it[screen] != null }
                if (now || !used) edit.remove("$screen.id").remove("$screen.file")
            }
            edit.commit()
            val keep = turns.flatMap { t -> screens.keys.mapNotNull { t[it] as? String } }.toSet()
            folder(context).listFiles()?.forEach { if (it.name.removeSuffix(".jpg") !in keep) it.delete() }
            if (now) return turn(context)
            schedule(context, list)
            return true
        }

        /// Puts up what counts by now. False when Android did not take it.
        @Synchronized
        fun turn(context: Context): Boolean {
            val prefs = prefs(context)
            val plan = JSONArray(prefs.getString(planKey, null) ?: return false)
            val time = System.currentTimeMillis()
            val current = (0 until plan.length()).map { plan.getJSONObject(it) }.lastOrNull { it.getLong("at") <= time }
            val manager = WallpaperManager.getInstance(context)
            var done = current != null && allowed(manager)
            if (done) {
                for ((screen, flag) in screens) {
                    val name = current!!.optString(screen)
                    if (name.isEmpty() || name == prefs.getString("$screen.file", null)) continue
                    if (taken(manager, prefs, screen)) continue
                    val worked = try {
                        File(folder(context), "$name.jpg").inputStream().use { manager.setStream(it, null, false, flag) } != 0
                    } catch (_: Exception) {
                        false
                    }
                    if (worked) {
                        prefs.edit()
                            .putString("$screen.file", name)
                            .putInt("$screen.id", manager.getWallpaperId(flag))
                            .commit()
                    } else {
                        done = false
                    }
                }
            }
            schedule(context, plan)
            return done
        }

        private fun schedule(context: Context, plan: JSONArray) {
            val jobs = context.getSystemService(JobScheduler::class.java) ?: return
            val time = System.currentTimeMillis()
            val next = (0 until plan.length()).map { plan.getJSONObject(it).getLong("at") }.firstOrNull { it > time }
            if (next == null) {
                jobs.cancel(jobId)
                return
            }
            jobs.schedule(
                JobInfo.Builder(jobId, ComponentName(context, CoverWallpaper::class.java))
                    .setMinimumLatency(next - time)
                    .setOverrideDeadline(next - time + 15 * 60 * 1000L)
                    .setPersisted(true)
                    .build()
            )
        }

        /// Leaves the wallpaper as it is from now on.
        @Synchronized
        fun stop(context: Context) {
            context.getSystemService(JobScheduler::class.java)?.cancel(jobId)
            prefs(context).edit().clear().commit()
            folder(context).deleteRecursively()
        }
    }
}
