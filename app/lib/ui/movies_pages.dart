import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/app_log.dart';
import '../core.dart';
import '../data/movies.dart';
import '../data/models.dart';
import '../data/search_filters.dart';
import '../data/store.dart';
import '../data/story.dart';
import '../data/trakt.dart';
import '../desktop/desktop_core.dart';
import '../player/cast_session.dart';
import '../services.dart';
import 'cast_controls.dart';
import 'components.dart';
import 'downloads_page.dart';
import 'play_on.dart';
import '../data/play_request.dart';
import '../data/to_play.dart';
import 'play.dart';
import 'episode_controls.dart';
import '../data/availability.dart';
import 'more_page.dart' show openDetail;
import 'open_book.dart';
import 'rate_prompt.dart';
import 'screen_menu.dart';
import 'show_page.dart' show episodeName;
import 'story_page.dart';
import 'tour.dart';
import '../words/words.dart';

/// Poster rows and cards are drawn for anime; a film or series is shown in
/// them under an id no AniList entry can have, and mapped back on open.
class TitleCards {
  final _byId = <int, MediaTitle>{};
  Anime card(MediaTitle t) {
    final id = -(t.trakt * 2 + (t.isShow ? 1 : 0)) - 10;
    _byId[id] = t;
    return Anime(
      id: id,
      malId: id,
      title: t.title,
      cover: t.poster,
      coverLarge: t.poster,
      banner: t.fanart,
      description: t.overview,
      format: t.isShow ? 'TV' : 'MOVIE',
      // Upcoming films and series are greyed like upcoming anime.
      status: upcomingTitle(t) ? 'NOT_YET_RELEASED' : '',
      year: t.year,
      duration: t.runtime,
      genres: t.genres.map(capitalized).toList(),
    );
  }

  MediaTitle? title(Anime a) => _byId[a.id];
}

final _cards = Expando<TitleCards>();

/// The cards films and series get on pages shared with anime (Home and
/// Search), so the shell can tell a film card from an anime one on open.
TitleCards titleCardsOf(AppServices services) =>
    _cards[services] ??= TitleCards();

/// What a film or series card in a Continue watching row says under it.
String titleCaption(MovieEntry e) {
  final left = e.duration > 0 && e.position > 0
      ? tr('{minutes} min left', {
          'minutes': ((e.duration - e.position) / 60).ceil(),
        })
      : '';
  if (e.title.isShow && e.episode > 0) {
    return left.isEmpty ? e.code : '${e.code} · $left';
  }
  return left.isEmpty ? tr('Movie') : tr('Movie · {left}', {'left': left});
}

/// The episode of a series to carry on with: the one stopped in, else the
/// one after the last watched.
TitleEpisode? titleUpNext(
  MovieService movies,
  MediaTitle title,
  List<TitleEpisode> episodes,
) {
  if (episodes.isEmpty) return null;
  final e = movies.entry(title);
  if (e != null && e.episode > 0) {
    final i = episodes.indexWhere(
      (x) => x.season == e.season && x.number == e.episode,
    );
    if (i >= 0) {
      final done = movies.watched(title, season: e.season, episode: e.episode);
      if (!done) return episodes[i];
      final later = episodes.skip(i + 1);
      final unseen = later
          .where(
            (x) => !movies.watched(title, season: x.season, episode: x.number),
          )
          .firstOrNull;
      // A show watched before carries on with the episode after.
      if (unseen ?? later.firstOrNull case final next?) return next;
    }
  }
  return episodes.firstWhere(
    (x) => !movies.watched(title, season: x.season, episode: x.number),
    orElse: () => episodes.first,
  );
}

/// Plays a film from where it was left, or a series from its next episode,
/// as Resume on Home does for anime. Opens the title page when the episodes
/// cannot be found.
Future<void> resumeTitle(
  BuildContext context,
  AppServices services,
  MediaTitle title,
  bool isTV,
) async {
  var episodes = <TitleEpisode>[];
  TitleEpisode? episode;
  if (title.isShow) {
    try {
      episodes = await services.trakt.episodes(title);
    } catch (caught) {
      logCaught('movies_pages', caught);
      // The title page explains and retries.
    }
    episode = titleUpNext(services.movies, title, episodes);
    if (!context.mounted) return;
    if (episode == null) return openTitle(context, services, title, isTV);
  }
  await startPlaying(
    context,
    services,
    ToPlay.title(
      titlePlay(services, title, episode: episode, episodes: episodes),
    ),
    isTV: isTV,
  );
}

Future<void> openTitle(
  BuildContext context,
  AppServices services,
  MediaTitle title,
  bool isTV,
) => Navigator.push(
  context,
  OtakaseRoute<void>(
    builder: (_) => TitlePage(services: services, title: title, isTV: isTV),
  ),
);

/// The shelves of the Movies & shows home: the viewer's own rows first,
/// then what is trending and popular on Trakt.
class MovieShelves {
  MovieShelves(this.trakt);
  final Trakt trakt;
  Future<Map<String, List<MediaTitle>>>? _loading;
  DateTime _loaded = DateTime(0);
  bool partialFailure = false;
  static const rows = {
    'Trending movies': ('movie', 'trending'),
    'Trending shows': ('show', 'trending'),
    'Popular movies': ('movie', 'popular'),
    'Popular shows': ('show', 'popular'),
    'Most watched this week': ('movie', 'watched'),
  };

