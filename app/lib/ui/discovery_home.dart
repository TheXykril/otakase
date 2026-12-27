import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../core.dart';
import '../data/catalog.dart' show CatalogFailure;
import '../data/models.dart';
import '../data/movies.dart' show ContentMode;
import '../data/trakt.dart' show MediaTitle;
import '../services.dart';
import 'components.dart';
import 'movies_pages.dart' show shelvesOf, titleCardsOf, traktSignIn;
import 'taste.dart';
import '../words/words.dart';

class DiscoveryHome extends StatefulWidget {
  const DiscoveryHome({
    super.key,
    required this.services,
    required this.isTV,
    required this.hasResume,
    required this.onOpen,
    required this.onSearch,
    required this.onAccounts,
    this.topInset = 0,
    this.showIntro = true,
    this.content = ContentMode.anime,
    this.known = const {},
  });
  final AppServices services;
  final bool isTV, hasResume;

  /// What the profile shows.
  final ContentMode content;
  bool get titles => content != ContentMode.anime;
  bool get anime => content != ContentMode.movies;

  /// Keys of what Home has further up.
  final Set<String> known;

  /// False on desktop, where the home hero already features a show.
  final bool showIntro;
  final double topInset;
  final ValueChanged<Anime> onOpen;
  final VoidCallback onSearch, onAccounts;
  @override
  State<DiscoveryHome> createState() => DiscoveryHomeState();
}

class DiscoveryHomeState extends State<DiscoveryHome> {
  HomeData? data;
  Map<String, List<MediaTitle>> titleRows = {};
  List<Anime> picked = [];
  String? error;
  bool busy = true;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  /// Whether something here did not load.
  bool get incomplete => error != null || widget.titles && titleRows.isEmpty;

  Future<void> loadTitles({bool refresh = false}) async {
    if (!widget.titles) return;
    try {
      final rows = await shelvesOf(widget.services).load(refresh: refresh);
      if (mounted) setState(() => titleRows = rows);
    } catch (caught) {
      logCaught('discovery_home', caught);
      if (!widget.anime) {
        throw CatalogFailure(tr('Movies and shows could not be loaded.'));
      }
      // Anime still shows; the film rows come back on the next refresh.
    }
  }

