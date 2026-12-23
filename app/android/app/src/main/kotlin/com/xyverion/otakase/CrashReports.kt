package com.xyverion.otakase

import android.annotation.TargetApi
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.io.PrintWriter
import java.io.StringWriter

/**
 * Why the app closed last times, for Diagnostics. Android keeps the reason
 * (crash, native crash, frozen, out of memory) from Android 11 on; a Java
 * crash's stack is written to the cache by [install].
 */
object CrashReports {
    private const val maxTrace = 32 * 1024

    /** Native crash records hold memory dumps too, so they run to megabytes. */
    private const val maxNativeRecord = 8 * 1024 * 1024
    private var installed = false

    private fun dir(context: Context) = File(context.cacheDir, "otakase-crash")

    /** Writes the stack of an uncaught Java or Kotlin exception before the app closes. */
    fun install(context: Context) {
        if (installed) return
        installed = true
        val app = context.applicationContext
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                val text = StringWriter().also { error.printStackTrace(PrintWriter(it)) }.toString()
                dir(app).mkdirs()
                File(dir(app), "java.txt").writeText("Thread ${thread.name}\n$text".take(maxTrace))
            } catch (_: Throwable) {
            }
            previous?.uncaughtException(thread, error)
        }
    }

    /** The last few times the app closed on an error. Runs off the main thread. */
    fun read(context: Context): Map<String, Any?> {
        val exits = mutableListOf<Map<String, Any?>>()
        val closes = mutableListOf<Map<String, Any?>>()
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                val activity = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val cleared = try { File(dir(context), "cleared.txt").readText().trim().toLong() } catch (_: Exception) { 0L }
                for (info in activity.getHistoricalProcessExitReasons(context.packageName, 0, 0)) {
                    if (info.timestamp <= cleared) continue
                    closes += mapOf(
                        "at" to info.timestamp,
                        "text" to listOfNotNull(
                            closeNames.getOrNull(info.reason) ?: "reason ${info.reason}",
                            state(info),
                            "status ${info.status}",
                            info.description,
                        ).joinToString(", "),
                    )
                    if (exits.size >= 5) continue
                    val reason = reasonName(info) ?: continue
                    exits += mapOf(
                        "reason" to reason,
                        "at" to info.timestamp,
                        "description" to listOfNotNull(info.description, state(info)).joinToString("\n"),
                        "trace" to trace(info),
                    )
                }
            } catch (_: Exception) {
            }
        }
        val java = File(dir(context), "java.txt")
        return mapOf(
            "exits" to exits,
            "closes" to closes,
            "device" to "${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE} (${Build.SUPPORTED_ABIS.firstOrNull()})",
            "java" to (if (java.exists()) java.readText() else null),
            "javaAt" to (if (java.exists()) java.lastModified() else null),
        )
    }

    /** Forgets the reports. Android's own record stays, so exits up to now are skipped from here on. */
    fun clear(context: Context) {
        File(dir(context), "java.txt").delete()
        dir(context).mkdirs()
        File(dir(context), "cleared.txt").writeText(System.currentTimeMillis().toString())
    }

    @TargetApi(30)
    private fun reasonName(info: ApplicationExitInfo): String? = when (info.reason) {
        ApplicationExitInfo.REASON_CRASH -> "crash"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "native crash"
        ApplicationExitInfo.REASON_ANR -> "froze"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "out of memory"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "used too much"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "failed to start"
        // Everyday in the background; on screen the viewer saw the app vanish.
        ApplicationExitInfo.REASON_SIGNALED,
        ApplicationExitInfo.REASON_DEPENDENCY_DIED,
        ApplicationExitInfo.REASON_OTHER,
        ->
            if (info.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND) "stopped by Android" else null
        else -> null
    }

    /** Every reason Android gives, by its number, for the list of all closes in a report. */
    private val closeNames = listOf(
        "unknown", "closed itself", "killed by a signal", "low memory", "crash", "native crash", "froze",
        "failed to start", "permission changed", "used too much", "closed by the user", "user stopped",
        "something it needs died", "other", "frozen in the background", "app was changed", "app was updated",
    )

    /**
     * Whether the app was on screen, and its memory when Android last looked.
     * Android closes apps in the background as a matter of course; only one
     * closed on screen points at the app.
     */
    @TargetApi(30)
    private fun state(info: ApplicationExitInfo): String {
        val where = when {
            info.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND -> "on screen"
            info.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND_SERVICE -> "working in the background"
            info.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE -> "partly on screen"
            else -> "in the background"
        }
        val memory = if (info.rss > 0) ", using ${info.rss / 1024} MB" else ""
        return "Closed while $where (${info.importance})$memory"
    }

    /** A frozen app's thread dump, or what a native crash's record says (Android 12 on). */
    @TargetApi(30)
    private fun trace(info: ApplicationExitInfo): String? {
        val native = info.reason == ApplicationExitInfo.REASON_CRASH_NATIVE
        if (!native && info.reason != ApplicationExitInfo.REASON_ANR) return null
        return try {
            info.traceInputStream?.use { stream ->
                if (native) {
                    NativeCrash.describe(readUpTo(stream, maxNativeRecord))?.take(maxTrace)
                } else {
                    String(readUpTo(stream, maxTrace))
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun readUpTo(stream: InputStream, limit: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val part = ByteArray(16 * 1024)
        while (out.size() < limit) {
            val n = stream.read(part, 0, minOf(part.size, limit - out.size()))
            if (n < 0) break
            out.write(part, 0, n)
        }
        return out.toByteArray()
    }
}
