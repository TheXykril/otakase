// In season: the new anime of three months, gone through once like a stack of
// cards. What is kept lands on the list and becomes a week.
import 'dart:convert';

import 'continuation.dart' show UpcomingEpisode;
import 'models.dart';
import 'store.dart';
import 'whole_story.dart' show Seen;
import '../words/words.dart';

/// What the time is for the season pages. Tests set it.
DateTime Function() seasonClock = DateTime.now;

class Season {
  const Season(this.year, this.quarter);

  /// The one [day] is in.
  factory Season.at(DateTime day) => Season(day.year, (day.month - 1) ~/ 3);

  /// The one to go through on [now]: the next one from three weeks before it
  /// starts.
  factory Season.due(DateTime now) =>
      Season.at(DateTime(now.year, now.month, now.day + _ahead));
  static const _ahead = 21;

  final int year;

  /// 0 is winter, which AniList starts in January.
  final int quarter;

  static const _names = ['Winter', 'Spring', 'Summer', 'Fall'];
  String get word => tr(_names[quarter]).toLowerCase();
  String get name => '${tr(_names[quarter])} $year';
  String get code => _names[quarter].toUpperCase();
  String get key => '$year-${quarter + 1}';
  DateTime get start => DateTime(year, quarter * 3 + 1);

  /// From when on it can be gone through.
  DateTime get opens => start.subtract(const Duration(days: _ahead));

  @override
  bool operator ==(Object other) =>
      other is Season && other.year == year && other.quarter == quarter;
  @override
  int get hashCode => Object.hash(year, quarter);
}

/// One new anime of a season.
class SeasonShow {
  const SeasonShow(this.anime, {this.released = (0, 0, 0), this.follows});
  final Anime anime;

  /// Year, month and day, each 0 while nobody knows.
  final (int, int, int) released;

  /// The season or film before it.
  final Anime? follows;

  factory SeasonShow.fromJson(Json j) {
    final start = j['startDate'] as Map? ?? const {};
    final before = [
      for (final edge
          in (j['relations'] as Map?)?['edges'] as List? ?? const [])
        if (edge is Map &&
            edge['relationType'] == 'PREQUEL' &&
            (edge['node'] as Map?)?['type'] == 'ANIME')
          Anime.fromJson((edge['node'] as Map).cast<String, dynamic>()),
    ];
    return SeasonShow(
      Anime.fromJson(j),
      released: (
        number(start['year']),
        number(start['month']),
        number(start['day']),
      ),
      follows: before.firstOrNull,
    );
  }

  /// When its next episode airs, to the minute, if that is known.
  DateTime? get airs => anime.nextAiringAt > 0
      ? DateTime.fromMillisecondsSinceEpoch(anime.nextAiringAt * 1000)
      : null;

  /// The day of its first episode.
  DateTime? get starts {
    if (anime.nextEpisode == 1 && airs != null) return airs;
    final (year, month, day) = released;
    return month > 0 && day > 0 ? DateTime(year, month, day) : null;
  }

  /// Monday is 0; null when no day is known.
  int? get weekday => switch (airs ?? starts) {
    final at? => at.weekday - 1,
    _ => null,
  };
}

/// What someone answered for one season.
class SeasonPicks {
  SeasonPicks({
    Set<int>? skipped,
    Set<int>? kept,
    Set<int>? unsent,
    this.count = 0,
    this.left = 0,
  }) : skipped = skipped ?? {},
       kept = kept ?? {},
       unsent = unsent ?? {};

  final Set<int> skipped, kept;

  /// Kept, but not on a list yet.
  final Set<int> unsent;

  /// How many cards there were, and how many wait for an answer.
  int count, left;

  static const key = 'InSeason';

  static Json _all(AppStore store) {
    try {
      return (jsonDecode(store.text(key)) as Map).cast<String, dynamic>();
    } catch (_) {
      // Nothing was answered yet.
      return {};
    }
  }

  factory SeasonPicks.read(AppStore store, Season season) {
    final j = _all(store)[season.key];
    if (j is! Map) return SeasonPicks();
    Set<int> ids(String name) =>
        (j[name] as List? ?? const []).whereType<int>().toSet();
    return SeasonPicks(
      skipped: ids('skipped'),
      kept: ids('kept'),
      unsent: ids('unsent'),
      count: number(j['count']),
      left: number(j['left']),
    );
  }

  /// Keeps this and the two seasons before it.
  Future<void> save(AppStore store, Season season) {
    final all = _all(store)
      ..[season.key] = {
        'skipped': [...skipped],
        'kept': [...kept],
        if (unsent.isNotEmpty) 'unsent': [...unsent],
        'count': count,
        'left': left,
      };
    for (final old in (all.keys.toList()..sort()).reversed.skip(3)) {
      all.remove(old);
    }
    return store.set(key, jsonEncode(all));
  }
}

/// A season as one person sees it.
class SeasonStack {
  SeasonStack(
    this.shows,
    this.picks, {
    required String Function(Anime) statusOf,
    required Seen Function(Anime) seen,
  }) {
    for (final show in shows) {
      final id = show.anime.id;
      switch (statusOf(show.anime)) {
        case 'PLANNING' || 'CURRENT' || 'REPEATING' || 'PAUSED' || 'COMPLETED':
          kept.add(show);
        case 'DROPPED':
          break;
        default:
          if (picks.kept.contains(id)) {
            kept.add(show);
          } else if (!picks.skipped.contains(id)) {
            left.add(show);
          }
      }
    }
    // What goes on from something they finished comes first.
    final known = [
      for (final show in left)
        if (show.follows case final before? when seen(before).done) show,
    ];
    left = [...known, ...left.where((s) => !known.contains(s))];
  }

  /// Most awaited first.
  final List<SeasonShow> shows;
  final SeasonPicks picks;

  /// Not answered yet, next card first.
  List<SeasonShow> left = [];
  final List<SeasonShow> kept = [];
  int get answered => shows.length - left.length;
}

/// The shows of a week, Monday first and early ones first, then those without
/// a day.
List<List<SeasonShow>> weekOf(Iterable<SeasonShow> shows) {
  final week = List.generate(8, (_) => <SeasonShow>[]);
  for (final show in shows) {
    week[show.weekday ?? 7].add(show);
  }
  int minute(SeasonShow show) => switch (show.airs) {
    final at? => at.hour * 60 + at.minute,
    _ => 24 * 60,
  };
  for (final day in week) {
    day.sort((a, b) => minute(a).compareTo(minute(b)));
  }
  return week;
}

/// The first episodes of what was [kept], until two days after each came out.
/// One without a known time has 0 for it.
List<UpcomingEpisode> firstEpisodes(Iterable<SeasonShow> kept, DateTime now) {
  final gone = now.subtract(const Duration(days: 2));
  return [
    for (final show in kept)
      if (!(show.starts?.isBefore(gone) ?? show.anime.nextEpisode > 1))
        UpcomingEpisode(show.anime, 1, switch (show.anime.nextEpisode) {
          0 => 0,
          1 => show.anime.nextAiringAt,
          _ => show.starts!.millisecondsSinceEpoch ~/ 1000,
        }),
  ];
}
