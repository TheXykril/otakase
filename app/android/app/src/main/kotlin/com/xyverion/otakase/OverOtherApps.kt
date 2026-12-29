package com.xyverion.otakase

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.view.WindowManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/// A small card in the corner of a TV, over whatever is on. Android TV shows
/// an app's notifications only in a list nobody opens. The card never takes
/// the remote away from what is on, so it has no buttons, and goes by itself.
internal object OverOtherApps {
    private const val seconds = 12L
    private const val slide = 300L
    private val main = Handler(Looper.getMainLooper())

    /// The screen is on and the viewer allowed it.
    fun ready(context: Context): Boolean = Settings.canDrawOverlays(context) &&
        context.getSystemService(PowerManager::class.java)?.isInteractive == true

    /// Shows the card and waits until it is gone. Not for the main thread.
    fun show(context: Context, title: String, text: String, picture: Bitmap?) {
        val gone = CountDownLatch(1)
        main.post {
            val windows = context.getSystemService(WindowManager::class.java)
            val card = card(context, title, text, picture)
            try {
                windows.addView(card, place(context))
            } catch (_: Exception) {
                gone.countDown()
                return@post
            }
            card.alpha = 0f
            card.animate().alpha(1f).setDuration(slide)
            main.postDelayed({
                card.animate().alpha(0f).setDuration(slide).withEndAction {
                    windows.removeViewImmediate(card)
                    gone.countDown()
                }
            }, seconds * 1000)
        }
        gone.await(seconds + 5, TimeUnit.SECONDS)
    }

    private fun place(context: Context) = WindowManager.LayoutParams(
        WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.WRAP_CONTENT,
        @Suppress("DEPRECATION")
        if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else WindowManager.LayoutParams.TYPE_PHONE,
        // Android 12 and later make a card that lets touches through see-through.
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
        PixelFormat.TRANSLUCENT,
    ).apply {
        gravity = Gravity.TOP or Gravity.END
        // Some TVs cut off the edge of the picture.
        x = dp(context, 48)
        y = dp(context, 27)
    }

    @SuppressLint("SetTextI18n")
    private fun card(context: Context, title: String, text: String, picture: Bitmap?): View {
        fun round(radius: Int, color: Int) = GradientDrawable().apply {
            cornerRadius = dp(context, radius).toFloat()
            setColor(color)
        }
        fun words(what: String, size: Float, color: Int, bold: Boolean, lines: Int) = TextView(context).apply {
            this.text = what
            textSize = size
            setTextColor(color)
            maxLines = lines
            ellipsize = TextUtils.TruncateAt.END
            if (bold) typeface = Typeface.DEFAULT_BOLD
        }
        val gap = dp(context, 12)
        return LinearLayout(context).apply {
            background = round(16, 0xFF191614.toInt()).apply { setStroke(dp(context, 1), 0xFF3C332D.toInt()) }
            gravity = Gravity.CENTER_VERTICAL
            setPadding(gap, gap, dp(context, 20), gap)
            if (picture != null) {
                addView(
                    ImageView(context).apply {
                        setImageBitmap(picture)
                        scaleType = ImageView.ScaleType.CENTER_CROP
                        background = round(8, 0xFF211B18.toInt())
                        outlineProvider = ViewOutlineProvider.BACKGROUND
                        clipToOutline = true
                    },
                    LinearLayout.LayoutParams(dp(context, 112), dp(context, 63)).apply { marginEnd = dp(context, 14) },
                )
            }
            addView(
                LinearLayout(context).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(words("Otakase", 12f, 0xFFF28B74.toInt(), true, 1))
                    addView(words(title, 16f, 0xFFFFF8EC.toInt(), true, 2))
                    addView(words(text, 14f, 0xFFB9B0A4.toInt(), false, 1))
                },
                LinearLayout.LayoutParams(dp(context, 230), LinearLayout.LayoutParams.WRAP_CONTENT),
            )
        }
    }

    private fun dp(context: Context, of: Int) = Math.round(of * context.resources.displayMetrics.density)
}
