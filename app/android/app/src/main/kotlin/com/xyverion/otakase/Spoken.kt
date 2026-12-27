package com.xyverion.otakase

import android.content.Context
import android.content.res.Configuration
import java.util.Locale

/// The app's language, which every profile picks for itself. The app keeps the
/// last one it spoke, so a notification or a widget speaks it too while the app
/// is closed. Null before the app was open once: the phone's own language then.
internal fun language(context: Context): String? =
    context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        .getString("flutter.language.last", null)

/// A text from strings.xml in the app's language.
internal fun Context.say(text: Int, vararg names: Any): String {
    val code = language(this) ?: return getString(text, *names)
    val own = Configuration(resources.configuration)
    own.setLocale(Locale.forLanguageTag(code))
    return createConfigurationContext(own).getString(text, *names)
}
