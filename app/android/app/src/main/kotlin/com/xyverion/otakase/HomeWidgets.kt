package com.xyverion.otakase

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.text.format.DateFormat
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

/// The row of what is being watched, on the phone's home screen.
class ContinueWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = HomeWidgets.redraw(this, context)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        HomeWidgets.redraw(this, context)
}

/// The next episode somebody waits for, and how long still.
class NextWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = HomeWidgets.redraw(this, context)
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == HomeWidgets.turn) HomeWidgets.redraw(this, context)
    }
}

/// What both widgets show. Home hands its rows over whenever they change;
/// they are kept, so the widgets stay right while the app is closed.
object HomeWidgets {
    private const val prefsName = "otakase_widgets"
    private const val hour = 60 * 60 * 1000L
    private const val day = 24 * hour
    /// An episode that came out stays this long before the one after it.
    private const val stays = 12 * hour
    /// Time to draw the countdown another way.
    const val turn = "com.xyverion.otakase.WIDGET_TURN"

    fun update(context: Context, data: Map<*, *>) {
        context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            .edit().putString("data", JSONObject(data).toString()).apply()
        Thread { tryDraw(context) }.start()
    }

    fun redraw(receiver: BroadcastReceiver, context: Context) {
        val work = receiver.goAsync()
        Thread {
            try {
                tryDraw(context.applicationContext)
            } finally {
                work?.finish()
            }
        }.start()
    }

    /// Android refuses a widget whose pictures take too much memory, and what a
    /// thread throws closes the whole app. The widget stays as it was then.
    private fun tryDraw(context: Context) {
        try {
            draw(context)
        } catch (e: Exception) {
            Log.w("Otakase", "Widgets not drawn", e)
        } catch (e: OutOfMemoryError) {
            Log.w("Otakase", "Widgets not drawn", e)
        }
    }

