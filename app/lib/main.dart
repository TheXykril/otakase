import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core.dart';
import 'data/account.dart';
import 'data/account_center.dart';
import 'data/app_links.dart';
import 'data/app_log.dart';
import 'data/auth.dart';
import 'data/connection.dart';
import 'data/discord.dart' show appVersion;
import 'data/sounds.dart';
import 'data/tv_remote.dart' show localDeviceName;
import 'data/memory.dart';
import 'data/notices.dart' show noticesEnabled;
import 'data/profiles.dart';
import 'data/world.dart';
import 'desktop/desktop_core.dart';
import 'desktop/launcher.dart';
import 'desktop/launcher_playback.dart';
import 'desktop/launcher_toggle.dart';
import 'desktop/link_inbox.dart';
import 'desktop/tiling.dart';
import 'desktop/window_frame.dart';
import 'host.dart';
import 'player/sound_player.dart';
import 'playback/tizen.dart';
import 'services.dart';
import 'ui/rate_prompt.dart';
import 'ui/app_keys.dart';
import 'ui/app_shell.dart';
import 'ui/components.dart';
import 'ui/first_start.dart';
import 'ui/gold_fire.dart';
import 'ui/look_arrival.dart';
import 'ui/night_packing.dart';
import 'ui/small_player.dart';
import 'ui/theme.dart';
import 'ui/profile_chooser.dart';
import 'ui/ruler_editor.dart' show RulerEditor;
import 'ui/screen_reader.dart';
import 'words/words.dart';

Future<void> main([List<String> args = const []]) async {
  // Any web page can open a link, so one never comes with other arguments.
  final link = args.where((a) => a.startsWith('otakase:')).firstOrNull;
  if (link != null) args = const [];
  final binding = WidgetsFlutterBinding.ensureInitialized();
  askContentOnFirstRun = true;
  noticesEnabled = true;
  final reduceMotion =
      binding.platformDispatcher.accessibilityFeatures.disableAnimations;
  final wayland = launcherFadesContent;
  logUncaughtErrors();
  Connection.instance.watch();
  binding.addObserver(LifecycleLog());
  if (Host.tizen) {
    readTizenArguments(args);
  } else {
    MediaKit.ensureInitialized();
  }
  unawaited(MoltenGold.load());
  LauncherToggle? toggle;
  LauncherPlayback? playback;
  String? workspace;
  if (isDesktop) {
    final playerArgument = args.indexOf(LauncherPlayback.argument);
    if (playerArgument >= 0) {
      if (playerArgument + 1 >= args.length) exit(1);
      try {
        playback = await LauncherPlayback.read(args[playerArgument + 1]);
      } on Exception {
        exit(1);
      } on StateError {
        exit(1);
      }
    }
    readDesktopArguments(args);
    if (desktopLauncher.value) {
      try {
        toggle = await LauncherToggle.open(
          await getApplicationSupportDirectory(),
        );
        if (toggle == null) exit(0);
      } on FileSystemException {
        // An unavailable settings directory should not prevent opening.
      }
      workspace = await focusedTilerWorkspace();
      await prepareLauncherWindow(fadeContent: wayland);
    } else {
      if (playback == null || playback.opensFullApp) await takeLinks(link);
      await setUpDesktopWindow(
        size: playback == null || playback.opensFullApp
            ? fullAppSize
            : launcherPlayerSize,
      );
      await showDesktopWindow();
    }
    await watchDesktopQuit();
  }
  await openAppLog(launcher: playback != null || desktopLauncher.value);
  final core = LoggedCore();
  final androidTV = !isDesktop && await core.isTV();
  Host.tv = androidTV;
  if (Host.smallDevice) limitImageMemory(tv: androidTV);
  if (androidTV) {
    // Material's own focus colours follow the highlight mode, which starts
    // as touch until a key arrives.
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  }
  final preferences = await SharedPreferences.getInstance();
  Sounds.instance
    ..remember(preferences)
    ..output = isDesktop
        ? SoundPlayer().play
        : Host.android
        ? playOnAndroid
        : null;
  final tokens = platformTokenStore();
  final profiles = ProfileManager(
    preferences: preferences,
    tokens: tokens,
    core: core,
    // Desktop starts from the wide TV layout (shelves, top navigation) and
    // adds mouse and window controls on top.
    isTV: isDesktop || androidTV,
    setsUp: true,
  );
  // Otakase accounts start first, so a sign-in link that opened the app
  // finds them ready.
  try {
    final deviceName = await localDeviceName().catchError((Object _) => null);
    profiles.accounts = AccountCenter(
      profiles: profiles,
      preferences: preferences,
      tokens: tokens,
      device: DeviceInfo(
        name: deviceName == null || deviceName.trim().isEmpty
            ? (androidTV ? 'Android TV' : 'Otakase')
            : deviceName.trim(),
        os: AccountManager.osName(),
        isTV: androidTV,
        version: appVersion,
      ),
    );
    await profiles.accounts!.initialize();
  } catch (caught) {
    logCaught('main', caught);
    /* Accounts are optional: the app works signed out. */
  }
  try {
    await profiles.initialize(playbackProfile: playback?.profileId);
  } catch (e) {
    logCaught('profiles', e);
    profiles.error = errorMessage(e);
  }
  if (!isDesktop) {
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom],
    );
  }
  final app = ProfileHost(
    manager: profiles,
    playback: playback?.opensFullApp == true ? null : playback,
  );
  final ready = isDesktop && desktopLauncher.value && wayland
      ? Completer<void>()
      : null;
  runApp(
    ready == null
        ? app
        : LauncherStartup(
            ready: ready.future,
            reduceMotion: reduceMotion,
            child: app,
          ),
  );
  if (Host.tizen) confirmTizenStart();
  if (isDesktop && desktopLauncher.value) {
    await binding.waitUntilFirstFrameRasterized;
    await revealLauncherWindow(
      reduceMotion: reduceMotion,
      fadeContent: ready != null,
      workspace: workspace,
    );
    ready?.complete();
    if (toggle != null) {
      final owner = toggle;
      desktopLauncher.addListener(() {
        if (!desktopLauncher.value) unawaited(owner.close());
      });
      owner.watch(() async {
        if (!desktopLauncher.value) return;
        if (desktopCloseHook != null) {
          await quitDesktopApp();
        } else {
          await dismissLauncherWindow(
            reduceMotion: reduceMotion,
            fadeContent: wayland,
          );
          await profiles.close().timeout(
            const Duration(seconds: 5),
            onTimeout: () {},
          );
          await closeDesktopWindow();
        }
      });
    }
  }
}

