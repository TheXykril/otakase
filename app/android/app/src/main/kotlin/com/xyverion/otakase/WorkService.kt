package com.xyverion.otakase

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.IBinder

/// What the notification of [WorkService] says, as the app last told it.
internal data class WorkNote(
    val title: String,
    val text: String,
    val picture: String,
    /// Null when nobody knows how far it is.
    val percent: Int?,
    /// Saved episodes can be stopped for a while. An update cannot.
    val downloads: Boolean,
) {
    constructor(values: Map<*, *>) : this(
        title = values["title"] as? String ?: "",
        text = values["text"] as? String ?: "",
        picture = values["picture"] as? String ?: "",
        percent = (values["percent"] as? Number)?.toInt(),
        downloads = values["downloads"] == true,
    )
}

/// Keeps the app running while it downloads an update or saves episodes, so
/// the work goes on after the screen turns off or the viewer switches apps.
/// Android shows its notification for as long as the work lasts.
class WorkService : Service() {
    private var awake: Awake? = null
    private val picture = NotePicture(256) { now?.let { show(it) } }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val now = now
        if (now == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        intent?.getStringExtra(extraPress)?.let {
            pressed?.invoke(it)
            return START_NOT_STICKY
        }
        running = this
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(notificationId, notification(now), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(notificationId, notification(now))
            }
        } catch (_: Exception) {
            // Android refused to run in the foreground; the work carries on
            // only while the app is open.
            stopSelf()
            return START_NOT_STICKY
        }
        if (awake == null) awake = Awake(this, "otakase:work")
        return START_NOT_STICKY
    }

    private fun show(note: WorkNote) {
        try {
            getSystemService(NotificationManager::class.java)?.notify(notificationId, notification(note))
        } catch (_: SecurityException) {
            // Notifications are not allowed. The work goes on.
        }
    }

    private fun notification(note: WorkNote): Notification {
        val builder = builder(this, note)
            .setLargeIcon(picture.of(note.picture))
            .setProgress(100, note.percent ?: 0, note.percent == null)
            .setOngoing(true)
        if (note.downloads) {
            builder
                .addAction(button(R.drawable.player_pause, R.string.player_pause, "pause"))
                .addAction(button(R.drawable.player_close, R.string.cancel, "cancel"))
        }
        return builder.build()
    }

    private fun button(icon: Int, label: Int, action: String) = Notification.Action.Builder(
        Icon.createWithResource(this, icon), say(label),
        PendingIntent.getService(
            this, action.hashCode(),
            Intent(this, WorkService::class.java).putExtra(extraPress, action),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        ),
    ).build()

    /// Android 15 ends this kind of work after six hours a day and closes the
    /// whole app when the service is still up a few seconds later.
    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    override fun onDestroy() {
        if (running === this) running = null
        picture.close()
        awake?.close()
        awake = null
        super.onDestroy()
    }

    companion object {
        private const val channelId = "work"
        private const val notificationId = 4101
        private const val pausedId = 4104
        private const val extraPress = "press"

        private var running: WorkService? = null
        private var now: WorkNote? = null

        /// Gets "pause" and "cancel" from the buttons.
        internal var pressed: ((String) -> Unit)? = null

        internal fun start(context: Context, note: WorkNote) {
            now = note
            paused(context, null)
            running?.let { return it.show(note) }
            // Not startForegroundService: with it Android closes the whole app
            // when the work ends before the service got to show its
            // notification, as a download that fails at once or a cast the
            // device refuses does. The app is on screen when work starts, so
            // a plain start is allowed; onStartCommand goes to the foreground.
            context.startService(Intent(context, WorkService::class.java))
        }

        fun stop(context: Context) {
            now = null
            context.stopService(Intent(context, WorkService::class.java))
        }

        /// Downloads that were stopped here wait in a notification of their
        /// own. Going on opens the app, which may be closed by then.
        internal fun paused(context: Context, note: WorkNote?) {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            if (note == null) return manager.cancel(pausedId)
            val resume = Notification.Action.Builder(
                Icon.createWithResource(context, R.drawable.player_play), context.say(R.string.resume),
                NoteParts.open(context, "downloads:resume"),
            )
            try {
                manager.notify(pausedId, builder(context, note).addAction(resume.build()).setAutoCancel(true).build())
            } catch (_: SecurityException) {
                // Notifications are not allowed. The Downloads page has them.
            }
        }

        private fun builder(context: Context, note: WorkNote) = NoteParts.builder(
            context, channelId, R.string.downloads_channel, R.string.downloads_channel_about,
            NotificationManager.IMPORTANCE_LOW, badge = false,
        )
            .setContentTitle(note.title)
            .setContentText(note.text)
            .setContentIntent(NoteParts.open(context, if (note.downloads) "downloads" else "update"))
            .setOnlyAlertOnce(true)
    }
}
