package com.lumen.lumen_app

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.webkit.WebViewDatabase
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/**
 * Displays the website's own login or anti-bot verification page inside a native WebView.
 * The user enters their own credentials/CAPTCHA directly on the real page.
 * Lumen NEVER reads, stores, or logs passwords — only session cookies returned by CookieManager.
 */
class LoginWebViewActivity : Activity() {
    private lateinit var webView: WebView
    private var loginUrl: String = ""
    private var successUrlContains: String? = null
    private var sessionCookieName: String? = null
    private var delivered = false
    private val pollHandler = Handler(Looper.getMainLooper())
    private val pollRunnable = object : Runnable {
        override fun run() {
            if (delivered || isFinishing || isDestroyed) return
            if (::webView.isInitialized) {
                val url = webView.url ?: loginUrl
                val title = webView.title ?: ""
                if (!isChallengePageTitle(title) && hasLoginMarker(url)) {
                    finishWithCurrentCookies(url)
                    return
                }
            }
            pollHandler.postDelayed(this, 700)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        loginUrl = intent.getStringExtra(EXTRA_URL) ?: run {
            finish()
            return
        }
        val title = intent.getStringExtra(EXTRA_TITLE) ?: "Login website"
        successUrlContains = intent.getStringExtra(EXTRA_SUCCESS_URL)?.takeIf { it.isNotBlank() }
        sessionCookieName = intent.getStringExtra(EXTRA_COOKIE_NAME)?.takeIf { it.isNotBlank() }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            setBackgroundColor(Color.parseColor("#EEF4FA"))
        }

        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(24, 36, 24, 20)
            setBackgroundColor(Color.parseColor("#FFFFFF"))
        }

        val titleView = TextView(this).apply {
            text = title
            textSize = 17f
            setTextColor(Color.parseColor("#1D2D44"))
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        val doneBtn = Button(this).apply {
            text = "Selesai"
            setOnClickListener { finishWithCurrentCookies() }
        }
        val closeBtn = Button(this).apply {
            text = "Batal"
            setOnClickListener {
                setResult(RESULT_CANCELED)
                finish()
            }
        }
        bar.addView(titleView)
        bar.addView(doneBtn)
        bar.addView(closeBtn)

        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)

        webView = WebView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f,
            )
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            @Suppress("DEPRECATION")
            settings.saveFormData = false
            cm.setAcceptThirdPartyCookies(this, true)
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean = false

                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    val pageTitle = view?.title ?: ""
                    if (url != null && !isChallengePageTitle(pageTitle) && hasLoginMarker(url)) {
                        finishWithCurrentCookies(url)
                    }
                }
            }
        }

        root.addView(bar)
        root.addView(webView)
        setContentView(root)
        webView.loadUrl(loginUrl)
        pollHandler.postDelayed(pollRunnable, 1200)
    }

    private fun hasLoginMarker(currentUrl: String): Boolean {
        val urlNeedle = successUrlContains
        val cookieNeedle = sessionCookieName
        val cookies = CookieManager.getInstance().getCookie(currentUrl)
            ?: CookieManager.getInstance().getCookie(loginUrl)
            ?: ""

        if (cookieNeedle != null) {
            val found = cookies.split(";").any { part ->
                val eq = part.indexOf('=')
                eq > 0 && part.substring(0, eq).trim() == cookieNeedle &&
                    part.substring(eq + 1).trim().isNotEmpty()
            }
            if (found) return true
        }
        if (urlNeedle != null && currentUrl.contains(urlNeedle, ignoreCase = true) && cookies.isNotBlank()) {
            return true
        }
        return false
    }

    private fun isChallengePageTitle(rawTitle: String): Boolean {
        val lower = rawTitle.trim().lowercase()
        if (lower.isEmpty()) return true
        return lower.contains("just a moment") ||
            lower.contains("attention required") ||
            lower.contains("checking your browser") ||
            lower.contains("one more step") ||
            lower.contains("verify you are human") ||
            lower.contains("ddos-guard")
    }

    private fun finishWithCurrentCookies(activeUrl: String? = null) {
        if (delivered) return
        delivered = true
        val cm = CookieManager.getInstance()
        cm.flush()
        AndroidWebViewFetcher.invalidateOrigin()
        val url = activeUrl ?: webView.url ?: loginUrl
        val cookies = cm.getCookie(url) ?: cm.getCookie(loginUrl) ?: ""
        val userAgent = webView.settings.userAgentString ?: ""
        WebViewDatabase.getInstance(this).clearFormData()
        val data = Intent().apply {
            putExtra(RESULT_COOKIES, cookies)
            putExtra(RESULT_DOMAIN_URL, url)
            putExtra(RESULT_USER_AGENT, userAgent)
        }
        setResult(if (cookies.isNotBlank()) RESULT_OK else RESULT_CANCELED, data)
        finish()
    }

    override fun onDestroy() {
        pollHandler.removeCallbacks(pollRunnable)
        WebViewDatabase.getInstance(this).clearFormData()
        if (::webView.isInitialized) {
            webView.destroy()
        }
        super.onDestroy()
    }

    companion object {
        const val EXTRA_URL = "login_url"
        const val EXTRA_TITLE = "title"
        const val EXTRA_SUCCESS_URL = "success_url_contains"
        const val EXTRA_COOKIE_NAME = "session_cookie_name"
        const val RESULT_COOKIES = "cookies"
        const val RESULT_DOMAIN_URL = "domain_url"
        const val RESULT_USER_AGENT = "user_agent"
    }
}
