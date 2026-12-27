package com.xyverion.otakase

import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Rect
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Rational
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// The video in a small window over other apps. The player says while it
/// plays that it may go there, and leaving the app does the rest.
class SmallWindow(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "otakase/small_window")
    private var offer: Offer? = null
    private var receiver: BroadcastReceiver? = null

    private class Offer(
        /// Whether leaving the app opens the window by itself.
        val leaving: Boolean,
        val playing: Boolean,
        /// The last button plays the next episode instead of skipping ahead.
        val next: Boolean,
        val shape: Rational,
        val picture: Rect?,
    )

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "supported" -> result.success(supported())
                "offer" -> {
                    offer = if (call.arguments == null) null else Offer(
                        leaving = call.argument<Boolean>("leaving") == true,
                        playing = call.argument<Boolean>("playing") == true,
                        next = call.argument<Boolean>("next") == true,
                        shape = shape(call.argument<Int>("width") ?: 16, call.argument<Int>("height") ?: 9),
                        picture = call.argument<List<Int>>("picture")?.let { Rect(it[0], it[1], it[2], it[3]) },
                    )
                    tell()
                    result.success(null)
                }
                "enter" -> result.success(enter())
                else -> result.notImplemented()
            }
        }
    }

    private fun supported() = Build.VERSION.SDK_INT >= 26 &&
        activity.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE) &&
        !activity.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)

    /// Android takes shapes between 1:2.39 and 2.39:1.
    private fun shape(width: Int, height: Int): Rational {
        if (width <= 0 || height <= 0) return Rational(16, 9)
        val ratio = width.toDouble() / height
        return if (ratio > 2.39) Rational(239, 100) else if (ratio < 1 / 2.39) Rational(100, 239) else Rational(width, height)
    }

    /// Android 12 and later open the window themselves from this.
    private fun tell() {
        if (Build.VERSION.SDK_INT < 26 || !supported()) return
        try {
            activity.setPictureInPictureParams(params())
        } catch (_: IllegalStateException) {
            // The phone's maker left the small window out.
        }
    }

    private fun params(): PictureInPictureParams {
        val now = offer
        val builder = PictureInPictureParams.Builder().setAspectRatio(now?.shape ?: Rational(16, 9))
        if (now != null) {
            builder.setSourceRectHint(now.picture)
            builder.setActions(
                listOf(
                    button("back", R.drawable.player_back, activity.say(R.string.player_back)),
                    if (now.playing) button("pause", R.drawable.player_pause, activity.say(R.string.player_pause))
                    else button("play", R.drawable.player_play, activity.say(R.string.player_play)),
                    if (now.next) button("next", R.drawable.player_next, activity.say(R.string.player_next))
                    else button("forward", R.drawable.player_forward, activity.say(R.string.player_forward)),
                )
            )
        }
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setAutoEnterEnabled(now != null && now.leaving)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun button(name: String, icon: Int, label: String) = RemoteAction(
        Icon.createWithResource(activity, icon), label, label,
        PendingIntent.getBroadcast(
            activity, name.hashCode(),
            Intent(pressed).setPackage(activity.packageName).putExtra("button", name),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        ),
    )

    fun enter(): Boolean {
        if (Build.VERSION.SDK_INT < 26 || !supported() || offer == null) return false
        return try {
            activity.enterPictureInPictureMode(params())
        } catch (_: IllegalStateException) {
            false
        }
    }

    /// The user goes to another app. Android 12 and later need no help.
    fun leaving() {
        if (Build.VERSION.SDK_INT < 31 && offer?.leaving == true) enter()
    }

    fun changed(small: Boolean) {
        if (small && receiver == null) {
            receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    channel.invokeMethod("button", intent?.getStringExtra("button"))
                }
            }
            ContextCompat.registerReceiver(
                activity, receiver, IntentFilter(pressed), ContextCompat.RECEIVER_NOT_EXPORTED,
            )
        } else if (!small) {
            stopListening()
        }
        channel.invokeMethod("changed", small)
    }

    private fun stopListening() {
        receiver?.let { activity.unregisterReceiver(it) }
        receiver = null
    }

    fun close() {
        stopListening()
        channel.setMethodCallHandler(null)
    }

    private companion object {
        const val pressed = "com.xyverion.otakase.SMALL_WINDOW"
    }
}
