// What someone watched in one year, for the book of their year: how much, what
// each month was about, the longest night. Read from the trackers they are
// signed in to and from what this device counted, and kept only here.
import 'dart:math' as math;

import 'app_log.dart';
import 'auth.dart';
import 'models.dart';
import 'movies.dart';
import 'store.dart';
import 'tracking.dart';
import 'trakt.dart';
import 'watch_stats.dart';

/// What the book takes for now. Tests set it, so Home looks the same in them
/// all year.
DateTime Function() yearClock = DateTime.now;

/// The year whose book is there to read on [now]: this one from December on,
/// else the one before.
int bookYear(DateTime now) => now.month == 12 ? now.year : now.year - 1;

/// Whether Home points at the book: around New Year only.
bool bookSeason(DateTime now) =>
    now.month == 12 && now.day >= 26 || now.month == 1 && now.day <= 7;

/// A show or film in the book.
class YearTitle {
  const YearTitle(
    this.key,
    this.name, {
    this.cover = '',
    this.film = false,
    this.quiet = false,
  });

  factory YearTitle.anime(Anime a, {bool private = false}) => YearTitle(
    a.key,
    a.title,
    cover: a.coverLarge.isEmpty ? a.cover : a.coverLarge,
    film: a.format == 'MOVIE',
    quiet: a.isAdult || private,
  );

  factory YearTitle.trakt(MediaTitle t) => YearTitle(
    titleStatsKey(t.kind, t.trakt),
    t.title,
    cover: t.poster,
    film: !t.isShow,
  );

  factory YearTitle.fromJson(Json j) => YearTitle(
    j['key'] as String,
    j['name'] as String,
    cover: j['cover'] as String? ?? '',
    film: j['film'] == true,
  );

  /// The one [WatchStats] counts it under.
  final String key;
  final String name, cover;
  final bool film;

  /// Counted, but never named or shown: 18+ and what the list keeps private.
  final bool quiet;

  Json toJson() => {'key': key, 'name': name, 'cover': cover, 'film': film};
}

/// Episodes of a show, or a film, the last of them finished [at].
class Watched {
  const Watched(
    this.title,
    this.at, {
    this.count = 1,
    this.length = 0,
    this.timed = true,
  });
  final YearTitle title;
  final DateTime at;

  /// None for what was only written down in this year.
  final int count;

  /// Minutes of one episode or the film.
  final int length;

  /// Whether [at] is when it was watched, not only roughly.
  final bool timed;

  int get minutes => count * length;

  /// The day it belongs to. What ends before 06:00 is still the day before.
  DateTime get day => DateTime.parse(nightOf(at));
}

/// More minutes than this in one night were written down, not watched.
const _nightMost = 12 * 60;

/// When the days of [year] begin.
DateTime _start(int year) => DateTime(year, 1, 1, 6);

/// A title of the year with what it took.
typedef YearShare = ({YearTitle title, int count, int minutes});

/// The night with the most in it.
class LongestNight {
  const LongestNight({
    required this.night,
    required this.until,
    required this.count,
    this.title,
    this.ofTitle = 0,
  });
  final DateTime night, until;

  /// How many episodes and films, and how many of them were [title].
  final int count, ofTitle;
  final YearTitle? title;

  factory LongestNight.fromJson(Json j) => LongestNight(
    night: DateTime.parse(j['night'] as String),
    until: DateTime.parse(j['until'] as String),
    count: number(j['count']),
    title: _title(j['title']),
    ofTitle: number(j['ofTitle']),
  );
  Json toJson() => {
    'night': night.toIso8601String(),
    'until': until.toIso8601String(),
    'count': count,
    'title': title?.toJson(),
    'ofTitle': ofTitle,
  };
}

YearTitle? _title(Object? j) =>
    j is Map ? YearTitle.fromJson(j.cast<String, dynamic>()) : null;

class YearBook {
  const YearBook({
    required this.year,
    this.episodes = 0,
    this.films = 0,
    this.minutes = 0,
    this.months = const [],
    this.most = const [],
    this.best = const [],
    this.week = const [],
    this.night,
    this.first,
    this.last,
    this.missing = const [],
  });
  final int year, episodes, films, minutes;

