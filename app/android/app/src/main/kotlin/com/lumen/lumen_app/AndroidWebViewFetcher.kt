package com.lumen.lumen_app

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewFeature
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
 * Local loopback HTTP bridge that executes same-origin `fetch()` requests inside
 * a hidden Android `WebView` sharing `CookieManager` & Chromium TLS fingerprint
 * with `LoginWebViewActivity`.
 *
 * Invoked by `lumen-net` ONLY after the user personally solved a Cloudflare
 * challenge in `LoginWebViewActivity`. Never attempts to bypass an expired
 * challenge: if Cloudflare presents a challenge title again, returns HTTP 403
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
    private var waitingOriginNav: Boolean = false
    private var pendingReqJson: String = ""
    private var pendingTargetUrl: String = ""
    private var pendingTargetOrigin: String = ""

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

    private fun fetchSync(reqJson: String): String? = synchronized(fetchLock) {
        val ctx = appContext ?: return null
        val targetUrl = try {
            JSONObject(reqJson).optString("url", "")
        } catch (_: Exception) {
            ""
        }
        val origin = extractOrigin(targetUrl) ?: return null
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

                if (currentOrigin != origin) {
                    waitingOriginNav = true
                    wv.loadUrl("$origin/")
                } else {
                    waitingOriginNav = false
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
                    waitingOriginNav = false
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
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            @Suppress("DEPRECATION")
            settings.saveFormData = false
            cm.setAcceptThirdPartyCookies(this, true)
            addJavascriptInterface(
                object {
                    @JavascriptInterface
                    fun onFetchResult(seq: Int, payload: String) {
                        mainHandler.post {
                            if (payload == "ERR") {
                                finishPending(seq, null)
                            } else {
                                finishPending(seq, payload)
                            }
                        }
                    }
                },
                "LumenBridge",
            )
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    if (!waitingOriginNav) return
                    waitingOriginNav = false
                    val seq = pendingSeq
                    val title = view?.title ?: ""
                    if (isChallengePageTitle(title)) {
                        currentOrigin = ""
                        val cfResp = JSONObject().apply {
                            put("status", 403)
                            put("headers", org.json.JSONArray().put(
                                org.json.JSONArray().put("cf-mitigated").put("challenge"),
                            ))
                            put("body", "cloudflare just a moment")
                            put("body_base64", JSONObject.NULL)
                            put("final_url", pendingTargetUrl)
                        }.toString()
                        finishPending(seq, cfResp)
                        return
                    }
                    currentOrigin = pendingTargetOrigin
                    if (view != null) {
                        executeJsFetch(view, seq, pendingReqJson)
                    } else {
                        finishPending(seq, null)
                    }
                }

                override fun onReceivedError(
                    view: WebView?,
                    request: WebResourceRequest?,
                    error: WebResourceError?,
                ) {
                    super.onReceivedError(view, request, error)
                    if (waitingOriginNav && request?.isForMainFrame == true) {
                        waitingOriginNav = false
                        currentOrigin = ""
                        finishPending(pendingSeq, null)
                    }
                }
            }
        }
        webView = wv
        return wv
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
        waitingOriginNav = false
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
}
