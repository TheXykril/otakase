package com.xyverion.otakase

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar

/// Packs the next episodes at night, on Wi-Fi while the phone charges. The
/// open app does it itself; else its Dart code runs here without a screen.
/// Android stops a job after some minutes, so a long one goes on in the next.
class NightPacking : JobService() {
    private var params: JobParameters? = null
    private var engine: FlutterEngine? = null
    private var core: CoreChannel? = null

    override fun onStartJob(params: JobParameters?): Boolean {
        this.params = params
        val open = app
        if (open != null) {
            open.invokeMethod("pack", null, object : MethodChannel.Result {
                override fun success(result: Any?) = finish(again = result != true)
                override fun error(code: String, message: String?, details: Any?) = finish(again = false)
                // Nobody has chosen a profile yet.
                override fun notImplemented() = finish(again = true)
            })
            return true
        }
        alone = this
        val engine = FlutterEngine(applicationContext, MainActivity.drawing(this).toTypedArray())
        this.engine = engine
        val messenger = engine.dartExecutor.binaryMessenger
        core = CoreChannel(applicationContext, messenger)
        MethodChannel(messenger, channel).setMethodCallHandler { call, result ->
            if (call.method == "done") {
                result.success(null)
                finish(again = false)
            } else result.notImplemented()
        }
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(FlutterInjector.instance().flutterLoader().findAppBundlePath(), "packByNight")
        )
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean {
        this.params = null
        end()
        return true
    }

    private fun finish(again: Boolean) {
        val done = params ?: return
        params = null
        end()
        jobFinished(done, again)
        // The next one replaces this job, so not while it is running.
        if (!again) schedule(applicationContext)
    }

    private fun end() {
        if (alone === this) alone = null
        core?.close()
        core = null
        engine?.destroy()
        engine = null
    }

    companion object {
        private const val jobId = 47616
        private const val channel = "otakase/night"
        private const val hour = 2
        private var app: MethodChannel? = null
        private var alone: NightPacking? = null

        /// The app opens. Two engines would write over each other's settings, so
        /// the one that packs stops and the job comes back later. It has to be
        /// gone before the next is made: what a plugin shares goes with it.
        fun makeWay() {
            alone?.finish(again = true)
        }

        fun attach(context: Context, messenger: BinaryMessenger) {
            app = MethodChannel(messenger, channel).apply {
                setMethodCallHandler { call, result ->
                    if (call.method == "keep") {
                        keep(context, call.arguments == true)
                        result.success(null)
                    } else result.notImplemented()
                }
            }
        }

        fun detach() {
            app?.setMethodCallHandler(null)
            app = null
        }

        private fun keep(context: Context, on: Boolean) {
            val jobs = context.getSystemService(JobScheduler::class.java) ?: return
            if (!on) jobs.cancel(jobId)
            else if (jobs.getPendingJob(jobId) == null) schedule(context)
        }

        private fun schedule(context: Context) {
            val now = Calendar.getInstance()
            val next = (now.clone() as Calendar).apply {
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, 0)
                if (!after(now)) add(Calendar.DATE, 1)
            }
            context.getSystemService(JobScheduler::class.java)?.schedule(
                JobInfo.Builder(jobId, ComponentName(context, NightPacking::class.java))
                    .setMinimumLatency(next.timeInMillis - now.timeInMillis)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_UNMETERED)
                    .setRequiresCharging(true)
                    .setPersisted(true)
                    .build()
            )
        }
    }
}
