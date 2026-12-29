import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_log.dart';
import '../data/continuation.dart';
import '../data/home_widgets.dart';
import '../data/models.dart';
import '../data/wall_pictures.dart';
import '../data/wall_plan.dart';
import '../host.dart';
import '../words/words.dart';
import 'wallpaper_art.dart';

// The phone's wallpaper, made of the shows being watched. Everything is
// painted while the app is open, for a week ahead, and handed to Android with
// the time each picture is for. Android then changes them by itself, see
// CoverWallpaper.kt.

/// The wallpaper as one profile of this phone set it.
class CoverWallpaper extends ChangeNotifier {
  CoverWallpaper._();
  @visibleForTesting
  CoverWallpaper.test();
  static final instance = CoverWallpaper._();

  static const _channel = MethodChannel('otakase/device');
  static const _profileKey = 'Wallpaper.profile',
      _lockKey = 'Wallpaper.lock',
      _homeKey = 'Wallpaper.home',
      _dailyKey = 'Wallpaper.daily';

  /// Raised when the painting changes, so that old pictures are not kept.
  static const _painting = 1;

  /// Tests stand in for an Android phone.
  @visibleForTesting
  static bool? debugPhone;
  static bool get offered => debugPhone ?? (Host.android && !Host.tv);

  /// Finds pictures sharp enough for a whole screen.
  WallPictures art = WallPictures();

  ({List<WallShow> shows, List<WallShow> done}) Function() _read = () =>
      (shows: const [], done: const []);

  /// How long Home has to be quiet first.
  @visibleForTesting
  Duration wait = const Duration(seconds: 5);
  String _profile = '';
  SharedPreferences? _preferences;
  Timer? _timer;
  Future<void> _work = Future.value();
  String _sent = '';

  /// What the profile watches, the last one first, and what it finished last.
  ({List<WallShow> shows, List<WallShow> done}) get shows => _read();

  static WallLook _look(SharedPreferences p, String key) =>
      WallLook.values.asNameMap()[p.getString(key)] ?? WallLook.none;

  bool isOn(SharedPreferences p, String profile) =>
      p.getString(_profileKey) == profile &&
      (_look(p, _lockKey) != WallLook.none ||
          _look(p, _homeKey) != WallLook.none);

  /// What [profile] picked, or what is suggested before it picked anything.
  ({WallLook lock, WallLook home, bool daily}) picked(
    SharedPreferences p,
    String profile,
  ) => isOn(p, profile)
      ? (
          lock: _look(p, _lockKey),
          home: _look(p, _homeKey),
          daily: p.getBool(_dailyKey) ?? false,
        )
      : (lock: WallLook.gold, home: WallLook.kanji, daily: false);

  /// Home hands over what [profile] watches and, the last one first, what it
  /// has [finished]. The [private] ones are on no wallpaper. Until the lists
  /// are here it is not [ready], and what is on the phone stays.
  void offer({
    required SharedPreferences preferences,
    required String profile,
    required Iterable<WidgetShow> watching,
    required Iterable<UpcomingEpisode> next,
    required Iterable<Anime> Function() finished,
    required Set<String> Function() private,
    bool ready = true,
  }) {
    if (!offered) return;
    _profile = profile;
    _preferences = preferences;
    // Sorted out only when somebody looks, not every time Home is built.
    _read = () => _sort(watching, next, finished(), private());
    if (!ready || !isOn(preferences, profile)) return;
    // The lists arrive one after another when the app starts, and Home has
    // better things to do then.
    _timer?.cancel();
    _timer = Timer(wait, () => unawaited(_refresh()));
  }

  static ({List<WallShow> shows, List<WallShow> done}) _sort(
    Iterable<WidgetShow> watching,
    Iterable<UpcomingEpisode> next,
    Iterable<Anime> finished,
    Set<String> private,
  ) {
    // What is for adults never lies open on a phone.
    bool shown(Anime a) => !a.isAdult && !private.contains(a.key);
    final all = <(int, WallShow)>[
      for (final s in watching)
        if (shown(s.entry.anime)) (s.entry.updated, WallShow.of(s)),
      for (final e in next)
        if (shown(e.anime)) (e.updated, WallShow.waiting(e)),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final seen = <String>{};
    return (
      shows: [
        for (final (_, s) in all)
          if (seen.add(s.key)) s,
      ].take(12).toList(),
      done: finished
          .where((a) => shown(a) && seen.add(a.key))
          .take(2)
          .map(WallShow.finished)
          .toList(),
    );
  }

  /// Puts the wallpaper on the phone right away. False when Android refused or
  /// the pictures did not come, and then everything stays as it was.
  Future<bool> set(
    SharedPreferences preferences,
    String profile, {
    required WallLook lock,
    required WallLook home,
    required bool daily,
  }) async {
    _preferences = preferences;
    _profile = profile;
    final before = {
      for (final key in [_profileKey, _lockKey, _homeKey])
        key: preferences.getString(key),
    };
    final daysBefore = preferences.getBool(_dailyKey) ?? false;
    await preferences.setString(_profileKey, profile);
    await preferences.setString(_lockKey, lock.name);
    await preferences.setString(_homeKey, home.name);
    await preferences.setBool(_dailyKey, daily);
    _timer?.cancel();
    final done = await _refresh(now: true);
    if (!done) {
      for (final MapEntry(:key, :value) in before.entries) {
        value == null
            ? await preferences.remove(key)
            : await preferences.setString(key, value);
      }
      await preferences.setBool(_dailyKey, daysBefore);
    }
    notifyListeners();
    return done;
  }

  /// Stops changing it. The last picture stays until the phone's owner picks
  /// another, as Android has nothing to go back to.
  Future<void> stop() async {
    final preferences = _preferences;
    _timer?.cancel();
    await preferences?.remove(_profileKey);
    _sent = '';
    await _ask<void>('wallpaperStop');
    notifyListeners();
  }

  /// Opens the phone's own page of wallpapers.
  Future<void> openPhones() => _ask<void>('wallpaperPick');

  Future<T?> _ask<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (caught) {
      logCaught('wallpaper', caught);
      return null;
    }
  }