    @Synchronized
    private fun draw(context: Context) {
        val manager = AppWidgetManager.getInstance(context) ?: return
        val rows = manager.getAppWidgetIds(ComponentName(context, ContinueWidget::class.java))
        val waits = manager.getAppWidgetIds(ComponentName(context, NextWidget::class.java))
        if (rows.isEmpty() && waits.isEmpty()) return
        val saved = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE).getString("data", null)
        val data = try {
            JSONObject(saved ?: "{}")
        } catch (_: Exception) {
            JSONObject()
        }
        val pictures = Covers(context)
        fun show() {
            for (id in rows) manager.updateAppWidget(id, continueViews(context, data, manager.getAppWidgetOptions(id), pictures))
            if (waits.isNotEmpty()) manager.updateAppWidget(waits, nextViews(context, data, pictures))
        }
        show()
        if (pictures.fetch()) show()
        if (rows.isNotEmpty() && waits.isNotEmpty()) pictures.tidy()
    }

    /// A widget has one size upright and another on a phone on its side.
    private fun continueViews(context: Context, data: JSONObject, size: Bundle, pictures: Covers): RemoteViews {
        fun dp(key: String, otherwise: Int) = size.getInt(key).takeIf { it > 0 } ?: otherwise
        return RemoteViews(
            row(context, data, pictures, dp(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 480), dp(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)),
            row(context, data, pictures, dp(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 320), dp(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 170)),
        )
    }

    private fun row(context: Context, data: JSONObject, pictures: Covers, width: Int, height: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_continue)
        val shows = entries(data.optJSONArray("continue"))
        val spine = width >= 230
        views.setViewVisibility(R.id.widget_spine, if (spine) View.VISIBLE else View.GONE)
        views.setImageViewResource(
            R.id.widget_spine,
            if (language(context) == "lt") R.drawable.widget_spine_lt else R.drawable.widget_spine,
        )
        views.setContentDescription(R.id.widget_spine, context.say(R.string.widget_continue))
        views.setViewVisibility(R.id.widget_empty, if (shows.isEmpty()) View.VISIBLE else View.GONE)
        views.setTextViewText(R.id.widget_empty, context.say(R.string.widget_continue_empty))
        views.setViewVisibility(R.id.widget_tiles, if (shows.isEmpty()) View.GONE else View.VISIBLE)
        views.setOnClickPendingIntent(android.R.id.background, open(context, 0))
        views.removeAllViews(R.id.widget_tiles)
        val room = width - 24 - if (spine) 44 else 0
        val shown = shows.take(if (room < 180) 1 else if (room < 330) 2 else if (room < 450) 3 else 4)
        val lines = 6 + 40 * context.resources.configuration.fontScale
        // Two lines under a picture that would be a strip are left out.
        val words = height - 24 - lines >= 44
        for ((i, show) in shown.withIndex()) {
            val tile = RemoteViews(context.packageName, R.layout.widget_tile)
            val wide = room / shown.size - 8f
            val high = height - 24 - if (words) lines else 0f
            val image = show.optString(if (wide / high > 1.4) "wide" else "tall")
            tile.setImageViewBitmap(
                R.id.widget_picture,
                pictures.draw(image, wide, high, 9f, play = true, progress = show.optDouble("progress", 0.0).toFloat()),
            )
            tile.setTextViewText(R.id.widget_title, show.optString("title"))
            tile.setTextViewText(R.id.widget_detail, show.optString("detail"))
            for (line in listOf(R.id.widget_title, R.id.widget_detail)) {
                tile.setViewVisibility(line, if (words) View.VISIBLE else View.GONE)
            }
            tile.setContentDescription(R.id.widget_tile, context.say(R.string.widget_continue_play, show.optString("title"), show.optString("detail")))
            tile.setOnClickPendingIntent(R.id.widget_tile, open(context, i + 1, page = "continue:${show.optString("key")}"))
            views.addView(R.id.widget_tiles, tile)
        }
        return views
    }

    private fun nextViews(context: Context, data: JSONObject, pictures: Covers): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_next)
        val now = System.currentTimeMillis()
        val next = entries(data.optJSONArray("next")).firstOrNull { it.optLong("at") * 1000 + stays > now }
        views.setViewVisibility(R.id.widget_left, View.GONE)
        views.setViewVisibility(R.id.widget_when, View.GONE)
        views.setViewVisibility(R.id.widget_picture, if (next == null) View.GONE else View.VISIBLE)
        if (next == null) {
            views.setTextViewText(R.id.widget_title, context.say(R.string.widget_next_none))
            views.setTextViewText(R.id.widget_detail, context.say(R.string.widget_next_none_about))
            views.setOnClickPendingIntent(android.R.id.background, open(context, 0))
            return views
        }
        val at = next.optLong("at") * 1000
        val episode = next.optInt("episode")
        views.setTextViewText(R.id.widget_title, next.optString("title"))
        views.setImageViewBitmap(R.id.widget_picture, pictures.draw(next.optString("tall"), 38f, 54f, 6f))
        when {
            at <= now -> views.setTextViewText(R.id.widget_detail, context.say(R.string.episode_out, episode))
            at - now < day -> {
                views.setTextViewText(R.id.widget_detail, context.say(R.string.widget_next_in, episode))
                views.setChronometerCountDown(R.id.widget_left, true)
                views.setChronometer(R.id.widget_left, SystemClock.elapsedRealtime() + at - now, null, true)
                views.setViewVisibility(R.id.widget_left, View.VISIBLE)
            }
            else -> {
                views.setTextViewText(R.id.widget_detail, context.say(R.string.episode_number, episode))
                val pattern = if (at - now < 6 * day) "EEE" else context.say(R.string.widget_next_date)
                val written = SimpleDateFormat(pattern, language(context)?.let(Locale::forLanguageTag) ?: Locale.getDefault())
                views.setTextViewText(
                    R.id.widget_when,
                    "${written.format(Date(at))}\n${DateFormat.getTimeFormat(context).format(Date(at))}",
                )
                views.setViewVisibility(R.id.widget_when, View.VISIBLE)
            }
        }
        val id = next.optInt("id")
        views.setOnClickPendingIntent(
            android.R.id.background,
            open(context, 0, link = if (id > 0) "otakase://play/anilist/$id?ep=$episode" else null),
        )
        wake(context, if (at <= now) at + stays else if (at - now < day) at else at - day + 1000)
        return views
    }

    /// Android runs this when the phone is in use at that time or next is.
    private fun wake(context: Context, at: Long) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        alarms.setWindow(
            AlarmManager.RTC, at, 10 * 60 * 1000L,
            PendingIntent.getBroadcast(
                context, 0, Intent(context, NextWidget::class.java).setAction(turn),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            ),
        )
    }

    private fun open(context: Context, code: Int, page: String? = null, link: String? = null): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (page != null) intent.setAction("com.xyverion.otakase.NOTICE").putExtra("page", page)
        else if (link != null) intent.setAction(Intent.ACTION_VIEW).data = Uri.parse(link)
        else intent.setAction(Intent.ACTION_MAIN)
        return PendingIntent.getActivity(context, code, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun entries(list: JSONArray?): List<JSONObject> =
        if (list == null) emptyList() else (0 until list.length()).mapNotNull { list.optJSONObject(it) }
}

