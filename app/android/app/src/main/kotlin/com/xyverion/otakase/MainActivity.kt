package com.xyverion.otakase

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.IntentFilter
import android.content.res.Configuration
import android.media.AudioManager
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import android.text.format.DateFormat
import android.view.WindowInsets
import android.view.WindowInsetsController
import io.flutter.plugin.common.EventChannel
import android.speech.RecognizerIntent
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import com.xyverion.otakase.car.CarPlayer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.MethodChannel
import java.net.NetworkInterface
import java.util.concurrent.Executors

/** The Wi-Fi or Ethernet this device is on, also while mobile data is on. */
internal fun localNetwork(connectivity: ConnectivityManager): Network? {
    @Suppress("DEPRECATION")
    val networks = connectivity.allNetworks.toList()
    return networks.sortedBy { if (it == connectivity.activeNetwork) 0 else 1 }.firstOrNull { network ->
        val caps = connectivity.getNetworkCapabilities(network) ?: return@firstOrNull false
        caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
    }
}

class MainActivity : FlutterActivity() {
    private var appUpdates: AppUpdates? = null
    private var tvInstall: TvInstall? = null
    private var smallWindow: SmallWindow? = null
    private var playingOn: PlayingOn? = null
    private var playingHere: PlayingHere? = null
    private var phoneCalls: PhoneCalls? = null
    private var screenReader: ScreenReader? = null
    private var sounds: Sounds? = null
    private var deviceChannel: MethodChannel? = null
    private var statusEvents: EventChannel.EventSink? = null
    private var statusReceiver: BroadcastReceiver? = null
    private var pendingLogin: String? = null
    private var pendingRemote: String? = null
    private var pendingLink: String? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var workNote: WorkNote? = null
    /** The otakase:// link an intent carries, when it is for one of [hosts]. */
    private fun appUri(intent: Intent?, vararg hosts: String): String? {
        // Reopened from the recent apps list: that link was opened long ago.
        if (intent == null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        return intent.data?.takeIf { it.scheme == "otakase" && it.host in hosts }?.toString()
    }
    private fun remoteUri(intent: Intent?) = appUri(intent, "remote")
    // Tracker logins and Otakase account sign-ins share one route.
    private fun loginUri(intent: Intent?) = appUri(intent, "login", "account")
    // Shows and watch parties opened from the Discord.
    private fun linkUri(intent: Intent?) = appUri(intent, "play", "party", "friend")
    /// Answers with what [work] gives, which may take a while.
    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) = workers.execute {
        try {
            val answer = work()
            main.post { if (!detached) result.success(answer) }
        } catch (e: Exception) {
            main.post { if (!detached) result.error("failed", e.toString(), null) }
        }
    }

    // The interface this device is on at home, as {name, index}. Android 11
    // and later hide the interface list from the Go core, which needs it to
    // search for Chromecasts.
    private fun localInterface(): Map<String, Any>? {
        val connectivity = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return null
        return try {
            val local = localNetwork(connectivity) ?: return null
            val name = connectivity.getLinkProperties(local)?.interfaceName ?: return null
            val index = NetworkInterface.getByName(name)?.index ?: return null
            if (index <= 0) null else mapOf("name" to name, "index" to index)
        } catch (_: Exception) {
            null
        }
    }

    /** Media volume 0..100, or -1 when the device's volume is fixed. */
    private fun systemVolume(): Int {
        val audio = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return -1
        if (audio.isVolumeFixed) return -1
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        if (max <= 0) return -1
        return Math.round(audio.getStreamVolume(AudioManager.STREAM_MUSIC) * 100f / max)
    }

    /** Sets the media volume from a phone remote, showing the TV's own bar. */
    private fun setSystemVolume(level: Int) {
        val audio = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        if (audio.isVolumeFixed) return
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        if (max <= 0) return
        val index = Math.round(level.coerceIn(0, 100) * max / 100f)
        volumeHandler.removeCallbacks(volumeStep)
        try {
            audio.setStreamVolume(AudioManager.STREAM_MUSIC, index, AudioManager.FLAG_SHOW_UI)
        } catch (_: SecurityException) {
            // Do Not Disturb can refuse volume changes.
            return
        }
        // Some TVs, mostly with sound going to a sound bar or receiver over
        // HDMI, take a set level as one press of the volume key. Step the
        // rest of the way, watching that each press still moves it.
        volumeTarget = index
        volumeLast = -1
        volumeStill = 0
        volumeSteps = 0
        volumeUp = 0
        volumeHandler.postDelayed(volumeStep, 200)
    }

