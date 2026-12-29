package com.xyverion.otakase

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.telephony.TelephonyManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// Tells the app that this phone rings or is in a call, while it controls a
/// screen. The phone's sound mode says so without any permission, but not when
/// it rings silently. That takes the Phone permission.
class PhoneCalls(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "otakase/calls")
    private val context = activity.applicationContext
    private val sound = context.getSystemService(AudioManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var asking: MethodChannel.Result? = null

    private var watching = false
    private var soundSays = false
    private var phoneSays = false
    private var told = false
    private var modeListener: Any? = null
    private var receiver: BroadcastReceiver? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "watch" -> {
                    watch(call.argument<Boolean>("on") == true, call.argument<Boolean>("silent") == true)
                    result.success(null)
                }
                "access" -> result.success(access())
                "ask" -> ask(result)
                "settings" -> result.success(openSettings())
                else -> result.notImplemented()
            }
        }
    }

    private fun granted() =
        context.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED

    /// "none" on a tablet that has no phone in it.
    private fun access() = when {
        !context.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY) -> "none"
        granted() -> "allowed"
        else -> "refused"
    }

    private fun ask(result: MethodChannel.Result) {
        if (granted()) return result.success("allowed")
        asking?.success("refused")
        asking = result
        activity.requestPermissions(arrayOf(Manifest.permission.READ_PHONE_STATE), REQUEST)
    }

    fun answered(request: Int) {
        if (request != REQUEST) return
        asking?.success(
            when {
                granted() -> "allowed"
                activity.shouldShowRequestPermissionRationale(Manifest.permission.READ_PHONE_STATE) -> "refused"
                // Android does not show its question again.
                else -> "blocked"
            }
        )
        asking = null
    }

    private fun openSettings() = try {
        activity.startActivity(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
        )
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    private fun watch(on: Boolean, silent: Boolean) {
        if (on && !watching) {
            watching = true
            // A call that is already going on is no news.
            soundSays = inCall()
            told = soundSays
            if (Build.VERSION.SDK_INT >= 31) {
                val listener = AudioManager.OnModeChangedListener { look() }
                sound?.addOnModeChangedListener(context.mainExecutor, listener)
                modeListener = listener
            } else {
                main.postDelayed(again, EVERY)
            }
        } else if (!on && watching) {
            watching = false
            main.removeCallbacks(again)
            if (Build.VERSION.SDK_INT >= 31) {
                (modeListener as? AudioManager.OnModeChangedListener)?.let { sound?.removeOnModeChangedListener(it) }
            }
            modeListener = null
        }
        hearPhone(on && silent && granted())
    }

    private val again = object : Runnable {
        override fun run() {
            look()
            main.postDelayed(this, EVERY)
        }
    }

    private fun inCall() = when (sound?.mode) {
        AudioManager.MODE_RINGTONE, AudioManager.MODE_IN_CALL, AudioManager.MODE_IN_COMMUNICATION -> true
        else -> false
    }

    private fun look() {
        soundSays = inCall()
        tell()
    }

    private fun hearPhone(on: Boolean) {
        if (on == (receiver != null)) return
        receiver?.let { context.unregisterReceiver(it) }
        receiver = null
        phoneSays = false
        if (!on) return
        val hears = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val state = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return
                phoneSays = state != TelephonyManager.EXTRA_STATE_IDLE
                tell()
            }
        }
        val filter = IntentFilter(TelephonyManager.ACTION_PHONE_STATE_CHANGED)
        // It comes from the phone app, which counts as another app. Only
        // Android itself can send it.
        if (Build.VERSION.SDK_INT >= 33) context.registerReceiver(hears, filter, Context.RECEIVER_EXPORTED)
        else context.registerReceiver(hears, filter)
        receiver = hears
    }

    private fun tell() {
        val now = soundSays || phoneSays
        if (!watching || now == told) return
        told = now
        channel.invokeMethod("call", now)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        watch(on = false, silent = false)
        asking?.success("refused")
        asking = null
    }

    private companion object {
        const val REQUEST = 47616
        const val EVERY = 1000L
    }
}