  Future<Map<String, List<MediaTitle>>> load({bool refresh = false}) {
    if (refresh ||
        DateTime.now().difference(_loaded) > const Duration(hours: 3)) {
      _loading = null;
    }
    return _loading ??= () async {
      _loaded = DateTime.now();
      final results = await Future.wait([
        for (final row in rows.values) _row(row.$1, row.$2),
      ]);
      partialFailure = results.any((r) => r.$2);
      final out = Map.fromIterables(rows.keys, results.map((r) => r.$1));
      if (out.values.every((r) => r.isEmpty) && results.any((r) => r.$2)) {
        _loading = null;
        throw TraktFailure(tr('Trakt could not be reached.'));
      }
      return out;
    }();
  }

  (String, Future<List<MediaTitle>>)? _picks;
  DateTime _picked = DateTime(0);

  /// Films and series trending in any of [genres], taking turns.
  Future<List<MediaTitle>> picks(List<String> genres) {
    final wanted = categoriesOf(genres).expand((c) => c.titles).join(',');
    if (wanted.isEmpty) return Future.value(const []);
    final (asked, loading) = _picks ?? ('', null);
    if (loading != null &&
        asked == wanted &&
        DateTime.now().difference(_picked) < const Duration(hours: 3)) {
      return loading;
    }
    _picked = DateTime.now();
    final found = Future.wait([
      for (final kind in ['movie', 'show'])
        trakt.list(kind, 'trending', filters: {'genres': wanted}),
    ]).then((rows) => dealt(rows).where((t) => !t.isAnime).toList());
    _picks = (wanted, found);
    // A failed look is not kept.
    unawaited(
      found.then<void>((_) {}, onError: (Object _) => _picked = DateTime(0)),
    );
    return found;
  }

  Future<(List<MediaTitle>, bool)> _row(String kind, String order) async {
    try {
      return (await trakt.list(kind, order), false);
    } catch (caught) {
      logCaught('movies_pages', caught);
      return (<MediaTitle>[], true);
    }
  }
}

final _shelves = Expando<MovieShelves>();
MovieShelves shelvesOf(AppServices services) =>
    _shelves[services] ??= MovieShelves(services.trakt);

/// A found stream as the player takes it.
PlayableMedia playableOf(MoviePlayback p) {
  final headers = Map<String, String>.of(p.stream.headers);
  if (p.stream.referrer.isNotEmpty) headers['Referer'] = p.stream.referrer;
  return PlayableMedia(
    url: p.stream.url,
    headers: headers,
    subtitles: p.stream.subtitles,
    audioLanguage: p.audioLanguage,
    copy: '${p.source.name}:${p.server}',
    // Sources are never named to the viewer.
    label: languageTitle(p.source.languageName),
    language: p.source.languageName,
  );
}

/// Plays a film, or one episode of a series with the rest following.
PlayRequest titlePlay(
  AppServices services,
  MediaTitle title, {
  TitleEpisode? episode,
  List<TitleEpisode> episodes = const [],
}) {
  final movies = services.movies;
  final season = episode?.season ?? 0, number = episode?.number ?? 0;
  // The episode [step] places from this one in the whole list.
  PlayRequest? sibling(int step) {
    final i = episodes.indexWhere(
      (e) => e.season == season && e.number == number,
    );
    final j = i + step;
    if (i < 0 || j < 0 || j >= episodes.length) return null;
    return titlePlay(services, title, episode: episodes[j], episodes: episodes);
  }

  return PlayRequest(
    item: title,
    drawn: title.isDrawn,
    title: title.title,
    cover: title.poster,
    remote: {'title': title.remote, 'season': season, 'episode': number},
    subtitle: episode == null
        ? (title.year > 0 ? '${title.year}' : '')
        : episode.label,
    length:
        (episode != null && episode.runtime > 0
            ? episode.runtime
            : title.runtime) *
        60,
    open: (failed, scope, status) async {
      // Another device may have paused this further along; look while the
      // stream is found so the spot is fresh when playback starts.
      final pulled = failed.isEmpty ? movies.refreshResume() : null;
      final p = await movies.resolve(
        title,
        season: season,
        episode: number,
        scope: scope,
        status: status,
        skip: failed,
      );
      await pulled;
      return playableOf(p);
    },
    onPlaying: (source) => unawaited(movies.rememberSource(title, source)),
    otherLanguages: (playing, scope) => movies.otherLanguages(
      title,
      season: season,
      playing: playing,
      scope: scope,
    ),
    openLanguage: (language, scope) async => playableOf(
      await movies.resolve(
        title,
        season: season,
        episode: number,
        scope: scope,
        status: (_) {},
        language: language,
      ),
    ),
    resumeAt: (duration) {
      final e = movies.entry(title);
      if (e == null) return 0;
      if (title.isShow && (e.season != season || e.episode != number)) return 0;
      return e.resumeAt(duration);
    },
    onProgress: (position, duration, completed) {
      if (completed &&
          movies.finishes(
            title,
            [for (final e in episodes) (season: e.season, number: e.number)],
            season: season,
            episode: number,
          )) {
        services.titleRatingDue = title;
      }
      return movies.progress(
        title,
        position,
        duration,
        season: season,
        episode: number,
        completed: completed,
        quiet: !completed,
      );
    },
    onScrobble: (action, percent) => unawaited(
      movies.scrobble(action, title, percent, season: season, episode: number),
    ),
    skips: title.tmdb <= 0
        ? null
        : episode == null
        ? (length, scope) =>
              services.skipTimes.lookupMovie(title.tmdb, length, scope: scope)
        : (length, scope) => services.skipTimes.lookupShow(
            title.tmdb,
            season,
            number,
            length,
            scope: scope,
          ),
    number: number,
    count: episodes.where((e) => e.season == season).length,
    next: episode == null ? null : () => sibling(1),
    previous: episode == null ? null : () => sibling(-1),
    pick: episode == null
        ? null
        : (n) {
            final e = episodes
                .where((e) => e.season == season && e.number == n)
                .firstOrNull;
            return e == null
                ? null
                : titlePlay(services, title, episode: e, episodes: episodes);
          },
  );
}

