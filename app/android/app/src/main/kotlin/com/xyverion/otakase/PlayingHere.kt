package com.xyverion.otakase

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// What this TV itself plays, told to Android. Android TV shows it to the
/// phones on the same network, whose buttons come back here.
class PlayingHere(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "otakase/playing_here")
    private val sound = context.getSystemService(AudioManager::class.java)
    private val picture = NotePicture(640) { now?.let { tell(it) } }
    private var session: MediaSession? = null
    private var now: PlayingNow? = null
    private var focus: AudioFocusRequest? = null

    private val focusChanged = AudioManager.OnAudioFocusChangeListener {
        if (it == AudioManager.AUDIOFOCUS_LOSS) {
            focused = false
            press("pause")
        }
    }
    private var focused = false

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "show") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            show((call.arguments as? Map<*, *>)?.let { PlayingNow(it) })
            result.success(null)
        }
    }

    private fun press(action: String, value: Long = 0) {
        channel.invokeMethod("pressed", mapOf("action" to action, "value" to value))
    }

    private fun show(next: PlayingNow?) {
        now = next
        if (next == null) {
            session?.run {
                isActive = false
                release()
            }
            session = null
            letGo()
            return
        }
        if (next.playing) hold()
        tell(next)
    }

    private fun tell(now: PlayingNow) {
        val session = session ?: MediaSession(context, "otakase").also {
            // Android before 8 asks for them.
            @Suppress("DEPRECATION")
            it.setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)
            it.setPlaybackToLocal(attributes)
            it.setCallback(SessionButtons(::press))
            it.setSessionActivity(
                PendingIntent.getActivity(
                    context, 0,
                    Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_IMMUTABLE,
                )
            )
            session = it
        }
        val details = now.metadata(picture.of(now.picture))
            .putString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE, now.title)
            .putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE, now.text)
        // Phones fetch the picture by its address.
        if (now.picture.startsWith("https://")) {
            details.putString(MediaMetadata.METADATA_KEY_ART_URI, now.picture)
                .putString(MediaMetadata.METADATA_KEY_DISPLAY_ICON_URI, now.picture)
        }
        session.setMetadata(details.build())
        session.setPlaybackState(now.state().build())
        // Last: Android TV reads a session once as it turns active, and leaves
        // out one that has no state yet.
        if (!session.isActive) session.isActive = true
    }

    /// Tells Android that the sound is this app's, so others go quiet.
    private fun hold() {
        if (focused) return
        val answer = if (Build.VERSION.SDK_INT >= 26) {
            val request = focus ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attributes)
                .setOnAudioFocusChangeListener(focusChanged)
                .build().also { focus = it }
            sound?.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            sound?.requestAudioFocus(focusChanged, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
        focused = answer == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun letGo() {
        if (!focused) return
        focused = false
        if (Build.VERSION.SDK_INT >= 26) {
            focus?.let { sound?.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            sound?.abandonAudioFocus(focusChanged)
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        show(null)
        picture.close()
    }

    private companion object {
        val attributes: AudioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
            .build()
    }
}
