import 'dart:math' show max;

import '../services.dart';
import 'app_log.dart';
import 'episode_metadata.dart' show episodeNumber;
import 'models.dart';
import 'store.dart';
import 'synced_resume.dart';
import 'trakt.dart' show MediaTitle;
import 'watch_stats.dart';
import '../words/words.dart';

/// An episode of a night that somebody slept through.
class NapSpot {
  const NapSpot({
    this.season = 0,
    required this.episode,
    this.position = 0,
    this.length = 0,
    required this.at,
    this.seen = false,
    this.done = false,
  });
  final int season, episode;

  /// Where it was, and how long it is, in seconds.
  final int position, length;

  /// When that was, in milliseconds since 1970.
  final int at;

  /// It counted as watched before anyone could have been asleep.
  final bool seen;

  /// It has counted as watched since.
  final bool done;

  /// Whether going back to before it takes its watched mark away.
  bool get slept => done && !seen;

  DateTime get time => DateTime.fromMillisecondsSinceEpoch(at);

  NapSpot copyWith({
    int? position,
    int? length,
    int? at,
    bool? seen,
    bool? done,
  }) => NapSpot(
    season: season,
    episode: episode,
    position: position ?? this.position,
    length: length ?? this.length,
    at: at ?? this.at,
    seen: seen ?? this.seen,
    done: done ?? this.done,
  );

  factory NapSpot.fromJson(Json j) => NapSpot(
    season: number(j['season']),
    episode: number(j['episode']),
    position: number(j['position']),
    length: number(j['length']),
    at: number(j['at']),
    seen: j['seen'] == true,
    done: j['done'] == true,
  );
  Json toJson() => {
    if (season > 0) 'season': season,
    'episode': episode,
    'position': position,
    'length': length,
    'at': at,
    if (seen) 'seen': true,
    if (done) 'done': true,
  };
}

/// A night a show played on by itself: from the episode somebody was last
/// awake in to the one it stopped in.
class Nap {
  const Nap({
    this.anime,
    this.title,
    required this.spots,
    required this.before,
    required this.screen,
    this.ended = false,
  }) : assert(anime != null || title != null);

  /// What played: an anime, or a series from Trakt.
  final Anime? anime;
  final MediaTitle? title;

  /// Everything that played, first the one with the last sign of life.
  final List<NapSpot> spots;

  /// How many episodes the trackers had when that was.
  final int before;

  /// What it played on: tv, phone or computer.
  final String screen;

  /// The last one played to its end, with nothing left after it.
  final bool ended;

  NapSpot get awake => spots.first;
  NapSpot get stopped => spots.last;
  String get name => anime?.title ?? title!.title;

  /// What its episodes are called.
  String label(NapSpot s, {bool inLine = false}) =>
      spots.any((o) => o.season != s.season)
      ? 'S${s.season}E${s.episode}'
      : tr(inLine ? 'episode {n}' : 'Episode {n}', {'n': s.episode});
  String get key => anime?.key ?? title!.key;

  /// The episodes that are unwatched again when the show goes back to the
  /// [index]th.
  List<NapSpot> undone(int index) => [
    for (final s in spots.skip(index))
      if (s.slept) s,
  ];

  /// Where the [index]th plays from.
  int from(int index) => index == spots.length - 1 && ended
      ? 0
      : index == 0 || index == spots.length - 1
      ? spots[index].position
      : 0;

  /// It says something for a few days, then nobody remembers the night.
  bool fresh(DateTime now) =>
      now.difference(stopped.time) < const Duration(days: 4);

  static Nap? fromJson(Object? value) {
    if (value is! Map) return null;
    try {
      final j = value.cast<String, dynamic>();
      final anime = j['anime'] as Map?, title = j['title'] as Map?;
      return Nap(
        anime: anime == null
            ? null
            : Anime.fromJson(anime.cast<String, dynamic>()),
        title: title == null
            ? null
            : MediaTitle.fromJson(title.cast<String, dynamic>()),
        spots: [
          for (final s in j['spots'] as List)
            NapSpot.fromJson((s as Map).cast<String, dynamic>()),
        ],
        before: number(j['before']),
        screen: j['screen'] as String? ?? '',
        ended: j['ended'] == true,
      );
    } catch (caught) {
      logCaught('nap', caught);
      return null;
    }
  }

