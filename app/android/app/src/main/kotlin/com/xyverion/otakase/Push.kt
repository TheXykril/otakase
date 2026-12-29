package com.xyverion.otakase

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Bundle
import org.json.JSONObject

/// Google's push service, which wakes this phone when there is news while the
/// app is closed. A push is empty: [Notices] asks the account server then, as
/// it does by itself now and then for phones without the service.
///
/// The Google services on the phone are asked directly for an address (a Web
/// Push one, for the key of our own server), so the app needs no Google
/// library and no Firebase project. UnifiedPush's embedded distributor does it
/// the same way: https://codeberg.org/UnifiedPush/android-embedded_fcm_distributor
/// Its version 3.0 asked with a broadcast, which newer services leave without
/// an answer. [GoogleServices] talks to them as version 3.1 does.
internal object Push {
    private const val prefsName = "otakase_push"
    private const val name = "news"
    private const val minute = 60 * 1000L
    private const val week = 7 * 24 * 60 * minute

    private fun prefs(context: Context) = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    /// Whether the server has the address of this phone.
    fun works(context: Context): Boolean = prefs(context).getLong("told", 0) > 0

    /// Gives the server this phone's address, again every week and when a
    /// switch changed, or takes it back. Needs a thread that may wait. Says
    /// what went wrong, for the app's log.
    @Synchronized
    fun keep(context: Context, on: Boolean, updates: Boolean, dev: Boolean): String? {
        val prefs = prefs(context)
        val now = System.currentTimeMillis()
        val address = prefs.getString("address", null)
        val allowed = context.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true
        if (!on || !allowed) {
            if (address == null) return null
            val gone = AccountServer.ask("/v1/push", JSONObject().put("address", address).put("off", true))
            // Tried again at the next chance.
            if (gone?.first == 200) prefs.edit().clear().apply()
            return null
        }
        if (!GoogleServices.here(context)) return null
        val wants = "$updates $dev"
        val told = prefs.getLong("told", 0)
        if (told > 0 && prefs.getString("wants", null) == wants && now - told in 0 until week) return null
        prefs.edit().putBoolean("updates", updates).putBoolean("dev", dev).apply()
        if (now - prefs.getLong("failed", 0) in 0 until 10 * minute) return null
        val problem = try {
            register(context)
        } catch (e: Exception) {
            e.toString()
        }
        if (problem != null) prefs.edit().putLong("failed", now).apply()
        return problem
    }

    private fun register(context: Context): String? {
        val prefs = prefs(context)
        val answer = AccountServer.ask("/v1/push") ?: return "the server does not answer"
        if (answer.first != 200) return "the server says ${answer.first} to the key"
        val key = JSONObject(answer.second).getString("key")
        if (prefs.getString("address", null) != null && prefs.getString("key", null) == key) return tell(context)
        prefs.edit().remove("address").remove("told").putString("key", key).apply()
        val given = ask(context, name, key)
        val id = given.getString("registration_id") ?: return "Google gives no address: ${given.getString("error")}"
        return answered(context, id)
    }

    /// Asks Google for an address for the server's [key]. Pushes to it come with
    /// [name], so that each kind has its own.
    fun ask(context: Context, name: String, key: String): Bundle =
        GoogleServices.ask(context, GoogleServices.register, Bundle().apply {
            putString("scope", "GCM")
            putString("sender", key)
            putString("subscription", key)
            putString("X-subscription", key)
            putString("subtype", "wp:$name")
            putString("X-subtype", "wp:$name")
            putString("kid", "0:$name")
        })

    /// Google's answer is "0:news:<address>", and the address has colons too.
    fun answered(context: Context, answer: String): String? {
        val address = addressIn(answer) ?: return "Google's answer has no address"
        prefs(context).edit().putString("address", address).remove("told").apply()
        return tell(context)
    }

    fun addressIn(answer: String, name: String = this.name): String? {
        val parts = answer.split(":", limit = 3)
        return parts.getOrNull(2)?.takeIf { parts[1] == name && it.isNotEmpty() }
    }

    private fun tell(context: Context): String? {
        val prefs = prefs(context)
        val updates = prefs.getBoolean("updates", false)
        val dev = prefs.getBoolean("dev", false)
        val answer = AccountServer.ask(
            "/v1/push",
            JSONObject().put("address", prefs.getString("address", null) ?: return null)
                .put("key", prefs.getString("key", null) ?: return null)
                .put("updates", updates).put("dev", dev),
        ) ?: return "the server does not answer"
        when (answer.first) {
            200 -> prefs.edit().putLong("told", System.currentTimeMillis()).putString("wants", "$updates $dev").apply()
            // The server has another key by now: start anew.
            409 -> prefs.edit().clear().apply()
        }
        return if (answer.first == 200) null else "the server says ${answer.first} to the address"
    }

    fun isFor(intent: Intent, name: String = this.name): Boolean = intent.getStringExtra("subtype") == "wp:$name"
}

/// Hears Google's service, and nobody else: the manifest asks for its
/// permission.
class PushReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            "com.google.android.c2dm.intent.RECEIVE" -> {
                if (Push.isFor(intent)) Notices.now(context)
                if (Push.isFor(intent, Door.name)) Door.open(context)
                val message = intent.extras ?: return
                inBackground { GoogleServices.received(context.applicationContext, message) }
            }
            "com.google.android.c2dm.intent.REGISTRATION" -> {
                val answer = intent.getStringExtra("registration_id") ?: return
                inBackground { Push.answered(context.applicationContext, answer) }
            }
        }
    }

    private fun inBackground(work: () -> Unit) {
        val waiting = goAsync()
        Thread {
            try {
                work()
            } catch (_: Exception) {
                // The news is on its way already, and the open app tells the
                // server the address the next time.
            } finally {
                waiting.finish()
            }
        }.start()
    }
}
