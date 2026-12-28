package com.xyverion.otakase

import android.app.Activity
import android.content.Intent
import android.net.ConnectivityManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.Inet4Address
import java.util.concurrent.Executors

/** What "Put on a TV" needs from Android; the core does the rest. */
class TvInstall(private val activity: FlutterActivity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "otakase/tv_install")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val chosen = File(activity.cacheDir, "samsung-tv/chosen.tpk")
    private var waiting: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "address" -> result.success(address())
                "app" -> result.success(activity.applicationInfo.sourceDir)
                "signIn" -> open(
                    Intent(activity, SamsungSignIn::class.java)
                        .putExtra(SamsungSignIn.PAGE, call.argument<String>("page"))
                        .putExtra(SamsungSignIn.NOTE, call.argument<String>("note")),
                    SIGN_IN, result,
                )
                "chooseFile" -> open(
                    Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"),
                    FILE, result,
                )
                else -> result.notImplemented()
            }
        }
    }

    /** This device's address at home, also while mobile data is on. */
    private fun address(): String? {
        val connectivity = activity.getSystemService(ConnectivityManager::class.java) ?: return null
        val network = localNetwork(connectivity) ?: return null
        return connectivity.getLinkProperties(network)?.linkAddresses
            ?.map { it.address }?.firstOrNull { it is Inet4Address && !it.isLinkLocalAddress }?.hostAddress
    }

    private fun open(intent: Intent, request: Int, result: MethodChannel.Result) {
        if (waiting != null) return result.error("busy", activity.say(R.string.tv_other_page), null)
        try {
            activity.startActivityForResult(intent, request)
            waiting = result
        } catch (_: Exception) {
            result.error("unavailable", activity.say(R.string.tv_no_app), null)
        }
    }

    fun onActivityResult(request: Int, code: Int, data: Intent?) {
        if (request != SIGN_IN && request != FILE) return
        val result = waiting ?: return
        waiting = null
        val file = data?.data
        when {
            request == SIGN_IN && code == SamsungSignIn.NO_BROWSER ->
                result.error("unavailable", activity.say(R.string.tv_webview), null)
            request == SIGN_IN -> result.success(code == Activity.RESULT_OK)
            file == null -> result.success(null)
            else -> worker.execute {
                val copied = try {
                    chosen.parentFile?.mkdirs()
                    activity.contentResolver.openInputStream(file)!!.use { from ->
                        chosen.outputStream().use { from.copyTo(it) }
                    }
                    true
                } catch (_: Exception) { false }
                main.post {
                    if (copied) result.success(chosen.absolutePath)
                    else result.error("unavailable", activity.say(R.string.tv_file_unreadable), null)
                }
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        waiting = null
        worker.shutdown()
    }

    private companion object {
        const val SIGN_IN = 3102
        const val FILE = 3103
    }
}
