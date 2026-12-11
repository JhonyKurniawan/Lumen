package com.lumen.lumen_app

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.webkit.WebViewDatabase
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject
import java.net.URI

/**
 * Displays the website's own login or anti-bot verification page inside a native WebView.
 * The user enters their own credentials/CAPTCHA directly on the real page.
 * Lumen NEVER bypasses challenges and NEVER reads, stores, or logs passwords —
 * only session cookies returned by CookieManager.
 *
 * Passively observes when the real target page finishes loading so the screen closes
 * automatically on success. The manual "Selesai" button appears after 5 seconds as a fallback.
 */
class LoginWebViewActivity : Activity() {
    private lateinit var webView: WebView
    private lateinit var statusView: TextView
    private lateinit var doneBtn: Button
    private var loginUrl: String = ""
    private var successUrlContains: String? = null
    private var sessionCookieName: String? = null
    private var initialCookieValue: String = ""
    private var openedAtMs: Long = 0L
    private var pageFinishedCount: Int = 0
    private var seenChallenge: Boolean = false
    private var inspectInFlight: Boolean = false
    private var delivered: Boolean = false

    private val mainHandler = Handler(Looper.getMainLooper())
    private val showDoneBtnRunnable = Runnable {
        if (!delivered && !isFinishing && !isDestroyed && ::doneBtn.isInitialized) {
            doneBtn.visibility = View.VISIBLE
        }
    }
    private val pollRunnable = object : Runnable {
        override fun run() {
            if (delivered || isFinishing || isDestroyed) return
            if (::webView.isInitialized && pageFinishedCount > 0) {
                inspectPageAndMaybeFinish()
            }
            mainHandler.postDelayed(this, 800)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        loginUrl = intent.getStringExtra(EXTRA_URL) ?: run {
            finish()
            return
        }
        val title = intent.getStringExtra(EXTRA_TITLE) ?: "Verifikasi website"
        successUrlContains = intent.getStringExtra(EXTRA_SUCCESS_URL)?.takeIf { it.isNotBlank() }
        sessionCookieName = intent.getStringExtra(EXTRA_COOKIE_NAME)?.takeIf { it.isNotBlank() }
        openedAtMs = SystemClock.elapsedRealtime()

        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)
        initialCookieValue = extractCookieValue(cm.getCookie(loginUrl).orEmpty(), sessionCookieName)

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
            setPadding(24, 42, 24, 18)
            setBackgroundColor(Color.parseColor("#FFFFFF"))
        }

        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        val titleView = TextView(this).apply {
            text = title
            textSize = 16f
            setTextColor(Color.parseColor("#1D2D44"))
        }
        statusView = TextView(this).apply {
            text = "Selesaikan verifikasi; jendela akan tertutup otomatis setelah berhasil"
            textSize = 12f
            setTextColor(Color.parseColor("#5C6F87"))
        }
        titleCol.addView(titleView)
        titleCol.addView(statusView)

