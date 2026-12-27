package com.xyverion.otakase

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool
import android.os.SystemClock
import io.flutter.FlutterInjector
import java.io.IOException

/**
 * Plays the app's short sounds. Each is read the first time it is needed, and
 * then kept.
 */
class Sounds(private val context: Context) {
    private val loaded = HashMap<String, Int>()
    private val ready = HashSet<Int>()
    /** Sounds still being read, since when somebody waits for them, and how loud. */
    private val awaited = HashMap<Int, Pair<Long, Float>>()
    private val pool = SoundPool.Builder()
        .setMaxStreams(5)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        .build()
        .apply {
            setOnLoadCompleteListener { _, id, status ->
                val waiting = awaited.remove(id)
                if (status != 0) return@setOnLoadCompleteListener
                ready.add(id)
                // Too late, it would only confuse.
                if (waiting != null && SystemClock.uptimeMillis() - waiting.first < 250) {
                    start(id, waiting.second)
                }
            }
        }

    fun play(asset: String, volume: Float) {
        val known = loaded[asset]
        if (known != null) {
            if (known in ready) start(known, volume)
            return
        }
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
        try {
            context.assets.openFd(key).use { file ->
                val id = pool.load(file, 1)
                loaded[asset] = id
                awaited[id] = SystemClock.uptimeMillis() to volume
            }
        } catch (_: IOException) {
            // Without its file a sound is left out.
        }
    }

    fun close() = pool.release()

    private fun start(id: Int, volume: Float) {
        pool.play(id, volume, volume, 1, 0, 1f)
    }
}
