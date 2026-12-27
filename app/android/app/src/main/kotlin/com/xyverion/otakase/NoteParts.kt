package com.xyverion.otakase

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/// What the app's notifications have in common.
internal object NoteParts {
    /// The app's red, for the words of the buttons.
    const val accent = 0xFFD2492F.toInt()

    /// A notification of the channel [id], which is made when it is not there
    /// yet, with its [name] and what it is [about] from strings.xml.
    /// [importance] is one of NotificationManager's.
    fun builder(
        context: Context,
        id: String,
        name: Int,
        about: Int,
        importance: Int,
        badge: Boolean = true,
    ): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            context.getSystemService(NotificationManager::class.java)?.createNotificationChannel(
                NotificationChannel(id, context.say(name), importance).apply {
                    description = context.say(about)
                    setShowBadge(badge)
                }
            )
            Notification.Builder(context, id)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).apply {
                if (importance >= NotificationManager.IMPORTANCE_HIGH) {
                    setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
                }
            }
        }
        return builder.setSmallIcon(R.drawable.ic_launcher_monochrome).setColor(accent)
    }

    /// Opens [page] of the app.
    fun open(context: Context, page: String): PendingIntent = PendingIntent.getActivity(
        context, page.hashCode(),
        Intent(context, MainActivity::class.java)
            .setAction("com.xyverion.otakase.NOTICE")
            .putExtra("page", page)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    /// The picture at [url], about [width] pixels wide, or null when it does
    /// not come. Not for the main thread.
    fun picture(url: String, width: Int): Bitmap? {
        if (!url.startsWith("https://")) return null
        return try {
            val connection = URL(url).openConnection() as HttpURLConnection
            connection.connectTimeout = 8000
            connection.readTimeout = 8000
            val bytes = try {
                if (connection.responseCode != 200 || connection.contentLength > largest) return null
                connection.inputStream.use { it.readBytes() }
            } finally {
                connection.disconnect()
            }
            val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, size)
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply {
                inSampleSize = 1
                while (size.outWidth / (inSampleSize * 2) >= width) inSampleSize *= 2
            })
        } catch (_: Exception) {
            null
        }
    }

    private const val largest = 12 * 1024 * 1024
}

/// The picture of a notification that changes while it shows. It is fetched in
/// the background, and [came] runs once it is there.
internal class NotePicture(private val width: Int, private val came: () -> Unit) {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var url = ""
    private var bitmap: Bitmap? = null

    fun of(next: String): Bitmap? {
        if (next == url) return bitmap
        url = next
        bitmap = null
        if (next.isEmpty()) return null
        worker.execute {
            val found = NoteParts.picture(next, width) ?: return@execute
            main.post {
                if (url != next) return@post
                bitmap = found
                came()
            }
        }
        return null
    }

    fun close() {
        url = ""
        worker.shutdown()
    }
}
