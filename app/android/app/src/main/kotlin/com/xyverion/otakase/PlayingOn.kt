package com.xyverion.otakase

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.VolumeProvider
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.SystemClock
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// What plays on another screen, or on this TV, as the app last told it.
internal class PlayingNow(values: Map<*, *>) {
    val title = values["title"] as? String ?: ""
    val text = values["text"] as? String ?: ""
    /// The name of the TV or the cast device.
    val screen = values["screen"] as? String ?: ""
    val picture = values["picture"] as? String ?: ""
    val playing = values["playing"] == true
    val loading = values["loading"] == true
    /// In milliseconds.
    val position = (values["position"] as? Number)?.toLong() ?: 0
    val duration = (values["duration"] as? Number)?.toLong() ?: 0
    /// 0 to 100, null when it cannot be set from here.
    val volume = (values["volume"] as? Number)?.toInt()
    val previous = values["previous"] == true
    val next = values["next"] == true
    /// The phone sends the video itself, so it has to stay awake for it.
    val cast = values["cast"] == true

    fun metadata(art: Bitmap?): MediaMetadata.Builder = MediaMetadata.Builder()
        .putString(MediaMetadata.METADATA_KEY_TITLE, title)
        .putString(MediaMetadata.METADATA_KEY_ARTIST, text)
        .putLong(MediaMetadata.METADATA_KEY_DURATION, duration)
        .apply { if (art != null) putBitmap(MediaMetadata.METADATA_KEY_ART, art) }

    fun state(): PlaybackState.Builder {
        var can = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_REWIND or PlaybackState.ACTION_FAST_FORWARD or PlaybackState.ACTION_STOP
        if (duration > 0) can = can or PlaybackState.ACTION_SEEK_TO
        if (previous) can = can or PlaybackState.ACTION_SKIP_TO_PREVIOUS
        if (next) can = can or PlaybackState.ACTION_SKIP_TO_NEXT
        return PlaybackState.Builder()
            .setActions(can)
            .setState(
                when {
                    loading -> PlaybackState.STATE_BUFFERING
                    playing -> PlaybackState.STATE_PLAYING
                    else -> PlaybackState.STATE_PAUSED
                },
                position,
                if (playing && !loading) 1f else 0f,
                SystemClock.elapsedRealtime(),
            )
    }
}

/// Hands the buttons of a media session to [press].
internal class SessionButtons(private val press: (String, Long) -> Unit) : MediaSession.Callback() {
    override fun onPlay() = press("play", 0)
    override fun onPause() = press("pause", 0)
    override fun onSkipToNext() = press("next", 0)
    override fun onSkipToPrevious() = press("previous", 0)
    override fun onSeekTo(position: Long) = press("seek_to", position)
    override fun onRewind() = press("back", 0)
    override fun onFastForward() = press("forward", 0)
    override fun onStop() = press("close", 0)
    override fun onCustomAction(action: String, extras: Bundle?) = press(action, 0)
}

/// The app's way to the controls on the lock screen: it says what plays on
/// another screen, and hears which button was pressed.
class PlayingOn(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "otakase/playing")

    init {
        PlayingService.pressed = { action, value ->
            channel.invokeMethod("pressed", mapOf("action" to action, "value" to value))
        }
        channel.setMethodCallHandler { call, result ->
            if (call.method != "show") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            // False when Android did not let it start from the background.
            result.success(PlayingService.show(context, (call.arguments as? Map<*, *>)?.let { PlayingNow(it) }))
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        PlayingService.pressed = null
        PlayingService.show(context, null)
    }
}

/// Holds the controls of what a TV or a cast device plays: on the lock
/// screen, among the notifications, and under the volume buttons.
class PlayingService : Service() {
    private lateinit var session: MediaSession
    private var volume: ScreenVolume? = null
    private var route: ScreenRoute? = null
    private var awake: Awake? = null
    private val picture = NotePicture(640) { now?.let { update(it) } }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = this
        session = MediaSession(this, "otakase")
        session.setCallback(SessionButtons(::press))
        if (Build.VERSION.SDK_INT >= 31) route = ScreenRoute(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val now = now
        if (now == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        intent?.getStringExtra(extraPress)?.let {
            press(it)
            return START_NOT_STICKY
        }
        tell(now)
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(notificationId, notification(now), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(notificationId, notification(now))
            }
        } catch (_: Exception) {
            // Android refused to run in the foreground.
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun press(action: String, value: Long = 0) {
        pressed?.invoke(action, value)
    }

    private fun update(now: PlayingNow) {
        tell(now)
        try {
            getSystemService(NotificationManager::class.java)?.notify(notificationId, notification(now))
        } catch (_: SecurityException) {
            // Notifications are not allowed. The lock screen follows the
            // session.
        }
    }

    /// Hands [now] to the session, which the lock screen draws.
    private fun tell(now: PlayingNow) {
        val art = picture.of(now.picture)
        // Android 11 draws neither the notification's own line about the
        // screen nor its name in the corner.
        val text = if (Build.VERSION.SDK_INT == 30) "${now.text} · ${now.screen}" else now.text
        session.setMetadata(
            now.metadata(art)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, text)
                .putString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST, now.screen)
                .build()
        )
        val state = now.state()
        // From Android 13 on these stand beside play, previous and next, as
        // far as there is room.
        for (button in listOf(back, forward, close)) {
            state.addCustomAction(PlaybackState.CustomAction.Builder(button.action, say(button.label), button.icon).build())
        }
        session.setPlaybackState(state.build())
        follow(now)
        session.isActive = true
        if (now.cast) {
            if (awake == null) awake = Awake(this, "otakase:cast")
        } else {
            awake?.close()
            awake = null
        }
    }

