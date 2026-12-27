package com.xyverion.otakase

import android.content.Context
import android.net.wifi.WifiManager
import android.os.PowerManager

/// Keeps the processor and the Wi-Fi going behind a dark screen until it is
/// closed.
internal class Awake(context: Context, name: String) {
    @Suppress("DEPRECATION")
    private val cpu: PowerManager.WakeLock =
        (context.getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, name).apply {
                setReferenceCounted(false)
                // A safety net in case the app never says the work ended.
                acquire(6 * 60 * 60 * 1000L)
            }

    @Suppress("DEPRECATION")
    private val wifi: WifiManager.WifiLock? = try {
        (context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
            .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, name).apply {
                setReferenceCounted(false)
                acquire()
            }
    } catch (_: Exception) {
        null
    }

    fun close() {
        if (cpu.isHeld) cpu.release()
        if (wifi?.isHeld == true) wifi.release()
    }
}
