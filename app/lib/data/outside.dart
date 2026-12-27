import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart' show accountHosts;
import 'app_log.dart';
import 'discord.dart' show appVersion;
import 'models.dart';
import 'sky.dart';
import 'world.dart';
import '../words/words.dart';

// The sky outside. The account server says what weather is over this app
// (worker/account/src/sky.js): it takes the place from the connection, or
// from a town that was typed in, and never knows it closer than 50 km. No
// permission is asked for. The app works out the sun by itself, so the hour
// is right without a connection too.

/// A town to have the weather of.
class Town {
  const Town(this.name, this.land, {required this.lat, required this.lon});

  static Town? read(Object? json) => switch (json) {
    {'name': final String name, 'at': [final num lat, final num lon]} => Town(
      name,
      json['land'] as String? ?? '',
      lat: lat.toDouble(),
      lon: lon.toDouble(),
    ),
    _ => null,
  };

  final String name, land;
  final double lat, lon;

  Json toJson() => {
    'name': name,
    'land': land,
    'at': [lat, lon],
  };
}

class Outside extends ChangeNotifier {
  Outside(
    this.preferences,
    this.world, {
    http.Client? client,
    this.hosts = accountHosts,
    this.clock = DateTime.now,
  }) : client = client ?? http.Client() {
    world.addListener(_changed);
  }
  final SharedPreferences preferences;
  final World world;
  final http.Client client;
  final List<String> hosts;
  final DateTime Function() clock;

  static const _offKey = 'Sky.off',
      _townKey = 'Sky.town',
      _lastKey = 'Sky.last';

  /// How often the weather is asked for, how long it is believed, and how
  /// often the sun moves on.
  static const every = Duration(hours: 1),
      believed = Duration(hours: 3),
      step = Duration(minutes: 4);

  /// The last answer, with when it came. Kept for the next start.
  late Json? _last = _kept(_lastKey);
  late Town? _town = Town.read(_kept(_townKey));

  Json? _kept(String key) {
    try {
      final kept = jsonDecode(preferences.getString(key) ?? 'null');
      return kept is Map ? kept.cast<String, dynamic>() : null;
    } catch (caught) {
      logCaught('outside', caught);
      return null;
    }
  }

  void _keep(String key, Json? value) => unawaited(
    value == null
        ? preferences.remove(key)
        : preferences.setString(key, jsonEncode(value)),
  );

  /// Whether Home has the weather outside. The ruler's comes either way.
  bool get on => preferences.getBool(_offKey) != true;
  set on(bool on) {
    unawaited(preferences.setBool(_offKey, !on));
    notifyListeners();
    if (on) unawaited(refresh());
  }

  /// The town that was typed in, or null for the place of the connection.
  Town? get town => _town;
  set town(Town? town) {
    _town = town;
    _last = null;
    _keep(_townKey, town?.toJson());
    _keep(_lastKey, null);
    notifyListeners();
    unawaited(refresh(again: true));
  }

  /// What the place is called, or empty where only the weather is known.
  String get place => _town?.name ?? _last?['place'] as String? ?? '';

  /// The weather here, or null when none came for a while.
  Weather? get weather {
    final last = _last;
    if (last == null) return null;
    final age = clock().millisecondsSinceEpoch - number(last['asked']);
    return age.abs() > believed.inMilliseconds
        ? null
        : Weather.read(last['sky']);
  }

  SkyNow? _shown;

  /// The sky around Home now, or null for the plain page.
  SkyNow? get now {
    final ruled = world.ruled;
    final at = switch (_last?['at']) {
      [final num lat, final num lon] => (lat.toDouble(), lon.toDouble()),
      _ => null,
    };
    final own = !on || at == null
        ? null
        : SkyNow(
            weather ?? const Weather(SkyKind.clear, cloud: .4),
            skyHour(clock(), lat: at.$1, lon: at.$2),
          );
    if (ruled == null) return own;
    final time = clock();
    return SkyNow(
      switch (ruled.kind) {
        final kind? => Weather.ruled(kind),
        _ => own?.weather ?? const Weather(SkyKind.clear, cloud: .1),
      },
      ruled.hour ?? own?.hour ?? time.hour + time.minute / 60,
      ruled: ruled.kind != null,
    );
  }

  void _changed() {
    final now = this.now;
    if (now == _shown) return;
    _shown = now;
    notifyListeners();
  }

  AppLifecycleListener? _life;
  Timer? _ask, _move;
  bool _closed = false;

  /// Asks while the app is on screen.
  void start() {
    if (_closed || _life != null) return;
    _life = AppLifecycleListener(onShow: _wake, onHide: _sleep);
    _wake();
  }

  void _wake() {
    _sleep();
    _ask = Timer.periodic(every, (_) => unawaited(refresh()));
    _move = Timer.periodic(step, (_) => _changed());
    _changed();
    unawaited(refresh());
  }

  void _sleep() {
    _ask?.cancel();
    _move?.cancel();
  }

  Future<void>? _asking;

  /// Asks for the weather unless it came just now. A failure waits for the
  /// next time.
  Future<void> refresh({bool again = false}) async {
    if (_closed || !on) return;
    final age = clock().millisecondsSinceEpoch - number(_last?['asked']);
    if (!again && age >= 0 && age < every.inMilliseconds ~/ 2) return;
    // A town that was just picked waits for the ask before it.
    await _asking;
    await (_asking = _refresh().whenComplete(() => _asking = null));
  }

  Future<void> _refresh() async {
    final town = _town;
    try {
      final said = await _get(
        '/v1/sky${town == null ? '' : '?at=${town.lat},${town.lon}'}',
      );
      if (_closed || town != _town || said['at'] is! List) return;
      _last = {...said, 'asked': clock().millisecondsSinceEpoch};
      _keep(_lastKey, _last);
      _changed();
    } catch (caught) {
      logCaught('outside', caught);
    }
  }

  /// Towns called [name], the biggest ones first.
  Future<List<Town>> towns(String name) async {
    final said = await _get(
      '/v1/sky/towns?name=${Uri.encodeQueryComponent(name)}',
    );
    return [
      for (final town in said['towns'] as List? ?? const []) ?Town.read(town),
    ];
  }

  Future<Json> _get(String path) async {
    Object? failed;
    for (final host in hosts) {
      try {
        final r = await client
            .get(
              Uri.parse('$host$path'),
              headers: {
                'Accept': 'application/json',
                'User-Agent': 'Otakase/$appVersion',
              },
            )
            .timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) {
          throw StateError(tr('The weather does not answer. Try again later.'));
        }
        return (jsonDecode(utf8.decode(r.bodyBytes)) as Map)
            .cast<String, dynamic>();
      } catch (caught) {
        // Some networks block one of the names.
        failed = caught;
      }
    }
    throw failed ?? StateError('No server');
  }

  @override
  void dispose() {
    _closed = true;
    world.removeListener(_changed);
    _life?.dispose();
    _sleep();
    super.dispose();
  }
}
