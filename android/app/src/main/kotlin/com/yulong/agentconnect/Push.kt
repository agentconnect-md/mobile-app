package com.yulong.agentconnect

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import org.json.JSONArray

/**
 * Server push through Firebase Cloud Messaging (agentconnect design
 * `docs/designs/mobile-push.md`). Dart registers the token with each
 * account's server; this side shows and clears what arrives.
 *
 * - An alert is an FCM notification message. With the app in the back the
 *   system shows it from the localization keys in `strings.xml` (`PUSH_*`),
 *   with its tag (`conv:<sessionId>`, or `req:<requestId>` for a capability
 *   request), so it replaces a local notice about the same conversation. With
 *   the app in front it reaches [received], which drops it when that
 *   conversation is open, and otherwise posts it the same way.
 * - A clear is a data-only message (`clear`): the notifications with those
 *   tags are removed. A farewell (`signedOut`) is a clear for an organization
 *   signed out on the server: its notifications go, and its pushes stop showing.
 *
 * Firebase is set up only when the build had a `google-services.json` (see
 * `android/app/build.gradle.kts`); without it, or without Google Play
 * services, [available] is false and the app keeps its local notifications.
 * Nothing here logs a token, a title or a name.
 */
object Push {
    const val CHANNEL_APPROVALS = "approvals"
    const val CHANNEL_REPLIES = "replies"
    const val CHANNEL_REQUESTS = "requests"
    private val CHANNELS = setOf(CHANNEL_APPROVALS, CHANNEL_REPLIES, CHANNEL_REQUESTS)

    /** The id every conversation notification is posted with; the tag tells them apart (FCM uses 0). */
    const val NOTIFICATION_ID = 0

    private const val PREFS = "agentconnect.push"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_ORGS = "orgs"
    private const val KEY_REGISTERED_AT = "registeredAt."

    /** The data keys a tapped push hands to Dart (`OpenTarget.fromPush`). */
    val DATA_KEYS = listOf("v", "kind", "orgId", "target", "targetKind", "targetId", "sessionId")

    /** Extra marking an intent as a tapped push the app posted itself. */
    const val EXTRA_PUSH = "acPush"

    /** Notification extra naming the organization a posted push belongs to, for a farewell. */
    private const val EXTRA_ORG = "acOrg"

    /** Calls into Dart while the app runs (set by [MainActivity]). */
    @Volatile
    var toDart: ((String, Any?) -> Unit)? = null

    /** The conversation open in front: its tags, of the organization [readingOrg]. */
    @Volatile
    var readingOrg: String? = null

    @Volatile
    var readingTags: Set<String> = emptySet()

    private val main = Handler(Looper.getMainLooper())

    fun available(context: Context): Boolean =
        try {
            FirebaseApp.getApps(context).isNotEmpty()
        } catch (e: Exception) {
            false
        }

    /** The token, or null (no Firebase, no Google Play services, no network yet). */
    fun token(context: Context, done: (String?) -> Unit) {
        if (!available(context)) return done(null)
        try {
            val messaging = FirebaseMessaging.getInstance()
            messaging.isAutoInitEnabled = true
            messaging.token.addOnCompleteListener { task ->
                done(if (task.isSuccessful) task.result else null)
            }
        } catch (e: Exception) {
            done(null)
        }
    }

