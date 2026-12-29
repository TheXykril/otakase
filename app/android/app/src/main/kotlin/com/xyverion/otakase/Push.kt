package com.xyverion.otakase

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONObject

/// Google's push service, which wakes this phone when there is news while the
/// app is closed. A push is empty: [Notices] asks the account server then, as
/// it does by itself now and then for phones without the service.
///
/// The Google services on the phone are asked directly for an address (a Web
/// Push one, for the key of our own server), so the app needs no Google
/// library and no Firebase project. UnifiedPush's embedded distributor does it
/// the same way: https://codeberg.org/UnifiedPush/android-embedded_fcm_distributor
internal object Push {
    private const val prefsName = "otakase_push"
    private const val google = "com.google.android.gms"
    private const val name = "news"
    private const val hour = 60 * 60 * 1000L
    private const val week = 7 * 24 * hour

    private fun prefs(context: Context) = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    /// Whether the server has the address of this phone.
    fun works(context: Context): Boolean = prefs(context).getLong("told", 0) > 0

    /// Gives the server this phone's address, again every week and when a
    /// switch changed, or takes it back. Needs a thread that may wait.
    @Synchronized
    fun keep(context: Context, on: Boolean, updates: Boolean, dev: Boolean) {
        val prefs = prefs(context)
        val now = System.currentTimeMillis()
        val address = prefs.getString("address", null)
        val allowed = context.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true
        if (!on || !allowed) {
            if (address == null) return
            val gone = AccountServer.ask("/v1/push", JSONObject().put("address", address).put("off", true))
            // Tried again at the next chance.
            if (gone?.first == 200) prefs.edit().clear().apply()
            return
        }
        if (!hasGoogle(context)) return
        val wants = "$updates $dev"
        val told = prefs.getLong("told", 0)
        if (told > 0 && prefs.getString("wants", null) == wants && now - told in 0 until week) return
        prefs.edit().putBoolean("updates", updates).putBoolean("dev", dev).apply()
        // Asked for and not answered yet.
        if (address == null && now - prefs.getLong("asked", 0) in 0 until hour) return
        val answer = AccountServer.ask("/v1/push") ?: return
        if (answer.first != 200) return
        val key = JSONObject(answer.second).optString("key")
        if (key.isEmpty()) return
        if (address != null && prefs.getString("key", null) == key) tell(context) else request(context, key)
    }

    private fun hasGoogle(context: Context): Boolean = try {
        context.packageManager.getApplicationInfo(google, 0).enabled
    } catch (_: Exception) { false }

    /// The answer comes to [PushReceiver].
    private fun request(context: Context, key: String) {
        prefs(context).edit().clear()
            .putBoolean("updates", prefs(context).getBoolean("updates", false))
            .putBoolean("dev", prefs(context).getBoolean("dev", false))
            .putString("key", key).putLong("asked", System.currentTimeMillis()).apply()
        context.sendBroadcast(
            Intent("com.google.iid.TOKEN_REQUEST").setPackage(google)
                .putExtra("scope", "GCM")
                .putExtra("sender", key)
                .putExtra("subscription", key)
                .putExtra("X-subscription", key)
                .putExtra("subtype", "wp:$name")
                .putExtra("X-subtype", "wp:$name")
                .putExtra("kid", "0:$name")
                // Says which app asks.
                .putExtra("app", PendingIntent.getBroadcast(context, 0, Intent(), PendingIntent.FLAG_IMMUTABLE))
        )
    }

    /// Google's answer is "0:news:<address>", and the address has colons too.
    fun answered(context: Context, answer: String) {
        val parts = answer.split(":", limit = 3)
        if (parts.size != 3 || parts[1] != name || parts[2].isEmpty()) return
        prefs(context).edit().putString("address", parts[2]).remove("told").apply()
        tell(context)
    }

    private fun tell(context: Context) {
        val prefs = prefs(context)
        val updates = prefs.getBoolean("updates", false)
        val dev = prefs.getBoolean("dev", false)
        val answer = AccountServer.ask(
            "/v1/push",
            JSONObject().put("address", prefs.getString("address", null) ?: return)
                .put("key", prefs.getString("key", null) ?: return)
                .put("updates", updates).put("dev", dev),
        ) ?: return
        when (answer.first) {
            200 -> prefs.edit().putLong("told", System.currentTimeMillis()).putString("wants", "$updates $dev").apply()
            // The server has another key by now: start anew.
            409 -> prefs.edit().clear().apply()
        }
    }

    fun isOurs(intent: Intent): Boolean = intent.getStringExtra("subtype") == "wp:$name"
}

/// Hears Google's service, and nobody else: the manifest asks for its
/// permission.
class PushReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            "com.google.android.c2dm.intent.RECEIVE" -> if (Push.isOurs(intent)) Notices.now(context)
            "com.google.android.c2dm.intent.REGISTRATION" -> {
                val answer = intent.getStringExtra("registration_id") ?: return
                val waiting = goAsync()
                Thread {
                    try {
                        Push.answered(context.applicationContext, answer)
                    } catch (_: Exception) {
                        // The open app tells the server the next time.
                    } finally {
                        waiting.finish()
                    }
                }.start()
            }
        }
    }
}
