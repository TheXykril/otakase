package com.xyverion.otakase

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.os.Handler
import android.os.Looper
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import java.io.File

/// What to do with an answer from Android about an update being installed.
internal enum class InstallStep {
    /// Android wants the person to confirm: show its screen.
    ASK,

    /// Installed. Android closes the app at this point.
    DONE,

    /// The person said no, or the confirmation screen already took over.
    STOPPED,

    /// No room for the update; the system installer would fail as well.
    NO_SPACE,

    /// Android or the maker's own rules refused this way of installing.
    /// The system installer may still accept the file.
    SYSTEM_INSTALLER,
}

internal fun installStep(status: Int, asked: Boolean): InstallStep = when {
    status == PackageInstaller.STATUS_PENDING_USER_ACTION -> InstallStep.ASK
    status == PackageInstaller.STATUS_SUCCESS -> InstallStep.DONE
    asked || status == PackageInstaller.STATUS_FAILURE_ABORTED -> InstallStep.STOPPED
    status == PackageInstaller.STATUS_FAILURE_STORAGE -> InstallStep.NO_SPACE
    else -> InstallStep.SYSTEM_INSTALLER
}

/// Installs an update of this app from inside the app. Android 12 and later
/// let an app that updates itself skip the confirmation screen. Android can
/// still decide to ask, and then its screen is shown as usual.
@RequiresApi(31)
internal class UpdateInstaller(private val activity: Activity, private val onStep: (InstallStep) -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private val action = "${activity.packageName}.UPDATE_STATUS"
    @Volatile private var session = -1
    @Volatile private var asked = false
    private var closed = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val id = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
            if (closed || id != session) return
            var step = installStep(
                intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE),
                asked,
            )
            if (step == InstallStep.ASK) {
                asked = true
                @Suppress("DEPRECATION")
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                try {
                    activity.startActivity(confirm!!)
                } catch (_: Exception) {
                    step = InstallStep.SYSTEM_INSTALLER
                }
            }
            finish(step)
        }
    }

    private val overdue = Runnable { if (!closed) finish(InstallStep.SYSTEM_INSTALLER) }

    init {
        ContextCompat.registerReceiver(
            activity, receiver, IntentFilter(action), ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    private fun finish(step: InstallStep) {
        main.removeCallbacks(overdue)
        if (step != InstallStep.ASK && step != InstallStep.DONE) {
            UpdateDone.forget(activity)
            abandon()
        }
        onStep(step)
    }

    private fun abandon() {
        val installer = activity.packageManager.packageInstaller
        for (old in installer.mySessions) {
            try {
                installer.abandonSession(old.sessionId)
            } catch (_: Exception) {
                // Already finished.
            }
        }
        session = -1
    }

    /// Hands [file] to Android. Takes a while, so not for the main thread.
    /// Throws when Android refuses to take the file at all.
    fun install(file: File, version: String) {
        abandon()
        asked = false
        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(activity.packageName)
            setSize(file.length())
            setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        session = id
        try {
            installer.openSession(id).use { open ->
                open.openWrite("otakase.apk", 0, file.length()).use { output ->
                    file.inputStream().use { it.copyTo(output, 1 shl 16) }
                    open.fsync(output)
                }
                // Android fills in the answer, so the intent has to be mutable.
                val answer = PendingIntent.getBroadcast(
                    activity, id, Intent(action).setPackage(activity.packageName),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
                )
                UpdateDone.expect(activity, version)
                main.postDelayed(overdue, 5 * 60 * 1000L)
                open.commit(answer.intentSender)
            }
        } catch (e: Exception) {
            main.removeCallbacks(overdue)
            UpdateDone.forget(activity)
            abandon()
            throw e
        }
    }

    fun close() {
        closed = true
        main.removeCallbacks(overdue)
        activity.unregisterReceiver(receiver)
    }
}
