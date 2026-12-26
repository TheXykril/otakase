package com.xyverion.otakase

import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.os.Environment
import android.os.Handler
import android.os.Looper
import com.xyverion.otakase.mobilecore.Mobilecore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/// The Go core and what the app asks about the device with it. [more] answers
/// what needs a screen.
class CoreChannel(
    private val context: Context,
    messenger: BinaryMessenger,
    private val more: (MethodCall, MethodChannel.Result) -> Unit = { _, result -> result.notImplemented() },
) {
    private val core = Mobilecore.newCore()
    // One thread per request the core may hold at once (its own limit is
    // 16). With fewer, a few slow lookups (every source searched at once,
    // availability checks while browsing) queue the request that starts
    // playback behind them.
    private val workers = Executors.newFixedThreadPool(16)
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "otakase/core")
    private var closed = false

    init {
        // Torrent sources keep the episode being played here; Go's default
        // temp directory is not writable for apps.
        core.setCacheDir(context.cacheDir.absolutePath)
        channel.setMethodCallHandler(::answer)
    }

    private fun answer(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "device" -> result.success(isTV(context))
            // Downloads for watching offline. The app's own folder needs
            // no storage permission and is removed with the app.
            "downloadsDir" -> result.success(
                (context.getExternalFilesDir(Environment.DIRECTORY_MOVIES) ?: File(context.filesDir, "downloads")).absolutePath
            )
            "metered" -> result.success(
                (context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager)
                    ?.isActiveNetworkMetered ?: false
            )
            "start" -> {
                val input = call.arguments as? String
                if (input == null) result.error("invalid_request", "JSON required", null)
                else {
                    val id = core.start(input)
                    if (id == 0L) result.error("busy", "Core closed or busy", null)
                    else result.success(id)
                }
            }
            "result" -> {
                val id = (call.arguments as? Number)?.toLong()
                if (id == null) result.error("invalid_handle", "Handle required", null)
                else workers.execute {
                    try {
                        val response = core.result(id)
                        main.post { if (!closed) result.success(response) }
                    } catch (_: Exception) {
                        main.post { if (!closed) result.error("core_error", "Core request failed", null) }
                    }
                }
            }
            "cancel" -> {
                (call.arguments as? Number)?.toLong()?.let { core.cancel(it) }
                result.success(null)
            }
            else -> more(call, result)
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        // Closing tells a cast device to stop, and one that does not answer
        // would hold up the screen's thread for many seconds.
        Thread { core.close() }.start()
        workers.shutdown()
    }

    companion object {
        fun isTV(context: Context) = context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            !context.packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
    }
}
