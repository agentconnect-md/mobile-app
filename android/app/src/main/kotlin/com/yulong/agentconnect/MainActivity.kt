package com.yulong.agentconnect

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.browser.customtabs.CustomTabsIntent
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Same "agentconnect/native" channel as iOS: build environment, the sign-in page
 * (Custom Tabs), the custom-scheme callback, console session links and local
 * notifications. Never logs URLs: they carry the authorization code.
 * FlutterFragmentActivity because local_auth needs it.
 */
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private var playback: Playback? = null
    private var pending: MethodChannel.Result? = null
    private var leftForBrowser = false

    /** The console link the app was launched with: kept until Dart asks for it. */
    private var initialLink: String? = null
    private var linksReady = false

    /** The notification the app was opened from: kept until Dart asks for it. */
    private var initialOpen: Map<String, Any>? = null

    override fun onDestroy() {
        // The engine goes with the activity, and the sound with it.
        playback?.stop()
        if (channel != null) Push.toDart = null
        if (channel != null && BackgroundPoll.foreground === channel) BackgroundPoll.foreground = null
        super.onDestroy()
    }

    private fun appVersion(): String? = try {
        packageManager.getPackageInfo(packageName, 0).versionName
    } catch (e: Exception) {
        null
    }

    /** Waiting for the answer to the notification permission prompt. */
    private var permissionResult: MethodChannel.Result? = null
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(ArtifactHost(this))
        val playbackChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agentconnect/playback")
        playback = Playback(applicationContext, playbackChannel).also { playbackChannel.setMethodCallHandler(it) }
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agentconnect/native")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "env" -> result.success(
                    mapOf(
                        "name" to getString(R.string.ac_env_name),
                        "apiBase" to getString(R.string.ac_api_base),
                        "callbackHost" to getString(R.string.ac_callback_host),
                        "callbackPath" to getString(R.string.ac_callback_path),
                        "urlScheme" to getString(R.string.ac_url_scheme),
                        // The second server offered at sign-in (empty: none).
                        "altName" to getString(R.string.ac_alt_name),
                        "altApiHost" to getString(R.string.ac_alt_api_host),
                        "altApiPath" to getString(R.string.ac_alt_api_path),
                        "altCallbackHost" to getString(R.string.ac_alt_callback_host),
                        "altUrlScheme" to getString(R.string.ac_alt_url_scheme),
                    )
                )
                "authenticate" -> {
                    val url = call.argument<String>("url")
                    if (url == null) {
                        result.error("FAILED", null, null)
                    } else {
                        authenticate(Uri.parse(url), result)
                    }
                }
                "cancel" -> {
                    finish(null, "CANCELED")
                    result.success(null)
                }
                "initialLink" -> {
                    linksReady = true
                    result.success(initialLink)
                    initialLink = null
                }
                "openInBrowser" -> {
                    call.arguments<String>()?.let { openInBrowser(Uri.parse(it)) }
                    result.success(null)
                }
                "timeZone" -> result.success(java.util.TimeZone.getDefault().id)
                "debugTab" -> result.success(intent?.getStringExtra("acDebugTab"))
                "debugOpen" -> result.success(intent?.getStringExtra("acDebugOpen"))
                "initialOpen" -> {
                    result.success(initialOpen)
                    initialOpen = null
                }
                "notifyStatus" -> result.success(
                    when {
                        notificationsAllowed() -> "granted"
                        Build.VERSION.SDK_INT >= 33 && !askedForNotifications() -> "undetermined"
                        else -> "denied"
                    }
                )
                "notifyRequest" -> requestNotifications(result)
                "notify" -> {
                    val id = call.argument<String>("id")
                    val title = call.argument<String>("title")
                    if (id == null || title == null) {
                        result.error("FAILED", "bad arguments", null)
                    } else {
                        Notices.post(
                            this, id, title, call.argument<String>("body") ?: "",
                            call.argument<String>("kind") ?: "", call.argument<String>("target") ?: "",
                            call.argument<Int>("badge") ?: 0, call.argument<String>("org"),
                        )
                        result.success(null)
                    }
                }
                "notifyClear" -> {
                    Push.cancel(this, (call.arguments as? List<*> ?: emptyList<Any>()).filterIsInstance<String>())
                    result.success(null)
                }
                "notifyClearOrg" -> {
                    (call.arguments as? String)?.let { Push.removeOrg(this, it) }
                    result.success(null)
                }
                "pushSupported" -> result.success(Push.available(this))
                "pushToken" -> Push.token(this) { token ->
                    result.success(
                        if (token == null) null else mapOf(
                            "provider" to "fcm",
                            "platform" to "android",
                            "appId" to packageName,
                            "token" to token,
                            "appVersion" to appVersion(),
                        )
                    )
                }
                "pushState" -> {
                    Push.setState(
                        this,
                        call.argument<Boolean>("enabled") ?: false,
                        (call.argument<List<*>>("orgs") ?: emptyList<Any>()).filterIsInstance<String>(),
                    )
                    result.success(null)
                }
                "pushReading" -> {
                    Push.readingOrg = call.argument<String>("org")
                    Push.readingTags = (call.argument<List<*>>("tags") ?: emptyList<Any>()).filterIsInstance<String>().toSet()
                    result.success(null)
                }
                // No launcher API for a count: it rides on the next notification (setNumber).
                "notifyBadge" -> result.success(null)
                // Background checks where server push can't be used (BackgroundPoll.kt).
                "pollSchedule" -> {
                    BackgroundPoll.schedule(this, call.argument<Boolean>("on") ?: false)
                    result.success(null)
                }
                "pollIdle" -> BackgroundPoll.whenIdle(result)
                "notifySettings" -> {
                    openNotificationSettings()
                    result.success(null)
                }
                "appSettings" -> {
                    openAppSettings()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        Push.toDart = { method, args -> channel?.invokeMethod(method, args) }
        BackgroundPoll.foreground = ch
        if (Push.available(this)) Push.ensureChannels(this)
        initialOpen = openTarget(intent)
        initialLink = consoleLink(intent)
        if (initialLink != null) intent.data = null
        handleCallback(intent)
    }

    private fun authenticate(url: Uri, result: MethodChannel.Result) {
        if (pending != null) finish(null, "CANCELED")
        pending = result
        try {
            CustomTabsIntent.Builder().setShowTitle(true).build().launchUrl(this, url)
            leftForBrowser = true
        } catch (e: ActivityNotFoundException) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW, url))
                leftForBrowser = true
            } catch (e2: ActivityNotFoundException) {
                finish(null, "FAILED")
            }
        }
    }

    private fun openInBrowser(url: Uri) {
        // Find a general browser before supplying the share URL. Resolving its actual host
        // would send it straight back here on devices with verified App Links.
        val probe = Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com"))
            .addCategory(Intent.CATEGORY_BROWSABLE)
        val flags = PackageManager.MATCH_DEFAULT_ONLY
        val browsers = packageManager.queryIntentActivities(probe, flags or PackageManager.GET_RESOLVED_FILTER)
            .filter { it.filter?.countDataAuthorities() == 0 && it.activityInfo.packageName != packageName }
        val preferred = packageManager.resolveActivity(probe, flags)?.activityInfo?.packageName
        val browser = browsers.firstOrNull { it.activityInfo.packageName == preferred }
            ?: browsers.firstOrNull() ?: return
        try {
            startActivity(Intent(Intent.ACTION_VIEW, url)
                .addCategory(Intent.CATEGORY_BROWSABLE)
                .setClassName(browser.activityInfo.packageName, browser.activityInfo.name))
        } catch (_: ActivityNotFoundException) {
            // The selected browser is no longer available.
        } catch (_: SecurityException) {
            // The browser is disabled by device policy.
        }
    }

    private fun finish(url: String?, error: String?) {
        val r = pending ?: return
        pending = null
        leftForBrowser = false
        if (url != null) r.success(url) else r.error(error ?: "FAILED", null, null)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val open = openTarget(intent)
        if (open != null) {
            channel?.invokeMethod("open", open)
            return
        }
        val link = consoleLink(intent)
        if (link != null) {
            intent.data = null
            if (linksReady) channel?.invokeMethod("link", link) else initialLink = link
            return
        }
        handleCallback(intent)
    }

    /**
     * A console session page (`https://<console>/<org>/sessions/<id>…`), an artifact page
     * (`/<org>/artifacts/<id>`), an artifact or folder share, or a QR sign-in link
     * (`https://<console>/mobile/link#…`, `agentconnect://link#…`) opened as an app
     * link. Other console pages are left alone; Dart parses the rest.
     */
    private fun consoleLink(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        val data = intent.data ?: return null
        if (data.scheme.equals("agentconnect", ignoreCase = true) && data.host == "link") return data.toString()
        if (!data.scheme.equals("https", ignoreCase = true)) return null
        val hosts = listOf(getString(R.string.ac_callback_host), getString(R.string.ac_alt_callback_host))
        if (hosts.none { it.isNotEmpty() && data.host.equals(it, ignoreCase = true) }) return null
        if (data.path == "/mobile/link") return data.toString()
        val segs = data.pathSegments.filter { it.isNotEmpty() }
        val page = segs.size == 3 && (segs[1] == "sessions" || segs[1] == "artifacts")
        val share = segs.size == 2 && segs[0] == "share"
        val folderShare = data.encodedPath?.startsWith("/share/folders/") == true
        return if (page || share || folderShare) data.toString() else null
    }

    /** `<scheme>://oauth/callback?...`: hand it to the waiting sign-in (state is checked in Dart). */
    private fun handleCallback(intent: Intent?) {
        val data = intent?.data ?: return
        val schemes = listOf(getString(R.string.ac_url_scheme), getString(R.string.ac_alt_url_scheme))
        if (schemes.none { it.isNotEmpty() && data.scheme.equals(it, ignoreCase = true) }) return
        intent.data = null
        if (data.host == "oauth" && data.path == "/callback") {
            if (pending != null) finish(data.toString(), null)
            else channel?.invokeMethod("staleCallback", null)
        } else {
            channel?.invokeMethod("link", data.toString())
        }
    }

    override fun onResume() {
        super.onResume()
        // Back from the browser without a callback: the user closed the page.
        if (leftForBrowser && pending != null) {
            main.postDelayed({ if (pending != null && leftForBrowser) finish(null, "CANCELED") }, 800)
        }
    }

    // --- Notifications. Dart decides what is worth one (it compares successive
    // states of the organization while the app runs) and posts it here. They carry
    // the agent's name and the conversation's title only. Server push is in Push.kt.

    private fun notificationsAllowed(): Boolean = Notices.allowed(this)

    private fun askedForNotifications(): Boolean =
        getPreferences(MODE_PRIVATE).getBoolean(ASKED_KEY, false)

    /** Android 13+: the system prompt, unless already answered; earlier versions only say whether they're on. */
    private fun requestNotifications(result: MethodChannel.Result) {
        if (notificationsAllowed() || Build.VERSION.SDK_INT < 33) {
            result.success(notificationsAllowed())
            return
        }
        permissionResult?.success(false)
        permissionResult = result
        getPreferences(MODE_PRIVATE).edit().putBoolean(ASKED_KEY, true).apply()
        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION_REQUEST)
    }

    @Deprecated("Deprecated in Java")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSION_REQUEST) return
        val r = permissionResult ?: return
        permissionResult = null
        r.success(notificationsAllowed())
    }

    /** This app's page in the system settings, where camera access is switched back on. */
    private fun openAppSettings() {
        try {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        } catch (e: ActivityNotFoundException) {
            // Nothing to open on this device.
        }
    }

    private fun openNotificationSettings() {
        val intent = if (Build.VERSION.SDK_INT >= 26) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
        try {
            startActivity(intent)
        } catch (e: ActivityNotFoundException) {
            // Nothing to open on this device.
        }
    }

    /**
     * The conversation a tapped notification opens, as Dart's OpenTarget. A
     * push shown by the system opens the app with its data fields as extras
     * (and `google.message_id`); one the app posted carries [Push.EXTRA_PUSH].
     */
    private fun openTarget(intent: Intent?): Map<String, Any>? {
        if (intent == null) return null
        val pushed = intent.hasExtra("google.message_id") || intent.getBooleanExtra(Push.EXTRA_PUSH, false) ||
            (intent.hasExtra("orgId") && intent.hasExtra("from"))
        if (pushed) {
            val data = mutableMapOf<String, String>()
            for (k in Push.DATA_KEYS) {
                intent.getStringExtra(k)?.let { data[k] = it }
                intent.removeExtra(k)
            }
            intent.removeExtra("google.message_id")
            intent.removeExtra(Push.EXTRA_PUSH)
            return if (data.isEmpty()) null else mapOf("push" to data)
        }
        if (intent.action != Notices.OPEN_ACTION) return null
        val kind = intent.getStringExtra(Notices.EXTRA_KIND) ?: return null
        val target = intent.getStringExtra(Notices.EXTRA_TARGET) ?: return null
        val org = intent.getStringExtra(Notices.EXTRA_ORG)
        intent.action = null
        return if (org.isNullOrEmpty()) mapOf("kind" to kind, "id" to target) else mapOf("kind" to kind, "id" to target, "orgId" to org)
    }

    companion object {
        private const val PERMISSION_REQUEST = 4201
        private const val ASKED_KEY = "notificationsAsked"
    }
}
