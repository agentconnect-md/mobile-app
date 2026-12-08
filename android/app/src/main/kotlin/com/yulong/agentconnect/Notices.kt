package com.yulong.agentconnect

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

/**
 * The app's own (local) notifications: Dart decides what is worth one and
 * posts it here, from the app's screens ([MainActivity]) or from a background
 * check ([BackgroundPoll]). They carry the agent's name and the conversation's
 * title only. Server push is in Push.kt.
 */
object Notices {
    const val CHANNEL_ID = "conversations"
    const val OPEN_ACTION = "com.yulong.agentconnect.OPEN_NOTIFICATION"
    const val EXTRA_KIND = "acOpenKind"
    const val EXTRA_TARGET = "acOpenTarget"

    /** The organization the target belongs to (a background check covers every account). */
    const val EXTRA_ORG = "acOpenOrg"

    fun allowed(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return false
        return NotificationManagerCompat.from(context).areNotificationsEnabled()
    }

    fun post(
        context: Context, id: String, title: String, body: String, kind: String, target: String, badge: Int,
        org: String? = null,
    ) {
        if (!allowed(context)) return
        val manager = NotificationManagerCompat.from(context)
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(
                CHANNEL_ID, context.getString(R.string.ac_notification_channel), NotificationManager.IMPORTANCE_HIGH
            )
            manager.createNotificationChannel(channel)
        }
        val open = Intent(context, MainActivity::class.java).apply {
            action = OPEN_ACTION
            putExtra(EXTRA_KIND, kind)
            putExtra(EXTRA_TARGET, target)
            if (!org.isNullOrEmpty()) putExtra(EXTRA_ORG, org)
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            // Started from outside an activity (a background check).
            if (context !is android.app.Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val tap = PendingIntent.getActivity(
            context, id.hashCode(), open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setNumber(badge)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            // Its organization, so an ended sign-in or a farewell takes it too (Push.removeOrg).
            .apply { if (!org.isNullOrEmpty()) addExtras(android.os.Bundle().apply { putString(Push.EXTRA_ORG, org) }) }
            .build()
        try {
            // One per conversation (the tag): a later one, local or pushed, replaces it.
            manager.notify(id, Push.NOTIFICATION_ID, notification)
        } catch (e: SecurityException) {
            // The permission was taken back meanwhile.
        }
    }
}
