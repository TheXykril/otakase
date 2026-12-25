package com.xyverion.otakase

import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import java.io.File
import java.io.IOException

/** Pictures the app draws itself, given to the gallery or to another app. */
object Pictures {
    /**
     * Puts [png] in Pictures/Otakase. Before Android 10 that takes a storage
     * permission the app doesn't ask for, so nothing is saved there.
     */
    fun save(context: Context, name: String, png: ByteArray): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        val pictures = context.contentResolver
        val entry = pictures.insert(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Otakase")
            },
        ) ?: throw IOException("no gallery")
        try {
            (pictures.openOutputStream(entry) ?: throw IOException("no gallery")).use { it.write(png) }
        } catch (e: Exception) {
            pictures.delete(entry, null, null)
            throw e
        }
        return true
    }

    /** Android's share sheet for [png]. */
    fun share(context: Context, name: String, png: ByteArray): Intent {
        val file = File(File(context.cacheDir, "pictures").apply { mkdirs() }, File(name).name)
        file.writeBytes(png)
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.updates", file)
        val send = Intent(Intent.ACTION_SEND)
            .setType("image/png")
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        // The sheet reads its preview from here.
        send.clipData = ClipData.newRawUri(null, uri)
        return Intent.createChooser(send, null)
    }
}