/// Where Android's job by night comes in, without a window.
@pragma('vm:entry-point')
Future<void> packByNight() async {
  WidgetsFlutterBinding.ensureInitialized();
  logUncaughtErrors();
  await openAppLog(launcher: false);
  try {
    await packWhileClosed();
  } catch (e) {
    logCaught('night', e);
  }
  await closedForTheNight();
}

/// Opens [link], the one this process was started for, and those opened
/// later. The app that is already open gets [link] instead when there is one.
Future<void> takeLinks(String? link) async {
  if (Host.macOS) {
    AppLinks.instance.listenOnMac();
    return;
  }
  if (link != null) AppLinks.instance.add(link);
  try {
    final inbox = await LinkInbox.open(
      await getApplicationSupportDirectory(),
      link: link,
    );
    if (inbox != null) {
      inbox.listen(AppLinks.instance.add);
    } else if (link != null) {
      exit(0);
    }
  } on FileSystemException catch (e) {
    logCaught('links', e);
  }
}

/// Starts writing the app log, headed by the app and system it is from.
Future<void> openAppLog({required bool launcher}) async {
  try {
    final support = await getApplicationSupportDirectory();
    AppLog.instance.open(
      Directory('${support.path}${Platform.pathSeparator}logs'),
      name: launcher ? 'launcher' : 'app',
    );
  } catch (e) {
    // The log stays in memory.
    logCaught('main', e);
  }
  appLog(
    'app',
    'started Otakase $appVersion on ${Host.name}, ${Platform.operatingSystemVersion}',
  );
}

final spokenLocales = [for (final l in AppLanguage.values) l.locale];

class ProfileHost extends StatefulWidget {
  const ProfileHost({super.key, required this.manager, this.playback});
  final ProfileManager manager;
  final LauncherPlayback? playback;
  @override
  State<ProfileHost> createState() => _ProfileHostState();
}

