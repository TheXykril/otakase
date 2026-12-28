package com.xyverion.otakase

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.accessibility.AccessibilityManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/// Whether someone has this device read out or uses it with switches. Flutter
/// takes every service that looks at the screen for that, also one that only
/// gives a remote's buttons new jobs.
class ScreenReader(private val context: Context, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private val manager = context.getSystemService(AccessibilityManager::class.java)
    private val channel = EventChannel(messenger, "otakase/screen_reader").also { it.setStreamHandler(this) }
    private var events: EventChannel.EventSink? = null
    private val changed = AccessibilityManager.AccessibilityStateChangeListener { tell() }
    private val touchChanged = AccessibilityManager.TouchExplorationStateChangeListener { tell() }
    private val main = Handler(Looper.getMainLooper())
    private val again = Runnable { tell() }

    /// Turning one more service on changes neither of the states above. Android
    /// needs a moment to start it.
    private val listChanged = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean) {
            main.removeCallbacks(again)
            main.postDelayed(again, 2000)
        }
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        events = sink
        manager?.addAccessibilityStateChangeListener(changed)
        manager?.addTouchExplorationStateChangeListener(touchChanged)
        context.contentResolver.registerContentObserver(
            Settings.Secure.getUriFor(Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES), false, listChanged,
        )
        tell()
    }

    override fun onCancel(arguments: Any?) {
        manager?.removeAccessibilityStateChangeListener(changed)
        manager?.removeTouchExplorationStateChangeListener(touchChanged)
        context.contentResolver.unregisterContentObserver(listChanged)
        main.removeCallbacks(again)
        events = null
    }

    fun tell() {
        events?.success(manager == null || manager.isTouchExplorationEnabled || services().any(::reads))
    }

    private fun services() =
        manager?.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK).orEmpty()

    /// Those that answer in every way at once only copied an example.
    private fun reads(service: AccessibilityServiceInfo): Boolean {
        val answers = service.feedbackType
        val aloud = answers and (AccessibilityServiceInfo.FEEDBACK_SPOKEN or AccessibilityServiceInfo.FEEDBACK_BRAILLE) != 0
        return aloud && answers and AccessibilityServiceInfo.FEEDBACK_GENERIC == 0 ||
            service.id.orEmpty().contains("switchaccess", ignoreCase = true)
    }

    fun close() {
        onCancel(null)
        channel.setStreamHandler(null)
    }
}
