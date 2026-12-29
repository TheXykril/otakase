package com.xyverion.otakase

import android.app.Activity
import android.app.ActivityManager
import android.app.AppOpsManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings

/// Whether the app may do something while it is closed.
internal enum class Allowed(val word: String) {
    YES("yes"),

    /// Once the viewer allows it to draw over other apps.
    ASK("ask"),

    /// Android gives this permission to no app on a device with little memory.
    NEVER("never"),
}

/// Drawing over other apps. Since Android 10 a device with little memory gives
/// it to no app.
internal fun drawsOver(sdk: Int, allowed: Boolean, littleMemory: Boolean): Allowed = when {
    allowed -> Allowed.YES
    sdk >= 29 && littleMemory -> Allowed.NEVER
    else -> Allowed.ASK
}

/// Android 10 stopped apps from opening while they are closed. An app that may
/// draw over others still can.
internal fun opensItself(sdk: Int, allowed: Boolean, littleMemory: Boolean): Allowed =
    if (sdk < 29) Allowed.YES else drawsOver(sdk, allowed, littleMemory)

internal object OverOthers {
    fun opens(context: Context) = opensItself(Build.VERSION.SDK_INT, Settings.canDrawOverlays(context), little(context))
    fun draws(context: Context) = drawsOver(Build.VERSION.SDK_INT, Settings.canDrawOverlays(context), little(context))

    private fun little(context: Context) =
        context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true

    /// What a press on the app's icon opens.
    fun door(context: Context): Intent = Intent(context, MainActivity::class.java)
        .setAction(Intent.ACTION_MAIN)
        .addCategory(Intent.CATEGORY_LAUNCHER)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    private val main = Handler(Looper.getMainLooper())
    private var watch: AppOpsManager.OnOpChangedListener? = null

    /// Opens Android's switch and comes back by itself once it is on. False
    /// when this device has no such page.
    fun ask(activity: Activity): Boolean {
        val page = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${activity.packageName}"))
        return try {
            activity.startActivity(page)
            comeBack(activity)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    /// The app's own page in Android's settings. Android 15 and later hide the
    /// way around their lock on the switch in its menu.
    fun details(activity: Activity): Boolean = try {
        activity.startActivity(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}"))
        )
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    private fun comeBack(activity: Activity) {
        stop(activity)
        val ops = activity.getSystemService(AppOpsManager::class.java) ?: return
        val listener = AppOpsManager.OnOpChangedListener { _, _ ->
            main.post {
                if (watch == null || !Settings.canDrawOverlays(activity)) return@post
                stop(activity)
                if (MainActivity.inFront || activity.isDestroyed) return@post
                // Android's page lies on the app in the same pile; this takes it off.
                activity.startActivity(
                    Intent(activity, MainActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                )
            }
        }
        watch = listener
        ops.startWatchingMode(AppOpsManager.OPSTR_SYSTEM_ALERT_WINDOW, activity.packageName, listener)
    }

    fun stop(context: Context) {
        watch?.let { context.getSystemService(AppOpsManager::class.java)?.stopWatchingMode(it) }
        watch = null
    }
}
