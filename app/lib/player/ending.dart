import 'dart:math' as math;

import '../data/app_log.dart';
import '../data/models.dart';
import '../data/play_request.dart';
import '../data/trakt.dart' show MediaTitle;
import '../data/watch_stats.dart';
import '../services.dart';
import '../ui/end_screen.dart';
import '../ui/movies_pages.dart' show titleCardsOf;

/// How many picks the end screen offers besides the sequel.
const endPicks = 6;

/// Whether [anime] has no more episodes to come once [episode] is watched.
/// One still airing, or not out yet, has more.
bool animeFinished(Anime anime, int episode) =>
    anime.status == 'FINISHED' ||
    !const {'RELEASING', 'NOT_YET_RELEASED', 'HIATUS'}.contains(anime.status) &&
        anime.episodes > 0 &&
        episode >= anime.episodes;

/// Whether a series on Trakt has more episodes on the way.
bool titleOngoing(MediaTitle title) =>
    title.isShow &&
    const {
      'returning series',
      'in production',
      'planned',
      'upcoming',
      'pilot',
    }.contains(title.status.toLowerCase());

/// "9h 12m", or "48m" under an hour.
String watchTime(int seconds) {
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '${minutes}m';
  return '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';
}

String _day(DateTime d) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';
}

String _clock(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _screen(String kind) => switch (kind) {
  'tv' => 'Mostly on the TV',
  'computer' => 'Mostly on the computer',
  'phone' => 'Mostly on the phone',
  _ => '',
};

/// The stats tiles for a show: watch time as the big number, then the
/// longest night, how long it took and what was skipped. Episodes finished
/// before stats were kept count at the show's usual length.
({EndStat? hero, List<EndStat> stats}) showStats(
  ShowStats? kept, {
  required int episodes,
  required int episodeSeconds,
  double average = 0,
  String averageNote = '',
}) {
  final counted = kept?.episodes ?? 0;
  final seconds =
      (kept?.seconds ?? 0) + math.max(0, episodes - counted) * episodeSeconds;
  final stats = <EndStat>[];
  final night = kept?.longestNight;
  if (night != null) {
    stats.add(
      EndStat(
        'Longest night',
        '${night.count} eps',
        '${_day(night.night)}, until ${_clock(night.until)}',
      ),
    );
  }
  if (average > 0) {
    stats.add(
      EndStat("Everyone's score", average.toStringAsFixed(1), averageNote),
    );
  }
  if (kept != null && kept.skipped >= 60) {
    stats.add(
      EndStat(
        'Skipped',
        '${(kept.skipped / 60).round()} min',
        'of openings and endings',
      ),
    );
  }
  // How long it took only means something when every episode was counted.
  if (kept != null && counted >= episodes && episodes > 1) {
    final days = math.max(1, ((kept.last - kept.first) / 86400).ceil());
    stats.add(
      EndStat(
        'Took you',
        days == 1 ? '1 day' : '$days days',
        _screen(kept.mainScreen),
      ),
    );
  }
  return (
    hero: seconds > 0 || episodes > 0
        ? EndStat(
            'You watched',
            watchTime(seconds),
            episodes == 1 ? '1 episode' : '$episodes episodes, start to end.',
          )
        : null,
    stats: stats,
  );
}

/// Gathers the end of an anime: its details for the sequel, picks and
/// airing time, and this profile's stats.
Future<EndingInfo> animeEnding(
  AppServices services,
  Anime anime,
  int episode, {
  required void Function(Anime) open,
}) async {
  var show = anime;
  try {
    show = await services.catalog.detail(
      anime,
      adult: services.store.flag('AdultContent'),
    );
  } catch (caught) {
    logCaught('ending', caught);
    // Offline or AniList down: the end still shows, with less on it.
  }
  final finished = animeFinished(show, episode);
  final store = services.store;
  final sequel = show.sequel;
  final picks = <EndPick>[
    if (sequel != null && store.visible(sequel))
      EndPick(card: sequel, note: 'Sequel', open: () => open(sequel)),
    for (final a
        in services.availability
            .visible(show.recommended.where(store.visible).toList())
            .where((a) => a.key != sequel?.key)
            .take(endPicks))
      EndPick(card: a, note: 'Similar', open: () => open(a)),
  ];
  final art = show.banner.isNotEmpty ? show.banner : show.coverLarge;
  if (!finished) {
    return EndingInfo(
      title: show.title,
      caughtUp: true,
      art: art,
      picks: picks,
      nextAt: show.nextAiringAt > 0
          ? DateTime.fromMillisecondsSinceEpoch(show.nextAiringAt * 1000)
          : null,
      nextEpisode: show.nextEpisode > 0 ? show.nextEpisode : episode + 1,
      aired: math.max(show.airedEpisodes, episode),
      total: show.episodes,
    );
  }
  final film = show.format == 'MOVIE';
  final watched = store.entry(show)?.watched.length ?? 0;
  final episodes = film ? 1 : math.max(watched, 1);
  final numbers = showStats(
    WatchStats.of(store).show(show.key),
    episodes: episodes,
    episodeSeconds: show.duration * 60,
    average: show.score,
    averageNote: 'AniList average',
  );
  final trackers = [
    if (services.auth.signedIn('AniList')) 'AniList',
    if (services.auth.signedIn('MAL')) 'MAL',
  ];
  return EndingInfo(
    title: show.title,
    kicker: film
        ? 'Film complete'
        : show.episodes > 0
        ? 'Series complete · $episode / ${show.episodes}'
        : 'Series complete',
    tracker: trackers.isEmpty
        ? 'Marked completed'
        : 'Marked completed on ${trackers.join(' and ')}',
    art: art,
    cover: show.coverLarge.isNotEmpty ? show.coverLarge : show.cover,
    picks: picks,
    hero: numbers.hero,
    stats: numbers.stats,
    canScore: true,
  );
}

/// Gathers the end of a film or a series' last episode: related titles
/// from Trakt and this profile's stats. A file has nothing to gather.
Future<EndingInfo> titleEnding(
  AppServices services,
  PlayRequest request, {
  required void Function(MediaTitle) open,
}) async {
  final item = request.item;
  if (item == null) return EndingInfo(title: request.title);
  var related = <MediaTitle>[];
  try {
    related = await services.trakt.related(item);
  } catch (caught) {
    logCaught('ending', caught);
    // Offline or Trakt down: the end still shows, with less on it.
  }
  final cards = titleCardsOf(services);
  final picks = [
    for (final t in related.take(endPicks))
      EndPick(
        card: cards.card(t),
        title: t,
        note: 'Similar',
        open: () => open(t),
      ),
  ];
  final art = item.fanart.isNotEmpty ? item.fanart : item.poster;
  if (titleOngoing(item)) {
    return EndingInfo(
      title: item.title,
      caughtUp: true,
      art: art,
      picks: picks,
    );
  }
  final kept = WatchStats.of(services.store)
      .show(titleStatsKey(item.kind, item.trakt));
  final ({EndStat? hero, List<EndStat> stats}) numbers;
  if (item.isShow) {
    numbers = showStats(
      kept,
      episodes: math.max(kept?.episodes ?? 0, request.number),
      episodeSeconds: item.runtime * 60,
      average: item.rating,
      averageNote: 'Trakt average',
    );
  } else {
    numbers = (
      hero: EndStat(
        'Runtime',
        watchTime(item.runtime * 60),
        item.year > 0 ? '${item.title}, ${item.year}' : item.title,
      ),
      stats: [
        if (item.rating > 0)
          EndStat(
            "Everyone's score",
            item.rating.toStringAsFixed(1),
            'Trakt average',
          ),
        EndStat('Watched', _day(DateTime.now()), _clock(DateTime.now())),
      ],
    );
  }
  return EndingInfo(
    title: item.title,
    kicker: item.isShow ? 'Series complete' : 'Film complete',
    tracker: services.trakt.signedIn ? 'Logged on Trakt' : 'Marked watched',
    art: art,
    cover: item.poster,
    picks: picks,
    hero: numbers.hero,
    stats: numbers.stats,
    canScore: true,
  );
}