  Future<bool> _refresh({bool now = false}) {
    final run = _work.then((_) async {
      try {
        return await _paint(now: now);
      } catch (caught) {
        logCaught('wallpaper', caught);
        return false;
      }
    });
    _work = run;
    return run;
  }

  Future<bool> _paint({required bool now}) async {
    final preferences = _preferences!, profile = _profile;
    if (!isOn(preferences, profile)) return false;
    final picked = this.picked(preferences, profile);
    final time = DateTime.now();
    final (:shows, :done) = _read();
    final sent = jsonEncode([
      profile,
      picked.lock.name,
      picked.home.name,
      picked.daily,
      appLanguage.value.code,
      time.year,
      time.month,
      time.day,
      for (final s in [...shows, ...done]) [s.look, s.episode, s.airingAt],
    ]);
    if (now) _sent = '';
    if (sent == _sent) return true;
    final state = await _ask<Map<Object?, Object?>>('wallpaperState');
    if (state == null || state['allowed'] != true) return false;
    // A wallpaper set by hand since then wins.
    if (!now) {
      for (final (key, taken) in [
        (_lockKey, state['lockTaken']),
        (_homeKey, state['homeTaken']),
      ]) {
        if (taken == true) {
          await preferences.setString(key, WallLook.none.name);
        }
      }
      if (!isOn(preferences, profile)) {
        await stop();
        return false;
      }
    }
    final (:lock, :home, :daily) = this.picked(preferences, profile);
    final size = ui.Size(
      (state['width'] as num).toDouble(),
      (state['height'] as num).toDouble(),
    );
    final here = {...?(state['files'] as List?)?.cast<String>()};
    final turns = <Map<String, Object?>>[];
    final images = <String, WallImages>{};
    var missing = false;
    try {
      days:
      for (final turn in planWallpaper(shows, daily: daily, now: time)) {
        final files = <String, String?>{};
        for (final (name, look, isHome) in [
          ('lock', lock, false),
          ('home', home, true),
        ]) {
          if (look == WallLook.none) continue;
          final scene = WallScene(
            look: look,
            home: isHome,
            turn: turn,
            done: done,
          );
          final file = _name(scene, size);
          files[name] = file;
          if (here.contains(file)) continue;
          // A week of shows at once would be too much for a small phone.
          for (final key in [...images.keys]) {
            if (!scene.needed.any((s) => key == _key(s, scene))) {
              images.remove(key)!.dispose();
            }
          }
          final loaded = <String, WallImages>{
            for (final show in scene.needed)
              show.key: images[_key(show, scene)] ??= await art.load(
                show,
                wide: scene.wide,
              ),
          };
          // Offline, or its server is: no picture is better than one with
          // holes. The next time Home is open it is tried again.
          if (scene.needed.any((s) => s.pictured && loaded[s.key]!.none)) {
            missing = true;
            continue days;
          }
          final bytes = await paintWallpaper(scene, loaded, size);
          await _channel.invokeMethod<void>('wallpaperPicture', {
            'name': file,
            'width': size.width.toInt(),
            'height': size.height.toInt(),
            'pixels': bytes,
          });
          here.add(file);
        }
        turns.add({'at': turn.at.millisecondsSinceEpoch, ...files});
      }
    } finally {
      for (final one in images.values) {
        one.dispose();
      }
    }
    if (turns.isEmpty) return false;
    // The first turn starts now, whenever that is.
    turns.first['at'] = 0;
    final up = await _ask<bool>('wallpaperPlan', {'turns': turns, 'now': now});
    if (up == true) _sent = missing ? '' : sent;
    return up == true;
  }

  static String _key(WallShow show, WallScene scene) =>
      '${show.key} ${scene.wide}';

  static String _name(WallScene scene, ui.Size size) => sha1
      .convert(
        utf8.encode(
          jsonEncode([
            _painting,
            scene.look.name,
            scene.home,
            size.width,
            size.height,
            if (scene.look == WallLook.gold) scene.turn.seed,
            for (final s in scene.needed) s.look,
            if (!scene.home) ...[
              scene.turn.shows.firstOrNull?.title,
              scene.turn.words().$1,
              scene.turn.words().$2,
            ],
          ]),
        ),
      )
      .toString();
}
