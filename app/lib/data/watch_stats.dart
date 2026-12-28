import 'dart:convert';
import 'dart:math';

import 'app_log.dart';
import 'store.dart';

/// What one show or film has been through on this profile: how much was
/// watched, when, on which screen, and how much was skipped. The end screen
/// reads it once a show or film is finished.
class ShowStats {
  ShowStats({
    this.first = 0,
    this.last = 0,
    this.episodes = 0,
    this.seconds = 0,
    this.skipped = 0,
    Map<String, List<int>>? nights,
    Map<String, int>? screens,
  }) : nights = nights ?? {},
       screens = screens ?? {};

  /// When the first and latest episodes counted here were finished, in
  /// seconds since 1970.
  int first, last;

  /// Episodes finished while these stats were kept, and their running time.
  int episodes, seconds;

  /// Seconds of openings, recaps and endings skipped.
  int skipped;

  /// Episodes finished per night (a night runs 06:00 to 06:00), as
  /// [count, latest finish].
  final Map<String, List<int>> nights;

  /// Episodes finished per screen: tv, phone or computer.
  final Map<String, int> screens;

  /// The night with the most episodes, or null with none of two or more.
  ({DateTime night, int count, DateTime until})? get longestNight {
    MapEntry<String, List<int>>? best;
    for (final e in nights.entries) {
      if (best == null || e.value[0] > best.value[0]) best = e;
    }
    if (best == null || best.value[0] < 2) return null;
    return (
      night: DateTime.parse(best.key),
      count: best.value[0],
      until: DateTime.fromMillisecondsSinceEpoch(best.value[1] * 1000),
    );
  }

  /// The screen most episodes were finished on, or '' with none.
  String get mainScreen {
    var best = '';
    var count = 0;
    for (final e in screens.entries) {
      if (e.value > count) {
        best = e.key;
        count = e.value;
      }
    }
    return best;
  }

  factory ShowStats.fromJson(Map<String, dynamic> j) => ShowStats(
    first: _int(j['first']),
    last: _int(j['last']),
    episodes: _int(j['episodes']),
    seconds: _int(j['seconds']),
    skipped: _int(j['skipped']),
    nights: {
      for (final e in (j['nights'] as Map? ?? {}).entries)
        if (e.value is List && (e.value as List).length == 2)
          '${e.key}': [_int((e.value as List)[0]), _int((e.value as List)[1])],
    },
    screens: {
      for (final e in (j['screens'] as Map? ?? {}).entries)
        '${e.key}': _int(e.value),
    },
  );

  Map<String, dynamic> toJson() => {
    'first': first,
    'last': last,
    'episodes': episodes,
    'seconds': seconds,
    'skipped': skipped,
    'nights': nights,
    'screens': screens,
  };
}

int _int(dynamic v) => v is num ? v.toInt() : 0;

