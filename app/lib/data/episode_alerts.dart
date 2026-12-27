import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../host.dart';
import 'app_log.dart';
import 'continuation.dart';
import 'models.dart';
import '../words/words.dart';

// New episode alerts for shows being watched. Android checks AniList's
// public airing times in the background, with no sign-in and no push
// service. Computers say so in the app while it is open. On every device
// the ones that came out also wait behind the bell, and on a phone in the
// pile above the tabs, until they were seen or watched.

/// An episode of a followed show that came out.
class EpisodeOut {
  EpisodeOut(this.anime, this.episode, this.at, {this.read = false});
  EpisodeOut.fromJson(Json j)
    : anime = Anime.fromJson((j['anime'] as Map).cast<String, dynamic>()),
      episode = number(j['episode']),
      at = number(j['at']),
      read = j['read'] == true;
  final Anime anime;
  final int episode;

  /// When it aired, in seconds since 1970.
  final int at;

  /// Seen behind the bell.
  bool read;

  String get id => '${anime.id}:$episode';
  DateTime get aired => DateTime.fromMillisecondsSinceEpoch(at * 1000);
  Json toJson() => {
    // Lists only need its names and pictures.
    'anime': anime.toJson()
      ..remove('description')
      ..remove('streamingEpisodes'),
    'episode': episode,
    'at': at,
    'read': read,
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

  /// How long an episode that nobody watched waits behind the bell.
  static const kept = Duration(days: 14);

  String get _comingKey => '${namespace}EpisodeAlerts.coming';
  String get _outKey => '${namespace}EpisodeAlerts.out';

  /// Shows a short line in the app, set by the app shell.
  void Function(String text)? show;

  Timer? _timer;
  String? _handed;

  /// What airs next, and what came out since, newest first.
  late List<EpisodeOut> _coming, _out;

  List<EpisodeOut> get out {
    final since = now().subtract(kept);
    return [
      for (final e in _out)
        if (e.aired.isAfter(since)) e,
    ];
  }

  int get unread => out.where((e) => !e.read).length;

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
  /// tells which episodes the trackers or this device have as watched.
  void watch(
    List<UpcomingEpisode> upNext, {
    required bool on,
    bool Function(Anime anime, int episode)? watched,
  }) {
    final shows = [
      for (final u in upNext)
        if (u.anime.id > 0) u,
    ];
    if (Host.android) _handOver(shows, on: on);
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
      final left = [
        for (final e in _out)
          if (!watched(e.anime, e.episode)) e,
      ];
      if (left.length != _out.length) {
        _save(_outKey, _out = left);
        notifyListeners();
      }
    }
    final known = {for (final e in _out) e.id};
    final coming = [
      for (final u in shows)
        // Without a time nobody knows yet when it airs.
        if (u.airingAt > 0 && !(watched?.call(u.anime, u.episode) ?? false))
          EpisodeOut(u.anime, u.episode, u.airingAt),
    ]..removeWhere((e) => known.contains(e.id));
    if (!listEquals(
      [for (final e in coming) (e.id, e.at)],
      [for (final e in _coming) (e.id, e.at)],
    )) {
      _save(_comingKey, _coming = coming);
      check();
    }
    if (_coming.isEmpty) return;
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => check());
  }

  /// Android looks for new episodes by itself, also while the app is closed.
  void _handOver(List<UpcomingEpisode> shows, {required bool on}) {
    final text = jsonEncode({
      'on': on,
      'shows': [
        for (final u in shows)
          {'id': u.anime.id, 'title': u.anime.title, 'episode': u.episode},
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

  /// Looks which followed episodes came out since the last look, and says so
  /// on a computer.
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
    }
    if (!Host.android) _say(aired);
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
      show?.call(
        tr('Episode {episode} of {title} is out', {
          'episode': e.episode,
          'title': e.anime.title,
        }),
      );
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