  /// What each month was about, null for a month with nothing.
  final List<YearTitle?> months;

  /// The titles that took the most time.
  final List<YearShare> most;

  /// The ones that got the best scores, out of ten.
  final List<({YearTitle title, double score})> best;

  /// Minutes per weekday from Monday on, empty with too little to tell.
  final List<int> week;
  final LongestNight? night;
  final ({YearTitle title, DateTime at})? first, last;

  /// The trackers that did not answer.
  final List<String> missing;

  int get hours => (minutes / 60).round();
  bool get empty => episodes + films == 0;

  factory YearBook.of(
    int year,
    Iterable<Watched> watched, {
    Map<String, double> scores = const {},
    List<String> missing = const [],
  }) {
    final all = [
      for (final w in watched)
        if (w.day.year == year && w.count > 0) w,
    ]..sort((a, b) => a.at.compareTo(b.at));
    final shown = all.where((w) => !w.title.quiet).toList();
    final week = List.filled(7, 0), nights = <String, List<Watched>>{};
    for (final w in all.where((w) => w.timed)) {
      nights.putIfAbsent(nightOf(w.at), () => []).add(w);
    }
    nights.removeWhere((_, all) => _sum(all, (w) => w.minutes) > _nightMost);
    for (final w in nights.values.expand((all) => all)) {
      week[w.day.weekday - 1] += w.minutes;
    }
    final titles = {for (final w in shown) w.title.key: w.title};
    final byScore = [
      for (final MapEntry(:key, :value) in scores.entries)
        if (titles[key] case final title? when value > 0)
          (title: title, score: value),
    ]..sort((a, b) => b.score.compareTo(a.score));
    ({YearTitle title, DateTime at})? edge(Watched? w) =>
        w == null ? null : (title: w.title, at: w.at);
    final timed = shown.where((w) => w.timed);
    return YearBook(
      year: year,
      episodes: _sum(all.where((w) => !w.title.film), (w) => w.count),
      films: _sum(all.where((w) => w.title.film), (w) => w.count),
      minutes: _sum(all, (w) => w.minutes),
      months: [
        for (var m = 1; m <= 12; m++)
          _shares(shown.where((w) => w.day.month == m)).firstOrNull?.title,
      ],
      most: _shares(shown).take(5).toList(),
      best: byScore.length < 3 ? const [] : byScore.take(6).toList(),
      week: nights.length < 14 ? const [] : week,
      night: _longest(nights),
      first: edge(timed.firstOrNull),
      last: edge(timed.lastOrNull),
      missing: missing,
    );
  }

  static LongestNight? _longest(Map<String, List<Watched>> nights) {
    MapEntry<String, List<Watched>>? best;
    var most = 0;
    for (final e in nights.entries) {
      final minutes = _sum(e.value, (w) => w.minutes);
      if (minutes > most) {
        best = e;
        most = minutes;
      }
    }
    final count = _sum(best?.value ?? const [], (w) => w.count);
    if (best == null || count < 3) return null;
    final main = _shares(best.value.where((w) => !w.title.quiet)).firstOrNull;
    return LongestNight(
      night: DateTime.parse(best.key),
      until: best.value.last.at,
      count: count,
      title: main?.title,
      ofTitle: main?.count ?? 0,
    );
  }

  /// What each title took, the most first.
  static List<YearShare> _shares(Iterable<Watched> watched) {
    final shares = <String, YearShare>{};
    for (final w in watched) {
      final old = shares[w.title.key];
      shares[w.title.key] = (
        title: w.title,
        count: (old?.count ?? 0) + w.count,
        minutes: (old?.minutes ?? 0) + w.minutes,
      );
    }
    return shares.values.toList()
      ..sort((a, b) => b.minutes.compareTo(a.minutes));
  }

