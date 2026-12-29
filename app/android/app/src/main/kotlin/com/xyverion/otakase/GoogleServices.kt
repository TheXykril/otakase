package com.xyverion.otakase

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import java.io.IOException
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

/// The messaging service of the Google services on the phone, talked to the
/// way Google's own library does.
internal object GoogleServices {
    private const val google = "com.google.android.gms"

    /// What can be asked: the service's own numbers.
    const val register = 1
    private const val delivered = 2
    private const val handled = 3

    /// The first version that wants to hear [handled].
    private const val wantsHandled = 233700000

    fun here(context: Context): Boolean = try {
        context.packageManager.getApplicationInfo(google, 0).enabled
    } catch (_: Exception) { false }

    /// Asks and waits up to [seconds] for the answer. Never on the main
    /// thread, where the answer arrives.
    fun ask(context: Context, what: Int, data: Bundle, seconds: Long = 15): Bundle {
        val heard = talk(context, what, data, seconds, false)
        if (heard.getBoolean("unsupported")) throw IOException("Google's service does not know this")
        return heard.getBundle("data") ?: throw IOException("Google's service answered nothing")
    }

    /// Tells the service that a push arrived, or it may count it as lost.
    @Suppress("DEPRECATION")
    fun received(context: Context, message: Bundle) {
        val about = Bundle()
        message.getString("google.message_id")?.let { about.putString("google.message_id", it) }
        if (message.containsKey("google.product_id")) {
            about.putInt("google.product_id", message.getInt("google.product_id"))
        }
        talk(context, delivered, Bundle(about).apply { putBoolean("supports_message_handled", true) }, 4, true)
        if (context.packageManager.getPackageInfo(google, 0).versionCode >= wantsHandled) {
            talk(context, handled, about, 4, true)
        }
    }

    private fun talk(context: Context, what: Int, data: Bundle, seconds: Long, oneWay: Boolean): Bundle {
        val until = System.nanoTime() + TimeUnit.SECONDS.toNanos(seconds)
        fun <T> LinkedBlockingQueue<T>.next(): T = poll(until - System.nanoTime(), TimeUnit.NANOSECONDS)
            ?: throw IOException("Google's service does not answer")

        val service = LinkedBlockingQueue<IBinder>()
        val answers = LinkedBlockingQueue<Bundle>()
        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName, binder: IBinder) {
                service.offer(binder)
            }

            override fun onServiceDisconnected(name: ComponentName) {}
        }
        try {
            val found = context.bindService(
                Intent("com.google.android.c2dm.intent.REGISTER").setPackage(google),
                connection,
                Context.BIND_AUTO_CREATE,
            )
            if (!found) throw IOException("Google's service is not there")
            val ears = Messenger(Handler(Looper.getMainLooper()) { message ->
                answers.offer(message.data)
                true
            })
            Messenger(service.next()).send(Message.obtain().apply {
                this.what = what
                arg1 = 1
                replyTo = ears
                this.data = Bundle().apply {
                    putBoolean("oneWay", oneWay)
                    putString("pkg", context.packageName)
                    putBundle("data", data)
                }
            })
            return answers.next()
        } finally {
            context.unbindService(connection)
        }
    }
}
