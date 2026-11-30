package com.xyverion.otakase

import android.annotation.TargetApi
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

/**
 * Why the app closed last times, for Diagnostics. Android keeps the reason
 * (crash, native crash, frozen, out of memory) from Android 11 on; a Java
 * crash's stack is written to the cache by [install].
 */
object CrashReports {
    private const val maxTrace = 32 * 1024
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
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                val activity = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val cleared = try { File(dir(context), "cleared.txt").readText().trim().toLong() } catch (_: Exception) { 0L }
                for (info in activity.getHistoricalProcessExitReasons(context.packageName, 0, 10)) {
                    if (info.timestamp <= cleared) continue
                    val reason = reasonName(info.reason) ?: continue
                    exits += mapOf(
                        "reason" to reason,
                        "at" to info.timestamp,
                        "description" to info.description,
                        "trace" to trace(info),
                    )
                    if (exits.size >= 5) break
                }
            } catch (_: Exception) {
            }
        }
        val java = File(dir(context), "java.txt")
        return mapOf(
            "exits" to exits,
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
    private fun reasonName(reason: Int): String? = when (reason) {
        ApplicationExitInfo.REASON_CRASH -> "crash"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "native crash"
        ApplicationExitInfo.REASON_ANR -> "froze"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "out of memory"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "used too much"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "failed to start"
        else -> null
    }

    /** A frozen app's thread dump. A native crash's record is binary and the core writes its own. */
    @TargetApi(30)
    private fun trace(info: ApplicationExitInfo): String? {
        if (info.reason != ApplicationExitInfo.REASON_ANR) return null
        return try {
            info.traceInputStream?.use { stream ->
                val bytes = ByteArray(maxTrace)
                var read = 0
                while (read < bytes.size) {
                    val n = stream.read(bytes, read, bytes.size - read)
                    if (n < 0) break
                    read += n
                }
                String(bytes, 0, read)
            }
        } catch (_: Exception) {
            null
        }
    }
}