class TitlePage extends StatefulWidget {
  const TitlePage({
    super.key,
    required this.services,
    required this.title,
    required this.isTV,
  });
  final AppServices services;
  final MediaTitle title;
  final bool isTV;
  @override
  State<TitlePage> createState() => _TitlePageState();
}

class _TitlePageState extends State<TitlePage> {
  late MediaTitle title = widget.title;
  List<TitleEpisode> episodes = [];
  bool loadingEpisodes = false, episodesLoaded = false;
  String episodeError = '';
  int season = 1;
  MovieService get movies => widget.services.movies;

  /// Episodes shown despite the spoiler setting, for this visit only.
  final revealed = <String>{};
  final episodeFocus = <String, FocusNode>{};
  final jumpFocus = FocusNode(debugLabel: 'Go to episode');
  final shelf = GlobalKey<EpisodeShelfState>();
  List<MediaTitle> related = [];
  final cards = TitleCards();

  @override
  void initState() {
    super.initState();
    unawaited(
      load().then((_) async {
        if (!mounted) return;
        await showNoteOnce(context, widget.services, titleListNote);
      }),
    );
    unawaited(loadRelated());
    unawaited(widget.services.availability.checkTitle(widget.title));
  }

  @override
  void dispose() {
    for (final n in episodeFocus.values) {
      n.dispose();
    }
    jumpFocus.dispose();
    super.dispose();
  }

  Future<void> loadRelated() async {
    try {
      final found = await widget.services.trakt.related(widget.title);
      if (mounted) setState(() => related = found);
    } catch (caught) {
      logCaught('movies_pages', caught);
      /* The page works without it. */
    }
  }

  Future<void> load({bool preserveSeason = false}) async {
    if (title.isShow) {
      setState(() {
        loadingEpisodes = true;
        episodeError = '';
      });
    }
    if (title.overview.isEmpty || title.fanart.isEmpty) {
      try {
        final full = await widget.services.trakt.details(title);
        if (mounted) setState(() => title = full);
      } catch (caught) {
        logCaught('movies_pages', caught);
        /* The list entry has enough to play from. */
      }
    }
    if (!mounted || !title.isShow) return;
    try {
      final list = await widget.services.trakt.episodes(title);
      if (!mounted) return;
      final e = movies.entry(title);
      setState(() {
        episodes = list;
        if (!episodesLoaded ||
            !preserveSeason ||
            !list.any((episode) => episode.season == season)) {
          season = e != null && e.season > 0
              ? e.season
              : (list.isEmpty ? 1 : list.first.season);
        }
        episodesLoaded = true;
      });
    } catch (caught) {
      logCaught('movies_pages', caught);
      if (mounted) {
        setState(() => episodeError = tr('Episodes could not be loaded.'));
      }
    } finally {
      if (mounted) setState(() => loadingEpisodes = false);
    }
  }

  /// The cast that plays this film or series, and the episode it is at.
  CastSession? get cast => switch (widget.services.casting.value) {
    final cast? when onCast(cast) => cast,
    _ => null,
  };
  bool onCast(CastSession cast) => cast.request?.item?.key == title.key;
  TitleEpisode? castEpisode(CastSession cast) {
    final remote = cast.request?.remote;
    return episodes
        .where(
          (e) =>
              e.season == remote?['season'] && e.number == remote?['episode'],
        )
        .firstOrNull;
  }

  ToPlay toPlay([TitleEpisode? episode, int startAt = 0]) => ToPlay.title(
    titlePlay(widget.services, title, episode: episode, episodes: episodes),
    startAt: startAt,
  );

  Future<void> play([TitleEpisode? episode, int startAt = 0]) async {
    final cast = this.cast;
    if (cast != null &&
        castEpisode(cast)?.code == episode?.code &&
        startAt == 0) {
      return cast.control('toggle');
    }
    await startPlaying(
      context,
      widget.services,
      toPlay(episode, startAt),
      isTV: widget.isTV,
      onPage: true,
    );
  }

  /// The episode to carry on with: the one stopped in, else the one after
  /// the last watched.
  TitleEpisode? get upNext => titleUpNext(movies, title, episodes);

