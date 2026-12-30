package com.yulong.agentconnect

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.PowerManager
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The system's playback controls for a meeting's recording, method channel "agentconnect/playback": the media
 * notification, the lock screen and a headset's buttons. Dart plays the sound and says what to show; what a person
 * does there goes back to Dart. [PlaybackService] keeps the app going while it sounds in the background.
 */
class Playback(private val context: Context, private val channel: MethodChannel) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "show" -> {
                show(
                    Now(
                        call.argument<String>("title") ?: "",
                        call.argument<Number>("positionMs")?.toLong() ?: 0,
                        call.argument<Number>("lengthMs")?.toLong(),
                        call.argument<Number>("speed")?.toFloat() ?: 1f,
                        call.argument<Boolean>("playing") ?: false,
                    )
                )
                result.success(null)
            }
            "hide" -> {
                stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun show(next: Now) {
        now = next
        toDart = { method, argument -> channel.invokeMethod(method, argument) }
        val running = service
        if (running != null) {
            running.update()
        } else if (next.playing) {
            try {
                ContextCompat.startForegroundService(context, Intent(context, PlaybackService::class.java))
            } catch (e: IllegalStateException) {
                // Not allowed from the background just now: it sounds while the app is in front.
            }
        }
    }

    /** The recording was closed, or the app's engine goes. */
    fun stop() {
        now = null
        toDart = null
        context.stopService(Intent(context, PlaybackService::class.java))
    }

    data class Now(
        val title: String, val positionMs: Long, val lengthMs: Long?, val speed: Float, val playing: Boolean,
    )

    companion object {
        var now: Now? = null
        var toDart: ((String, Any?) -> Unit)? = null
        var service: PlaybackService? = null
    }
}

class PlaybackService : Service() {
    private lateinit var session: MediaSession

    /** The player decodes on the processor, which would sleep with the screen off. */
    private lateinit var awake: PowerManager.WakeLock

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        Playback.service = this
        awake = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "AgentConnect:playback")
            .apply { setReferenceCounted(false) }
        session = MediaSession(this, "AgentConnect")
        session.setCallback(object : MediaSession.Callback() {
            override fun onPlay() = tell("play")
            override fun onPause() = tell("pause")
            override fun onStop() = tell("pause")
            override fun onSeekTo(pos: Long) = tell("seek", pos)
            override fun onRewind() = tell("skip", -SKIP_MS)
            override fun onFastForward() = tell("skip", SKIP_MS)
            override fun onCustomAction(action: String, extras: Bundle?) = act(action)
        })
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID, getString(R.string.ac_playback_channel), NotificationManager.IMPORTANCE_LOW
                )
            )
        }
        session.isActive = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Always, and first: the system ends an app whose foreground service doesn't say so in time.
        val notification = publish()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        if (Playback.now == null) stopSelf() else intent?.action?.let { act(it) }
        return START_NOT_STICKY
    }

    fun update() {
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, publish())
    }

    /** The app was swiped away: nothing plays any more. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        tell("pause")
        stopSelf()
    }

    override fun onDestroy() {
        Playback.service = null
        awake.release()
        session.release()
        super.onDestroy()
    }

    private fun tell(method: String, argument: Any? = null) {
        Playback.toDart?.invoke(method, argument)
    }

    private fun act(action: String) = when (action) {
        PLAY -> tell("play")
        PAUSE -> tell("pause")
        BACK -> tell("skip", -SKIP_MS)
        FORWARD -> tell("skip", SKIP_MS)
        else -> Unit
    }

    /** What the session and the notification say now. */
    private fun publish(): Notification {
        val now = Playback.now ?: Playback.Now("", 0, null, 1f, false)
        // No longer than a call may last (four hours), should the app forget it.
        if (now.playing) awake.acquire(5 * 3_600_000L) else awake.release()
        session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, now.title)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, now.lengthMs ?: -1)
                .build()
        )
        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
                        PlaybackState.ACTION_SEEK_TO or PlaybackState.ACTION_REWIND or
                        PlaybackState.ACTION_FAST_FORWARD
                )
                .setState(
                    if (now.playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    now.positionMs, if (now.playing) now.speed else 0f,
                )
                .addCustomAction(BACK, getString(R.string.ac_playback_back), android.R.drawable.ic_media_rew)
                .addCustomAction(FORWARD, getString(R.string.ac_playback_forward), android.R.drawable.ic_media_ff)
                .build()
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        val open = Intent(this, MainActivity::class.java)
            .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK)
        return builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(now.title)
            .setContentIntent(PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE))
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(now.playing)
            .setShowWhen(false)
            .addAction(action(android.R.drawable.ic_media_rew, R.string.ac_playback_back, BACK))
            .addAction(
                if (now.playing) action(android.R.drawable.ic_media_pause, R.string.ac_playback_pause, PAUSE)
                else action(android.R.drawable.ic_media_play, R.string.ac_playback_play, PLAY)
            )
            .addAction(action(android.R.drawable.ic_media_ff, R.string.ac_playback_forward, FORWARD))
            .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken).setShowActionsInCompactView(0, 1, 2))
            .build()
    }

    private fun action(icon: Int, label: Int, action: String): Notification.Action {
        val intent = PendingIntent.getService(
            this, action.hashCode(), Intent(this, PlaybackService::class.java).setAction(action),
            PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Action.Builder(
            android.graphics.drawable.Icon.createWithResource(this, icon), getString(label), intent
        ).build()
    }

    private companion object {
        const val CHANNEL_ID = "playback"
        const val NOTIFICATION_ID = 7301
        const val SKIP_MS = 15_000L
        const val PLAY = "play"
        const val PAUSE = "pause"
        const val BACK = "back"
        const val FORWARD = "forward"
    }
}
