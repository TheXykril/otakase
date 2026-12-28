import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../host.dart';
import 'app_log.dart';
import 'continuation.dart';
import 'models.dart';
import 'trakt.dart' show MediaTitle;
import '../words/words.dart';

// New episode alerts for shows being watched. Android checks AniList's
// public airing times in the background, with no sign-in and no push
// service, and says so while the app is not on the screen. Computers say so
// in the app while it is open. On every device the ones that came out also
// wait behind the bell, and on a phone in the pile above the tabs, until they
// were seen or watched.

/// An episode of a followed anime or series that came out.
class EpisodeOut {
  EpisodeOut(Anime this.anime, this.episode, this.at)
    : series = null,
      season = 0;
  EpisodeOut.series(MediaTitle this.series, this.season, this.episode, this.at)
    : anime = null;
  EpisodeOut.fromJson(Json j)
    : anime = switch (j['anime']) {
        final Map anime => Anime.fromJson(anime.cast<String, dynamic>()),
        _ => null,
      },
      series = switch (j['series']) {
        final Map series => MediaTitle.fromJson(series.cast<String, dynamic>()),
        _ => null,
      },
      season = number(j['season']),
      episode = number(j['episode']),
      at = number(j['at']),
      read = j['read'] == true,
      removed = j['removed'] == true,
      watched = j['watched'] == true;

  /// One of the two is there.
  final Anime? anime;
  final MediaTitle? series;
  final int season, episode;

  /// When it aired, in seconds since 1970.
  final int at;

  /// Seen behind the bell.
  bool read = false;

  /// Taken away by the viewer. Kept, so that it does not come back.
  bool removed = false;
  bool watched = false;

  String get id => series == null
      ? '${anime!.id}:$episode'
      : '${series!.key}:S${season}E$episode';
  String get title => series?.title ?? anime!.title;
  String get cover => series?.poster ?? anime!.cover;

  /// The show's wide picture, empty when it has none.
  String get wide => series?.fanart ?? anime!.banner;

  /// "Episode 6 is out", or of a series "S2 E1 is out".
  String get words => series == null
      ? tr('Episode {episode} is out', {'episode': episode})
      : tr('S{season} E{episode} is out', {
          'season': season,
          'episode': episode,
        });

  /// The same with the name of the show.
  String get headline => series == null
      ? tr('Episode {episode} of {title} is out', {
          'episode': episode,
          'title': title,
        })
      : tr('S{season} E{episode} of {title} is out', {
          'season': season,
          'episode': episode,
          'title': title,
        });

  DateTime get aired => DateTime.fromMillisecondsSinceEpoch(at * 1000);
  Json toJson() => {
    // Lists only need its names and pictures.
    if (anime case final anime?)
      'anime': anime.toJson()
        ..remove('description')
        ..remove('streamingEpisodes'),
    if (series case final series?) ...{
      'series': series.toJson(),
      'season': season,
    },
    'episode': episode,
    'at': at,
    'read': read,
    if (removed) 'removed': true,
    if (watched) 'watched': true,
  };
}

class EpisodeAlerts extends ChangeNotifier {
  EpisodeAlerts(
    this.preferences, {
    this.namespace = '',
    DateTime Function()? now,
  }) : now = now ?? DateTime.now {
    _coming = _saved(_comingKey);
    _out = _saved(_outKey);
  }
  final SharedPreferences preferences;

  /// What came out is kept for each profile by itself.
  final String namespace;
  final DateTime Function() now;

  static const _sentKey = 'EpisodeAlerts.sent';
  static const _channel = MethodChannel('otakase/device');

  /// How long an episode stays behind the bell.
  static const kept = Duration(days: 14);

  String get _comingKey => '${namespace}EpisodeAlerts.coming';
  String get _outKey => '${namespace}EpisodeAlerts.out';

  /// Says that an episode came out, set by the app shell.
  void Function(EpisodeOut out)? show;

  Timer? _timer;
  String? _handed;

  /// What airs next, and what came out since, newest first.
  late List<EpisodeOut> _coming, _out;

  List<EpisodeOut> get out {
    final since = now().subtract(kept);
    return [
      for (final e in _out)
        if (e.aired.isAfter(since) && !e.removed) e,
    ];
  }

  /// Whether an episode of an anime is or was here.
  bool tells(int anilistId, int episode) =>
      _out.any((e) => e.anime?.id == anilistId && e.episode == episode);

  /// Takes the ones called [ids] away, or puts them back.
  void remove(Set<String> ids, {bool back = false}) {
    for (final e in _out) {
      if (ids.contains(e.id)) e.removed = !back;
    }
    _save(_outKey, _out);
    notifyListeners();
  }

  int get unread => fresh.length;

  /// The ones nobody saw or watched yet.
  List<EpisodeOut> get fresh => [
    for (final e in out)
      if (!e.read && !e.watched) e,
  ];

  List<EpisodeOut> _saved(String key) {
    try {
      return [
        for (final j in jsonDecode(preferences.getString(key) ?? '[]') as List)
          EpisodeOut.fromJson((j as Map).cast<String, dynamic>()),
      ];
    } catch (caught) {
      logCaught('episode_alerts', caught);
      return [];
    }
  }

  void _save(String key, List<EpisodeOut> list) =>
      unawaited(preferences.setString(key, jsonEncode(list)));

