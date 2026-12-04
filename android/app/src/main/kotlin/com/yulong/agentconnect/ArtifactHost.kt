package com.yulong.agentconnect

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.net.Uri
import android.net.http.SslError
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.view.KeyEvent
import android.view.ViewGroup
import android.webkit.ClientCertRequest
import android.webkit.CookieManager
import android.webkit.HttpAuthHandler
import android.webkit.RenderProcessGoneDetail
import android.webkit.SafeBrowsingResponse
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.annotation.RequiresApi
import androidx.core.content.FileProvider
import androidx.webkit.JavaScriptReplyProxy
import androidx.webkit.WebMessageCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi
import java.io.File

/**
 * The native half of the artifact web view (agentconnect mobile-artifacts.md §4.3), channel
 * "agentconnect/artifact-host". The bridge object `acArtifactHost` is injected with
 * addWebMessageListener for the console origin only, which reaches main frames of that origin and
 * never the artifact's cross-origin frames; each message is checked again (main frame, origin) before
 * Dart sees it. Never addJavascriptInterface or webview_flutter's JavaScript channels: those reach
 * every frame. Messages and replies are not logged (signed URLs are bearer links).
 */
class ArtifactHost(private val activity: Activity) : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var binding: FlutterPlugin.FlutterPluginBinding? = null
    private var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())
    private val attached = mutableMapOf<Long, Attached>()

    private class Attached(val webView: WebView, val origin: String) {
        var gone = false
    }

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        binding = b
        channel = MethodChannel(b.binaryMessenger, "agentconnect/artifact-host").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        for (a in attached.values) release(a)
        attached.clear()
        channel?.setMethodCallHandler(null)
        channel = null
        binding = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "attach" -> {
                val id = (call.argument<Any>("id") as? Number)?.toLong()
                val origin = call.argument<String>("origin")?.let(::originOf)
                val path = call.argument<String>("path")
                if (id == null || origin == null || path == null || !path.startsWith("/")) {
                    result.success("failed")
                    return
                }
                result.success(attach(id, origin, path))
            }
            "detach" -> {
                (call.argument<Any>("id") as? Number)?.toLong()?.let { id -> attached.remove(id)?.let(::release) }
                result.success(null)
            }
            "clearData" -> {
                clearData()
                result.success(null)
            }
            "handOffDir" -> result.success(handOffDir().absolutePath)
            "openWith" -> {
                val path = call.argument<String>("path")
                val type = call.argument<String>("mediaType")
                result.success(if (path == null || type == null) false else openWith(File(path), type))
            }
            else -> result.notImplemented()
        }
    }

    private fun debuggable() = (activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0

    @SuppressLint("SetJavaScriptEnabled", "RequiresFeature")
    private fun attach(id: Long, origin: String, hostPath: String): String {
        // Without a main-frame, origin-scoped bridge the page gets none: the viewer falls back to the browser.
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) return "outdated"
        val b = binding ?: return "failed"
        val webView = WebViewFlutterAndroidExternalApi.getWebView(b, id) ?: return "failed"
        attached.remove(id)?.let(::release)
        val entry = Attached(webView, origin)

        WebView.setWebContentsDebuggingEnabled(debuggable())
        webView.settings.apply {
            // Popups: window.open and target=_blank become main-frame navigations, which the host page refuses.
            setSupportMultipleWindows(false)
            javaScriptCanOpenWindowsAutomatically = false
            allowFileAccess = false
            allowContentAccess = false
            setGeolocationEnabled(false)
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            // Pinch belongs to the page (canvases, decks), not to zooming the host page.
            setSupportZoom(false)
            builtInZoomControls = false
            displayZoomControls = false
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, false)
        // Downloads go through native Download, never the web view.
        webView.setDownloadListener { _, _, _, _, _ -> }

        WebViewCompat.addWebMessageListener(webView, CHANNEL, setOf(origin)) { _, message, sourceOrigin, isMainFrame, reply ->
            receive(id, entry, message, sourceOrigin, isMainFrame, reply)
        }
        // A dead renderer must not take the app down (the plugin's own client lets it): wrap that client.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            webView.webViewClient = GuardedClient(webView.webViewClient, origin, hostPath) { gone(id, entry) }
        }
        attached[id] = entry
        return "ok"
    }

    private fun receive(
        id: Long,
        entry: Attached,
        message: WebMessageCompat,
        sourceOrigin: Uri,
        isMainFrame: Boolean,
        reply: JavaScriptReplyProxy,
    ) {
        // Checked again here: only the host page's own top level may speak.
        if (!isMainFrame || entry.gone || attached[id] !== entry) return
        if (originOf(sourceOrigin.toString()) != entry.origin) return
        if (message.type != WebMessageCompat.TYPE_STRING) return
        val data = message.data ?: return
        if (data.length > MAX_MESSAGE) return
        val ch = channel ?: return
        ch.invokeMethod("message", mapOf("id" to id, "data" to data), object : MethodChannel.Result {
            override fun success(answer: Any?) {
                if (answer is String && !entry.gone && attached[id] === entry) reply.postMessage(answer)
            }

            override fun error(code: String, msg: String?, details: Any?) {}
            override fun notImplemented() {}
        })
    }

    private fun gone(id: Long, entry: Attached) {
        entry.gone = true
        channel?.invokeMethod("gone", mapOf("id" to id))
    }

    @SuppressLint("RequiresFeature")
    private fun release(entry: Attached) {
        val webView = entry.webView
        if (!entry.gone) {
            try {
                WebViewCompat.removeWebMessageListener(webView, CHANNEL)
            } catch (e: Exception) {
            }
            return
        }
        // A web view whose renderer died can only be destroyed; Dart has already taken it off screen.
        main.post {
            try {
                (webView.parent as? ViewGroup)?.removeView(webView)
                webView.destroy()
            } catch (e: Exception) {
            }
        }
    }

    /** Everything artifact pages kept: storage of every origin (service workers included), cookies, the HTTP cache. */
    private fun clearData() {
        WebStorage.getInstance().deleteAllData()
        CookieManager.getInstance().removeAllCookies(null)
        CookieManager.getInstance().flush()
        try {
            val scratch = WebView(activity)
            scratch.clearCache(true)
            scratch.destroy()
        } catch (e: Exception) {
        }
        handOffDir().listFiles()?.forEach { it.deleteRecursively() }
    }

    /** Files handed to another app live here only (res/xml/artifact_files.xml), deleted when the viewer closes. */
    private fun handOffDir(): File = File(activity.cacheDir, "artifact-open").apply { mkdirs() }

    private fun openWith(file: File, type: String): Boolean {
        val dir = handOffDir().canonicalFile
        val f = file.canonicalFile
        if (!f.isFile || !f.path.startsWith(dir.path + File.separator)) return false
        val uri = try {
            FileProvider.getUriForFile(activity, "${activity.packageName}.artifacts", f)
        } catch (e: IllegalArgumentException) {
            return false
        }
        val view = Intent(Intent.ACTION_VIEW).setDataAndType(uri, type).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        return try {
            activity.startActivity(Intent.createChooser(view, null))
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    companion object {
        const val CHANNEL = "acArtifactHost"
        const val MAX_MESSAGE = 1024 * 1024

        /** `https://host[:port]` of an https URL or origin, or null. */
        fun originOf(raw: String): String? {
            val u = Uri.parse(raw)
            if (u.scheme != "https") return null
            val host = u.host?.lowercase() ?: return null
            if (host.isEmpty()) return null
            return if (u.port == -1 || u.port == 443) "https://$host" else "https://$host:${u.port}"
        }
    }
}

/**
 * The plugin's WebViewClient, forwarded call for call, plus what it lacks: a renderer that dies is
 * reported and its web view retired instead of crashing the app, and a main-frame navigation off the
 * host page is refused here too (Dart's navigation delegate refuses it as well).
 */
@RequiresApi(Build.VERSION_CODES.O)
private class GuardedClient(
    private val inner: WebViewClient,
    private val origin: String,
    private val hostPath: String,
    private val onGone: () -> Unit,
) : WebViewClient() {
    private fun offHost(url: Uri) = ArtifactHost.originOf(url.toString()) != origin || url.path != hostPath

    override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
        onGone()
        return true
    }

    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
        if (request.isForMainFrame && offHost(request.url)) return true
        return inner.shouldOverrideUrlLoading(view, request)
    }

    @Deprecated("Deprecated in Java")
    override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean {
        @Suppress("DEPRECATION")
        return inner.shouldOverrideUrlLoading(view, url)
    }

    override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) = inner.onPageStarted(view, url, favicon)
    override fun onPageFinished(view: WebView, url: String) = inner.onPageFinished(view, url)
    override fun onLoadResource(view: WebView, url: String) = inner.onLoadResource(view, url)
    override fun onPageCommitVisible(view: WebView, url: String) = inner.onPageCommitVisible(view, url)

    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
        inner.shouldInterceptRequest(view, request)

    @Deprecated("Deprecated in Java")
    override fun shouldInterceptRequest(view: WebView, url: String): WebResourceResponse? {
        @Suppress("DEPRECATION")
        return inner.shouldInterceptRequest(view, url)
    }

    @Deprecated("Deprecated in Java")
    override fun onTooManyRedirects(view: WebView, cancelMsg: Message, continueMsg: Message) {
        @Suppress("DEPRECATION")
        inner.onTooManyRedirects(view, cancelMsg, continueMsg)
    }

    override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) =
        inner.onReceivedError(view, request, error)

    @Deprecated("Deprecated in Java")
    override fun onReceivedError(view: WebView, errorCode: Int, description: String?, failingUrl: String?) {
        @Suppress("DEPRECATION")
        inner.onReceivedError(view, errorCode, description, failingUrl)
    }

    override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, errorResponse: WebResourceResponse) =
        inner.onReceivedHttpError(view, request, errorResponse)

    override fun onFormResubmission(view: WebView, dontResend: Message, resend: Message) =
        inner.onFormResubmission(view, dontResend, resend)

    override fun doUpdateVisitedHistory(view: WebView, url: String, isReload: Boolean) =
        inner.doUpdateVisitedHistory(view, url, isReload)

    override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) =
        inner.onReceivedSslError(view, handler, error)

    override fun onReceivedClientCertRequest(view: WebView, request: ClientCertRequest) =
        inner.onReceivedClientCertRequest(view, request)

    override fun onReceivedHttpAuthRequest(view: WebView, handler: HttpAuthHandler, host: String, realm: String) =
        inner.onReceivedHttpAuthRequest(view, handler, host, realm)

    override fun shouldOverrideKeyEvent(view: WebView, event: KeyEvent): Boolean = inner.shouldOverrideKeyEvent(view, event)
    override fun onUnhandledKeyEvent(view: WebView, event: KeyEvent) = inner.onUnhandledKeyEvent(view, event)
    override fun onScaleChanged(view: WebView, oldScale: Float, newScale: Float) = inner.onScaleChanged(view, oldScale, newScale)

    override fun onReceivedLoginRequest(view: WebView, realm: String, account: String?, args: String) =
        inner.onReceivedLoginRequest(view, realm, account, args)

    @RequiresApi(Build.VERSION_CODES.O_MR1)
    override fun onSafeBrowsingHit(view: WebView, request: WebResourceRequest, threatType: Int, callback: SafeBrowsingResponse) =
        inner.onSafeBrowsingHit(view, request, threatType, callback)
}