  /// What happened before the next episode, once the series was left alone
  /// for weeks.
  StoryDetails? get story {
    final entry = movies.entry(title), next = upNext;
    if (entry == null || next == null || seen(next)) return null;
    final last = DateTime.fromMillisecondsSinceEpoch(entry.updated);
    if (!StorySoFar.forgotten(last)) return null;
    final before = [
      for (final e in episodes.takeWhile((e) => e.code != next.code))
        if (seen(e)) e,
    ];
    final story = StorySoFar.of([
      for (final e in before)
        Scene(
          season: e.season,
          episode: e.number,
          still: e.thumbnail,
          words: e.overview,
        ),
    ], last);
    if (story == null) return null;
    final resumed = resumeOf(next) > 0;
    void leaveFor(TitleEpisode e, [int startAt = 0]) {
      Navigator.pop(context);
      unawaited(play(e, startAt));
    }

    return StoryDetails(
      story: story,
      title: title.title,
      last: before.last.code,
      unfinished: resumed ? next.code : '',
      play: '${resumed ? tr('Resume') : tr('Play')} ${next.code}',
      onPlay: () => leaveFor(next),
      again: resumed
          ? tr('{code} from its start', {'code': next.code})
          : tr('From {code}', {'code': episodes.first.code}),
      onAgain: () => resumed ? leaveFor(next, 1) : leaveFor(episodes.first, 1),
      onScene: (scene) => unawaited(
        episodeInfo(
          before.firstWhere(
            (e) => e.season == scene.season && e.number == scene.episode,
          ),
          leaving: () => Navigator.pop(context),
        ),
      ),
    );
  }

  Future<void> download([TitleEpisode? episode]) =>
      downloadTitle(context, widget.services, title, episode: episode);

  bool get wide => widget.isTV || isDesktop;

  /// The episodes of the season on the shelf.
  List<TitleEpisode> get shown => [
    for (final e in episodes)
      if (e.season == season) e,
  ];

  bool seen(TitleEpisode e) =>
      movies.watched(title, season: e.season, episode: e.number);

  /// The place on the shelf of the episode that plays on another screen, or
  /// of the one to carry on with.
  int get startIndex {
    final next = switch (cast) {
      final cast? => castEpisode(cast),
      null => upNext,
    };
    return next == null
        ? 0
        : max(0, shown.indexWhere((e) => e.code == next.code));
  }

  /// Where a film stands, once it was started.
  String get filmState {
    if (title.isShow) return '';
    if (movies.watched(title)) return tr('Watched');
    final entry = movies.entry(title);
    if (entry == null || !entry.started) return '';
    final left = entry.duration - entry.position;
    return left > 0
        ? tr('{length} left', {'length': lengthText(max(1, left ~/ 60))})
        : tr('Started');
  }

  TitleAbout get about => TitleAbout(
    overview: title.overview,
    tagline: title.tagline,
    lines: wide ? null : 3,
    facts: {
      tr('Genres'): title.genres.map(genreTitle).join(', '),
      tr('Network'): title.network,
      tr('Rated'): title.certification,
      tr('Length'): title.runtime == 0
          ? ''
          : title.isShow
          ? tr('{length} per episode', {'length': lengthText(title.runtime)})
          : lengthText(title.runtime),
    },
  );