  /// Follows the shows being watched that have an episode coming. [watched]
  /// tells which episodes the trackers or this device have as watched. With
  /// [tv] there is another screen to play on; with [stills] pictures of
  /// episodes nobody watched yet may be shown.
  void watch(
    List<UpcomingEpisode> upNext, {
    required bool on,
    bool Function(EpisodeOut out)? watched,
    bool tv = false,
    bool stills = true,
  }) {
    final shows = [
      for (final u in upNext)
        if (u.anime.id > 0) u,
    ];
    // A TV shows no notifications, so nothing has to look while it is closed.
    if (Host.android) {
      _handOver(shows, on: on && !Host.tv, tv: tv, stills: stills);
      _shown();
    }
    _timer?.cancel();
    _timer = null;
    if (!on) {
      if (_coming.isEmpty && _out.isEmpty) return;
      _save(_comingKey, _coming = []);
      _save(_outKey, _out = []);
      notifyListeners();
      return;
    }
    // Once an episode is out the show is no longer among the coming ones,
    // so what was coming before is looked at first.
    check();
    if (watched != null) {
      final now = [
        for (final e in _out)
          if (!e.watched && watched(e)) e,
      ];
      if (now.isNotEmpty) {
        for (final e in now) {
          e.watched = true;
        }
        _save(_outKey, _out);
        notifyListeners();
      }
    }
    _follow([
      for (final u in shows)
        // Without a time nobody knows yet when it airs.
        if (u.airingAt > 0) EpisodeOut(u.anime, u.episode, u.airingAt),
      ..._coming.where((e) => e.series != null),
    ], watched);
  }

  /// Follows the episodes [coming] of series, as Trakt has them.
  void watchSeries(
    List<EpisodeOut> coming, {
    required bool Function(EpisodeOut out) watched,
  }) {
    check();
    _follow([..._coming.where((e) => e.series == null), ...coming], watched);
  }

  void _follow(List<EpisodeOut> all, [bool Function(EpisodeOut)? watched]) {
    final known = {for (final e in _out) e.id};
    final coming = [
      for (final e in all)
        if (!known.contains(e.id) && !(watched?.call(e) ?? false)) e,
    ];
    if (!listEquals(
      [for (final e in coming) (e.id, e.at)],
      [for (final e in _coming) (e.id, e.at)],
    )) {
      _save(_comingKey, _coming = coming);
      check();
    }
    _timer?.cancel();
    _timer = _coming.isEmpty
        ? null
        : Timer.periodic(const Duration(minutes: 5), (_) => check());
  }

  /// Android looks for new episodes by itself, also while the app is closed.
  void _handOver(
    List<UpcomingEpisode> shows, {
    required bool on,
    required bool tv,
    required bool stills,
  }) {
    final text = jsonEncode({
      'on': on,
      'tv': tv,
      'stills': stills,
      'shows': [
        for (final u in shows)
          {
            'id': u.anime.id,
            'title': u.anime.title,
            'episode': u.episode,
            'adult': u.anime.isAdult,
          },
      ],
    });
    if (text == _handed) return;
    _handed = text;
    unawaited(
      _channel
          .invokeMethod<void>('episodeAlerts', jsonDecode(text))
          .catchError((Object _) {}),
    );
  }

  /// The newest episode here of each anime, by its AniList id.
  @visibleForTesting
  Map<int, int> get newest {
    final episodes = <int, int>{};
    for (final e in _out) {
      if (e.anime case final anime?) {
        episodes[anime.id] = math.max(e.episode, episodes[anime.id] ?? 0);
      }
    }
    return episodes;
  }

  /// Tells Android which episodes wait in the app, so it does not announce
  /// them once more after the app was closed. It does not count them while
  /// the app is in the background.
  void _shown() {
    if (!Host.android || Host.tv) return;
    final episodes = newest;
    if (episodes.isEmpty) return;
    unawaited(
      _channel
          .invokeMethod<void>('episodesShown', episodes)
          .catchError((Object _) {}),
    );
  }

  /// The app is back on the screen.
  void resumed() {
    check();
    _shown();
  }

  /// Looks which followed episodes came out since the last look, and says so
  /// on a TV or a computer.
  void check() {
    final at = now().millisecondsSinceEpoch ~/ 1000;
    final aired = [
      for (final e in _coming)
        if (e.at <= at) e,
    ];
    if (aired.isEmpty) return;
    _save(_comingKey, _coming = [..._coming]..removeWhere(aired.contains));
    final known = {for (final e in _out) e.id};
    final since = now().subtract(kept);
    final fresh = [
      for (final e in aired)
        if (!known.contains(e.id) && e.aired.isAfter(since)) e,
    ];
    if (fresh.isNotEmpty) {
      _out = [...fresh, ..._out.where((e) => e.aired.isAfter(since))]
        ..sort((a, b) => b.at.compareTo(a.at));
      _save(_outKey, _out);
      notifyListeners();
      _shown();
    }
    // A phone has the pile above its tabs, and Android's own notification.
    if (!Host.android || Host.tv) _say(aired);
  }

  /// Each episode is said once on this device, whoever watches.
  void _say(List<EpisodeOut> aired) {
    final sent = preferences.getStringList(_sentKey) ?? const <String>[];
    final fresh = [
      for (final e in aired)
        if (!sent.contains(e.id)) e,
    ];
    if (fresh.isEmpty) return;
    for (final e in fresh) {
      show?.call(e);
    }
    // Only recent ones matter.
    final keep = [...sent, for (final e in fresh) e.id];
    unawaited(
      preferences.setStringList(
        _sentKey,
        keep.sublist(keep.length > 200 ? keep.length - 200 : 0),
      ),
    );
  }

  /// All of them, or the one called [id], were seen.
  void markRead([String? id]) {
    final unseen = _out.where((e) => !e.read && (id == null || e.id == id));
    if (unseen.isEmpty) return;
    for (final e in unseen.toList()) {
      e.read = true;
    }
    _save(_outKey, _out);
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
