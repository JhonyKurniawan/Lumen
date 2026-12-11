package com.lumen.lumen_app

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewFeature
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.security.SecureRandom
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

/**
 * Local loopback HTTP bridge that executes requests inside a hidden Android `WebView`
 * sharing `CookieManager` & Chromium TLS fingerprint with `LoginWebViewActivity`.
 *
 * Invoked by `lumen-net` ONLY after the user personally solved a Cloudflare
 * challenge in `LoginWebViewActivity`. Never attempts to bypass an expired
 * challenge: if Cloudflare presents a challenge page again, returns HTTP 403
 * so Lumen prompts the user visibly.
 */
object AndroidWebViewFetcher {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val fetchLock = Any()
    private val seqCounter = AtomicInteger(0)

    @Volatile
    private var appContext: Context? = null
    @Volatile
    private var serverSocket: ServerSocket? = null
    @Volatile
    private var boundPort: Int = 0
    @Volatile
    private var authToken: String = ""

    private var webView: WebView? = null
    private var currentOrigin: String = ""
    private var pendingSeq: Int = 0
    private var pendingLatch: CountDownLatch? = null
    private var pendingResult: AtomicReference<String?>? = null
    private var navMode: NavMode = NavMode.NONE
    private var pendingReqJson: String = ""
    private var pendingTargetUrl: String = ""
    private var pendingTargetOrigin: String = ""
    private var pendingCanNavFallback: Boolean = false
    private var pendingNavFallbackUsed: Boolean = false

    private enum class NavMode {
        NONE,
        ORIGIN_THEN_FETCH,
        DIRECT_DOCUMENT,
    }