class _ProfileHostState extends State<ProfileHost>
    with SingleTickerProviderStateMixin {
  /// The page a profile was picked on goes dark, and the profile comes out of
  /// it.
  late final dark = AnimationController(
    vsync: this,
    duration: KageMotion.slow,
    reverseDuration: KageMotion.hero,
  );

  /// What is on screen. It stays until the next profile is ready, though the
  /// one before is closed by then.
  Widget? shown;

  @override
  void initState() {
    super.initState();
    widget.manager.leave = leave;
    appLanguage.addListener(sayAnew);
  }

  void sayAnew() {
    if (mounted) _drawAnew(context);
  }

  @override
  void dispose() {
    appLanguage.removeListener(sayAnew);
    widget.manager.leave = null;
    dark.dispose();
    unawaited(widget.manager.close());
    super.dispose();
  }

  Future<void> leave() async {
    try {
      await dark.forward().orCancel;
    } on TickerCanceled {
      // The app is closing.
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.manager, desktopLauncher]),
    builder: (context, _) {
      final manager = widget.manager;
      final now = manager.busy
          ? shown ??= page(manager.session)
          : shown = page(manager.session);
      if (!manager.busy && dark.isCompleted) {
        // The first picture of a profile takes the longest. It is there
        // before the light comes back.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && dark.isCompleted) unawaited(dark.reverse());
        });
      }
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            now,
            if (manager.busy && !manager.staying)
              ColoredBox(color: bg, child: PageSkeleton(hero: true)),
            IgnorePointer(
              child: FadeTransition(
                opacity: dark,
                child: ColoredBox(color: bg),
              ),
            ),
          ],
        ),
      );
    },
  );

  /// What [services] has open, or the question whose it should be.
  Widget page(AppServices? services) => services != null
      ? OtakaseApp(
          key: ValueKey(
            'session-${widget.manager.activeId}-${widget.manager.generation}-${desktopLauncher.value}',
          ),
          services: services,
          isTV: widget.manager.isTV,
          playback: widget.playback,
        )
      : AppLayout(
          isTV: widget.manager.isTV,
          child: MaterialApp(
            shortcuts: appShortcuts,
            locale: appLanguage.value.locale,
            supportedLocales: spokenLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            debugShowCheckedModeBanner: false,
            builder: (context, child) => desktopLauncher.value
                ? child!
                : ReadersOnly(
                    child: DesktopFrame(
                      child: widget.manager.isTV
                          ? TVViewport(child: child!)
                          : CutoutInset(child: child!),
                    ),
                  ),
            theme: buildOtakaseTheme(isTV: widget.manager.isTV),
            home: widget.manager.profiles.isEmpty || !widget.manager.initialized
                ? Scaffold(
                    body: SafeArea(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.manager.error ?? tr('Loading profiles'),
                            ),
                            if (widget.manager.error != null)
                              TextButton(
                                onPressed: () async {
                                  try {
                                    await widget.manager.initialize(
                                      playbackProfile:
                                          widget.playback?.profileId,
                                    );
                                  } catch (e) {
                                    logCaught('profiles', e);
                                    widget.manager.error = errorMessage(e);
                                    if (mounted) setState(() {});
                                  }
                                },
                                child: Text(tr('Retry')),
                              ),
                          ],
                        ),
                      ),
                    ),
                  )
                : ProfilesChooser(manager: widget.manager),
          ),
        );
}

class OtakaseApp extends StatefulWidget {
  const OtakaseApp({
    super.key,
    required this.services,
    required this.isTV,
    this.playback,
  });
  final AppServices services;
  final LauncherPlayback? playback;
  final bool isTV;
  @override
  State<OtakaseApp> createState() => _OtakaseAppState();
}

/// Puts every text on screen into the language picked just now or the ruler's
/// words, and everything into their colours. The pages and what they hold stay
/// as they are.
void _drawAnew(BuildContext context) {
  void visit(Element element) {
    element
      ..markNeedsBuild()
      ..visitChildren(visit);
    if (element is RenderObjectElement) element.renderObject.markNeedsPaint();
  }

  context.visitChildElements(visit);
}

class _OtakaseAppState extends State<OtakaseApp> {
  late final ratingPrompt = RatingPrompt(widget.services, isTV: widget.isTV);
  bool _openingFullApp = false;

  /// What the app wears today. The world says so much more that only a change
  /// of look builds everything again.
  AppLook? _look;
  String? _name;

  /// The one the ruler tries here, and when the one of all apps began.
  String? _tried;
  int _began = 0;
  bool _arriving = false;
  World get world => widget.services.world;