    private val volumeHandler = Handler(Looper.getMainLooper())
    private var volumeTarget = -1
    private var volumeLast = -1
    private var volumeStill = 0
    private var volumeSteps = 0
    private var volumeUp = 0

    private val volumeStep: Runnable = object : Runnable {
        override fun run() {
            val audio = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            val now = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
            if (now == volumeTarget || volumeSteps >= 150) return
            val up = if (now < volumeTarget) 1 else -1
            // Passed the level (steps bigger than one): stop instead of
            // swinging around it.
            if (volumeUp != 0 && up != volumeUp) return
            volumeUp = up
            if (now == volumeLast) {
                // Presses no longer move it: this TV can't go further.
                if (++volumeStill >= 4) return
            } else {
                volumeStill = 0
            }
            volumeLast = now
            volumeSteps++
            try {
                audio.adjustStreamVolume(
                    AudioManager.STREAM_MUSIC,
                    if (up > 0) AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER,
                    AudioManager.FLAG_SHOW_UI,
                )
            } catch (_: SecurityException) {
                return
            }
            volumeHandler.postDelayed(this, 120)
        }
    }

    /** The name people gave this phone or TV in its settings, else its maker and model. */
    private fun deviceName(): String {
        val named = try {
            android.provider.Settings.Global.getString(contentResolver, "device_name")
        } catch (_: Exception) { null }
        if (!named.isNullOrBlank() && !buildName(named.trim())) return named.trim()
        val maker = Build.MANUFACTURER.orEmpty().replaceFirstChar { it.uppercase() }
        val model = Build.MODEL.orEmpty()
        val made = if (model.startsWith(maker, ignoreCase = true)) model else "$maker $model".trim()
        if (made.isNotBlank() && !buildName(model)) return made
        // A build code such as sdk_google_atv64_x86_64 means nothing to people.
        return if (packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)) "Android TV" else "Android phone"
    }

    private fun buildName(name: String) = name.contains('_') && !name.contains(' ')

    private fun deviceStatus(): Map<String, Any> {
        val battery = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
        val state = battery?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val values = mutableMapOf<String, Any>(
            "use24Hour" to DateFormat.is24HourFormat(this),
            "voiceAvailable" to (Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).resolveActivity(packageManager) != null)
        )
        if (level >= 0 && scale > 0) {
            values["battery"] = (level * 100 / scale).coerceIn(0, 100)
            values["charging"] = state == BatteryManager.BATTERY_STATUS_CHARGING || state == BatteryManager.BATTERY_STATUS_FULL
        }
        return values
    }
    // How Flutter draws the app, from the Screen drawing setting, which the
    // app saves as flutter.Renderer. It applies from the next start. TVs
    // default to Skia: several TV graphics chips flicker and ghost the
    // whole screen with Impeller.
    override fun getFlutterShellArgs(): FlutterShellArgs {
        val args = super.getFlutterShellArgs()
        drawing(this).forEach(args::add)
        return args
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        CrashReports.install(this)
        // Draw under the camera cutout too. Without this Android leaves a
        // black strip on the cutout side, most visibly in the landscape
        // player; Flutter keeps content out of it through its safe area.
        if (Build.VERSION.SDK_INT >= 28) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        NightPacking.makeWay()
        super.onCreate(savedInstanceState)
        // With a remote or keyboard Android frames the whole app in green.
        if (Build.VERSION.SDK_INT >= 26) {
            findViewById<View>(FLUTTER_VIEW_ID)?.defaultFocusHighlightEnabled = false
        }
        UpdateDone.clear(this)
    }
    private var pendingPage: String? = null

    /// The page a pressed notification or widget opens. Taken out of the intent, so
    /// turning the phone does not open it again.
    private fun noticePage(intent: Intent?): String? {
        if (intent?.action != "com.xyverion.otakase.NOTICE") return null
        // Reopened from the recent apps list: that press was long ago.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        val page = intent.getStringExtra("page")
        intent.removeExtra("page")
        if (page?.startsWith("episode:") == true) page.split(":").getOrNull(2)?.toIntOrNull()?.let { EpisodeAlerts.clear(this, it) }
        return page
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        noticePage(intent)?.let { page ->
            pendingPage = page
            deviceChannel?.invokeMethod("open", page, object : MethodChannel.Result {
                override fun success(result: Any?) { pendingPage = null }
                override fun error(code: String, message: String?, details: Any?) { pendingPage = null }
                // No profile is open yet: the page waits until one asks.
                override fun notImplemented() {}
            })
        }
        linkUri(intent)?.let { uri ->
            pendingLink = uri
            deviceChannel?.invokeMethod("link", null)
            intent.data = null
        }
        remoteUri(intent)?.let { uri ->
            pendingRemote = uri
            deviceChannel?.invokeMethod("remote", uri)
            intent.data = null
        }
        loginUri(intent)?.let { uri ->
            if (deviceChannel != null) deviceChannel!!.invokeMethod("login", uri)
            else pendingLogin = uri
            intent.data = null
        }
    }
    override fun onResume() {
        super.onResume()
        inFront = true
        if (Build.VERSION.SDK_INT >= 30) {
            window.insetsController?.apply {
                hide(WindowInsets.Type.statusBars())
                systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        }
        statusEvents?.success(deviceStatus())
        screenReader?.tell()
    }

    override fun onPause() {
        inFront = false
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        val context = applicationContext
        if (!detached) workers.execute { CoverWallpaper.turn(context) }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        smallWindow?.leaving()
    }

    override fun onPictureInPictureModeChanged(small: Boolean, config: Configuration) {
        super.onPictureInPictureModeChanged(small, config)
        smallWindow?.changed(small)
    }

    private var core: CoreChannel? = null
    private val workers = Executors.newFixedThreadPool(4)
    private val main = Handler(Looper.getMainLooper())
    private var detached = false
    private var voiceResult: MethodChannel.Result? = null
    private val voiceRequest = 3101

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        detached = false
        NightPacking.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        appUpdates = AppUpdates(this, flutterEngine.dartExecutor.binaryMessenger)
        tvInstall = TvInstall(this, flutterEngine.dartExecutor.binaryMessenger)
        smallWindow = SmallWindow(this, flutterEngine.dartExecutor.binaryMessenger)
        WorkService.pressed = { deviceChannel?.invokeMethod("open", "downloads:$it") }
        playingOn = PlayingOn(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        playingHere = PlayingHere(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        phoneCalls = PhoneCalls(this, flutterEngine.dartExecutor.binaryMessenger)
        screenReader = ScreenReader(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        CarPlayer.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        pendingLogin = pendingLogin ?: loginUri(intent)
        pendingRemote = pendingRemote ?: remoteUri(intent)
        pendingLink = pendingLink ?: linkUri(intent)
        intent.data = null
        pendingPage = pendingPage ?: noticePage(intent)
        deviceChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "otakase/device")
        deviceChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "initialLogin" -> { result.success(pendingLogin); pendingLogin = null }
                "initialRemote" -> { result.success(pendingRemote); pendingRemote = null }
                "leave" -> { result.success(true); finishAndRemoveTask() }
                "takeLink" -> { result.success(pendingLink); pendingLink = null }
                "initialPage" -> { result.success(pendingPage); pendingPage = null }
                "localDiscovery" -> try {
                    if (call.arguments == true && multicastLock == null) {
                        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        multicastLock = wifi.createMulticastLock("otakase-discovery").apply { setReferenceCounted(false); acquire() }
                    } else if (call.arguments != true) {
                        multicastLock?.let { if (it.isHeld) it.release() }
                        multicastLock = null
                    }
                    result.success(if (call.arguments == true) localInterface() else null)
                } catch (_: Exception) { result.error("unavailable", "Local discovery unavailable", null) }
                "episodeAlerts" -> {
                    val on = call.argument<Boolean>("on") == true
                    @Suppress("UNCHECKED_CAST")
                    val shows = call.argument<List<Map<String, Any?>>>("shows") ?: emptyList()
                    if (on && Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 47614)
                    }
                    EpisodeAlerts.update(
                        applicationContext, on,
                        tv = call.argument<Boolean>("tv") == true,
                        stills = call.argument<Boolean>("stills") == true,
                        shows = shows,
                    )
                    result.success(null)
                }
                "episodesShown" -> {
                    @Suppress("UNCHECKED_CAST")
                    val episodes = call.arguments as? Map<Int, Int> ?: emptyMap()
                    // One that came while nobody looks still needs Android's.
                    if (inFront) EpisodeAlerts.shown(applicationContext, episodes)
                    result.success(null)
                }
                "widgets" -> {
                    HomeWidgets.update(applicationContext, call.arguments as Map<*, *>)
                    result.success(null)
                }
                "wallpaperState" -> inBackground(result) { CoverWallpaper.state(applicationContext) }
                "wallpaperPicture" -> inBackground(result) {
                    CoverWallpaper.picture(
                        applicationContext,
                        call.argument<String>("name")!!,
                        call.argument<Int>("width")!!,
                        call.argument<Int>("height")!!,
                        call.argument<ByteArray>("pixels")!!,
                    )
                    null
                }
                "wallpaperPlan" -> inBackground(result) {
                    CoverWallpaper.plan(
                        applicationContext,
                        call.argument<List<Map<String, Any?>>>("turns")!!,
                        now = call.argument<Boolean>("now") == true,
                    )
                }
                "wallpaperStop" -> inBackground(result) { CoverWallpaper.stop(applicationContext); null }
                "wallpaperPick" -> {
                    try {
                        startActivity(Intent.createChooser(Intent(Intent.ACTION_SET_WALLPAPER), null))
                    } catch (_: ActivityNotFoundException) {
                    }
                    result.success(null)
                }
                "notices" -> {
                    val on = call.argument<Boolean>("on") == true
                    val updates = call.argument<Boolean>("updates") == true
                    val dev = call.argument<Boolean>("dev") == true
                    val list = call.argument<String>("list") ?: "{}"
                    workers.execute {
                        // The background job or the next check tries again.
                        val problem = try { Notices.update(applicationContext, on, updates, dev, list) } catch (e: Exception) { e.toString() }
                        main.post { if (!detached) result.success(problem) }
                    }
                }
                "door" -> workers.execute {
                    try {
                        val door = Door.address(applicationContext)
                        main.post { if (!detached) result.success(door) }
                    } catch (e: Exception) {
                        main.post { if (!detached) result.error("door", e.message ?: e.toString(), null) }
                    }
                }
                "noticePermission" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 47615)
                    }
                    result.success(null)
                }
                "crashReport" -> workers.execute {
                    val report = try { CrashReports.read(applicationContext) } catch (_: Exception) { null }
                    main.post { if (!detached) result.success(report) }
                }
                "clearCrashReport" -> {
                    CrashReports.clear(applicationContext)
                    result.success(null)
                }
                "status" -> result.success(deviceStatus())
                "deviceName" -> result.success(deviceName())
                "systemVolume" -> result.success(systemVolume())
                "setSystemVolume" -> {
                    setSystemVolume(call.argument<Int>("level") ?: 100)
                    result.success(systemVolume())
                }
                "sound" -> {
                    call.argument<String>("asset")?.let { asset ->
                        val volume = call.argument<Double>("volume") ?: 1.0
                        (sounds ?: Sounds(applicationContext).also { sounds = it })
                            .play(asset, volume.toFloat())
                    }
                    result.success(null)
                }
                // The camera reads the code on a TV and opens its link.
                "openCamera" -> result.success(
                    try {
                        startActivity(Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA))
                        true
                    } catch (_: ActivityNotFoundException) {
                        false
                    } catch (_: SecurityException) {
                        false
                    },
                )
                "keepAwake" -> {
                    keepAwake(
                        call.argument<Boolean>("screen") == true,
                        call.argument<Map<*, *>>("work")?.let { WorkNote(it) },
                    )
                    result.success(null)
                }
                "pausedDownloads" -> {
                    WorkService.paused(this, (call.arguments as? Map<*, *>)?.let { WorkNote(it) })
                    result.success(null)
                }
                "sharePicture", "savePicture" -> {
                    val png = call.argument<ByteArray>("png")
                    val name = call.argument<String>("name")
                    if (png == null || name == null) result.error("invalid_request", "Picture required", null)
                    else workers.execute {
                        try {
                            if (call.method == "savePicture") {
                                val saved = Pictures.save(applicationContext, name, png)
                                main.post { if (!detached) result.success(saved) }
                            } else {
                                val sheet = Pictures.share(applicationContext, name, png)
                                main.post {
                                    if (!detached) {
                                        try {
                                            startActivity(sheet)
                                            result.success(null)
                                        } catch (_: ActivityNotFoundException) {
                                            // Some TVs have no share sheet.
                                            result.error("unavailable", "Nothing to share with", null)
                                        }
                                    }
                                }
                            }
                        } catch (_: Exception) {
                            main.post { if (!detached) result.error("unavailable", "Picture not written", null) }
                        }
                    }
                }
                "shareText" -> {
                    val text = call.argument<String>("text")
                    if (text == null) result.error("invalid_request", "Text required", null)
                    else {
                        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
                        startActivity(Intent.createChooser(send, null))
                        result.success(null)
                    }
                }
                "launchUri" -> try {
                    val uri = android.net.Uri.parse(call.arguments as String)
                    require(uri.scheme == "https" && uri.host in listOf("anilist.co", "myanimelist.net", "otakase.com", "account.otakase.com", "otakase.xyverion.com", "bot.xyverion.com", "discord.com", "discord.gg", "trakt.tv", "auth.trakt.tv"))
                    startActivity(Intent(Intent.ACTION_VIEW, uri))
                    result.success(null)
                } catch (_: Exception) { result.error("unavailable", "Browser unavailable", null) }
                else -> result.notImplemented()
            }
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "otakase/status").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                statusEvents = events
                statusReceiver = object : BroadcastReceiver() {
                    override fun onReceive(context: Context?, intent: Intent?) { events.success(deviceStatus()) }
                }
                val filter = IntentFilter().apply {
                    addAction(Intent.ACTION_BATTERY_CHANGED)
                    addAction(Intent.ACTION_TIME_CHANGED)
                    addAction(Intent.ACTION_TIMEZONE_CHANGED)
                }
                if (Build.VERSION.SDK_INT >= 33) registerReceiver(statusReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
                else registerReceiver(statusReceiver, filter)
                events.success(deviceStatus())
            }
            override fun onCancel(arguments: Any?) {
                statusReceiver?.let { unregisterReceiver(it) }
                statusReceiver = null
                statusEvents = null
            }
        })
        core = CoreChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger) { call, result ->
            if (call.method != "voiceSearch") result.notImplemented()
            else if (voiceResult != null) result.error("busy", "Voice search already open", null)
            else try {
                voiceResult = result
                startActivityForResult(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_PROMPT, call.arguments as? String ?: "Search Otakase")
                }, voiceRequest)
            } catch (_: Exception) {
                voiceResult = null
                result.error("unavailable", "Voice search unavailable", null)
            }
        }
    }

    /// [screen] keeps the display on while the app is in front. Its own view
    /// flag, so the player's keep-awake while a video plays stays separate.
    /// [work] is about background work (downloads) that must go on after the
    /// screen turns off; null when there is none.
    private fun keepAwake(screen: Boolean, work: WorkNote?) {
        window.decorView.keepScreenOn = screen
        if (work == workNote) return
        try {
            if (work == null) WorkService.stop(this) else WorkService.start(this, work)
            workNote = work
        } catch (_: Exception) {
            // Android blocks starting it from the background; the next
            // change while the app is open tries again.
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == voiceRequest) {
            voiceResult?.success(if (resultCode == Activity.RESULT_OK)
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null)
            voiceResult = null
        }
        tvInstall?.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        phoneCalls?.answered(requestCode)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        appUpdates?.close()
        smallWindow?.close()
        smallWindow = null
        playingOn?.close()
        playingOn = null
        playingHere?.close()
        playingHere = null
        phoneCalls?.close()
        phoneCalls = null
        screenReader?.close()
        screenReader = null
        sounds?.close()
        sounds = null
        CarPlayer.detach(flutterEngine.dartExecutor.binaryMessenger)
        appUpdates = null
        tvInstall?.close()
        tvInstall = null
        multicastLock?.let { if (it.isHeld) it.release() }
        multicastLock = null
        // Downloads run in the core, which closes with the app.
        if (workNote != null) WorkService.stop(this)
        workNote = null
        WorkService.pressed = null
        voiceResult?.success(null)
        voiceResult = null
        detached = true
        statusReceiver?.let { unregisterReceiver(it) }
        statusReceiver = null
        statusEvents = null
        deviceChannel?.setMethodCallHandler(null)
        deviceChannel = null
        NightPacking.detach()
        core?.close()
        core = null
        workers.shutdown()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        /** Whether the app is on the screen. A small window over other apps does not count. */
        @Volatile var inFront = false
            private set

        /** What the engine starts with, from the Screen drawing setting. */
        fun drawing(context: Context): List<String> {
            val saved = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.Renderer", null)
            return when (saved?.takeIf { it != "auto" } ?: if (CoreChannel.isTV(context)) "skia" else "impeller") {
                "skia" -> listOf("--enable-impeller=false")
                "opengl" -> listOf("--impeller-backend=opengles")
                else -> emptyList()
            }
        }
    }
}
