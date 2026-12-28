package com.xyverion.otakase

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.os.Message
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView

/**
 * Samsung's own sign-in page. It hands the account to the core, which listens
 * on this device, so all this does is show the page and close after that.
 */
class SamsungSignIn : Activity() {
    private var web: WebView? = null
    private var notice: AlertDialog? = null
    private lateinit var host: TextView
    private lateinit var loading: ProgressBar

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val page = intent.getStringExtra(PAGE)
        // Android closed the app meanwhile, and the core's ear with it.
        if (page == null || savedInstanceState != null) return finish()
        try {
            setContentView(layout(intent.getStringExtra(NOTE).orEmpty()))
        } catch (_: Exception) {
            // No WebView on this device, or one that is being updated.
            setResult(NO_BROWSER)
            return finish()
        }
        forget { web?.loadUrl(page) }
    }

    private fun dp(size: Int) = (size * resources.displayMetrics.density).toInt()

    private fun text(size: Float, color: Int) = TextView(this).apply {
        textSize = size
        setTextColor(color)
    }

    private fun layout(note: String): View {
        val close = text(17f, ACCENT).apply {
            text = say(R.string.tv_sign_in_close)
            gravity = Gravity.CENTER
            minHeight = dp(56)
            setPadding(dp(20), 0, dp(20), 0)
            setOnClickListener { finish() }
        }
        // Whoever types a password should see whose page this is.
        host = text(15f, MUTED)
        loading = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply { max = 100 }
        val bar = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(host, LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f).apply { marginStart = dp(20) })
            addView(close)
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(BACKGROUND)
            fitsSystemWindows = true
            addView(bar)
            addView(text(18f, Color.WHITE).apply {
                text = note
                setPadding(dp(20), 0, dp(20), dp(12))
            })
            addView(loading, LinearLayout.LayoutParams(MATCH_PARENT, dp(4)))
            addView(browser().also { web = it }, LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f))
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun browser() = WebView(this).apply {
        settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            setSupportMultipleWindows(true)
            javaScriptCanOpenWindowsAutomatically = true
            // The page ends with a form for this device, over plain HTTP.
            mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
            // Samsung's pages break for a browser that calls itself a WebView.
            userAgentString = userAgentString.replace("; wv)", ")").replace(Regex(" Version/[0-9.]+"), "")
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
        webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                request.isForMainFrame && stops(request.url)

            // Unanswered, Android closes the whole app with the page.
            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                setResult(NO_BROWSER)
                finish()
                return true
            }

            override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                host.text = Uri.parse(url).host
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (handedOver(url)) {
                    setResult(RESULT_OK)
                    finish()
                }
            }
        }
        webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView, percent: Int) {
                loading.progress = percent
                loading.visibility = if (percent < 100) View.VISIBLE else View.INVISIBLE
            }

            override fun onCreateWindow(view: WebView, dialog: Boolean, gesture: Boolean, result: Message): Boolean {
                val transport = result.obj as? WebView.WebViewTransport ?: return false
                // A new window only says where it wants to go; it opens here.
                transport.webView = WebView(this@SamsungSignIn).apply {
                    webViewClient = object : WebViewClient() {
                        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                            if (!stops(request.url)) web?.loadUrl(request.url.toString())
                            view.post { view.destroy() }
                            return true
                        }
                    }
                }
                result.sendToTarget()
                return true
            }
        }
    }

    private fun handedOver(url: String) = Uri.parse(url).let {
        it.scheme == "http" && it.host == "localhost" && it.path == "/signin/callback"
    }

    /** Stays on web pages, and away from Google, which lets nobody sign in inside an app. */
    private fun stops(url: Uri): Boolean {
        if (url.host == "accounts.google.com") {
            if (notice?.isShowing != true) {
                notice = AlertDialog.Builder(this)
                    .setTitle(say(R.string.tv_google_title))
                    .setMessage(say(R.string.tv_google_text))
                    .setPositiveButton("OK", null)
                    .show()
            }
            return true
        }
        return url.scheme != "https" && url.scheme != "http"
    }

    /** Nobody stays signed in here: the TV needs the account only once a year. */
    private fun forget(then: () -> Unit = {}) {
        WebStorage.getInstance().deleteAllData()
        CookieManager.getInstance().removeAllCookies { then() }
    }

    @Deprecated("The replacement needs Android 13")
    override fun onBackPressed() {
        val web = web
        if (web?.canGoBack() == true) web.goBack()
        else @Suppress("DEPRECATION") super.onBackPressed()
    }

    override fun onDestroy() {
        notice?.dismiss()
        if (web != null) forget()
        web?.destroy()
        web = null
        super.onDestroy()
    }

    companion object {
        const val PAGE = "page"
        const val NOTE = "note"
        const val NO_BROWSER = RESULT_FIRST_USER
        private val BACKGROUND = Color.parseColor("#080707")
        private val ACCENT = Color.parseColor("#f28b74")
        private val MUTED = Color.parseColor("#b9b0a4")
    }
}
