import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/app_log.dart';
import '../core.dart';
import '../data/movies.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../data/trakt.dart';
import '../desktop/desktop_core.dart';
import '../desktop/window_frame.dart';
import '../services.dart';
import 'catalog_pages.dart'
    show ActiveFilters, FilterButton, SearchFilters, showSearchFilters;
import 'components.dart';
import 'device_status.dart';
import 'downloads_page.dart';
import 'play_on.dart';
import 'remote_now_playing.dart';
import '../data/play_request.dart';
import '../player.dart';
import 'episode_controls.dart';
import '../data/availability.dart';
import 'more_page.dart' show openDetail;
import 'rate_prompt.dart';
import 'tour.dart';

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
      genres: t.genres.map(languageTitle).toList(),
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
      ? '${((e.duration - e.position) / 60).ceil()} min left'
      : '';
  if (e.title.isShow && e.episode > 0) {
    return left.isEmpty ? e.code : '${e.code} · $left';
  }
  return left.isEmpty ? 'Movie' : 'Movie · $left';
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
  await Navigator.push(
    context,
    OtakaseRoute<void>(
      builder: (_) => PlayerPage.title(
        services: services,
        isTV: isTV,
        request: titlePlay(
          services,
          title,
          episode: episode,
          episodes: episodes,
        ),
      ),
    ),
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
        throw const TraktFailure('Trakt could not be reached.');
      }
      return out;
    }();
  }

  (String, Future<List<MediaTitle>>)? _picks;
  DateTime _picked = DateTime(0);

  /// Films and series trending in any of [genres], taking turns.
  Future<List<MediaTitle>> picks(List<String> genres) {
    final wanted = genres.map(traktGenre).nonNulls.join(',');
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

class MoviesHome extends StatefulWidget {
  const MoviesHome({
    super.key,
    required this.services,
    required this.isTV,
    this.searchButton = true,
  });
  final AppServices services;
  final bool isTV;

  /// Off when the Search tab already searches films and series.
  final bool searchButton;
  @override
  State<MoviesHome> createState() => _MoviesHomeState();
}

class _MoviesHomeState extends State<MoviesHome> {
  final cards = TitleCards();
  late Future<Map<String, List<MediaTitle>>> shelves;
  List<MediaTitle> picked = [];
  List<String> genres = const [];
  MovieService get movies => widget.services.movies;
  late final AppLifecycleListener lifecycle = AppLifecycleListener(
    onResume: () => unawaited(movies.syncIfStale()),
  );

  /// Picks up what other devices did while this page stays open.
  late final Timer poll = Timer.periodic(
    const Duration(minutes: 5),
    (_) => unawaited(movies.syncIfStale(gap: const Duration(minutes: 4))),
  );

  @override
  void initState() {
    super.initState();
    lifecycle;
    poll;
    shelves = shelvesOf(widget.services).load();
    unawaited(widget.services.trakt.load().then((_) => movies.sync()));
    unawaited(loadPicks());
  }

  @override
  void didUpdateWidget(MoviesHome old) {
    super.didUpdateWidget(old);
    if (!listEquals(genres, widget.services.store.strings('Genres'))) {
      unawaited(loadPicks());
    }
  }

  Future<void> loadPicks() async {
    genres = widget.services.store.strings('Genres');
    try {
      final found = await shelvesOf(widget.services).picks(genres);
      if (mounted) setState(() => picked = found);
    } catch (caught) {
      logCaught('movies_pages', caught);
      // The other rows say when Trakt cannot be reached.
    }
  }

  @override
  void dispose() {
    lifecycle.dispose();
    poll.cancel();
    super.dispose();
  }

  void open(Anime a, Object _) {
    final t = cards.title(a);
    if (t != null) {
      unawaited(openTitle(context, widget.services, t, widget.isTV));
    }
  }

  Widget row(
    String title,
    List<MediaTitle> items, {
    double? Function(Anime)? progress,
    String? Function(Anime)? captions,
    void Function(Anime)? onMenu,
  }) => items.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: PosterRow(
            title: title,
            items: [for (final t in items) cards.card(t)],
            isTV: widget.isTV,
            onOpen: (a) => open(a, ''),
            progress: progress,
            captions: captions,
            onMenu: onMenu,
          ),
        );

  /// Offers to take a card off Continue watching.
  Future<void> removeContinue(Anime card, MovieEntry? e) async {
    if (e == null) return;
    const remove = 'Remove from Continue watching';
    final choice = await chooseValue(context, card.title, [
      remove,
      'Cancel',
    ], selected: 'Cancel');
    if (choice == remove) await movies.hideContinue(e);
  }

  @override
  Widget build(BuildContext context) => PosterNavigation(
    onOpen: open,
    child: ListenableBuilder(
      listenable: Listenable.merge([movies, widget.services.trakt]),
      builder: (context, _) {
        final continuing = movies.continuing;
        final byCard = {for (final e in continuing) e.title.key: e};
        final pad = widget.isTV ? 48.0 : 20.0;
        return RefreshIndicator(
          onRefresh: () async {
            setState(() {
              shelves = shelvesOf(widget.services).load(refresh: true);
            });
            await movies.sync(force: true);
          },
          child: ListView(
            key: const PageStorageKey('movies-home'),
            scrollCacheExtent: widget.services.store.flag('Tour')
                ? tourExtent
                : null,
            // On TV and desktop the page starts under the floating top bar.
            padding: EdgeInsets.only(
              top: ScrollClearance.topOf(context),
              bottom: contentBottom(context),
            ),
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 12, pad, 8),
                child: Row(
                  children: [
                    const Expanded(child: PageHeading('Movies & shows', '映')),
                    if (widget.searchButton)
                      IconButton(
                        key: const Key('movies-search'),
                        tooltip: 'Search movies and shows',
                        onPressed: () => Navigator.push(
                          context,
                          OtakaseRoute<void>(
                            builder: (_) => Scaffold(
                              appBar: AppBar(leading: const AppBackButton()),
                              body: MovieSearchPage(
                                services: widget.services,
                                isTV: widget.isTV,
                                autofocus: true,
                              ),
                            ),
                          ),
                        ),
                        icon: const Icon(LucideIcons.search),
                      ),
                    // Downloads are for phones and computers; a TV streams.
                    if (!widget.isTV || isDesktop)
                      IconButton(
                        key: const Key('movies-downloads'),
                        tooltip: 'Downloads',
                        onPressed: () => openDownloads(
                          context,
                          widget.services,
                          widget.isTV,
                        ),
                        icon: const Icon(LucideIcons.download),
                      ),
                  ],
                ),
              ),
              if (!widget.services.trakt.signedIn)
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, 0, pad, 16),
                  child: FocusBox(
                    key: const Key('movies-trakt'),
                    isTV: widget.isTV,
                    radius: KageRadius.tile,
                    onPressed: () =>
                        traktSignIn(context, widget.services, widget.isTV),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: panel,
                        border: Border.all(color: line),
                        borderRadius: BorderRadius.circular(KageRadius.tile),
                      ),
                      child: Row(
                        children: [
                          const Icon(LucideIcons.listVideo, color: accentText),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              'Sign in to Trakt to keep your watchlist and what you watched in sync.',
                              style: uiStyle(context, size: 15, color: muted),
                            ),
                          ),
                          Text(
                            'Sign in',
                            style: uiStyle(
                              context,
                              size: 15,
                              color: accentText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              row(
                'Continue watching',
                [for (final e in continuing) e.title],
                onMenu: (a) {
                  final t = cards.title(a);
                  unawaited(
                    removeContinue(a, t == null ? null : byCard[t.key]),
                  );
                },
                progress: (a) {
                  final t = cards.title(a);
                  final e = t == null ? null : byCard[t.key];
                  return e == null || e.progress <= 0 ? null : e.progress;
                },
                captions: (a) {
                  final t = cards.title(a);
                  final e = t == null ? null : byCard[t.key];
                  return e != null && t!.isShow && e.episode > 0
                      ? e.code
                      : null;
                },
              ),
              row('Your watchlist', movies.watchlist),
              row(
                'Picked for you',
                widget.services.availability.visibleTitles(picked),
              ),
              FutureBuilder(
                future: shelves,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return FailureView(
                      message: 'Movies and shows could not be loaded.',
                      isTV: widget.isTV,
                      onRetry: () => setState(() {
                        shelves = shelvesOf(widget.services)
                            .load(refresh: true);
                      }),
                    );
                  }
                  if (!snap.hasData) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: SkeletonList(rows: 4, height: 180),
                    );
                  }
                  if (snap.data!.values.every((items) => items.isEmpty)) {
                    return const EmptyState(
                      message: 'No movies or shows to display right now.',
                      action: Text('Check back later for new titles.'),
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (snap.connectionState == ConnectionState.waiting)
                        const LinearProgressIndicator(color: shu)
                      else if (shelvesOf(widget.services).partialFailure)
                        FailureView(
                          message: 'Some movie and show lists could not be loaded. Available titles are still shown.',
                          onRetry: () => setState(() {
                            shelves = shelvesOf(widget.services)
                                .load(refresh: true);
                          }),
                          isTV: widget.isTV,
                        ),
                      for (final e in snap.data!.entries)
                        row(
                          e.key,
                          widget.services.availability.visibleTitles(e.value),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    ),
  );
}

class MovieSearchPage extends StatefulWidget {
  const MovieSearchPage({
    super.key,
    required this.services,
    required this.isTV,
    this.autofocus = false,
    this.fieldFocus,
  });
  final AppServices services;
  final bool isTV, autofocus;
  final FocusNode? fieldFocus;
  @override
  State<MovieSearchPage> createState() => _MovieSearchPageState();
}

class _MovieSearchPageState extends State<MovieSearchPage> {
  final controller = TextEditingController();
  final cards = TitleCards();
  Timer? debounce;
  String query = '', error = '';
  List<MediaTitle> results = [];
  bool loading = false;
  int generation = 0;
  SearchFilters filters = const SearchFilters();

  /// Whether anything is asked: a title, or filters to browse by.
  bool get asked => query.isNotEmpty || filters.count > 0;

  /// Trending films and series, shown while nothing is asked; kept so
  /// clearing the field brings them back without asking again.
  List<MediaTitle>? trending;

  @override
  void initState() {
    super.initState();
    unawaited(search('', retry: true));
  }

  @override
  void dispose() {
    debounce?.cancel();
    controller.dispose();
    super.dispose();
  }

  void changed(String value) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 450), () => search(value));
  }

  Future<void> search(String value, {bool retry = false}) async {
    final q = value.trim();
    if (q == query && !retry && (loading || error.isEmpty)) return;
    query = q;
    final g = ++generation;
    if (!asked && trending != null) {
      setState(() {
        results = trending!;
        loading = false;
        error = '';
      });
      return;
    }
    setState(() {
      loading = true;
      error = '';
      results = [];
    });
    final browse = !asked;
    try {
      final f = filters;
      final found = await findTitles(
        widget.services.trakt,
        q,
        format: f.format,
        year: f.year,
        genre: f.genre,
        status: f.status,
        sort: browse ? 'TRENDING' : f.sort,
        decade: f.decade,
        minScore: f.minScore,
        language: f.language,
        age: f.age,
        length: f.length,
      );
      if (browse) trending = found;
      if (mounted && g == generation) setState(() => results = found);
    } catch (caught) {
      logCaught('movies_pages', caught);
      if (mounted && g == generation) {
        setState(
          () => error = !browse
              ? 'Movies and shows could not be searched. Check your connection and retry.'
              : 'Trending movies and shows could not be loaded. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted && g == generation) setState(() => loading = false);
    }
  }

  Future<void> apply(SearchFilters next) async {
    setState(() => filters = next);
    await search(controller.text, retry: true);
  }

  Future<void> openFilters() async {
    final result = await showSearchFilters(
      context,
      initial: filters,
      genres: traktGenreNames,
      isTV: widget.isTV,
      titles: true,
      // TV applies each choice at once; phones confirm with Apply filters.
      onChanged: widget.isTV ? apply : null,
    );
    if (result != null && mounted) await apply(result);
  }

  @override
  Widget build(BuildContext context) {
    final pad = widget.isTV ? 48.0 : 20.0;
    final width = MediaQuery.sizeOf(context).width;
    final cardWidth = fittedCardWidth(
      width,
      widget.isTV ? 180 : 108,
      padding: pad,
      gap: 12,
    );
    return PosterNavigation(
      onOpen: (a, _) {
        final t = cards.title(a);
        if (t != null) {
          unawaited(openTitle(context, widget.services, t, widget.isTV));
        }
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(pad, 12, pad, contentBottom(context)),
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: RemoteTextInput(
                    isTV: widget.isTV,
                    // Rebuilt as the text changes, for the clear button.
                    builder: (focus) => ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) => FieldName(
                        'Search movies and shows',
                        controller: controller,
                        child: TextField(
                          key: const Key('movie-search-field'),
                          focusNode: widget.fieldFocus ?? focus,
                          autofocus: widget.autofocus,
                          controller: controller,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: 'Search movies and shows',
                            prefixIcon: const Icon(LucideIcons.search),
                            suffixIcon:
                                controller.text.isNotEmpty &&
                                    !(widget.isTV && !isDesktop)
                                ? IconButton(
                                    key: const Key('movie-search-clear'),
                                    tooltip: 'Clear search',
                                    icon: const Icon(LucideIcons.x),
                                    onPressed: () {
                                      controller.clear();
                                      debounce?.cancel();
                                      unawaited(search(''));
                                    },
                                  )
                                : null,
                          ),
                          onChanged: changed,
                          onSubmitted: search,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: widget.isTV ? 14 : 10),
                FilterButton(
                  count: filters.count,
                  isTV: widget.isTV,
                  onPressed: openFilters,
                ),
              ],
            ),
          ),
          if (isDesktop)
            ActiveFilters(
              filters: filters,
              titles: true,
              onChanged: (next) => unawaited(apply(next)),
            ),
          const SizedBox(height: 20),
          if (loading) ...[
            const LinearProgressIndicator(color: shu),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                asked
                    ? 'Searching movies and shows…'
                    : 'Loading trending movies and shows…',
                style: uiStyle(context, color: muted),
              ),
            ),
          ],
          if (error.isNotEmpty)
            FailureView(
              message: error,
              onRetry: () => search(query, retry: true),
              isTV: widget.isTV,
            ),
          if (!loading && error.isEmpty && asked && results.isEmpty)
            filters.count == 0
                ? const EmptyState(
                    message: 'No matching movies or shows.',
                    action: Text('Try a different title or spelling.'),
                  )
                : EmptyState(
                    message: 'No movies or shows match these filters.',
                    action: AppButton(
                      label: 'Clear filters',
                      isTV: widget.isTV,
                      onPressed: () => unawaited(apply(const SearchFilters())),
                    ),
                  ),
          if (!loading && error.isEmpty && !asked && results.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: SectionLabel('Trending movies & shows'),
            ),
          if (!loading && error.isEmpty && !asked && results.isEmpty)
            const EmptyState(
              message: 'Search for a movie or show.',
              action: Text('Enter a title above, or pick filters to browse.'),
            ),
          Wrap(
            spacing: 12,
            runSpacing: 16,
            children: [
              for (final t in results)
                PosterCard(
                  key: ValueKey('movie-${t.key}'),
                  anime: cards.card(t),
                  width: cardWidth,
                  isTV: widget.isTV,
                  caption: t.isShow
                      ? 'Series'
                      : (t.year > 0 ? '${t.year}' : 'Movie'),
                  onOpen: () => unawaited(
                    openTitle(context, widget.services, t, widget.isTV),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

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
        setState(() => episodeError = 'Episodes could not be loaded.');
      }
    } finally {
      if (mounted) setState(() => loadingEpisodes = false);
    }
  }

  Future<void> play([TitleEpisode? episode]) => Navigator.push(
    context,
    OtakaseRoute<void>(
      builder: (_) => PlayerPage.title(
        services: widget.services,
        isTV: widget.isTV,
        request: titlePlay(
          widget.services,
          title,
          episode: episode,
          episodes: episodes,
        ),
      ),
    ),
  );

  /// Plays the film or [episode] where the viewer picks: here, on an
  /// Otakase TV this phone then controls, or on a cast device.
  Future<void> playOn([TitleEpisode? episode]) async {
    final target = await pickPlayTarget(context, widget.services, queue: true);
    if (target == null || !mounted) return;
    final request = titlePlay(
      widget.services,
      title,
      episode: episode,
      episodes: episodes,
    );
    switch (target) {
      case PlayHere():
        await play(episode);
      case PlayOnTV(:final tv, queue: true):
        await queueOnTV(
          context,
          widget.services,
          tv,
          request.remote!,
          [
            request.title,
            request.subtitle,
          ].where((s) => s.isNotEmpty).join(' · '),
        );
      case PlayOnCast(:final device):
        await Navigator.push(
          context,
          OtakaseRoute<void>(
            builder: (_) => PlayerPage.title(
              services: widget.services,
              isTV: widget.isTV,
              request: request,
              castTo: device,
            ),
          ),
        );
      case PlayOnTV(:final tv):
        final messenger = ScaffoldMessenger.of(context);
        try {
          final link = widget.services.controlTV(tv);
          await link.ready();
          await link.send('start', args: request.remote!);
        } catch (e) {
          final note = SnackBar(content: Text(errorMessage(e)));
          messenger.showSnackBar(mounted ? placeNote(context, note) : note);
          return;
        }
        if (!mounted) return;
        await Navigator.push(
          context,
          OtakaseRoute<void>(
            builder: (_) => RemoteNowPlaying(
              services: widget.services,
              starting: [
                request.title,
                request.subtitle,
              ].where((s) => s.isNotEmpty).join(' · '),
            ),
          ),
        );
    }
  }

  /// The episode to carry on with: the one stopped in, else the one after
  /// the last watched.
  TitleEpisode? get upNext => titleUpNext(movies, title, episodes);

  Future<void> download([TitleEpisode? episode]) =>
      downloadTitle(context, widget.services, title, episode: episode);

  Widget meta(BuildContext context) => MetaText(
    [
      if (title.year > 0) '${title.year}',
      if (title.isShow)
        'Series'
      else if (title.runtime > 0)
        '${title.runtime} min',
      if (title.certification.isNotEmpty) title.certification,
      if (title.rating > 0) '★ ${title.rating.toStringAsFixed(1)}',
      if (title.network.isNotEmpty) title.network,
      ...title.genres.take(3).map(languageTitle),
    ],
    size: 15,
    color: fg,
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
        ? 'Episode information is loading.'
        : episodeError.isNotEmpty
        ? 'Episode information is unavailable. Retry below.'
        : 'No aired episodes are available.';
    final playLabel = title.isShow
        ? next == null
              ? (loadingEpisodes
                    ? 'Loading episodes'
                    : episodeError.isNotEmpty
                    ? 'Episodes unavailable'
                    : 'No episodes yet')
              : '${resume ? 'Resume' : 'Play'} ${next.code}'
        : resume
        ? 'Resume'
        : 'Play';
    final controls = FrameOutdent(
      child: !widget.isTV
          ? phoneActions(playLabel, next, unavailable, watched)
          : RemoteButtonRow(
              isTV: widget.isTV,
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
                  NoteSpot(
                    'title-list',
                    child: AppButton(
                      key: const Key('title-watchlist'),
                      label: movies.onWatchlist(title)
                          ? 'On watchlist'
                          : 'Watchlist',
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
                        ? 'Rated ${movies.score(title)}/10'
                        : 'Rate',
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
                      label: watched ? 'Watched' : 'Mark watched',
                      icon: watched
                          ? LucideIcons.circleCheck
                          : LucideIcons.circle,
                      isTV: widget.isTV,
                      onPressed: () => movies.markWatched(title, !watched),
                    ),
                    // Downloads are for phones and computers; a TV streams.
                    if (!widget.isTV || isDesktop)
                      AppButton(
                        key: const Key('title-download'),
                        label: 'Download',
                        icon: LucideIcons.download,
                        isTV: widget.isTV,
                        onPressed: () => download(),
                      ),
                  ],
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
      final rate = rated > 0 ? 'Rated $rated/10 · change' : 'Rate';
      final mark = watched ? 'Mark unwatched' : 'Mark watched';
      const save = 'Download';
      final choice = await chooseValue(context, title.title, [
        rate,
        if (!title.isShow) mark,
        if (!title.isShow) save,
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
        Row(
          children: [
            Expanded(
              child: NoteSpot(
                'title-list',
                child: AppButton(
                  key: const Key('title-watchlist'),
                  label: listed ? 'On watchlist' : 'Watchlist',
                  icon: listed
                      ? LucideIcons.bookmarkCheck
                      : LucideIcons.bookmarkPlus,
                  size: ButtonSize.sm,
                  onPressed: () => movies.setWatchlist(title, !listed),
                ),
              ),
            ),
            const SizedBox(width: KageSpace.s2),
            AppButton(
              key: const Key('title-play-on'),
              disabledReason: unavailable,
              label: 'Play on…',
              icon: LucideIcons.cast,
              iconOnly: tightActions(context),
              size: ButtonSize.sm,
              onPressed: noEpisode ? null : () => playOn(next),
            ),
            const SizedBox(width: KageSpace.s2),
            AppButton(
              key: const Key('title-more'),
              label: 'More actions',
              icon: LucideIcons.ellipsis,
              iconOnly: true,
              size: ButtonSize.sm,
              onPressed: () => unawaited(more()),
            ),
          ],
        ),
      ],
    );
  }

  /// Whether [e]'s still and name stay covered by the spoiler setting.
  bool hiddenEpisode(TitleEpisode e) =>
      widget.services.store.flag('HideEpisodeSpoilers') &&
      !revealed.contains(e.code) &&
      !movies.watched(title, season: e.season, episode: e.number);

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
  Future<void> episodeInfo(TitleEpisode e) => openDetail(
    context,
    StatefulBuilder(
      builder: (context, update) => EpisodeInfo(
        episode: e.number,
        heading: e.code,
        title: e.title.isEmpty ? 'Episode ${e.number}' : e.title,
        airdate: airdate(e),
        description: e.overview,
        duration: e.runtime > 0 ? e.runtime : title.runtime,
        position: resumeOf(e),
        seen: movies.watched(title, season: e.season, episode: e.number),
        hidden: hiddenEpisode(e),
        isTV: widget.isTV,
        artwork: episodeArt(e),
        onPlay: () {
          Navigator.pop(context);
          unawaited(play(e));
        },
        onReveal: () {
          setState(() => revealed.add(e.code));
          update(() {});
        },
      ),
    ),
    widget.isTV,
  );

  /// Picks an episode of the season by number and moves to it.
  Future<void> jumpToEpisode(List<TitleEpisode> shown) async {
    if (shown.isEmpty) return;
    final current = upNext?.season == season ? upNext!.number : 1;
    final target = await chooseEpisode(
      context,
      total: shown.last.number,
      current: current,
      isTV: widget.isTV,
    );
    if (target == null || !mounted) return;
    final e = shown.where((e) => e.number == target).firstOrNull;
    if (e == null) return;
    final node = focusFor(e);
    node.requestFocus();
    await WidgetsBinding.instance.endOfFrame;
    if (node.context case final c? when c.mounted) {
      await Scrollable.ensureVisible(c, alignment: .3);
    }
  }

  /// Marks every episode in [shown] watched, after asking.
  Future<void> markSeason(List<TitleEpisode> shown) async {
    final of = shown.first.season;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Mark season watched?'),
        content: Text(
          movies.trakt.signedIn
              ? 'Every episode of season $of is marked watched here and on '
                    'Trakt.'
              : 'Every episode of season $of is marked watched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Mark watched'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await movies.markSeasonWatched(title, of, [
      for (final e in shown) e.number,
    ]);
  }

  Widget episodeList(BuildContext context) {
    final seasons = episodes.map((e) => e.season).toSet().toList()..sort();
    final shown = episodes.where((e) => e.season == season).toList();
    final thumb = widget.isTV || isDesktop ? 160.0 : 112.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: seasons.length > 1
                    ? AppSegmented<int>(
                        isTV: widget.isTV,
                        keyOf: (s) => ValueKey('season-$s'),
                        options: [for (final s in seasons) (s, 'Season $s')],
                        selected: season,
                        onChanged: (s) => setState(() => season = s),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
            if (shown.length > 12)
              AppButton(
                key: const Key('title-episode-jump'),
                label: 'Go to episode',
                icon: LucideIcons.listOrdered,
                isTV: widget.isTV,
                onPressed: () => unawaited(jumpToEpisode(shown)),
              ),
            if (shown.any(
              (e) =>
                  !movies.watched(title, season: e.season, episode: e.number),
            ))
              IconButton(
                key: const Key('title-season-watched'),
                tooltip: 'Mark season watched',
                onPressed: () => unawaited(markSeason(shown)),
                icon: const Icon(
                  LucideIcons.checkCheck,
                  size: 20,
                  color: muted,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        for (final e in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: CardMenu(
                    onMenu: () => unawaited(episodeInfo(e)),
                    child: FocusBox(
                      key: ValueKey('episode-${e.code}'),
                      focusNode: focusFor(e),
                      isTV: widget.isTV,
                      radius: KageRadius.tile,
                      padding: const EdgeInsets.all(8),
                      onPressed: () => play(e),
                      onLongPress: () => unawaited(episodeInfo(e)),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(KageRadius.sm),
                            child: SizedBox(
                              width: thumb,
                              height: thumb * 9 / 16,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  SpoilerArt(
                                    hidden: hiddenEpisode(e),
                                    child: episodeArt(e, width: thumb),
                                  ),
                                  if (movies.watched(
                                    title,
                                    season: e.season,
                                    episode: e.number,
                                  )) ...[
                                    ColoredBox(
                                      color: bgDeep.withValues(alpha: .55),
                                    ),
                                    const Center(child: WatchedStamp(size: 24)),
                                  ],
                                  if (resumeOf(e) > 0 &&
                                      (movies.entry(title)?.duration ?? 0) > 0)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      child: LinearProgressIndicator(
                                        value:
                                            (resumeOf(e) /
                                                    movies
                                                        .entry(title)!
                                                        .duration)
                                                .clamp(0, 1),
                                        minHeight: 3,
                                        color: shu,
                                        backgroundColor: line,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  hiddenEpisode(e) || e.title.isEmpty
                                      ? 'Episode ${e.number}'
                                      : '${e.number}. ${e.title}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: uiStyle(
                                    context,
                                    weight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  [
                                    if (airdate(e).isNotEmpty) airdate(e),
                                    if (e.runtime > 0) '${e.runtime} min',
                                    if (resumeOf(e) > 0)
                                      'Resume at ${resumeOf(e) ~/ 60}m',
                                  ].join(' · '),
                                  style: uiStyle(
                                    context,
                                    size: 15,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Episode details',
                  onPressed: () => unawaited(episodeInfo(e)),
                  icon: const Icon(LucideIcons.info, size: 20, color: muted),
                ),
                IconButton(
                  tooltip:
                      movies.watched(title, season: e.season, episode: e.number)
                      ? 'Mark unwatched'
                      : 'Mark watched',
                  onPressed: () => movies.markWatched(
                    title,
                    !movies.watched(title, season: e.season, episode: e.number),
                    season: e.season,
                    episode: e.number,
                  ),
                  icon: const Icon(LucideIcons.check, size: 20, color: muted),
                ),
                if (!widget.isTV || isDesktop)
                  IconButton(
                    tooltip: 'Download ${e.code}',
                    onPressed: () => download(e),
                    icon: const Icon(
                      LucideIcons.download,
                      size: 20,
                      color: muted,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// Films or shows like this one, from Trakt.
  Widget relatedRow() => related.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: PosterRow(
            title: 'Related',
            items: [
              for (final t in widget.services.availability.visibleTitles(
                related,
              ))
                cards.card(t),
            ],
            isTV: widget.isTV,
            onOpen: (a) {
              if (cards.title(a) case final t?) {
                unawaited(openTitle(context, widget.services, t, widget.isTV));
              }
            },
          ),
        );

  @override
  Widget build(BuildContext context) {
    final pad = widget.isTV ? 48.0 : (isDesktop ? 40.0 : 20.0);
    final size = MediaQuery.sizeOf(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: movies,
        builder: (context, _) => ListView(
          padding: EdgeInsets.only(bottom: contentBottom(context)),
          children: [
            SizedBox(
              // Phones use the anime page's header height, so both detail
              // pages start the same way.
              height: widget.isTV || isDesktop
                  ? (size.height * .55).clamp(260, 640)
                  : 346 *
                        MediaQuery.textScalerOf(context)
                            .scale(1)
                            .clamp(1.0, 3.0),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (title.fanart.isNotEmpty || title.poster.isNotEmpty)
                    CoverImage(
                      title.fanart.isNotEmpty ? title.fanart : title.poster,
                      width: size.width,
                      height: size.height * .55,
                      banner: true,
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [bg60, bg20, bg],
                        stops: [0, .45, 1],
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Align(
                      alignment: Alignment.topLeft,
                      // The window has no frame on a computer, so the top
                      // edge moves it and holds its buttons, as on anime.
                      child: WindowDragArea(
                        child: Padding(
                          padding: EdgeInsets.all(
                            isDesktop ? 8 : (widget.isTV ? 24 : 8),
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                key: const Key('title-back'),
                                tooltip: 'Back',
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(
                                  LucideIcons.arrowLeft,
                                  color: fgBright,
                                ),
                              ),
                              const Spacer(),
                              if (isDesktop) const TopBarEnd(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    // The words read on bright art too, however many lines
                    // the title takes.
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [bgClear, bg85],
                          stops: [0, .3],
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(pad, 48, pad, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title.isShow ? 'SERIES' : 'MOVIE',
                              style: mono.copyWith(
                                letterSpacing: 3,
                                color: accentText,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Heading(
                              child: Text(
                                title.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: display.copyWith(
                                  fontSize: widget.isTV || isDesktop ? 48 : 32,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            meta(context),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 12, pad, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  actions(context),
                  if (title.tagline.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      title.tagline,
                      style: uiStyle(
                        context,
                        weight: FontWeight.w600,
                        color: fgBright,
                      ),
                    ),
                  ],
                  if (title.overview.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Synopsis(
                        title.overview,
                        lines: widget.isTV ? 3 : 2,
                        isTV: widget.isTV,
                      ),
                    ),
                  ],
                  if (movies.lastError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      movies.lastError!,
                      style: uiStyle(context, size: 15, color: warn),
                    ),
                  ],
                  if (title.isShow) ...[
                    const SizedBox(height: 28),
                    const SectionLabel('Episodes'),
                    const SizedBox(height: 12),
                    if (loadingEpisodes)
                      const SkeletonList(rows: 4, height: 72)
                    else if (episodeError.isNotEmpty)
                      FailureView(
                        message: episodeError,
                        onRetry: () => load(preserveSeason: true),
                        isTV: widget.isTV,
                      )
                    else if (episodes.isEmpty)
                      const EmptyState(
                        message: 'No episodes to display yet.',
                        action: Text('Check back after an episode airs.'),
                      )
                    else
                      episodeList(context),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [relatedRow()],
              ),
            ),
          ],
        ),
      ),
    );
  }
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
              ? 'Signed in to Trakt${name.isEmpty ? '' : ' as $name'}.'
              : 'Trakt did not sign you in. Try again.',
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
          const SnackBar(
            content: Text('Trakt could not be reached. Try again.'),
          ),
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
      title: const Text('Sign in to Trakt'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            isTV
                ? 'Scan with your phone, the code is filled in. Or go to ${code.verificationUrl} and enter'
                : 'Open Trakt fills in the code for you. Or go to ${code.verificationUrl} and enter',
            style: uiStyle(dialog, color: muted),
          ),
          const SizedBox(height: 12),
          Tooltip(
            message: 'Copy code',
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
                        const SnackBar(content: Text('Code copied.')),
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
            'Waiting for Trakt…',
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
                          const SnackBar(
                            content: Text('No browser could open Trakt.'),
                          ),
                        ),
                      );
                    }
                  }),
            ),
            child: const Text('Open Trakt'),
          ),
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Cancel'),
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
              e is TraktFailure ? e.message : 'Trakt could not be opened.',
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
      title: const Text('Sign in to Trakt'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Finish sign in in your browser. Return here after approval.',
              style: uiStyle(dialog),
            ),
            TextButton(
              onPressed: () =>
                  unawaited(services.auth.launch(url).catchError((_) {})),
              child: const Text('Open browser'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Cancel'),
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
          return store.set('DownloadSpots', spots);
        },
  open: (failed, scope, status) async {
    if (failed.isNotEmpty) {
      throw const CoreFailure('no_stream', 'This file could not be played.');
    }
    return PlayableMedia(
      url: path,
      subtitles: [
        for (final s in subtitles)
          {'url': s['path'], 'label': s['label'], 'language': s['language']},
      ],
      label: 'Downloaded',
    );
  },
);