  @override
  void didUpdateWidget(DiscoveryHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.content != oldWidget.content) unawaited(load());
  }

  Future<void> load({bool refresh = false}) async {
    if (widget.anime) unawaited(loadTitles(refresh: refresh));
    unawaited(
      pickedForYou(widget.services).then((found) {
        if (mounted) setState(() => picked = found);
      }),
    );
    final request = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!widget.anime) return await loadTitles(refresh: refresh);
      if (refresh) widget.services.catalog.clear();
      // Home never shows 18+ titles, whatever the account allows.
      final result = await widget.services.catalog.home(adult: false);
      if (mounted && request == generation) setState(() => data = result);
    } catch (e) {
      if (mounted && request == generation) {
        setState(() => error = errorMessage(e));
      }
    } finally {
      if (mounted && request == generation) setState(() => busy = false);
    }
  }

  /// [items] less the titles no source has, when the viewer hides them.
  List<Anime> shown(List<Anime> items) =>
      widget.services.availability.visible(items);

  /// The cards of a list of films or series from Trakt.
  List<Anime> titleCards(String name) {
    final cards = titleCardsOf(widget.services);
    return [
      if (widget.titles)
        for (final t in titleRows[name] ?? const <MediaTitle>[]) cards.card(t),
    ];
  }

  /// A row of them, opened like anime cards.
  Widget titleRow(String name, String kanji) => PosterRow(
    title: name,
    kanji: kanji,
    items: shown(titleCards(name)),
    isTV: widget.isTV,
    onOpen: widget.onOpen,
  );

  @override
  Widget build(BuildContext context) {
    final anime = widget.anime;
    final data = anime ? this.data : null;
    bool visible(Anime a) => !a.isAdult;
    final trending = anime
        ? data?.trending.where(visible).toList() ?? <Anime>[]
        : dealt([
            titleCards(tr('Trending movies')),
            titleCards(tr('Trending shows')),
          ]);
    final seasonal = data?.season.where(visible).toList() ?? <Anime>[];
    final recent = <String, Airing>{};
    for (final airing in data?.recent ?? <Airing>[]) {
      if (visible(airing.anime)) {
        recent.putIfAbsent(airing.anime.key, () => airing);
      }
    }
    final featured = trending.firstOrNull ?? seasonal.firstOrNull;
    final side = widget.isTV ? 48.0 : 20.0;
    // A short phone can't show the welcome text and the featured card in
    // one view, and the card's button ended up under the floating tab bar,
    // so there the card comes first.
    final compact =
        !widget.isTV &&
        featured != null &&
        !widget.hasResume &&
        MediaQuery.sizeOf(context).height < 720;
    final trakt = widget.services.trakt.signedIn;
    final welcome = Padding(
      padding: EdgeInsets.fromLTRB(side, widget.hasResume ? 28 : 12, side, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeading(tr('Find your next story'), '探'),
          const SizedBox(height: 8),
          Text(switch (widget.content) {
            ContentMode.both => tr(
              'Browse anime, movies and shows, or link AniList, MAL or Trakt to see your lists and sync progress.',
            ),
            ContentMode.anime => tr(
              'Browse anime, or link AniList or MAL to see your lists and sync progress.',
            ),
            ContentMode.movies when trakt => tr(
              'Browse movies and shows, or search for one you know.',
            ),
            ContentMode.movies => tr(
              'Browse movies and shows, or sign in to Trakt to keep your watchlist and progress in sync.',
            ),
          }, style: uiStyle(context, color: muted)),
          const SizedBox(height: 12),
          FrameOutdent(
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                AppButton(
                  label: widget.titles
                      ? trAs('button', 'Search')
                      : tr('Search anime'),
                  icon: LucideIcons.search,
                  isTV: widget.isTV,
                  autofocus: !widget.hasResume,
                  onPressed: widget.onSearch,
                ),
                if (anime)
                  AppButton(
                    label: tr('Accounts'),
                    isTV: widget.isTV,
                    onPressed: widget.onAccounts,
                  )
                else if (!trakt)
                  AppButton(
                    key: const Key('movies-trakt'),
                    label: tr('Sign in to Trakt'),
                    isTV: widget.isTV,
                    onPressed: () =>
                        traktSignIn(context, widget.services, widget.isTV),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    final card = featured != null && !widget.hasResume
        ? _FeaturedAnime(
            anime: featured,
            isTV: widget.isTV,
            action: switch (titleCardsOf(widget.services).title(featured)) {
              final t? => t.isShow ? tr('View series') : tr('View movie'),
              _ => tr('View anime'),
            },
            showArtwork: !widget.isTV,
            onOpen: () => widget.onOpen(featured),
          )
        : null;
    final introduction = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: widget.topInset),
        if (compact) ...[
          const SizedBox(height: 12),
          card!,
          welcome,
        ] else ...[
          welcome,
          if (busy && trending.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: const SkeletonBlock(height: 292),
            ),
          ?card,
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Signed in with something to resume, films need no welcome.
        if (!widget.showIntro || !anime && trakt && widget.hasResume)
          const SizedBox.shrink()
        else if (widget.isTV && !widget.hasResume)
          TVHomeHero(
            key: const Key('tv-home-hero'),
            anime: featured,
            child: introduction,
          )
        else
          introduction,
        if (error != null)
          FailureView(
            message: error!,
            onRetry: () => load(refresh: true),
            isTV: widget.isTV,
          ),
        if (!anime &&
            error == null &&
            shelvesOf(widget.services).partialFailure)
          FailureView(
            message: tr(
              'Some movie and show lists could not be loaded. Available titles are still shown.',
            ),
            onRetry: () => load(refresh: true),
            isTV: widget.isTV,
          ),
        if (!anime &&
            !busy &&
            error == null &&
            titleRows.values.every((r) => r.isEmpty))
          EmptyState(
            message: tr('No movies or shows to display right now.'),
            action: Text(tr('Check back later for new titles.')),
          ),
        if (anime &&
            !busy &&
            error == null &&
            featured == null &&
            recent.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side, vertical: 20),
            child: Text(
              tr(
                'No featured anime right now. Search for a title to start watching.',
              ),
              style: uiStyle(context, color: muted),
            ),
          ),
        PickedRow(
          items: shown(picked),
          known: {...widget.known, for (final a in trending) a.key},
          isTV: widget.isTV,
          onOpen: widget.onOpen,
        ),
        PosterRow(
          title: tr('Trending'),
          kanji: '熱',
          ranked: !anime && widget.showIntro,
          items: anime
              ? shown(trending)
              : shown(trending)
                    .where((a) => !widget.known.contains(a.key))
                    .take(10)
                    .toList(),
          isTV: widget.isTV,
          onOpen: widget.onOpen,
        ),
        if (anime) ...[
          titleRow(tr('Trending movies'), '映'),
          titleRow(tr('Trending shows'), '劇'),
        ],
        PosterRow(
          title: tr('Popular this season'),
          kanji: '季',
          items: shown(seasonal),
          isTV: widget.isTV,
          onOpen: widget.onOpen,
        ),
        titleRow(tr('Popular movies'), '映'),
        titleRow(tr('Popular shows'), '劇'),
        if (!anime) titleRow(tr('Most watched this week'), '観'),
        PosterRow(
          title: tr('Recently aired'),
          kanji: '新',
          items: shown(recent.values.map((e) => e.anime).toList()),
          isTV: widget.isTV,
          onOpen: widget.onOpen,
          captions: (anime) =>
              tr('Episode {episode}', {'episode': recent[anime.key]!.episode}),
        ),
      ],
    );
  }
}

class _FeaturedAnime extends StatelessWidget {
  const _FeaturedAnime({
    required this.anime,
    required this.isTV,
    required this.onOpen,
    required this.action,
    this.showArtwork = true,
  });
  final Anime anime;
  final String action;
  final bool isTV, showArtwork;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final full = math.max(
      292.0,
      292 * MediaQuery.textScalerOf(context).scale(1),
    );
    // On a short phone the full height pushes the button under the
    // floating tab bar on first view, so the card gives some up there.
    final height = isTV
        ? full
        : math.min(
            full,
            math.max(
              MediaQuery.textScalerOf(context).scale(220),
              MediaQuery.sizeOf(context).height * .4,
            ),
          );
    return Container(
      key: const Key('discovery-featured'),
      height: height,
      margin: EdgeInsets.symmetric(horizontal: isTV ? 0 : 20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(isTV ? 0 : KageRadius.panel),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // The button on the card does the same for a screen reader.
          excludeFromSemantics: true,
          onTap: onOpen,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (showArtwork) HeroArt(anime, height: height),
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    isTV ? 48 : 18,
                    24,
                    isTV ? 300 : 18,
                    20,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Trending now'),
                        style: uiStyle(context, color: muted),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        anime.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: uiStyle(
                          context,
                          size: isTV ? 36 : 28,
                          weight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FrameOutdent(
                        child: AppButton(
                          key: const Key('discovery-open'),
                          label: action,
                          filled: true,
                          isTV: isTV,
                          onPressed: onOpen,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