  Json toJson() => {
    // Only what its page shows: it travels to the other devices.
    if (anime case final a?)
      'anime': {
        ...a.toJson(),
        'description': '',
        'streamingEpisodes': [
          for (final e in a.episodeArt)
            if (spots.any((s) => s.episode == episodeNumber(e))) e,
        ],
      },
    if (title case final t?) 'title': t.toJson(),
    'spots': [for (final s in spots) s.toJson()],
    'before': before,
    'screen': screen,
    if (ended) 'ended': true,
  };
}

/// The night this profile slept through last, on any of its devices, until
/// something was done about it.
class Naps {
  const Naps(this.services);
  final AppServices services;
  AppStore get _store => services.store;

  static const key = 'Nap';

  /// The device a night was on keeps its watch stats, so only that one takes
  /// the episodes out of them again.
  static const _here = 'NapHere';

  Nap? get last {
    final nap = Nap.fromJson(_store.value(key));
    return nap != null && nap.spots.length > 1 && nap.fresh(DateTime.now())
        ? nap
        : null;
  }

  Future<void> save(Nap nap) async {
    await _store.setCache(_here, nap.stopped.at);
    await _store.set(key, nap.toJson());
  }

  /// Nothing more to say about it. With [show], only when it was that one.
  Future<void> forget([String? show]) async {
    final saved = _store.value(key);
    if (saved == null) return;
    if (show != null && Nap.fromJson(saved)?.key != show) return;
    await _store.set(key, null);
  }

  /// Takes the show back to the [index]th episode of the night. It can play
  /// once this is through; [lists] goes on until the trackers know, with what
  /// to say when one of them does not.
  Future<({Future<String?> lists})> goBack(Nap nap, int index) async {
    final to = nap.spots[index], undone = nap.undone(index);
    await forget();
    services
      ..ratingDue = null
      ..titleRatingDue = null;
    await _forgetStats(nap, undone);
    if (nap.title case final title?) {
      final lists = _forgetTitle(title, undone);
      await services.movies.progress(
        title,
        nap.from(index),
        to.length,
        season: to.season,
        episode: to.episode,
      );
      return (lists: lists);
    }
    final anime = nap.anime!;
    await _store.goBack(
      anime,
      to.episode,
      position: nap.from(index),
      duration: to.length,
      unwatched: {for (final s in undone) s.episode},
    );
    return (
      lists: undone.isEmpty || !services.auth.hasAccounts
          ? Future<String?>.value()
          : _tellLists(nap, index),
    );
  }

  /// Trakt gets what it could not be told on the next sync.
  Future<String?> _forgetTitle(MediaTitle title, List<NapSpot> undone) async {
    for (final s in undone) {
      await services.movies.markWatched(
        title,
        false,
        season: s.season,
        episode: s.episode,
      );
    }
    return null;
  }

  Future<String?> _tellLists(Nap nap, int index) async {
    final to = nap.spots[index];
    final reached = to.seen ? to.episode : to.episode - 1;
    try {
      await services.tracking.goBack(
        nap.anime!,
        max(reached, nap.before),
        SyncedResume(to.episode, nap.from(index)),
      );
      return null;
    } catch (caught) {
      logCaught('nap', caught);
      return tr('Not every list was updated. Set the count in List status.');
    }
  }

  Future<void> _forgetStats(Nap nap, List<NapSpot> undone) async {
    if (_store.cache(_here) != nap.stopped.at) return;
    final title = nap.title;
    for (final s in undone) {
      await WatchStats.of(_store).slept(
        title == null ? nap.key : titleStatsKey(title.kind, title.trakt),
        seconds: s.length,
        screen: nap.screen,
        at: nap.stopped.time,
      );
    }
  }
}
