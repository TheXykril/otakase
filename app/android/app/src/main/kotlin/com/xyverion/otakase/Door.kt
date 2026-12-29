package com.xyverion.otakase

import android.content.Context
import android.os.PowerManager
import org.json.JSONObject
import java.io.IOException

/// Opens the app on a TV where it is closed, when a phone of the same account
/// wants to play there. The account server rings with an empty push to an
/// address of its own, and the phone then connects as it always does.
internal object Door {
    const val name = "door"

    /// The address to ring at and the server's key it was made for, or null
    /// where a ring could not open the app. Needs a thread that may wait.
    fun address(context: Context): Map<String, String>? {
        if (OverOthers.opens(context) != Allowed.YES || !GoogleServices.here(context)) return null
        val answer = AccountServer.ask("/v1/push") ?: throw IOException("the server does not answer")
        if (answer.first != 200) throw IOException("the server says ${answer.first} to the key")
        val key = JSONObject(answer.second).getString("key")
        val given = Push.ask(context, name, key)
        val address = given.getString("registration_id")?.let { Push.addressIn(it, name) }
            ?: throw IOException("Google gives no address: ${given.getString("error")}")
        return mapOf("address" to address, "key" to key)
    }

    fun open(context: Context) {
        if (MainActivity.inFront || !CoreChannel.isTV(context) || OverOthers.opens(context) != Allowed.YES) return
        wake(context)
        try {
            context.startActivity(OverOthers.door(context))
        } catch (_: Exception) {
            // The phone says that the TV did not come.
        }
    }

    /// A TV that sleeps would open the app behind a dark screen.
    @Suppress("DEPRECATION")
    private fun wake(context: Context) {
        val power = context.getSystemService(PowerManager::class.java) ?: return
        if (power.isInteractive) return
        power.newWakeLock(
            PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP, "otakase:door",
        ).acquire(10_000)
    }
}