    /** Whether the system allows notifications and which organizations registered; kept for a push with no app running. */
    fun setState(context: Context, enabled: Boolean, orgs: Collection<String>) {
        val prefs = prefs(context)
        val before = prefs.getStringSet(KEY_ORGS, emptySet()).orEmpty()
        val edit = prefs.edit().putBoolean(KEY_ENABLED, enabled).putStringSet(KEY_ORGS, orgs.toSet())
        // When each organization joined the set: a farewell from before then ends an earlier sign-in.
        val now = System.currentTimeMillis()
        for (org in orgs.toSet() - before) edit.putLong(KEY_REGISTERED_AT + org, now)
        for (org in before - orgs.toSet()) edit.remove(KEY_REGISTERED_AT + org)
        edit.apply()
        if (enabled && available(context)) ensureChannels(context)
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = NotificationManagerCompat.from(context)
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_APPROVALS, context.getString(R.string.ac_channel_approvals), NotificationManager.IMPORTANCE_HIGH
            )
        )
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_REPLIES, context.getString(R.string.ac_channel_replies), NotificationManager.IMPORTANCE_HIGH
            )
        )
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_REQUESTS, context.getString(R.string.ac_channel_requests), NotificationManager.IMPORTANCE_DEFAULT
            )
        )
    }

    /** Removes delivered notifications by tag (pushed or local: both use the tag). */
    fun cancel(context: Context, tags: Collection<String>) {
        val manager = NotificationManagerCompat.from(context)
        for (tag in tags) {
            manager.cancel(tag, NOTIFICATION_ID)
            // Local notices of earlier versions were posted with id 1.
            manager.cancel(tag, 1)
        }
    }

    fun isSignedOut(raw: String?): Boolean = raw == "1" || raw == "true"

    /** An ISO-8601 instant in epoch milliseconds, or null. */
    fun parseInstant(raw: String?): Long? =
        try {
            if (raw == null || Build.VERSION.SDK_INT < 26) null else java.time.Instant.parse(raw).toEpochMilli()
        } catch (e: Exception) {
            null
        }

    /** Signed out on the server (agentconnect `mobile-devices-qr-login.md` §7.3): its pushes stop showing and the notices it posted go. */
    private fun farewell(context: Context, org: String) {
        val prefs = prefs(context)
        val orgs = prefs.getStringSet(KEY_ORGS, emptySet()).orEmpty() - org
        prefs.edit().putStringSet(KEY_ORGS, orgs).remove(KEY_REGISTERED_AT + org).apply()
        removeOrg(context, org)
    }

    /** Cancels the posted pushes of [org]: on a farewell, or when the app finds its sign-in has ended. */
    fun removeOrg(context: Context, org: String) {
        if (Build.VERSION.SDK_INT < 23) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        try {
            for (sbn in manager.activeNotifications) {
                if (sbn.notification.extras?.getString(EXTRA_ORG) == org) manager.cancel(sbn.tag, sbn.id)
            }
        } catch (e: Exception) {
            // Reading the shade is best effort; the tags in `clear` still go.
        }
    }

    /** `clear` as a JSON array of tags, or tags separated by commas. */
    fun parseTags(raw: String): List<String> {
        val s = raw.trim()
        if (s.startsWith("[")) {
            return try {
                val a = JSONArray(s)
                (0 until a.length()).mapNotNull { a.optString(it).takeIf { t -> t.isNotBlank() } }
            } catch (e: Exception) {
                emptyList()
            }
        }
        return s.split(',').map { it.trim() }.filter { it.isNotEmpty() }
    }

    fun received(context: Context, message: RemoteMessage) {
        val data = message.data
        val clear = data["clear"]
        if (clear != null) {
            val org = data["orgId"]
            if (org != null && isSignedOut(data["signedOut"])) {
                // Registered again after the revocation: this farewell ends an earlier sign-in.
                val since = prefs(context).getLong(KEY_REGISTERED_AT + org, 0L)
                val at = parseInstant(data["at"])
                if (at != null && since > at) return notifyDart("pushReceived", null)
                farewell(context, org)
            }
            cancel(context, parseTags(clear))
            notifyDart("pushReceived", null)
            return
        }
        val n = message.notification ?: return
        notifyDart("pushReceived", null)
        val prefs = prefs(context)
        // Not allowed (as of the app's last look), or an organization signed out whose DELETE did not
        // get through: not shown.
        if (!prefs.getBoolean(KEY_ENABLED, false)) return
        val org = data["orgId"]
        if (org != null && prefs.getStringSet(KEY_ORGS, emptySet())?.contains(org) != true) return
        val tag = n.tag ?: data["tag"] ?: "push"
        // The conversation open in front: read as it arrives.
        if (org != null && org == readingOrg && readingTags.contains(tag)) return
        val title = text(context, n.titleLocalizationKey, n.titleLocalizationArgs) ?: n.title ?: return
        val body = text(context, n.bodyLocalizationKey, n.bodyLocalizationArgs) ?: n.body ?: ""
        val channel = n.channelId?.takeIf { it in CHANNELS } ?: CHANNEL_REPLIES
        val open = Intent(context, MainActivity::class.java).apply {
            putExtra(EXTRA_PUSH, true)
            for (k in DATA_KEYS) data[k]?.let { putExtra(k, it) }
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        post(context, tag, title, body, channel, open, n.notificationCount ?: 0, org)
    }

    /** A localization key and its arguments, rendered from this app's strings. */
    private fun text(context: Context, key: String?, args: Array<String>?): String? {
        if (key.isNullOrEmpty()) return null
        val id = context.resources.getIdentifier(key, "string", context.packageName)
        if (id == 0) return null
        return try {
            context.getString(id, *(args ?: emptyArray()))
        } catch (e: Exception) {
            null
        }
    }

    private fun post(
        context: Context, tag: String, title: String, body: String, channel: String, open: Intent, count: Int, org: String?
    ) {
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        ensureChannels(context)
        val tap = PendingIntent.getActivity(
            context, tag.hashCode(), open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(context, channel)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setNumber(count)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .apply { if (org != null) addExtras(android.os.Bundle().apply { putString(EXTRA_ORG, org) }) }
            .build()
        try {
            manager.notify(tag, NOTIFICATION_ID, notification)
        } catch (e: SecurityException) {
            // The permission was taken back meanwhile.
        }
    }

    fun notifyDart(method: String, args: Any?) {
        val f = toDart ?: return
        main.post { f(method, args) }
    }
}

/** Receives FCM tokens and messages (declared in the manifest). */
class PushService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        // Dart registers it with every account's server; with no app running,
        // the next launch does (it registers on every launch).
        Push.notifyDart("pushToken", null)
    }

    override fun onMessageReceived(message: RemoteMessage) {
        Push.received(this, message)
    }
}
