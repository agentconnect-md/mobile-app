package com.yulong.agentconnect

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.TimeUnit

/**
 * Where server push can't be used for an account (no Google Play services, a
 * build without Firebase, or a server that answered `delivery: off`), Android
 * checks that account's server about every 15 minutes with WorkManager. Dart
 * decides whether the work is wanted (`pollSchedule`) and does the check
 * itself (`lib/core/push/fallback.dart`): the same tokens (Keystore), rules and
 * notifications as the app.
 *
 * A check never runs beside the app's own Dart: while [MainActivity]'s engine
 * is up, the check is handed to it (`backgroundPoll` on its channel), so one
 * isolate refreshes tokens at a time. Otherwise a headless engine runs the
 * Dart entry point `backgroundPoll` (lib/main.dart). An app started meanwhile
 * asks for `pollIdle` before it reads its tokens: the headless check is told
 * to stop (`pollStop`, it ends after the account in hand) and its engine is
 * destroyed after [STOP_GRACE_MS] at the latest, so no Dart of the check can
 * use a token once the app gets its answer. Everything here runs on the main
 * thread.
 */
object BackgroundPoll {
    private const val WORK_NAME = "agentconnect.poll"

    /** How long one check may take before it is given up (WorkManager allows 10 minutes). */
    private const val TIMEOUT_MS = 3 * 60 * 1000L

    /** How long a headless check may finish its current account once the app wants to start. */
    private const val STOP_GRACE_MS = 20 * 1000L

    /** The app's own channel while its engine runs (set by [MainActivity]). */
    var foreground: MethodChannel? = null

    /** A headless check is running. */
    private var headless = false
    private val idleWaiters = mutableListOf<MethodChannel.Result>()

    /** The running headless check: its channel and what ends it. */
    private var headlessChannel: MethodChannel? = null
    private var headlessDone: CompletableDeferred<Unit>? = null
    private val main = Handler(Looper.getMainLooper())

    /**
     * Periodic work at WorkManager's shortest interval, only with a network,
     * kept across reboots by WorkManager. KEEP: asking again (every launch)
     * does not restart the period.
     */
    fun schedule(context: Context, on: Boolean) {
        val work = WorkManager.getInstance(context.applicationContext)
        if (!on) {
            work.cancelUniqueWork(WORK_NAME)
            return
        }
        val request = PeriodicWorkRequestBuilder<PollWorker>(15, TimeUnit.MINUTES)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .build()
        work.enqueueUniquePeriodicWork(WORK_NAME, ExistingPeriodicWorkPolicy.KEEP, request)
    }

    /**
     * Answers once no headless check is running. One that is running is asked
     * to stop and, if it has not within [STOP_GRACE_MS], its engine is destroyed
     * (a refresh cut off there leaves the previous refresh token, which the
     * server accepts once more).
     */
    fun whenIdle(result: MethodChannel.Result) {
        if (!headless) {
            result.success(true)
            return
        }
        idleWaiters.add(result)
        headlessChannel?.invokeMethod("pollStop", null)
        val done = headlessDone
        main.postDelayed({ done?.complete(Unit) }, STOP_GRACE_MS)
    }

    suspend fun run(context: Context) {
        val app = foreground
        if (app != null) {
            call(app, "backgroundPoll")
            return
        }
        headless = true
        try {
            runHeadless(context.applicationContext)
        } finally {
            headless = false
            val waiting = idleWaiters.toList()
            idleWaiters.clear()
            for (r in waiting) r.success(true)
        }
    }

    /** Invokes [method] on [channel] and waits for any answer (or the timeout). */
    private suspend fun call(channel: MethodChannel, method: String) {
        val done = CompletableDeferred<Unit>()
        channel.invokeMethod(method, null, object : MethodChannel.Result {
            override fun success(result: Any?) {
                done.complete(Unit)
            }

            override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                done.complete(Unit)
            }

            override fun notImplemented() {
                done.complete(Unit)
            }
        })
        withTimeoutOrNull(TIMEOUT_MS) { done.await() }
    }

    private suspend fun runHeadless(context: Context) {
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(context)
        loader.ensureInitializationComplete(context, null)
        // Registers the app's plugins (secure storage, preferences) on this engine.
        val engine = FlutterEngine(context)
        val done = CompletableDeferred<Unit>()
        // The part of the app's channel a check needs; the rest answers not implemented.
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "agentconnect/native")
        headlessChannel = channel
        headlessDone = done
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "notifyStatus" -> result.success(if (Notices.allowed(context)) "granted" else "denied")
                "notify" -> {
                    val id = call.argument<String>("id")
                    val title = call.argument<String>("title")
                    if (id != null && title != null) {
                        Notices.post(
                            context, id, title, call.argument<String>("body") ?: "",
                            call.argument<String>("kind") ?: "", call.argument<String>("target") ?: "",
                            call.argument<Int>("badge") ?: 0, call.argument<String>("org"),
                        )
                    }
                    result.success(null)
                }
                "notifyClear" -> {
                    Push.cancel(context, (call.arguments as? List<*> ?: emptyList<Any>()).filterIsInstance<String>())
                    result.success(null)
                }
                "pushSupported" -> result.success(Push.available(context))
                "pollSchedule" -> {
                    schedule(context, call.argument<Boolean>("on") ?: false)
                    result.success(null)
                }
                "pollDone" -> {
                    result.success(null)
                    done.complete(Unit)
                }
                else -> result.notImplemented()
            }
        }
        try {
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "backgroundPoll")
            )
            withTimeoutOrNull(TIMEOUT_MS) { done.await() }
        } finally {
            headlessChannel = null
            headlessDone = null
            channel.setMethodCallHandler(null)
            engine.destroy()
        }
    }
}

/** One background check (scheduled by [BackgroundPoll.schedule]). */
class PollWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        try {
            withContext(Dispatchers.Main) { BackgroundPoll.run(applicationContext) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Nothing to retry early: the next period checks again.
        }
        return Result.success()
    }
}
