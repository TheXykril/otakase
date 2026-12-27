import 'dart:math' as math;

import '../data/app_log.dart';
import '../data/models.dart';
import '../data/play_request.dart';
import '../data/trakt.dart' show MediaTitle;
import '../data/watch_stats.dart';
import '../data/whole_story.dart';
import '../services.dart';
import '../ui/end_screen.dart';
import '../ui/movies_pages.dart' show titleCardsOf;
import '../ui/whole_story_page.dart' show seenOf;
import '../words/words.dart';
import '../words/dates.dart';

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
  if (minutes < 60) return tr('{n}m', {'n': minutes});
  return tr('{hours}h {minutes}m', {
    'hours': minutes ~/ 60,
    'minutes': '${minutes % 60}'.padLeft(2, '0'),
  });
}

String _day(DateTime d) => '${shortDayName(d.weekday)} ${shortDayAndMonth(d)}';

String _screen(String kind) => switch (kind) {
  'tv' => tr('Mostly on the TV'),
  'computer' => tr('Mostly on the computer'),
  'phone' => tr('Mostly on the phone'),
  _ => '',
};

/// The stats of a show: how long it was watched, then the longest night, how
/// long it took and what was skipped. Episodes finished before stats were
/// kept count at the show's usual length.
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
        tr('Longest night'),
        tr('{count} episodes', {'count': night.count}),
        tr('{day}, until {time}', {
          'day': _day(night.night),
          'time': clockTime(night.until),
        }),
      ),
    );
  }
  if (average > 0) {
    stats.add(
      EndStat(tr("Everyone's score"), average.toStringAsFixed(1), averageNote),
    );
  }
  if (kept != null && kept.skipped >= 60) {
    stats.add(
      EndStat(
        tr('Skipped'),
        tr('{skipped} min', {'skipped': (kept.skipped / 60).round()}),
        tr('of openings and endings'),
      ),
    );
  }
  // How long it took only means something when every episode was counted.
  if (kept != null && counted >= episodes && episodes > 1) {
    final days = math.max(1, ((kept.last - kept.first) / 86400).ceil());
    stats.add(
      EndStat(
        tr('Took you'),
        trn(days, '1 day', '{n} days'),
        _screen(kept.mainScreen),
      ),
    );
  }
  return (
    hero: seconds > 0 || episodes > 0
        ? EndStat(
            tr('You watched'),
            watchTime(seconds),
            trn(episodes, '1 episode', '{n} episodes'),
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
  void Function(Anime, int episode)? play,
  void Function(WholeStory)? whole,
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
  final story = await _storyOf(services, show);
  final part = story?.part(show);
  final place = story == null
      ? null
      : StoryPlace(story, (a) => seenOf(services, a));
  final next = part == null ? null : place?.after(part);
  // The part that came out next may only tell this one again.
  final repeat = part == null || next == null
      ? null
      : story!.main
            .where((p) => p.number > part.number && p.number < next.number)
            .where((p) => place!.sameAs(p) == part)
            .firstOrNull;
  final sequel = next?.anime ?? (part == null ? show.sequel : null);
  final picks = <EndPick>[
    if (sequel != null && store.visible(sequel))
      EndPick(
        card: sequel,
        note: next == null
            ? tr('Sequel')
            : tr('Part {number}', {'number': next.number}),
        name: next?.name,
        follows: true,
        open: () => open(sequel),
      ),
    for (final a
        in services.availability
            .visible(show.recommended.where(store.visible).toList())
            .where((a) => a.key != sequel?.key)
            .take(endPicks))
      EndPick(card: a, note: tr('Similar'), open: () => open(a)),
  ];
  final art = show.banner.isNotEmpty ? show.banner : show.coverLarge;
  final cover = show.coverLarge.isNotEmpty ? show.coverLarge : show.cover;
  if (!finished) {
    return EndingInfo(
      title: show.title,
      nativeTitle: show.nativeTitle,
      caughtUp: true,
      art: art,
      cover: cover,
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
    averageNote: tr('AniList average'),
  );
  final trackers = [
    if (services.auth.signedIn('AniList')) 'AniList',
    if (services.auth.signedIn('MAL')) 'MAL',
  ];
  return EndingInfo(
    title: show.title,
    nativeTitle: show.nativeTitle,
    kicker: film ? tr('Film complete') : tr('Series complete'),
    tracker: trackers.isEmpty
        ? tr('Marked completed')
        : tr('Marked completed on {services}', {
            'services': trackers.join(tr(' and ')),
          }),
    art: art,
    cover: cover,
    picks: picks,
    hero: numbers.hero,
    stats: numbers.stats,
    canScore: true,
    why: repeat == null
        ? ''
        : tr('{name} tells the same story again, so part {number} is next.', {
            'name': repeat.name,
            'number': next!.number,
          }),
    play: play == null || next == null || !store.visible(next.anime)
        ? null
        : (
            tr('Play part {number}', {'number': next.number}),
            () => play(next.anime, place!.episode(next)),
          ),
    whole: whole == null || story == null ? null : () => whole(story),
  );
}

/// The whole story of [show] when it is known soon enough for the end.
Future<WholeStory?> _storyOf(AppServices services, Anime show) async {
  if (show.related.isEmpty) return null;
  try {
    return await services.catalog
        .wholeStory(show, adult: services.store.flag('AdultContent'))
        .timeout(const Duration(seconds: 5));
  } catch (caught) {
    logCaught('ending', caught);
    return null;
  }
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
        note: tr('Similar'),
        open: () => open(t),
      ),
  ];
  final art = item.fanart.isNotEmpty ? item.fanart : item.poster;
  if (titleOngoing(item)) {
    return EndingInfo(
      title: item.title,
      caughtUp: true,
      art: art,
      cover: item.poster,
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
      averageNote: tr('Trakt average'),
    );
  } else {
    numbers = (
      hero: EndStat(
        tr('Runtime'),
        watchTime(item.runtime * 60),
        item.year > 0 ? '${item.year}' : '',
      ),
      stats: [
        if (item.rating > 0)
          EndStat(
            tr("Everyone's score"),
            item.rating.toStringAsFixed(1),
            tr('Trakt average'),
          ),
        EndStat(tr('Watched'), _day(DateTime.now()), clockTime(DateTime.now())),
      ],
    );
  }
  return EndingInfo(
    title: item.title,
    kicker: item.isShow ? tr('Series complete') : tr('Film complete'),
    tracker: services.trakt.signedIn
        ? tr('Logged on Trakt')
        : tr('Marked watched'),
    art: art,
    cover: item.poster,
    picks: picks,
    hero: numbers.hero,
    stats: numbers.stats,
    canScore: true,
  );
}