    @Synchronized
    fun ensureStarted(context: Context): Pair<Int, String> {
        appContext = context.applicationContext
        if (serverSocket != null && boundPort > 0 && authToken.isNotEmpty()) {
            return boundPort to authToken
        }
        val rnd = ByteArray(24)
        SecureRandom().nextBytes(rnd)
        authToken = rnd.joinToString("") { "%02x".format(it) }
        val ss = ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))
        serverSocket = ss
        boundPort = ss.localPort
        Thread({
            while (!ss.isClosed) {
                try {
                    val sock = ss.accept()
                    Thread({ handleSocket(sock) }, "lumen-wv-conn").start()
                } catch (_: Exception) {
                    if (ss.isClosed) break
                }
            }
        }, "lumen-wv-server").start()
        return boundPort to authToken
    }

    fun invalidateOrigin() {
        mainHandler.post {
            currentOrigin = ""
            CookieManager.getInstance().flush()
        }
    }

    fun applyDohProxy(proxyUrl: String?) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) return
        val clean = proxyUrl?.trim().orEmpty()
        mainHandler.post {
            try {
                if (clean.isEmpty()) {
                    ProxyController.getInstance().clearProxyOverride({}, {})
                } else {
                    val cfg = ProxyConfig.Builder()
                        .addProxyRule(clean)
                        .addBypassRule("localhost")
                        .addBypassRule("127.0.0.1")
                        .addBypassRule("<local>")
                        .build()
                    ProxyController.getInstance().setProxyOverride(cfg, {}, {})
                }
            } catch (_: Exception) {
                // Non-fatal if WebView process rejects proxy override.
            }
        }
    }

    private fun handleSocket(socket: Socket) {
        socket.use { s ->
            s.soTimeout = 24_000
            val input = BufferedInputStream(s.getInputStream())
            val headerBytes = readUntilHeadersEnd(input) ?: return
            val headerStr = String(headerBytes, Charsets.UTF_8)
            val lines = headerStr.split("\r\n")
            if (lines.isEmpty()) return

            var tokenHeader = ""
            var contentLength = 0
            for (i in 1 until lines.size) {
                val line = lines[i]
                val colon = line.indexOf(':')
                if (colon <= 0) continue
                val key = line.substring(0, colon).trim().lowercase()
                val value = line.substring(colon + 1).trim()
                if (key == "x-lumen-token") tokenHeader = value
                if (key == "content-length") contentLength = value.toIntOrNull() ?: 0
            }

            if (tokenHeader != authToken) {
                writeHttp(s, 401, "Unauthorized", "")
                return
            }
            if (contentLength <= 0 || contentLength > 4 * 1024 * 1024) {
                writeHttp(s, 400, "Bad Request", "")
                return
            }

            val bodyBuf = ByteArray(contentLength)
            var offset = 0
            while (offset < contentLength) {
                val n = input.read(bodyBuf, offset, contentLength - offset)
                if (n <= 0) break
                offset += n
            }
            val reqJson = String(bodyBuf, 0, offset, Charsets.UTF_8)
            val respJson = fetchSync(reqJson)
            if (respJson != null) {
                writeHttp(s, 200, "OK", respJson)
            } else {
                writeHttp(s, 502, "Bad Gateway", "")
            }
        }
    }

    private fun readUntilHeadersEnd(input: BufferedInputStream): ByteArray? {
        val baos = ByteArrayOutputStream()
        var matched = 0
        val marker = byteArrayOf('\r'.code.toByte(), '\n'.code.toByte(), '\r'.code.toByte(), '\n'.code.toByte())
        while (baos.size() < 32_768) {
            val b = input.read()
            if (b < 0) return null
            baos.write(b)
            matched = if (b.toByte() == marker[matched]) matched + 1 else if (b.toByte() == marker[0]) 1 else 0
            if (matched == 4) return baos.toByteArray()
        }
        return null
    }

    private fun writeHttp(socket: Socket, code: Int, reason: String, body: String) {
        val bodyBytes = body.toByteArray(Charsets.UTF_8)
        val head = "HTTP/1.1 $code $reason\r\n" +
            "Content-Type: application/json; charset=utf-8\r\n" +
            "Content-Length: ${bodyBytes.size}\r\n" +
            "Connection: close\r\n\r\n"
        val out = socket.getOutputStream()
        out.write(head.toByteArray(Charsets.UTF_8))
        if (bodyBytes.isNotEmpty()) out.write(bodyBytes)
        out.flush()
    }

    private fun isDocumentGetRequest(reqObj: JSONObject): Boolean {
        val method = reqObj.optString("method", "GET").trim().uppercase()
        if (method != "GET") return false
        val headers = reqObj.optJSONArray("headers") ?: return true
        for (i in 0 until headers.length()) {
            val pair = headers.optJSONArray(i) ?: continue
            if (pair.length() < 2) continue
            val k = pair.optString(0, "").trim().lowercase()
            val v = pair.optString(1, "").trim().lowercase()
            if (k == "x-requested-with") return false
            if (k == "accept" && v.contains("application/json") && !v.contains("text/html")) {
                return false
            }
        }
        return true
    }

    private fun fetchSync(reqJson: String): String? = synchronized(fetchLock) {
        val ctx = appContext ?: return null
        val reqObj = try {
            JSONObject(reqJson)
        } catch (_: Exception) {
            return null
        }
        val targetUrl = reqObj.optString("url", "")
        val origin = extractOrigin(targetUrl) ?: return null
        val canDirectDoc = isDocumentGetRequest(reqObj)
        val latch = CountDownLatch(1)
        val resultRef = AtomicReference<String?>(null)
        val seq = seqCounter.incrementAndGet()

        mainHandler.post {
            try {
                val wv = ensureWebView(ctx)
                pendingSeq = seq
                pendingLatch = latch
                pendingResult = resultRef
                pendingReqJson = reqJson
                pendingTargetUrl = targetUrl
                pendingTargetOrigin = origin
                pendingCanNavFallback = canDirectDoc
                pendingNavFallbackUsed = false

                if (currentOrigin != origin) {
                    if (canDirectDoc) {
                        // Direct document navigation establishes real Sec-Fetch-Mode: navigate
                        // headers and avoids CORS errors if the site redirects subdomains.
                        pendingNavFallbackUsed = true
                        navMode = NavMode.DIRECT_DOCUMENT
                        wv.loadUrl(targetUrl)
                    } else {
                        navMode = NavMode.ORIGIN_THEN_FETCH
                        wv.loadUrl("$origin/")
                    }
                } else {
                    navMode = NavMode.NONE
                    executeJsFetch(wv, seq, reqJson)
                }
            } catch (_: Exception) {
                finishPending(seq, null)
            }
        }

        val done = latch.await(22, TimeUnit.SECONDS)
        if (!done) {
            mainHandler.post {
                if (pendingSeq == seq) {
                    navMode = NavMode.NONE
                    pendingLatch = null
                    pendingResult = null
                }
            }
            return null
        }
        resultRef.get()
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun ensureWebView(ctx: Context): WebView {
        webView?.let { return it }
        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)
        val wv = WebView(ctx).apply {
            layout(0, 0, 1080, 1920)
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            @Suppress("DEPRECATION")
            settings.saveFormData = false
            cm.setAcceptThirdPartyCookies(this, true)
            webChromeClient = WebChromeClient()
            addJavascriptInterface(
                object {
                    @JavascriptInterface
                    fun onFetchResult(seq: Int, payload: String) {
                        mainHandler.post {
                            handleJsFetchResult(seq, payload)
                        }
                    }
                },
                "LumenBridge",
            )
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    val mode = navMode
                    if (mode == NavMode.NONE) return
                    val seq = pendingSeq
                    // Allow a brief tick so document.title & DOM settle before inspecting.
                    mainHandler.postDelayed({
                        if (pendingSeq != seq || navMode != mode || view == null) return@postDelayed
                        inspectLoadedPage(view, seq, mode)
                    }, 180)
                }

                override fun onReceivedError(
                    view: WebView?,
                    request: WebResourceRequest?,
                    error: WebResourceError?,
                ) {
                    super.onReceivedError(view, request, error)
                    if (navMode != NavMode.NONE && request?.isForMainFrame == true) {
                        navMode = NavMode.NONE
                        currentOrigin = ""
                        finishPending(pendingSeq, null)
                    }
                }
            }
        }
        webView = wv
        return wv
    }

    private fun handleJsFetchResult(seq: Int, payload: String) {
        if (pendingSeq != seq) return
        val wv = webView
        if (payload == "ERR") {
            if (wv != null && pendingCanNavFallback && !pendingNavFallbackUsed) {
                pendingNavFallbackUsed = true
                navMode = NavMode.DIRECT_DOCUMENT
                wv.loadUrl(pendingTargetUrl)
                return
            }
            finishPending(seq, null)
            return
        }
        // If JS fetch() hit a 403/503 (e.g. Cloudflare checking Sec-Fetch-Dest: document),
        // fall back once to real document navigation before surfacing a challenge error.
        if (wv != null && pendingCanNavFallback && !pendingNavFallbackUsed) {
            try {
                val obj = JSONObject(payload)
                val status = obj.optInt("status", 200)
                if (status == 403 || status == 503) {
                    pendingNavFallbackUsed = true
                    navMode = NavMode.DIRECT_DOCUMENT
                    wv.loadUrl(pendingTargetUrl)
                    return
                }
            } catch (_: Exception) {
                // Fall through and deliver payload as-is.
            }
        }
        finishPending(seq, payload)
    }

    private fun inspectLoadedPage(wv: WebView, seq: Int, mode: NavMode) {
        val includeHtml = mode == NavMode.DIRECT_DOCUMENT
        val js = "(function(){" +
            "var t=(document.title||'').trim();" +
            "var bt=(document.body&&document.body.innerText?document.body.innerText:'').trim();" +
            "var isChl=!!document.querySelector('#challenge-running,#challenge-stage,#cf-challenge-running,#challenge-form,.cf-browser-verification,iframe[src*=\"challenges.cloudflare.com\"],input[name=\"cf-turnstile-response\"]')" +
            "||/just a moment|checking your browser|attention required|verify you are human|one more step|ddos-guard/i.test(t)" +
            "||(bt.length<400&&/checking your browser|verify you are human|performing security verification|enable javascript and cookies/i.test(bt));" +
            "return JSON.stringify({isChallenge:isChl,url:location.href||'',html:" +
            (if (includeHtml) "(document.documentElement?document.documentElement.outerHTML:'')" else "''") +
            "});" +
            "})();"

        wv.evaluateJavascript(js) { raw ->
            if (pendingSeq != seq || navMode != mode) return@evaluateJavascript
            navMode = NavMode.NONE
            val obj = parseEvalJson(raw)
            if (obj == null) {
                currentOrigin = ""
                finishPending(seq, null)
                return@evaluateJavascript
            }
            val isChallenge = obj.optBoolean("isChallenge", false)
            val finalUrl = obj.optString("url", pendingTargetUrl).ifBlank { pendingTargetUrl }
            if (isChallenge) {
                currentOrigin = ""
                val cfResp = JSONObject().apply {
                    put("status", 403)
                    put(
                        "headers",
                        JSONArray().put(JSONArray().put("cf-mitigated").put("challenge")),
                    )
                    put("body", "cloudflare just a moment")
                    put("body_base64", JSONObject.NULL)
                    put("final_url", finalUrl)
                }.toString()
                finishPending(seq, cfResp)
                return@evaluateJavascript
            }

            currentOrigin = extractOrigin(finalUrl) ?: pendingTargetOrigin
            if (mode == NavMode.DIRECT_DOCUMENT) {
                val html = obj.optString("html", "")
                val docResp = JSONObject().apply {
                    put("status", 200)
                    put(
                        "headers",
                        JSONArray().put(
                            JSONArray().put("content-type").put("text/html; charset=utf-8"),
                        ),
                    )
                    put("body", html)
                    put("body_base64", JSONObject.NULL)
                    put("final_url", finalUrl)
                }.toString()
                finishPending(seq, docResp)
            } else {
                executeJsFetch(wv, seq, pendingReqJson)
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

    private fun executeJsFetch(wv: WebView, seq: Int, reqJson: String) {
        val js = "(async()=>{const req=$reqJson;" +
            "const skip=new Set(['user-agent','cookie','referer','host','origin','content-length','accept-encoding']);" +
            "const hdrs={};" +
            "for(const p of (req.headers||[])){if(p&&p.length>=2&&!skip.has(String(p[0]).toLowerCase()))hdrs[p[0]]=p[1];}" +
            "const opt={method:(req.method||'GET').toUpperCase(),headers:hdrs,credentials:'include',redirect:'follow'};" +
            "if(req.body!=null&&opt.method!=='GET'&&opt.method!=='HEAD'){opt.body=req.body;}" +
            "try{const r=await fetch(req.url,opt);const txt=await r.text();" +
            "const rh=[];r.headers.forEach((v,k)=>rh.push([k,v]));" +
            "window.LumenBridge.onFetchResult($seq,JSON.stringify({status:r.status,headers:rh,body:txt,body_base64:null,final_url:r.url||req.url}));}" +
            "catch(e){window.LumenBridge.onFetchResult($seq,'ERR');}})();"
        wv.evaluateJavascript(js, null)
    }

    private fun finishPending(seq: Int, payload: String?) {
        if (pendingSeq != seq) return
        navMode = NavMode.NONE
        pendingResult?.set(payload)
        pendingLatch?.countDown()
        pendingLatch = null
        pendingResult = null
    }

    private fun extractOrigin(rawUrl: String): String? = try {
        val u = URI(rawUrl)
        val scheme = u.scheme?.lowercase() ?: return null
        val host = u.host ?: return null
        if (u.port > 0) "$scheme://$host:${u.port}" else "$scheme://$host"
    } catch (_: Exception) {
        null
    }
}