  factory YearBook.fromJson(Json j) {
    ({YearTitle title, DateTime at})? edge(Object? v) => v is Map
        ? (title: _title(v['title'])!, at: DateTime.parse(v['at'] as String))
        : null;
    return YearBook(
      year: number(j['year']),
      episodes: number(j['episodes']),
      films: number(j['films']),
      minutes: number(j['minutes']),
      months: [for (final t in j['months'] as List) _title(t)],
      most: [
        for (final s in (j['most'] as List).cast<Map>())
          (
            title: _title(s['title'])!,
            count: number(s['count']),
            minutes: number(s['minutes']),
          ),
      ],
      best: [
        for (final s in (j['best'] as List).cast<Map>())
          (title: _title(s['title'])!, score: (s['score'] as num).toDouble()),
      ],
      week: [for (final m in j['week'] as List) number(m)],
      night: j['night'] is Map
          ? LongestNight.fromJson((j['night'] as Map).cast<String, dynamic>())
          : null,
      first: edge(j['first']),
      last: edge(j['last']),
    );
  }

  Json toJson() {
    Json? edge(({YearTitle title, DateTime at})? e) => e == null
        ? null
        : {'title': e.title.toJson(), 'at': e.at.toIso8601String()};
    return {
      'year': year,
      'episodes': episodes,
      'films': films,
      'minutes': minutes,
      'months': [for (final t in months) t?.toJson()],
      'most': [
        for (final s in most)
          {'title': s.title.toJson(), 'count': s.count, 'minutes': s.minutes},
      ],
      'best': [
        for (final s in best) {'title': s.title.toJson(), 'score': s.score},
      ],
      'week': week,
      'night': night?.toJson(),
      'first': edge(first),
      'last': edge(last),
    };
  }
}

int _sum<T>(Iterable<T> all, int Function(T) of) =>
    all.fold(0, (sum, one) => sum + of(one));

/// What AniList's log of list changes says was watched. A line reads
/// "watched episode 3 - 5" or "completed"; the time is of the last episode.
/// The shows in [private] stay unnamed. Someone filling their list adds whole
/// shows in one evening, which does not count as watching them.
List<Watched> watchedInLog(
  Iterable<Json> log, {
  Set<String> private = const {},
}) {
  final seen = <String, Set<int>>{}, out = <Watched>[];
  // What came at once, and how long all of it is per night.
  final whole = <Watched>{}, nights = <String, int>{};
  for (final line in log) {
    final media = line['media'];
    if (media is! Map) continue;
    final anime = Anime.fromJson(media.cast<String, dynamic>());
    final status = line['status'] as String? ?? '';
    final span = [
      for (final n in '${line['progress'] ?? ''}'.split('-'))
        ?int.tryParse(n.trim()),
    ];
    final known = seen.putIfAbsent(anime.key, () => {});
    final count = switch (status) {
      'watched episode' when span.isNotEmpty => [
        for (var e = span.first; e <= span.last; e++) e,
      ].where(known.add).length,
      'rewatched episode' when span.isNotEmpty => span.last - span.first + 1,
      // The last episode has no line of its own.
      'completed' =>
        anime.episodes > 0 && known.contains(anime.episodes) ? 0 : 1,
      'rewatched' => 1,
      _ => 0,
    };
    if (count == 0) continue;
    final watched = Watched(
      YearTitle.anime(anime, private: private.contains(anime.key)),
      DateTime.fromMillisecondsSinceEpoch(number(line['createdAt']) * 1000),
      count: count,
      length: anime.duration,
    );
    if (status == 'completed' && known.isEmpty ||
        watched.minutes > _nightMost) {
      whole.add(watched);
      final minutes = math.max(count, anime.episodes) * anime.duration;
      nights.update(
        nightOf(watched.at),
        (sum) => sum + minutes,
        ifAbsent: () => minutes,
      );
    }
    if (status == 'completed') known.add(anime.episodes);
    out.add(watched);
  }
  return [
    for (final w in out)
      if (whole.contains(w) && nights[nightOf(w.at)]! > _nightMost)
        Watched(w.title, w.at, count: 0)
      else
        w,
  ];
}