/// The widgets' pictures, kept on the phone and drawn the way they stand.
private class Covers(private val context: Context) {
    private val folder = File(context.filesDir, "widgets")
    private val wanted = linkedSetOf<String>()
    private val density = context.resources.displayMetrics.density

    private fun file(url: String) = File(
        folder,
        MessageDigest.getInstance("SHA-1").digest(url.toByteArray()).joinToString("") { "%02x".format(it) },
    )

    /// Downloads what was asked for and is not here yet. True when any came.
    fun fetch(): Boolean {
        var came = false
        for (url in wanted) {
            val file = file(url)
            if (file.exists()) continue
            try {
                folder.mkdirs()
                val connection = URL(url).openConnection() as HttpURLConnection
                connection.connectTimeout = 4000
                connection.readTimeout = 4000
                val part = File(folder, "${file.name}.part")
                try {
                    if (connection.responseCode != 200) continue
                    connection.inputStream.use { from -> part.outputStream().use { from.copyTo(it) } }
                } finally {
                    connection.disconnect()
                }
                came = part.renameTo(file) || came
            } catch (_: Exception) {
                // No connection now: the plain tile stays until the next time.
            }
        }
        return came
    }

    /// Drops the pictures of shows that left the widgets.
    fun tidy() {
        val kept = wanted.map { file(it).name }.toSet()
        folder.listFiles()?.filter { it.name !in kept }?.forEach { it.delete() }
    }

    /// [url] cut to [width] by [height], in dp, with round corners.
    fun draw(url: String, width: Float, height: Float, radius: Float, play: Boolean = false, progress: Float = 0f): Bitmap {
        val w = max(1f, width * density)
        val h = max(1f, height * density)
        val bitmap = Bitmap.createBitmap(w.roundToInt(), h.roundToInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val box = RectF(0f, 0f, w, h)
        val round = radius * density
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        paint.color = 0xFF191614.toInt()
        canvas.drawRoundRect(box, round, round, paint)
        read(url, w, h)?.let { picture ->
            val scale = max(w / picture.width, h / picture.height)
            paint.shader = BitmapShader(picture, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
                setLocalMatrix(
                    Matrix().apply {
                        setScale(scale, scale)
                        // Faces are in the upper part of a cover.
                        postTranslate((w - picture.width * scale) / 2, (h - picture.height * scale) * .25f)
                    }
                )
            }
            canvas.drawRoundRect(box, round, round, paint)
            paint.shader = null
        }
        if (play) playButton(canvas, paint, w / 2, h / 2)
        if (progress > 0) bar(canvas, paint, RectF(8 * density, h - 13 * density, w - 8 * density, h - 8 * density), progress)
        return bitmap
    }

    private fun playButton(canvas: Canvas, paint: Paint, x: Float, y: Float) {
        paint.color = 0xB30E0D0C.toInt()
        canvas.drawCircle(x, y, 18 * density, paint)
        paint.color = 0xFFFFF8EC.toInt()
        paint.style = Paint.Style.FILL_AND_STROKE
        paint.strokeWidth = 2 * density
        paint.strokeJoin = Paint.Join.ROUND
        canvas.drawPath(
            Path().apply {
                moveTo(x - 4 * density, y - 6 * density)
                lineTo(x + 7 * density, y)
                lineTo(x - 4 * density, y + 6 * density)
                close()
            },
            paint,
        )
        paint.style = Paint.Style.FILL
    }

    private fun bar(canvas: Canvas, paint: Paint, box: RectF, progress: Float) {
        val round = box.height() / 2
        paint.color = 0xCC0E0D0C.toInt()
        canvas.drawRoundRect(box, round, round, paint)
        val done = RectF(box.left, box.top, box.left + max(box.height(), box.width() * progress.coerceAtMost(1f)), box.bottom)
        paint.shader = LinearGradient(
            done.left, 0f, done.right, 0f,
            intArrayOf(0xFFD9971F.toInt(), 0xFFD9971F.toInt(), 0xFFFFF0B8.toInt()), floatArrayOf(0f, .6f, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawRoundRect(done, round, round, paint)
        paint.shader = null
    }

    private fun read(url: String, width: Float, height: Float): Bitmap? {
        if (!url.startsWith("https://")) return null
        wanted += url
        val path = file(url).takeIf { it.exists() }?.path ?: return null
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, size)
        val options = BitmapFactory.Options().apply {
            inSampleSize = 1
            while (size.outWidth / (inSampleSize * 2) >= width && size.outHeight / (inSampleSize * 2) >= height) inSampleSize *= 2
        }
        return BitmapFactory.decodeFile(path, options)
    }
}