  Widget actions(BuildContext context) {
    final entry = movies.entry(title);
    final next = upNext;
    final watched = movies.watched(title);
    final resume = title.isShow
        ? (next != null &&
              entry != null &&
              entry.season == next.season &&
              entry.episode == next.number &&
              entry.started)
        : entry?.started ?? false;
    final unavailable = !title.isShow || next != null
        ? null
        : loadingEpisodes
        ? tr('Episode information is loading.')
        : episodeError.isNotEmpty
        ? tr('Episode information is unavailable. Retry below.')
        : tr('No aired episodes are available.');
    final verb = resume ? tr('Resume') : tr('Play');
    final playLabel = title.isShow && next == null
        ? loadingEpisodes
              ? tr('Loading episodes')
              : episodeError.isNotEmpty
              ? tr('Episodes unavailable')
              : tr('No episodes yet')
        : playLabelOn(
            widget.services,
            resume: resume,
            here: next == null ? verb : '$verb ${next.code}',
          );
    final controls = FrameOutdent(
      child: !widget.isTV
          ? phoneActions(playLabel, next, unavailable, watched)
          : RemoteButtonRow(
              isTV: widget.isTV,
              onDown: shown.isEmpty ? null : () => bring(shown[startIndex]),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  AppButton(
                    key: const Key('title-play'),
                    disabledReason: unavailable,
                    label: playLabel,
                    icon: LucideIcons.play,
                    filled: true,
                    autofocus: true,
                    isTV: widget.isTV,
                    onPressed: title.isShow && next == null
                        ? null
                        : () => play(next),
                  ),
                  if (isDesktop)
                    ScreenButton(
                      key: const Key('title-screen'),
                      services: widget.services,
                      isTV: widget.isTV,
                    ),
                  NoteSpot(
                    'title-list',
                    child: AppButton(
                      key: const Key('title-watchlist'),
                      label: movies.onWatchlist(title)
                          ? tr('On watchlist')
                          : tr('Watchlist'),
                      icon: movies.onWatchlist(title)
                          ? LucideIcons.bookmarkCheck
                          : LucideIcons.bookmarkPlus,
                      isTV: widget.isTV,
                      onPressed: () => movies.setWatchlist(
                        title,
                        !movies.onWatchlist(title),
                      ),
                    ),
                  ),
                  AppButton(
                    key: const Key('title-rate'),
                    label: movies.score(title) > 0
                        ? tr('Rated {score}/10', {'score': movies.score(title)})
                        : tr('Rate'),
                    icon: LucideIcons.star,
                    isTV: widget.isTV,
                    onPressed: () => unawaited(
                      askTitleRating(
                        context,
                        widget.services,
                        title,
                        widget.isTV,
                        finished: false,
                      ),
                    ),
                  ),
                  if (!title.isShow) ...[
                    AppButton(
                      key: const Key('title-watched'),
                      label: watched ? tr('Watched') : tr('Mark watched'),
                      icon: watched
                          ? LucideIcons.circleCheck
                          : LucideIcons.circle,
                      isTV: widget.isTV,
                      onPressed: () => movies.markWatched(title, !watched),
                    ),
                    // Downloads are for phones and computers; a TV streams.
                    if (isDesktop)
                      AppButton(
                        key: const Key('title-download'),
                        label: tr('Download'),
                        icon: LucideIcons.download,
                        isTV: widget.isTV,
                        onPressed: () => download(),
                      ),
                  ],
                  if (shown.length > 12) jumpButton(),
                  if (!about.isEmpty)
                    AppButton(
                      key: const Key('title-about'),
                      label: tr('About'),
                      icon: LucideIcons.info,
                      isTV: widget.isTV,
                      onPressed: () =>
                          openDetail(context, about.page(), widget.isTV),
                    ),
                ],
              ),
            ),
    );
    if (unavailable == null) return controls;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        controls,
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            unavailable,
            key: const Key('title-action-explanation'),
            style: uiStyle(context, color: muted),
          ),
        ),
      ],
    );
  }

  /// Phone: the primary button, then one row of compact actions with the
  /// rest under ⋯, like the anime page.
  Widget phoneActions(
    String playLabel,
    TitleEpisode? next,
    String? unavailable,
    bool watched,
  ) {
    final noEpisode = title.isShow && next == null;
    final listed = movies.onWatchlist(title);
    final rated = movies.score(title);
    Future<void> more() async {
      final rate = rated > 0
          ? tr('Rated {rated}/10 · change', {'rated': rated})
          : tr('Rate');
      final mark = watched ? tr('Mark unwatched') : tr('Mark watched');
      final save = tr('Download');
      final link = widget.services.remoteLink.value;
      final queue = !noEpisode && remoteQueues(link)
          ? tr('Add to queue on {name}', {'name': link!.tv.name})
          : '';
      final choice = await chooseValue(context, title.title, [
        rate,
        if (!title.isShow) mark,
        if (!title.isShow) save,
        if (queue.isNotEmpty) queue,
      ]);
      if (!mounted || choice == null) return;
      if (choice == rate) {
        await askTitleRating(
          context,
          widget.services,
          title,
          widget.isTV,
          finished: false,
        );
      } else if (choice == mark) {
        await movies.markWatched(title, !watched);
      } else if (choice == save) {
        await download();
      } else {
        final what = toPlay(next);
        await queueOnTV(
          context,
          widget.services,
          link!.tv,
          what.forTV!,
          what.name,
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppButton(
          key: const Key('title-play'),
          disabledReason: unavailable,
          label: playLabel,
          icon: LucideIcons.play,
          filled: true,
          autofocus: true,
          onPressed: noEpisode ? null : () => play(next),
        ),
        const SizedBox(height: KageSpace.s2),
        ActionRow(
          screen: ScreenButton(
            key: const Key('title-screen'),
            services: widget.services,
            inRow: true,
          ),
          list: NoteSpot(
            'title-list',
            child: AppButton(
              key: const Key('title-watchlist'),
              label: listed ? tr('On watchlist') : tr('Watchlist'),
              icon: tightActions(context)
                  ? null
                  : listed
                  ? LucideIcons.bookmarkCheck
                  : LucideIcons.bookmarkPlus,
              size: ButtonSize.sm,
              frameGap: ActionRow.frameGap,
              onPressed: () => movies.setWatchlist(title, !listed),
            ),
          ),
          more: AppButton(
            key: const Key('title-more'),
            label: tr('More actions'),
            icon: LucideIcons.ellipsis,
            iconOnly: true,
            size: ButtonSize.sm,
            frameGap: ActionRow.frameGap,
            onPressed: () => unawaited(more()),
          ),
        ),
      ],
    );
  }

  /// Whether [e]'s still and name stay covered by the spoiler setting.
  bool hiddenEpisode(TitleEpisode e) =>
      widget.services.store.flag('HideEpisodeSpoilers') &&
      !revealed.contains(e.code) &&
      !seen(e);

  /// Where [e] was left, in seconds, 0 when it was not started.
  int resumeOf(TitleEpisode e) {
    final entry = movies.entry(title);
    if (entry == null ||
        entry.season != e.season ||
        entry.episode != e.number ||
        !entry.started) {
      return 0;
    }
    return entry.position;
  }

  FocusNode focusFor(TitleEpisode e) =>
      episodeFocus.putIfAbsent(e.code, () => FocusNode(debugLabel: e.code));

  Widget episodeArt(TitleEpisode e, {double width = 560}) {
    final height = width * 9 / 16;
    final still = e.thumbnail.isNotEmpty ? e.thumbnail : title.fanart;
    if (still.isNotEmpty) {
      return CoverImage(
        still,
        banner: e.thumbnail.isEmpty,
        width: width,
        height: height,
      );
    }
    return EpisodeArtFallback(
      title.poster,
      e.number,
      width: width,
      height: height,
    );
  }

  String airdate(TitleEpisode e) => e.aired == null
      ? ''
      : '${e.aired!.year}-${e.aired!.month.toString().padLeft(2, '0')}-${e.aired!.day.toString().padLeft(2, '0')}';

  /// The episode's still, name, date and summary, with Play.
  /// [leaving] closes a page that stands between this one and the player.
  Future<void> episodeInfo(TitleEpisode e, {VoidCallback? leaving}) =>
      openDetail(
        context,
        StatefulBuilder(
          builder: (context, update) => EpisodeInfo(
            episode: e.number,
            heading: e.code,
            title: e.title.isEmpty
                ? tr('Episode {number}', {'number': e.number})
                : e.title,
            airdate: airdate(e),
            description: e.overview,
            duration: e.runtime > 0 ? e.runtime : title.runtime,
            position: resumeOf(e),
            seen: seen(e),
            hidden: hiddenEpisode(e),
            isTV: widget.isTV,
            artwork: episodeArt(e),
            onPlay: () {
              Navigator.pop(context);
              leaving?.call();
              unawaited(play(e));
            },
            onWatched: () async {
              await movies.markWatched(
                title,
                !seen(e),
                season: e.season,
                episode: e.number,
              );
              if (context.mounted) update(() {});
            },
            // Downloads are for phones and computers; a TV streams.
            onDownload: widget.isTV && !isDesktop
                ? null
                : () => unawaited(download(e)),
            onReveal: () {
              setState(() => revealed.add(e.code));
              update(() {});
            },
          ),
        ),
        widget.isTV,
      );

  Widget jumpButton({bool iconOnly = false}) => AppButton(
    key: const Key('title-episode-jump'),
    focusNode: jumpFocus,
    label: tr('Go to episode'),
    icon: LucideIcons.hash,
    iconOnly: iconOnly,
    size: iconOnly ? ButtonSize.sm : ButtonSize.md,
    isTV: widget.isTV,
    onPressed: () => unawaited(jumpToEpisode()),
  );

  /// Picks an episode of the season by number and moves to it.
  Future<void> jumpToEpisode() async {
    final target = await chooseEpisode(
      context,
      total: shown.last.number,
      current: shown[startIndex].number,
      isTV: widget.isTV,
    );
    if (!mounted) return;
    final e = shown.where((e) => e.number == target).firstOrNull;
    (e == null ? jumpFocus : await bring(e))?.requestFocus();
  }

  /// Brings [e] onto the shelf, for the remote to go to.
  Future<FocusNode?> bring(TitleEpisode e) async {
    await shelf.currentState?.show(shown.indexOf(e));
    return mounted ? focusFor(e) : null;
  }

  /// Marks every episode of the season watched, after asking.
  Future<void> markSeason() async {
    final of = season, all = shown;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Mark season watched?')),
        content: Text(
          movies.trakt.signedIn
              ? tr(
                  'Every episode of season {of} is marked watched here and on Trakt.',
                  {'of': of},
                )
              : tr('Every episode of season {of} is marked watched.', {
                  'of': of,
                }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(tr('Mark watched')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await movies.markSeasonWatched(title, of, [for (final e in all) e.number]);
  }

  Widget still(TitleEpisode e, double width) {
    final watched = seen(e), seconds = watched ? 0 : resumeOf(e);
    final length = seconds > 0 ? movies.entry(title)!.duration : 0;
    final minutes = e.runtime > 0 ? e.runtime : title.runtime;
    final cast = this.cast;
    final playing = cast != null && castEpisode(cast)?.code == e.code;
    return EpisodeStill(
      key: ValueKey('episode-${e.code}'),
      number: e.number,
      name: hiddenEpisode(e) ? '' : episodeName(e.title, e.number),
      state: playing
          ? cast.device.playsNow
          : watched
          ? tr('Watched')
          : length > seconds
          ? tr('{minutes} min left', {
              'minutes': max(1, (length - seconds) ~/ 60),
            })
          : seconds > 0
          ? tr('Started')
          : minutes > 0
          ? lengthText(minutes)
          : airdate(e),
      width: width,
      art: episodeArt(e, width: width),
      isTV: widget.isTV,
      focusNode: focusFor(e),
      seen: watched,
      resumed: seconds > 0,
      current: cast == null ? started && e.code == upNext?.code : playing,
      playing: playing,
      hidden: hiddenEpisode(e),
      onPlay: () => play(e),
      onMore: () => unawaited(episodeInfo(e)),
    );
  }

  /// Whether any of it was watched.
  bool get started =>
      (movies.entry(title)?.started ?? false) || episodes.any(seen);

  Widget episodeShelf() {
    final all = shown;
    final seasons = <int, int>{};
    for (final e in episodes) {
      seasons.update(e.season, (n) => n + 1, ifAbsent: () => 1);
    }
    final menu = seasons.length > 1 || !all.every(seen);
    return EpisodeShelf(
      key: shelf,
      isTV: widget.isTV,
      id: '${title.key}-$season',
      count: all.length,
      start: startIndex,
      spineFocus: menu,
      spine: (height) => SeasonSpine(
        isTV: widget.isTV,
        kanji: '$season',
        name: tr('Season'),
        height: height,
        seasons: {
          for (final s in seasons.keys.toList()..sort()) s: seasons[s]!,
        },
        season: season,
        onSeason: (s) => setState(() => season = s),
        onWatched: all.every(seen) ? null : () => unawaited(markSeason()),
      ),
      still: (i, width) => still(all[i], width),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListenableBuilder(
      listenable: movies,
      builder: (context, _) => WithCast(
        services: widget.services,
        plays: onCast,
        builder: (context, cast) {
          final playing = cast == null ? null : castEpisode(cast);
          final side = EdgeInsets.symmetric(horizontal: wide ? 48 : 20);
          final all = shown;
          return OpenBookPage(
            services: widget.services,
            isTV: widget.isTV,
            backKey: const Key('title-back'),
            title: title.title,
            cover: title.poster,
            banner: title.fanart,
            overview: title.overview,
            state: filmState,
            facts: [
              if (title.year > 0) '${title.year}',
              if (title.isShow)
                episodes.isEmpty
                    ? tr('Series')
                    : trn(episodes.length, '{n} episode', '{n} episodes')
              else if (title.runtime > 0)
                lengthText(title.runtime),
              if (title.certification.isNotEmpty) title.certification,
              if (title.network.isNotEmpty) title.network,
              if (title.rating > 0) '★ ${title.rating.toStringAsFixed(1)}',
            ],
            actions: actions(context),
            playing: cast == null
                ? null
                : castHead(
                    cast,
                    isTV: widget.isTV,
                    still: playing == null || hiddenEpisode(playing)
                        ? ''
                        : playing.thumbnail,
                    episode: playing == null
                        ? null
                        : CastEpisode(
                            playing.number,
                            hiddenEpisode(playing)
                                ? ''
                                : episodeName(playing.title, playing.number),
                          ),
                  ),
            story: switch (story) {
              final story? => StoryStrip(story),
              null => null,
            },
            sections: [
              SizedBox(height: wide ? 24 : 16),
              if (movies.lastError case final problem?)
                Padding(
                  padding: side,
                  child: Text(
                    problem,
                    style: uiStyle(context, size: 15, color: warn),
                  ),
                ),
              if (title.isShow) ...[
                EpisodesHeading(
                  isTV: widget.isTV,
                  count: all.isEmpty
                      ? ''
                      : tr('{where} of {all} watched', {
                          'where': all.where(seen).length,
                          'all': all.length,
                        }),
                  tools: [
                    if (!wide && all.length > 12) jumpButton(iconOnly: true),
                  ],
                ),
                if (loadingEpisodes && episodes.isEmpty)
                  Padding(
                    padding: side,
                    child: const SkeletonList(rows: 2, height: 72),
                  )
                else if (episodeError.isNotEmpty)
                  FailureView(
                    message: episodeError,
                    onRetry: () => load(preserveSeason: true),
                    isTV: widget.isTV,
                  )
                else if (all.isEmpty)
                  EmptyState(
                    message: tr('No episodes to display yet.'),
                    action: Text(tr('Check back after an episode airs.')),
                  )
                else
                  episodeShelf(),
              ],
              if (!wide && !about.isEmpty) AboutSection(about),
              // Films or shows like this one, from Trakt.
              PosterRow(
                title: tr('More like this'),
                items: [
                  for (final t in widget.services.availability.visibleTitles(
                    related,
                  ))
                    cards.card(t),
                ],
                isTV: widget.isTV,
                onOpen: (a) {
                  if (cards.title(a) case final t?) {
                    unawaited(
                      openTitle(context, widget.services, t, widget.isTV),
                    );
                  }
                },
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Shows a sign-in dialog until [done] tells how it went: true once signed
/// in, false when it ran out or was turned down, null when the viewer left.
Future<bool?> _whileSigningIn(
  BuildContext context,
  Future<bool> done,
  WidgetBuilder builder,
) async {
  BuildContext? open;
  unawaited(
    done.then((ok) {
      if (open case final dialog? when dialog.mounted) {
        Navigator.pop(dialog, ok);
      }
    }),
  );
  final result = await showDialog<bool>(
    context: context,
    builder: (dialog) => builder(open = dialog),
  );
  open = null;
  return result;
}

/// Says how a Trakt sign-in ended and pulls the lists after a good one.
void _traktSignInEnded(BuildContext context, AppServices services, bool ok) {
  final name = services.trakt.username;
  ScaffoldMessenger.of(context).showSnackBar(
    placeNote(
      context,
      SnackBar(
        content: Text(
          ok
              ? name.isEmpty
                    ? tr('Signed in to Trakt.')
                    : tr('Signed in to Trakt as {name}.', {'name': name})
              : tr('Trakt did not sign you in. Try again.'),
        ),
      ),
    ),
  );
  if (ok) unawaited(services.movies.sync(force: true));
}

/// Trakt sign-in. A computer opens Trakt in its browser and gets the
/// approval straight back, like AniList and MAL; phones and TVs use Trakt's
/// device sign-in: a short code to enter at trakt.tv/activate.
Future<void> traktSignIn(
  BuildContext context,
  AppServices services,
  bool isTV,
) async {
  if (isDesktop) return _traktBrowserSignIn(context, services);
  final trakt = services.trakt;
  TraktDeviceCode code;
  try {
    code = await trakt.startSignIn();
  } catch (caught) {
    logCaught('movies_pages', caught);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        placeNote(
          context,
          SnackBar(content: Text(tr('Trakt could not be reached. Try again.'))),
        ),
      );
    }
    return;
  }
  if (!context.mounted) return;
  var cancelled = false;
  final done = trakt.finishSignIn(code, cancelled: () => cancelled);
  final ok = await _whileSigningIn(
    context,
    done,
    (dialog) => AlertDialog(
      title: Text(tr('Sign in to Trakt')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            isTV
                ? tr(
                    'Scan with your phone, the code is filled in. Or go to {address} and enter',
                    {'address': code.verificationUrl},
                  )
                : tr(
                    'Open Trakt fills in the code for you. Or go to {address} and enter',
                    {'address': code.verificationUrl},
                  ),
            style: uiStyle(dialog, color: muted),
          ),
          const SizedBox(height: 12),
          Tooltip(
            message: tr('Copy code'),
            child: Semantics(
              container: true,
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(KageRadius.sm),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: code.userCode));
                  if (dialog.mounted) {
                    ScaffoldMessenger.of(dialog).showSnackBar(
                      placeNote(
                        dialog,
                        SnackBar(content: Text(tr('Code copied.'))),
                      ),
                    );
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    code.userCode,
                    style: display.copyWith(letterSpacing: 4),
                  ),
                ),
              ),
            ),
          ),
          // A TV shows the page as a QR code for a phone; a phone opens it.
          // Both carry the code, so it never has to be typed.
          if (isTV) ...[
            const SizedBox(height: 16),
            Container(
              color: fgBright,
              padding: const EdgeInsets.all(8),
              child: QrImageView(data: code.activationUrl, size: 180),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            tr('Waiting for Trakt…'),
            style: uiStyle(dialog, size: 15, color: muted),
          ),
        ],
      ),
      actions: [
        if (!isTV)
          TextButton(
            onPressed: () => unawaited(
              // The page opens with the code in it; the clipboard covers
              // a browser that drops it on the way through sign-in.
              Clipboard.setData(ClipboardData(text: code.userCode))
                  .catchError((Object _) {})
                  .then(
                    (_) => services.auth.launch(Uri.parse(code.activationUrl)),
                  )
                  .catchError((_) {
                    if (dialog.mounted) {
                      ScaffoldMessenger.of(dialog).showSnackBar(
                        placeNote(
                          dialog,
                          SnackBar(
                            content: Text(tr('No browser could open Trakt.')),
                          ),
                        ),
                      );
                    }
                  }),
            ),
            child: Text(tr('Open Trakt')),
          ),
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(dialog),
          child: Text(tr('Cancel')),
        ),
      ],
    ),
  );
  cancelled = ok != true;
  if (ok != null && context.mounted) _traktSignInEnded(context, services, ok);
}

Future<void> _traktBrowserSignIn(
  BuildContext context,
  AppServices services,
) async {
  final trakt = services.trakt;
  Uri url;
  try {
    url = await trakt.beginBrowserSignIn();
    await services.auth.launch(url);
  } catch (e) {
    await trakt.cancelBrowserSignIn();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        placeNote(
          context,
          SnackBar(
            content: Text(
              e is TraktFailure ? e.message : tr('Trakt could not be opened.'),
            ),
          ),
        ),
      );
    }
    return;
  }
  if (!context.mounted) {
    await trakt.cancelBrowserSignIn();
    return;
  }
  final ok = await _whileSigningIn(
    context,
    trakt.browserSignIn,
    (dialog) => AlertDialog(
      title: Text(tr('Sign in to Trakt')),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Finish sign in in your browser. Return here after approval.'),
              style: uiStyle(dialog),
            ),
            TextButton(
              onPressed: () =>
                  unawaited(services.auth.launch(url).catchError((_) {})),
              child: Text(tr('Open browser')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(dialog),
          child: Text(tr('Cancel')),
        ),
      ],
    ),
  );
  await trakt.cancelBrowserSignIn();
  if (ok != null && context.mounted) _traktSignInEnded(context, services, ok);
}

/// Plays a downloaded file. With a [store], where it was left is kept per
/// download, so a saved film or episode resumes like a streamed one.
PlayRequest filePlay(
  String title,
  String label,
  String path,
  List<Json> subtitles, {
  AppStore? store,
  String id = '',
}) => PlayRequest(
  title: title,
  subtitle: label,
  resumeAt: store == null || id.isEmpty
      ? null
      : (_) => number((store.value('DownloadSpots') as Map?)?[id]),
  onProgress: store == null || id.isEmpty
      ? null
      : (position, duration, completed) {
          final spots = Map<String, dynamic>.from(
            store.value('DownloadSpots') as Map? ?? {},
          );
          completed ? spots.remove(id) : spots[id] = position;
          return store.set('DownloadSpots', spots, quiet: !completed);
        },
  open: (failed, scope, status) async {
    if (failed.isNotEmpty) {
      throw CoreFailure('no_stream', tr('This file could not be played.'));
    }
    return PlayableMedia(
      url: path,
      subtitles: [
        for (final s in subtitles)
          {'url': s['path'], 'label': s['label'], 'language': s['language']},
      ],
      label: tr('Downloaded'),
    );
  },
);