/// What the lists say about [year] that is not in [have]: a show started in
/// it has been watched in it. [alone] means there is no log beside the lists,
/// so a show with only an end date counts too.
List<Watched> watchedInLists(
  int year,
  Iterable<ListEntry> lists,
  List<Watched> have, {
  required bool alone,
}) {
  final out = <Watched>[];
  for (final e in lists) {
    final title = YearTitle.anime(e.anime, private: e.isPrivate);
    final counts =
        e.startedAt.year == year ||
        alone && e.startedAt.year == 0 && e.completedAt.year == year;
    if (!counts || e.progress == 0) continue;
    final known = have.where((w) => w.title.key == title.key);
    if (known.any((w) => w.count == 0)) continue;
    final counted = _sum(
      known.where((w) => w.day.year == year),
      (w) => w.count,
    );
    final left = (title.film ? 1 : e.progress) - counted;
    if (left <= 0) continue;
    DateTime? day(FuzzyDate d) => d.year == year && d.month > 0
        ? DateTime(year, d.month, d.day == 0 ? 15 : d.day, 12)
        : null;
    final changed = e.updatedAt?.toLocal();
    out.add(
      Watched(
        title,
        day(e.completedAt) ??
            (changed?.year == year ? changed : null) ??
            day(e.startedAt) ??
            DateTime(year, 12, 31, 12),
        count: left,
        length: e.anime.duration,
        timed: false,
      ),
    );
  }
  return out;
}

/// [have] with what this device counted in [year]. It knows to the minute when
/// an episode ended, so where it saw as much as the trackers, it is believed.
List<Watched> withDevice(
  int year,
  List<Watched> have,
  Map<String, ShowStats> stats,
  YearTitle? Function(String key) titleOf,
) {
  final out = [...have];
  for (final MapEntry(:key, value: show) in stats.entries) {
    final nights = {
      for (final e in show.nights.entries)
        if (e.key.startsWith('$year-')) e.key: e.value,
    };
    if (nights.isEmpty) continue;
    final from = (nights.keys.toList()..sort()).first;
    bool same(Watched w) =>
        w.title.key == key && nightOf(w.at).compareTo(from) >= 0;
    final known = out.where(same).toList();
    if (_sum(known, (w) => w.count) > _sum(nights.values, (n) => n[0])) {
      continue;
    }
    final title = known.firstOrNull?.title ?? titleOf(key);
    if (title == null) continue;
    out.removeWhere(same);
    for (final [count, until] in nights.values) {
      out.add(
        Watched(
          title,
          DateTime.fromMillisecondsSinceEpoch(until * 1000),
          count: count,
          length: show.episodes == 0
              ? 0
              : (show.seconds / show.episodes / 60).round(),
        ),
      );
    }
  }
  return out;
}

/// Reads the book of a year for one profile.
class YearReader {
  YearReader({
    required this.auth,
    required this.tracking,
    required this.trakt,
    required this.movies,
    required this.store,
    this.wait = const Duration(seconds: 61),
  });
  final AuthService auth;
  final TrackingService tracking;
  final Trakt trakt;
  final MovieService movies;
  final AppStore store;

  /// How long AniList has to rest after too many questions.
  final Duration wait;

  /// Whether there is anything to write a book from.
  bool get possible =>
      auth.hasAccounts ||
      trakt.signedIn ||
      WatchStats.of(store).shows.isNotEmpty;

  String _key(int year) => 'YourYear.$year';

  /// Whose year it is: another sign-in means another book.
  String get _who => [
    for (final a in auth.accounts.values) '${a.service}:${a.username}',
    if (trakt.signedIn) 'Trakt:${trakt.username}',
  ].join(' ');

  /// The book as it was read last, to open at once.
  YearBook? saved(int year) {
    final data = store.cache(_key(year));
    if (data is! Map || data['who'] != _who) return null;
    try {
      return YearBook.fromJson((data['book'] as Map).cast<String, dynamic>());
    } catch (caught) {
      logCaught('your_year', caught);
      return null;
    }
  }