        doneBtn = Button(this).apply {
            text = "Selesai"
            // Hidden for the first 5 seconds while automatic verification detection runs.
            visibility = View.GONE
            setOnClickListener { finishWithCurrentCookies() }
        }
        val closeBtn = Button(this).apply {
            text = "Batal"
            setOnClickListener {
                setResult(RESULT_CANCELED)
                finish()
            }
        }
        bar.addView(titleCol)
        bar.addView(doneBtn)
        bar.addView(closeBtn)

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
            webChromeClient = WebChromeClient()
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean = false

                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    pageFinishedCount++
                    if (url != null && url != "about:blank") {
                        mainHandler.postDelayed({ inspectPageAndMaybeFinish() }, 350)
                    }
                }
            }
        }

        root.addView(bar)
        root.addView(webView)
        setContentView(root)
        webView.loadUrl(loginUrl)
        mainHandler.postDelayed(showDoneBtnRunnable, DONE_BUTTON_DELAY_MS)
        mainHandler.postDelayed(pollRunnable, 1200)
    }

    private fun inspectPageAndMaybeFinish() {
        if (delivered || inspectInFlight || isFinishing || isDestroyed || !::webView.isInitialized) {
            return
        }
        val elapsed = SystemClock.elapsedRealtime() - openedAtMs
        if (elapsed < 1000L) return

        inspectInFlight = true
        val js = "(function(){" +
            "var t=(document.title||'').trim();" +
            "var bt=(document.body&&document.body.innerText?document.body.innerText:'').trim();" +
            "var isChl=!!document.querySelector('#challenge-running,#challenge-stage,#cf-challenge-running,#challenge-form,.cf-browser-verification,iframe[src*=\"challenges.cloudflare.com\"],input[name=\"cf-turnstile-response\"]')" +
            "||/just a moment|checking your browser|attention required|verify you are human|one more step|ddos-guard/i.test(t)" +
            "||(bt.length<400&&/checking your browser|verify you are human|performing security verification|enable javascript and cookies/i.test(bt));" +
            "return JSON.stringify({ready:document.readyState==='complete',url:location.href||'',title:t,isChallenge:isChl,textLen:bt.length,linkCount:document.querySelectorAll('a[href]').length});" +
            "})();"

        webView.evaluateJavascript(js) { raw ->
            inspectInFlight = false
            if (delivered || isFinishing || isDestroyed) return@evaluateJavascript
            val obj = parseEvalJson(raw) ?: return@evaluateJavascript
            val ready = obj.optBoolean("ready", false)
            val currentUrl = obj.optString("url", webView.url ?: loginUrl)
            val pageTitle = obj.optString("title", webView.title ?: "")
            val isChallenge = obj.optBoolean("isChallenge", true)
            val textLen = obj.optInt("textLen", 0)
            val linkCount = obj.optInt("linkCount", 0)

            if (currentUrl.isBlank() || currentUrl == "about:blank") return@evaluateJavascript
            if (isChallenge || isChallengePageTitle(pageTitle)) {
                seenChallenge = true
                statusView.text = "Selesaikan verifikasi di bawah; akan tertutup otomatis"
                return@evaluateJavascript
            }
            if (!ready || isUrlLikeTitle(pageTitle, currentUrl)) return@evaluateJavascript

            val mergedCookies = collectMergedCookies(currentUrl)
            val cookieNeedle = sessionCookieName
            val urlNeedle = successUrlContains
            val isChallengeMode = cookieNeedle.equals("cf_clearance", ignoreCase = true)

            val cookieVal = extractCookieValue(mergedCookies, cookieNeedle)
            val hasFreshCookie = cookieVal.isNotEmpty() &&
                (cookieVal != initialCookieValue || seenChallenge || (textLen >= 80 && linkCount >= 3))
            val urlMatched = urlNeedle != null && currentUrl.contains(urlNeedle, ignoreCase = true)
            val realSiteRendered = isChallengeMode &&
                textLen >= 100 && linkCount >= 5 &&
                (seenChallenge || elapsed >= 2000L)

            if (hasFreshCookie || (urlMatched && mergedCookies.isNotBlank()) || realSiteRendered) {
                statusView.text = "Verifikasi berhasil, kembali ke Lumen..."
                finishWithCurrentCookies(currentUrl)
            }
        }
    }

    private fun parseEvalJson(raw: String?): JSONObject? {
        if (raw == null || raw == "null" || raw.isBlank()) return null
        return try {
            val unquoted = if (raw.startsWith("\"") && raw.endsWith("\"")) {
                JSONObject("{\"v\":$raw}").getString("v")
            } else {
                raw
            }
            JSONObject(unquoted)
        } catch (_: Exception) {
            null
        }
    }

    private fun collectMergedCookies(activeUrl: String): String {
        val cm = CookieManager.getInstance()
        val ordered = LinkedHashMap<String, String>()
        fun absorb(raw: String?) {
            if (raw.isNullOrBlank()) return
            for (part in raw.split(";")) {
                val eq = part.indexOf('=')
                if (eq <= 0) continue
                val k = part.substring(0, eq).trim()
                val v = part.substring(eq + 1).trim()
                if (k.isNotEmpty()) ordered[k] = v
            }
        }
        absorb(cm.getCookie(loginUrl))
        absorb(cm.getCookie(activeUrl))
        extractOrigin(activeUrl)?.let { absorb(cm.getCookie("$it/")) }
        return ordered.entries.joinToString("; ") { "${it.key}=${it.value}" }
    }

    private fun extractCookieValue(cookieHeader: String, targetName: String?): String {
        if (targetName.isNullOrBlank() || cookieHeader.isBlank()) return ""
        for (part in cookieHeader.split(";")) {
            val eq = part.indexOf('=')
            if (eq > 0 && part.substring(0, eq).trim().equals(targetName, ignoreCase = true)) {
                return part.substring(eq + 1).trim()
            }
        }
        return ""
    }

    private fun extractOrigin(rawUrl: String): String? = try {
        val u = URI(rawUrl)
        val scheme = u.scheme?.lowercase() ?: return null
        val host = u.host ?: return null
        if (u.port > 0) "$scheme://$host:${u.port}" else "$scheme://$host"
    } catch (_: Exception) {
        null
    }

    private fun isChallengePageTitle(rawTitle: String): Boolean {
        val lower = rawTitle.trim().lowercase()
        if (lower.isEmpty()) return false
        return lower.contains("just a moment") ||
            lower.contains("attention required") ||
            lower.contains("checking your browser") ||
            lower.contains("one more step") ||
            lower.contains("verify you are human") ||
            lower.contains("ddos-guard")
    }

    private fun isUrlLikeTitle(rawTitle: String, rawUrl: String): Boolean {
        val lt = rawTitle.trim().lowercase()
        if (lt.isEmpty()) return true
        if (lt.startsWith("http://") || lt.startsWith("https://")) return true
        val lu = rawUrl.trim().lowercase()
        val idx = lu.indexOf("://")
        if (idx >= 0) {
            val noScheme = lu.substring(idx + 3).trimEnd('/')
            if (lt == noScheme) return true
            val slash = noScheme.indexOf('/')
            val host = if (slash >= 0) noScheme.substring(0, slash) else noScheme
            if (lt == host) return true
        }
        return false
    }

    private fun finishWithCurrentCookies(activeUrl: String? = null) {
        if (delivered) return
        delivered = true
        mainHandler.removeCallbacks(pollRunnable)
        mainHandler.removeCallbacks(showDoneBtnRunnable)

        val cm = CookieManager.getInstance()
        cm.flush()
        AndroidWebViewFetcher.invalidateOrigin()

        val url = activeUrl ?: webView.url ?: loginUrl
        val cookies = collectMergedCookies(url)
        val userAgent = webView.settings.userAgentString ?: ""
        WebViewDatabase.getInstance(this).clearFormData()

        val data = Intent().apply {
            putExtra(RESULT_COOKIES, cookies)
            putExtra(RESULT_DOMAIN_URL, url)
            putExtra(RESULT_USER_AGENT, userAgent)
            putExtra(RESULT_VERIFIED, true)
        }
        setResult(RESULT_OK, data)
        finish()
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(pollRunnable)
        mainHandler.removeCallbacks(showDoneBtnRunnable)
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
        const val RESULT_VERIFIED = "verified"
        private const val DONE_BUTTON_DELAY_MS = 5000L
    }
}
