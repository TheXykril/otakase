// The bento by night: what comes next in the shows being watched is saved
// while nobody uses the device, and what was seen goes.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_log.dart';
import '../data/auth.dart';
import '../data/bento.dart';
import '../data/bento_kitchen.dart';
import '../data/catalog.dart';
import '../data/steady_client.dart';
import '../data/profiles.dart' show ProfileTokens;
import '../data/store.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../host.dart';
import '../services.dart';
import 'evening_dishes.dart';
import '../words/words.dart';

/// Android's side is NightPacking.kt.
const _channel = MethodChannel('otakase/night');

/// The hour a new night's packing may begin.
const _nightHour = 2;

/// Fills the box of [services] up. Through when everything is saved that can
/// be.
Future<void> packNight(AppServices services) async {
  await services.trakt.load();
  await services.movies.syncIfStale();
  final dishes = await eveningDishes(services, ongoing: true);
  await services.bento.refill((have, room) async {
    final bites = topUp(dishes, have: have, room: room);
    return Future.wait([
      for (final bite in bites)
        if (bite.anime case final anime? when !bite.film)
          services.catalog
              .detail(anime, adult: services.store.adultAllowed)
              .then(bite.withAnime, onError: (Object _) => bite)
        else
          Future.value(bite),
    ]);
  });
}

Object? _saved(SharedPreferences preferences, String key) {
  try {
    return jsonDecode(preferences.getString(key) ?? 'null');
  } on FormatException {
    return null;
  }
}

/// The profiles of this device that want it, by id.
List<String> _wanted(SharedPreferences preferences) {
  final saved = _saved(preferences, 'profiles.v1');
  return [
    if (saved is Map)
      for (final p in saved['profiles'] as List? ?? const [])
        if (p is Map)
          if (p['id'] case final String id)
            if (_saved(preferences, 'profile.$id.settings.v1')
                case final Map settings when settings[nightPackingKey] == true)
              id,
  ];
}

/// Android's job at night, while the app is closed: packs for every profile
/// that wants it.
Future<void> packWhileClosed() async {
  final preferences = await SharedPreferences.getInstance();
  final core = LoggedCore(), tokens = platformTokenStore();
  for (final id in _wanted(preferences)) {
    final client = SteadyClient(LoggedClient('http'));
    final auth = AuthService(
      client: client,
      storage: ProfileTokens(tokens, preferences, id),
    );
    final services = AppServices(
      catalog: Catalog(client: client),
      store: AppStore(preferences, namespace: 'profile.$id.'),
      core: core,
      auth: auth,
      profileId: id,
    );
    appLanguage.value = languageFor(
      preferences,
      services.store.text('Language'),
    );
    try {
      await auth.initialize(platformCallbacks: false);
      await packNight(services);
    } catch (e) {
      logCaught('night', e);
    } finally {
      await services.close();
    }
  }
}

/// Tells Android's job that [packWhileClosed] is through.
Future<void> closedForTheNight() => _channel.invokeMethod<void>('done');

/// Packs by night while the app is open, and keeps Android's job for when it
/// is not.
class NightShift {
  NightShift(this.services) {
    if (!Host.tv) unawaited(_goOn());
    if (Host.android && !Host.tv) {
      services.store.addListener(_tell);
      _tell();
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'pack') throw MissingPluginException();
        return pack();
      });
    } else if (isDesktop) {
      _timer = Timer.periodic(const Duration(minutes: 10), (_) => _hour());
    }
  }
  final AppServices services;
  Timer? _timer;
  bool? _told;
  bool _busy = false;
  static const _lastKey = 'NightPacking.last';

  bool get on => services.store.flag(nightPackingKey);

  /// Goes on with a box that was not done when the app closed.
  Future<void> _goOn() async {
    final kitchen = services.bento, box = kitchen.bento;
    if (box == null ||
        DateTime.now().difference(box.packed) > const Duration(days: 3) ||
        kitchen.left.every((b) => kitchen.stateOf(b) == Packing.ready) ||
        await services.core.metered() ||
        services.closed) {
      return;
    }
    await kitchen.resume();
  }

  void _tell() {
    if (on == _told) return;
    _told = on;
    // What this profile just chose may not be saved yet.
    final wanted =
        on ||
        _wanted(services.store.preferences)
            .any((id) => id != services.profileId);
    unawaited(
      _channel
          .invokeMethod<void>('keep', wanted)
          .then<void>((_) {}, onError: (Object e) => logCaught('night', e)),
    );
  }

  /// False when it has to wait, because something plays.
  Future<bool> pack() async {
    if (!on) return true;
    if (_busy || services.nowPlaying != null) return false;
    _busy = true;
    try {
      await packNight(services);
    } catch (e) {
      logCaught('night', e);
    } finally {
      _busy = false;
    }
    return true;
  }

  /// The night [now] belongs to, by the day it began on.
  static String night(DateTime now) => now
      .subtract(const Duration(hours: _nightHour))
      .toIso8601String()
      .substring(0, 10);

  Future<void> _hour() async {
    final tonight = night(DateTime.now());
    final preferences = services.store.preferences;
    final key = '${services.store.namespace}$_lastKey';
    if (!on || preferences.getString(key) == tonight) return;
    if (await pack()) await preferences.setString(key, tonight);
  }

  void close() {
    _timer?.cancel();
    services.store.removeListener(_tell);
    if (Host.android) _channel.setMethodCallHandler(null);
  }
}