  Future<YearBook> read(int year) async {
    final who = _who, missing = <String>[];
    Future<T?> ask<T>(String name, Future<T> Function() from) async {
      try {
        return await from();
      } catch (caught) {
        logCaught('your_year', caught);
        missing.add(name);
        return null;
      }
    }

    final watched = <Watched>[], scores = <String, double>{};
    var lists = const <ListEntry>[];
    for (final service in ['AniList', 'MAL'].where(auth.signedIn)) {
      final page = await ask(
        service,
        () => tracking.list(service, adult: true, filterAdult: false),
      );
      if (page == null) continue;
      lists = page.entries;
      break;
    }
    if (auth.signedIn('AniList')) {
      final log = await ask('AniList', () => _log(year));
      watched.addAll(
        watchedInLog(
          log ?? const [],
          private: {
            for (final e in lists)
              if (e.isPrivate) e.anime.key,
          },
        ),
      );
    }
    watched.addAll(
      watchedInLists(year, lists, watched, alone: watched.isEmpty),
    );
    for (final e in lists) {
      if (e.score > 0) scores[e.anime.key] = e.score / 10;
    }
    final byMal = {
      for (final e in lists)
        if (e.anime.malId > 0) e.anime.malId: YearTitle.anime(e.anime),
    };
    if (trakt.signedIn) {
      final log = await ask(
        'Trakt',
        () => trakt.watchedBetween(_start(year), _start(year + 1)),
      );
      watched.addAll([
        for (final w in log ?? const <TraktWatch>[])
          // Anime is on the anime tracker already.
          if (lists.isEmpty || !w.title.isAnime)
            Watched(
              YearTitle.trakt(w.title),
              w.at,
              length: w.minutes,
              timed: !w.bulk,
            ),
      ]);
      scores.addAll({
        for (final (title, score)
            in await ask('Trakt', trakt.ratings) ?? const <(MediaTitle, int)>[])
          titleStatsKey(title.kind, title.trakt): score.toDouble(),
      });
    }
    final shows = {for (final h in store.allHistory) h.anime.key: h.anime};
    final titles = {
      for (final t in movies.started) titleStatsKey(t.kind, t.trakt): t,
    };
    final book = YearBook.of(
      year,
      withDevice(
        year,
        watched,
        {
          for (final MapEntry(:key, :value) in WatchStats.of(
            store,
          ).shows.entries)
            byMal[shows[key]?.malId]?.key ?? key: value,
        },
        (key) => switch ((shows[key], titles[key])) {
          (final Anime a, _) => YearTitle.anime(a),
          (_, final MediaTitle t) => YearTitle.trakt(t),
          _ => null,
        },
      ),
      scores: scores,
      missing: missing.toSet().toList(),
    );
    if (book.missing.isEmpty && who == _who) {
      await store.setCache(_key(year), {'who': who, 'book': book.toJson()});
    }
    return book;
  }

  /// AniList's log of [year]. A page holds 50 lines and counts as a question
  /// of its own, and AniList takes 30 of those a minute.
  Future<List<Json>> _log(int year) async {
    const together = 4, most = 48;
    final log = <Json>[];
    var rested = 0;
    for (var page = 1; page <= most;) {
      final Json answer;
      try {
        answer = await auth.graph(
          'query(\$id:Int,\$from:Int,\$to:Int){${[for (var i = 0; i < together; i++) 'p$i:Page(page:${page + i},perPage:50){pageInfo{hasNextPage} activities(userId:\$id,type:ANIME_LIST,createdAt_greater:\$from,createdAt_lesser:\$to,sort:ID){... on ListActivity{createdAt status progress media{id idMal title{romaji english native} format duration episodes isAdult coverImage{large extraLarge}}}}}'].join(' ')}}',
          {
            'id': auth.account('AniList')!.userId,
            'from': _start(year).millisecondsSinceEpoch ~/ 1000 - 1,
            'to': _start(year + 1).millisecondsSinceEpoch ~/ 1000,
          },
        );
      } on LoginFailure catch (caught) {
        if (caught.statusCode != 429 || rested == 2) rethrow;
        rested++;
        await Future<void>.delayed(wait);
        continue;
      }
      for (var i = 0; i < together; i++) {
        log.addAll(
          ((answer['p$i'] as Map)['activities'] as List).whereType<Map>().map(
            (line) => line.cast<String, dynamic>(),
          ),
        );
      }
      final last = (answer['p${together - 1}'] as Map)['pageInfo'] as Map;
      if (last['hasNextPage'] != true) break;
      page += together;
    }
    return log;
  }
}