  void _dress() {
    if (_arriving) return;
    final trying = world.trying, began = world.lookOn?.from ?? 0;
    // One that was on before comes back without a word.
    final starts = trying != null || (_tried == null && began > _began);
    _tried = trying;
    _began = began;
    final look = AppLook.worn(world), navigator = ratingPrompt.navigator;
    if (look == _look) return;
    // The ruler's own changes to what it wears already come in quietly.
    final same = _name == world.look;
    _name = world.look;
    if (same ||
        look?.name != _name ||
        navigator == null ||
        !starts ||
        !_mayArrive) {
      _wear(look);
    } else {
      unawaited(_arrive(look!, navigator));
    }
  }

  void _wear(AppLook? look) {
    final before = _look?.recipe?.colors, after = look?.recipe?.colors;
    setState(() => _look = look);
    if (mapEquals(before ?? const {}, after ?? const {})) return;
    Palette.now = AppLook.paletteOf(look?.recipe);
    _drawAnew(context);
  }

  /// Not over a video, the launcher, the first questions or the ruler's
  /// editor, which plays one only when asked.
  bool get _mayArrive {
    final services = widget.services, profiles = services.profiles;
    return services.playerStatus == null &&
        widget.playback == null &&
        !desktopLauncher.value &&
        !RulerEditor.taken &&
        profiles?.setupStep(services.profileId) == null;
  }

  Future<void> _arrive(AppLook look, NavigatorState navigator) async {
    _arriving = true;
    await showLookArrival(
      navigator,
      look,
      onCovered: () {
        if (mounted) _wear(look);
      },
    );
    _arriving = false;
    // It may be another one by now.
    if (mounted) _dress();
  }

  @override
  void initState() {
    super.initState();
    _look = AppLook.worn(world);
    Palette.now = AppLook.paletteOf(_look?.recipe);
    _name = world.look;
    _tried = world.trying;
    _began = world.lookOn?.from ?? 0;
    world.addListener(_dress);
  }

  @override
  void dispose() {
    world.removeListener(_dress);
    Palette.now = const Palette();
    super.dispose();
  }

  final pageSounds = PageSounds();

  Future<void> openFullApp() async {
    if (_openingFullApp) return;
    _openingFullApp = true;
    await resizeDesktopWindow(launcher: false);
    desktopLauncher.value = false;
  }

  @override
  Widget build(BuildContext context) {
    return AppLayout(
      isTV: widget.isTV,
      child: MaterialApp(
        title: 'Otakase',
        shortcuts: appShortcuts,
        locale: appLanguage.value.locale,
        supportedLocales: spokenLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        navigatorObservers: [ratingPrompt, pageSounds],
        debugShowCheckedModeBanner: false,
        builder: (context, child) => desktopLauncher.value
            ? child!
            : ReadersOnly(
                child: DesktopFrame(
                  child: widget.isTV
                      ? TVViewport(child: desktopFocusTheme(picture(child!)))
                      : SmallWindowCover(
                          child: CutoutInset(child: picture(child!)),
                        ),
                ),
              ),
        // Built once: switching between touch, mouse and keys no longer
        // rebuilds the whole app.
        theme: buildOtakaseTheme(isTV: widget.isTV, look: _look),
        themeAnimationDuration: KageMotion.hero,
        home: widget.playback != null
            ? LauncherPlayerWindow(
                request: widget.playback!,
                services: widget.services,
              )
            : desktopLauncher.value
            ? LauncherPage(services: widget.services, onOpenApp: openFullApp)
            : home(widget.services),
      ),
    );
  }

  Widget picture(Widget app) => RepaintBoundary(key: appPicture, child: app);

  /// The app, or the questions its profile still has to answer first.
  Widget home(AppServices services) {
    final app = AppShell(services: services, isTV: widget.isTV);
    final profiles = services.profiles;
    if (profiles == null) return app;
    return ListenableBuilder(
      listenable: profiles,
      builder: (context, app) => profiles.setupStep(services.profileId) == null
          ? app!
          : SetupPage(services: services, isTV: widget.isTV),
      child: app,
    );
  }
}

/// A mouse click must not leave a focus tint behind on desktop, so the ink
/// focus colour follows the keyboard there. Phone and TV ink shows focus
/// only in remote mode anyway.
Widget desktopFocusTheme(Widget child) => !isDesktop
    ? child
    : ListenableBuilder(
        listenable: FocusRings.instance,
        builder: (context, child) => Theme(
          data: Theme.of(
            context,
          ).copyWith(focusColor: FocusRings.show ? line : Colors.transparent),
          child: child!,
        ),
        child: child,
      );