    /// The volume buttons reach the other screen while its controls show.
    private fun follow(now: PlayingNow) {
        if (Build.VERSION.SDK_INT >= 31) route?.show(now.screen)
        val old = volume
        if (old == null || old.settable != (now.volume != null)) {
            val set = { level: Long -> press("volume", level) }
            volume = (if (Build.VERSION.SDK_INT >= 31) ScreenVolume(now.volume, ScreenRoute.id, set) else ScreenVolume(now.volume, set))
                .also { session.setPlaybackToRemote(it) }
        } else if (now.volume != null) {
            old.told(now.volume)
        }
    }

    private class Button(val action: String, val label: Int, val icon: Int)

    private fun notification(now: PlayingNow): Notification {
        val buttons = mutableListOf<Button>()
        if (now.previous) buttons += Button("previous", R.string.player_previous, R.drawable.player_previous)
        buttons += back
        val middle = buttons.size
        buttons += if (now.playing) Button("pause", R.string.player_pause, R.drawable.player_pause)
        else Button("play", R.string.player_play, R.drawable.player_play)
        buttons += forward
        if (now.next) buttons += Button("next", R.string.widget_next, R.drawable.player_next)
        // Android draws five of them.
        if (buttons.size < 5) buttons += close
        val builder = NoteParts.builder(
            this, channelId, R.string.playing_channel, R.string.playing_channel_about,
            NotificationManager.IMPORTANCE_LOW, badge = false,
        )
        for (button in buttons) {
            builder.addAction(
                Notification.Action.Builder(Icon.createWithResource(this, button.icon), say(button.label), intent(button.action)).build()
            )
        }
        return builder
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(middle - 1, middle, middle + 1)
            )
            .setContentTitle(now.title)
            .setContentText(now.text)
            .setSubText(now.screen)
            .setLargeIcon(picture.of(now.picture))
            .setContentIntent(NoteParts.open(this, "playing"))
            .setDeleteIntent(intent("close"))
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(false)
            .setOngoing(now.playing)
            .setOnlyAlertOnce(true)
            .build()
    }

    private fun intent(action: String) = PendingIntent.getService(
        this, action.hashCode(),
        Intent(this, PlayingService::class.java).putExtra(extraPress, action),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    override fun onDestroy() {
        running = null
        if (Build.VERSION.SDK_INT >= 31) route?.close()
        awake?.close()
        picture.close()
        session.isActive = false
        session.release()
        super.onDestroy()
    }

    companion object {
        private const val channelId = "playing"
        private const val notificationId = 4103
        private const val extraPress = "press"

        private val back = Button("back", R.string.player_back, R.drawable.player_back)
        private val forward = Button("forward", R.string.player_forward, R.drawable.player_forward)
        private val close = Button("close", R.string.player_close, R.drawable.player_close)

        private var running: PlayingService? = null
        private var now: PlayingNow? = null
        internal var pressed: ((String, Long) -> Unit)? = null

        internal fun show(context: Context, next: PlayingNow?): Boolean {
            now = next
            val service = running
            return try {
                when {
                    next == null -> context.stopService(Intent(context, PlayingService::class.java))
                    service != null -> service.update(next)
                    // Not startForegroundService, for the reason WorkService
                    // gives.
                    else -> context.startService(Intent(context, PlayingService::class.java))
                }
                true
            } catch (_: Exception) {
                false
            }
        }
    }
}

/// The volume of the other screen, in twentieths. [set] gets a new one from
/// 0 to 100.
private class ScreenVolume : VolumeProvider {
    val settable: Boolean
    private val set: (Long) -> Unit

    constructor(level: Int?, set: (Long) -> Unit) : super(control(level), steps, step(level)) {
        settable = level != null
        this.set = set
    }

    /// With the [route] it belongs to, the controls name that screen.
    @RequiresApi(31)
    constructor(level: Int?, route: String, set: (Long) -> Unit) : super(control(level), steps, step(level), route) {
        settable = level != null
        this.set = set
    }

    fun told(level: Int) {
        if (step(level) != currentVolume) currentVolume = step(level)
    }

    override fun onSetVolumeTo(volume: Int) {
        currentVolume = volume.coerceIn(0, steps)
        set(currentVolume * 100L / steps)
    }

    override fun onAdjustVolume(direction: Int) {
        if (direction != 0) onSetVolumeTo(currentVolume + direction)
    }

    private companion object {
        const val steps = 20
        fun control(level: Int?) = if (level == null) VOLUME_CONTROL_FIXED else VOLUME_CONTROL_ABSOLUTE
        fun step(level: Int?) = Math.round((level ?: 100).coerceIn(0, 100) * steps / 100f)
    }
}
