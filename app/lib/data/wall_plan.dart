import 'dart:math' as math;

import '../words/dates.dart';
import '../words/words.dart';
import 'continuation.dart';
import 'home_widgets.dart';
import 'models.dart';
import 'wall_kanji.dart';

/// What a wallpaper looks like. [none] leaves the phone's own one alone.
enum WallLook { none, poster, kanji, shelf, gold }

/// A show the way a wallpaper has it.
class WallShow {
  const WallShow({
    required this.key,
    required this.title,
    this.kanji = '任',
    this.anilist = 0,
    this.poster = '',
    this.wide = '',
    this.episode = '',
    this.out = '',
    this.airingAt = 0,
    this.progress = 0,
  });

  factory WallShow.of(WidgetShow show) {
    final entry = show.entry, anime = entry.anime;
    return WallShow._anime(
      anime,
      // The time left of a film would be old after every look into it.
      episode: show.title != null || anime.format != 'MOVIE'
          ? switch (show.title) {
              final t? when !t.isShow => tr('Movie'),
              null => tr('Episode {episode}', {'episode': entry.episode}),
              _ => show.detail,
            }
          : tr('Movie'),
      progress: anime.episodes > 1
          ? (entry.episode - 1) / anime.episodes
          : entry.duration > 0
          // Whole tenths, so that a minute more paints nothing new.
          ? (entry.position / entry.duration * 10).floor() / 10
          : 0,
    );
  }

  factory WallShow.waiting(UpcomingEpisode next) => WallShow._anime(
    next.anime,
    episode: tr('Episode {episode}', {'episode': next.episode}),
    out: tr('Episode {episode} is out', {'episode': next.episode}),
    airingAt: next.airingAt,
    progress: next.anime.episodes > 1
        ? (next.episode - 1) / next.anime.episodes
        : 0,
  );

  factory WallShow.finished(Anime anime) =>
      WallShow._anime(anime, episode: '', progress: 1);

  factory WallShow._anime(
    Anime a, {
    required String episode,
    required double progress,
    String out = '',
    int airingAt = 0,
  }) => WallShow(
    key: a.key,
    title: a.title,
    kanji: kanjiOf(a.nativeTitle),
    anilist: math.max(a.id, 0),
    poster: a.coverLarge.isNotEmpty ? a.coverLarge : a.cover,
    wide: a.banner,
    episode: episode,
    out: out,
    airingAt: airingAt,
    progress: progress.clamp(0, 1).toDouble(),
  );

  final String key, title, kanji, poster, wide;
  final int anilist;

  /// "Episode 7", and what it says once that came out.
  final String episode, out;

  /// When it airs, in seconds since 1970, or 0 when it is there to watch.
  final int airingAt;

  /// How much of the show is watched, from 0 to 1.
  final double progress;

  /// Whether there is a picture of it to look for.
  bool get pictured => poster.isNotEmpty || wide.isNotEmpty;

  DateTime? get airs => airingAt > 0
      ? DateTime.fromMillisecondsSinceEpoch(airingAt * 1000)
      : null;

  /// Kanji nobody wants to see big on a phone: funeral, death, killing,
  /// misfortune, corpse, ruin.
  static const _grim = '葬死殺凶屍亡';

  /// Words in front of a title that say nothing about the show.
  static final _label = RegExp('劇場版|映画|新編集版|完全版|特別編|第[0-9０-９一二三四五六七八九十]+[期章部]');
  static final _kanji = RegExp('[\u4e00-\u9fff]');

  /// The first kanji of a Japanese title that can stand by itself, or our
  /// own when it has none.
  static String kanjiOf(String title) =>
      _kanji
          .allMatches(title.replaceAll(_label, ''))
          .map((m) => m[0]!)
          .where((k) => !_grim.contains(k) && wallKanji.contains(k))
          .firstOrNull ??
      '任';

  /// Everything of it that can be seen, to tell pictures apart.
  Object get look => [
    key,
    title,
    kanji,
    poster,
    wide,
    (progress * 100).round(),
  ];
}

/// One picture of the plan: which show leads from [at] on, and the others
/// beside it.
class WallTurn {
  const WallTurn(this.at, this.shows, {this.isOut = false, this.seed = 0});
  final DateTime at;

  /// The leading one first. Empty when nothing is being watched.
  final List<WallShow> shows;

  /// The leading show's next episode came out by then.
  final bool isOut;

  /// Changes how the gold runs.
  final int seed;

  /// The line under the title. The day has its name, since "today" would be
  /// wrong tomorrow.
  (String, String) words() {
    final lead = shows.firstOrNull;
    if (lead == null) return ('', '');
    final airs = lead.airs;
    if (airs == null) return (lead.episode, '');
    if (isOut) return (lead.out, '');
    final days = airs.difference(at).inDays;
    final day = days < 6 ? dayName(airs.weekday) : shortDayAndMonth(airs);
    final time =
        '${airs.hour.toString().padLeft(2, '0')}:'
        '${airs.minute.toString().padLeft(2, '0')}';
    return (lead.episode, '$day $time');
  }
}

/// What the wallpaper shows over the next [days]. Every day another of the
/// [shows], or always the first one. An episode that comes out changes the
/// picture of its show.
List<WallTurn> planWallpaper(
  List<WallShow> shows, {
  required bool daily,
  required DateTime now,
  int days = 7,
}) {
  if (shows.isEmpty) return [WallTurn(now, const [])];
  // While shows take turns, the last one watched must not push the others
  // around within a day.
  final order = daily
      ? ([...shows]..sort((a, b) => a.key.compareTo(b.key)))
      : shows;
  // A new day starts when most people sleep.
  DateTime morning(int day) => DateTime(now.year, now.month, now.day + day, 4);
  final first = now.isBefore(morning(0)) ? -1 : 0;
  final turns = <WallTurn>[];
  for (var d = 0; d < (daily ? days : 1); d++) {
    final from = d == 0 ? now : morning(first + d);
    final until = morning(first + (daily ? d + 1 : days));
    final date = morning(first + d);
    final number =
        DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    final lead = daily ? number % order.length : 0;
    final row = [
      for (var i = 0; i < order.length; i++) order[(lead + i) % order.length],
    ];
    final seed = daily ? number : 0;
    final airs = row.first.airs;
    final out = airs != null && !airs.isAfter(from);
    turns.add(WallTurn(from, row, isOut: out, seed: seed));
    if (airs != null && !out && airs.isBefore(until)) {
      turns.add(WallTurn(airs, row, isOut: true, seed: seed));
    }
  }
  return turns;
}