/// The night [at] belongs to: one that ends at 06:00, so an episode at
/// 02:40 counts with the evening before.
String nightOf(DateTime at) {
  final d = at.subtract(const Duration(hours: 6));
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// The kind of screen this app runs on, as stats count it.
String screenKind({required bool tv, required bool computer}) =>
    tv ? 'tv' : (computer ? 'computer' : 'phone');

/// The stats key of a film or series: its Trakt id.
String titleStatsKey(String kind, int trakt) => 'trakt:$kind:$trakt';

/// Keeps [ShowStats] per show for one profile, beside its settings.
class WatchStats {
  WatchStats._(this._store);
  final AppStore _store;
  Map<String, ShowStats>? _all;

  static final _byStore = Expando<WatchStats>();

  /// The stats of the profile [store] belongs to.
  static WatchStats of(AppStore store) =>
      _byStore[store] ??= WatchStats._(store);

  String get _key => '${_store.namespace}watchstats.v1';

  Map<String, ShowStats> get _stats => _all ??= () {
    try {
      final raw = _store.preferences.getString(_key);
      if (raw == null) return <String, ShowStats>{};
      return {
        for (final e in (jsonDecode(raw) as Map).entries)
          if (e.value is Map)
            '${e.key}': ShowStats.fromJson(
              (e.value as Map).cast<String, dynamic>(),
            ),
      };
    } catch (caught) {
      logCaught('watch_stats', caught);
      return <String, ShowStats>{};
    }
  }();

  ShowStats? show(String key) => _stats[key];

  /// The stats of everything finished on this device.
  Map<String, ShowStats> get shows => Map.unmodifiable(_stats);

  /// Episodes, hours, titles and nights of the last [days], or of all of them
  /// for 0, and for how many nights in a row until now there was one.
  ({int episodes, int hours, int titles, int nights, int streak}) totals({
    int days = 0,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final since = days == 0
        ? ''
        : nightOf(today.subtract(Duration(days: days - 1)));
    final nights = <String>{};
    var episodes = 0, titles = 0, seconds = 0.0;
    for (final show in _stats.values) {
      final here = days == 0
          ? show.episodes
          : [
              for (final MapEntry(:key, :value) in show.nights.entries)
                if (key.compareTo(since) >= 0) value[0],
            ].fold(0, (a, b) => a + b);
      nights.addAll(show.nights.keys);
      if (here == 0) continue;
      titles++;
      episodes += here;
      // Only the whole running time of a show is kept.
      seconds += show.seconds * here / max(1, show.episodes);
    }
    var streak = 0;
    // The night that has only begun does not end it.
    for (var i = nights.contains(nightOf(today)) ? 0 : 1; ; i++) {
      if (!nights.contains(nightOf(today.subtract(Duration(days: i))))) break;
      streak++;
    }
    return (
      episodes: episodes,
      hours: (seconds / 3600).round(),
      titles: titles,
      nights: nights.where((night) => night.compareTo(since) >= 0).length,
      streak: streak,
    );
  }

  /// Whether anything was finished in each of the last [count] nights, the
  /// last one at the end.
  List<bool> lit(int count, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final nights = {for (final show in _stats.values) ...show.nights.keys};
    return [
      for (var i = count - 1; i >= 0; i--)
        nights.contains(nightOf(today.subtract(Duration(days: i)))),
    ];
  }

  /// An episode or film of [key] was finished: [seconds] long, on [screen].
  Future<void> finished(
    String key, {
    required int seconds,
    required String screen,
    DateTime? at,
  }) {
    final when = at ?? DateTime.now();
    final s = _stats.putIfAbsent(key, ShowStats.new);
    final epoch = when.millisecondsSinceEpoch ~/ 1000;
    if (s.first == 0) s.first = epoch;
    s.last = epoch;
    s.episodes++;
    s.seconds += seconds > 0 ? seconds : 0;
    final night = s.nights.putIfAbsent(nightOf(when), () => [0, 0]);
    night[0]++;
    night[1] = epoch;
    s.screens[screen] = (s.screens[screen] ?? 0) + 1;
    return _save();
  }

  /// An episode of [key] counted by [finished] was slept through: it is taken
  /// out again. [at] is a time in that night.
  Future<void> slept(
    String key, {
    required int seconds,
    required String screen,
    required DateTime at,
  }) {
    final s = _stats[key];
    if (s == null || s.episodes == 0) return Future.value();
    s.episodes--;
    s.seconds = max(0, s.seconds - max(0, seconds));
    final night = nightOf(at), counted = s.nights[night];
    if (counted != null && --counted[0] <= 0) s.nights.remove(night);
    final on = (s.screens[screen] ?? 0) - 1;
    on > 0 ? s.screens[screen] = on : s.screens.remove(screen);
    return _save();
  }

  /// [seconds] of an opening, recap or ending of [key] were skipped, or
  /// played after all when below zero.
  Future<void> skipped(String key, int seconds) {
    if (seconds == 0) return Future.value();
    final s = _stats.putIfAbsent(key, ShowStats.new);
    s.skipped = max(0, s.skipped + seconds);
    return _save();
  }

  Future<void> _save() async {
    // Only the nights of the last year are kept; older ones say nothing
    // about how a show was watched.
    final cutoff = nightOf(DateTime.now().subtract(const Duration(days: 400)));
    for (final s in _stats.values) {
      s.nights.removeWhere((night, _) => night.compareTo(cutoff) < 0);
    }
    await _store.preferences.setString(
      _key,
      jsonEncode({for (final e in _stats.entries) e.key: e.value.toJson()}),
    );
  }
}
