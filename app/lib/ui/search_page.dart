import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/models.dart';
import '../data/movies.dart' show ContentMode;
import '../data/search.dart';
import '../data/search_doors.dart';
import '../data/search_filters.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'catalog_pages.dart' show catalogMessage;
import 'components.dart';
import 'movie_page.dart';
import 'movies_pages.dart' show titleCardsOf;
import 'search_filter_sheet.dart';
import 'surprise_pick.dart';

/// Search over anime, films and series as one. It opens on the category
/// doors; typing, a door or a filter turns it into one grid of results.
class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.services,
    required this.isTV,
    required this.onOpen,
    required this.onVoice,
    this.onNavigateUp,
    this.fieldFocus,
    this.mode = ContentMode.anime,
  });

  /// What this profile shows, and so what Search looks through.
  final ContentMode mode;

  /// Focus of the search field, so the shell can move into it.
  final FocusNode? fieldFocus;
  final AppServices services;
  final bool isTV;
  final void Function(Anime) onOpen;
  final Future<String?> Function() onVoice;
  final VoidCallback? onNavigateUp;
  @override
  State<SearchPage> createState() => SearchPageState();
}

class SearchPageState extends State<SearchPage> {
  final query = TextEditingController();
  final scroll = ScrollController();
  final surpriseFocus = FocusNode(debugLabel: 'Surprise me');
  final doorFocus = <String, FocusNode>{};
  Timer? debounce;
  bool voiceAvailable = false, editing = false;
  late bool adultSeen = widget.services.store.adultAllowed;
  late SearchFilters filters = cleared;

  /// The search behind the grid, or null while the doors show.
  Search? search;
  List<Anime> items = [];
  String? error;
  bool busy = false;
  int generation = 0;

  List<Anime> trending = [];
  bool trendingBusy = false;
  String? trendingError;
  late SearchDoors doors;
  bool dressing = false;

  /// The door the results came from and how far down it was, to go back to.
  String? door;
  double doorOffset = 0;

  SearchFilters get cleared =>
      SearchFilters(hideSeen: widget.services.store.flag('SearchHideSeen'));
  bool get adult => widget.services.store.flag('AdultContent');
  bool get remote => widget.isTV && !isDesktop;
  String get typed => query.text.trim();
  bool get onDoors =>
      typed.isEmpty && filters.count == 0 && filters.sort == null;

  /// Results of a door or filters, with nothing typed.
  bool get browsing => typed.isEmpty && !onDoors;
  List<SearchCategory> get categories =>
      doors.arrange(categoriesFor(widget.mode, adult: adultSeen));

  @override
  void initState() {
    super.initState();
    unawaited(
      const MethodChannel('otakase/device')
          .invokeMapMethod<dynamic, dynamic>('status')
          .then((status) {
            if (mounted) {
              setState(
                () => voiceAvailable = status?['voiceAvailable'] == true,
              );
            }
          })
          .catchError((Object _) {}),
    );
    openDoors();
  }

  @override
  void didUpdateWidget(SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final allowed = widget.services.store.adultAllowed;
    if (oldWidget.mode == widget.mode && adultSeen == allowed) {
      // The lists that tell the favourites load after this page.
      if (onDoors) unawaited(doors.favour(taste));
      return;
    }
    adultSeen = allowed;
    debounce?.cancel();
    final known = {
      for (final c in categoriesFor(widget.mode, adult: allowed)) c.name,
    };
    filters = filters.copyWith(
      categories: filters.categories.intersection(known),
      without: filters.without.intersection(known),
      kind: oldWidget.mode == widget.mode ? null : () => null,
    );
    openDoors();
    unawaited(load());
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    scroll.dispose();
    surpriseFocus.dispose();
    for (final node in doorFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  ViewingTaste get taste => ViewingTaste(
    widget.services.store,
    widget.services.tracking,
    widget.services.movies,
  );

  /// A search as this page shows it: nothing its viewer hides, and nothing
  /// seen before while no title is typed.
  Search find(
    SearchFilters filters, {
    String query = '',
    bool? adult,
    ContentMode? mode,
  }) {
    final availability = widget.services.availability;
    final upcoming = filters.status == 'NOT_YET_RELEASED';
    final seen = query.isEmpty && filters.hideSeen ? taste : null;
    return Search(
      catalog: widget.services.catalog,
      trakt: widget.services.trakt,
      mode: mode ?? widget.mode,
      adult: adult ?? this.adult,
      query: query,
      filters: filters,
      shown: (hit) =>
          !(seen?.finished(hit) ?? false) &&
          switch (hit.anime) {
            null => availability.visibleTitles([
              hit.title!,
            ], upcomingOk: upcoming).isNotEmpty,
            final a => availability.visible([
              a,
            ], upcomingOk: upcoming).isNotEmpty,
          },
    );
  }

  Anime card(SearchHit hit) =>
      hit.anime ?? titleCardsOf(widget.services).card(hit.title!);

  /// What a card says under its title: which of the three it is. An
  /// anime-only profile keeps the format instead.
  String? caption(Anime a) {
    if (widget.mode == ContentMode.anime) return null;
    final title = titleCardsOf(widget.services).title(a);
    final kind = title == null
        ? 'Anime'
        : title.isShow
        ? 'Series'
        : 'Movie';
    return a.year > 0 ? '$kind · ${a.year}' : kind;
  }

  /// Fills the first page: what is trending, and the doors.
  void openDoors() {
    doors = SearchDoors(widget.services.store, widget.mode);
    unawaited(doors.favour(taste));
    unawaited(loadTrending());
  }

  Future<void> loadTrending() async {
    final asked = doors;
    setState(() {
      trending = [];
      trendingBusy = true;
      trendingError = null;
    });
    final found = find(cleared.copyWith(sort: () => 'TRENDING'), adult: false);
    try {
      final page = await found.next();
      if (!mounted || asked != doors) return;
      setState(() {
        trending = [for (final hit in page.take(20)) card(hit)];
        trendingBusy = false;
      });
      if (!doors.dressed) await dress([...page, ...found.waiting]);
    } catch (e) {
      logCaught('search', e);
      if (mounted && asked == doors) {
        setState(() {
          if (trending.isEmpty) {
            trendingError = catalogMessage(
              e,
              'Trending titles could not be loaded. Check your connection and retry.',
            );
          }
          trendingBusy = false;
        });
      }
    }
  }

  /// Finds this week's pictures for the doors among the well-known titles.
  Future<void> dress(List<SearchHit> pool) async {
    final hanging = doors;
    const everything = SearchFilters(hideSeen: false);
    final popular = find(everything, adult: false);
    final page = await popular.next();
    await hanging.dress(
      categoriesFor(widget.mode, adult: false),
      [...page, ...popular.waiting, ...pool],
      (c) => find(
        everything.copyWith(categories: {c.name}),
        adult: false,
        // One catalog is enough to find a picture.
        mode: widget.mode == ContentMode.both ? ContentMode.movies : null,
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> load({bool more = false}) async {
    if (more && (busy || search == null)) return;
    final g = more ? generation : ++generation;
    if (!more) {
      // A title typed inside a category is looked for everywhere; one typed
      // with filters keeps them.
      if (typed.isNotEmpty &&
          filters.count == 1 &&
          filters.categories.contains(door)) {
        filters = cleared;
      }
      final run = onDoors
          ? null
          : find(
              // What was typed decides the order.
              typed.isEmpty ? filters : filters.copyWith(sort: () => null),
              query: typed,
            );
      setState(() {
        search = run;
        items = [];
        error = null;
        busy = false;
      });
      if (run == null) return;
      if (otakaseMovieEnabled && typed.toLowerCase() == 'otakase') {
        setState(() {
          search = null;
          items = [otakaseMovieEntry];
        });
        return;
      }
      if (typed.isNotEmpty && widget.mode != ContentMode.movies) {
        // The same words go to a source's search, which marks every show
        // it has at once.
        unawaited(widget.services.availability.searched(query.text));
      }
    }
    final run = search!;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final page = await run.next();
      if (!mounted || g != generation) return;
      setState(() {
        items = [...items, for (final hit in page) card(hit)];
        busy = false;
        error = run.error == null ? null : 'Some results could not be loaded. Check your connection and retry.';
      });
    } catch (e) {
      if (!mounted || g != generation) return;
      setState(() {
        busy = false;
        error = items.isEmpty
            ? catalogMessage(
                e,
                'Nothing could be loaded. Check your connection and retry.',
              )
            : 'More results could not be loaded. Your results are still here.';
      });
    }
  }

  /// Whether the next page loads by itself near the end. TV keeps the Load
  /// more button, since paging under the remote can trap focus.
  bool get pagesOn =>
      (search?.hasMore ?? false) && !busy && error == null && !remote;

  bool nearEnd(ScrollNotification note) {
    if (note.depth == 0 &&
        note is ScrollUpdateNotification &&
        note.metrics.extentAfter < 900 &&
        pagesOn) {
      unawaited(load(more: true));
    }
    return false;
  }

  Future<void> apply(SearchFilters next) async {
    final fromDoors = onDoors;
    if (next.hideSeen != filters.hideSeen) {
      unawaited(widget.services.store.set('SearchHideSeen', next.hideSeen));
    }
    if (fromDoors && scroll.hasClients) doorOffset = scroll.offset;
    filters = next;
    final loaded = load();
    if (fromDoors && !onDoors) {
      if (scroll.hasClients) scroll.jumpTo(0);
    } else if (onDoors && !fromDoors) {
      backToDoors();
    }
    await loaded;
  }

  Future<void> openDoor(SearchFilters next, [String? name]) async {
    door = name;
    final loaded = apply(next);
    if (!widget.isTV) return loaded;
    // The door is gone; the remote waits above the results and moves on to
    // the first one when they come.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) surpriseFocus.requestFocus();
    });
    await loaded;
    if (!mounted || items.isEmpty) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && surpriseFocus.hasFocus) surpriseFocus.nextFocus();
  }

  /// From the results of a door or filters back to the doors. False when
  /// there is nothing to go back from.
  bool leave() {
    if (!browsing) return false;
    unawaited(apply(cleared));
    return true;
  }

  void backToDoors() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (scroll.hasClients) {
        scroll.jumpTo(doorOffset.clamp(0, scroll.position.maxScrollExtent));
      }
      if (widget.isTV) (doorFocus[door] ?? widget.fieldFocus)?.requestFocus();
    });
  }

  Future<void> openFilters() async {
    final result = await showSearchFilters(
      context,
      initial: filters,
      categories: categories,
      mode: widget.mode,
      isTV: widget.isTV,
      // TV applies each choice at once; phones confirm with Show results.
      onChanged: widget.isTV ? (next) => unawaited(apply(next)) : null,
    );
    if (result != null && mounted) await apply(result);
  }

  Future<void> surprise(List<Search> Function() searches) async {
    final hit = await showSurprise(
      context,
      picks: Surprise(searches()),
      isTV: widget.isTV,
      mode: widget.mode,
    );
    if (hit != null && mounted) widget.onOpen(card(hit));
  }

  /// A few categories at random, so a pick from everything is not always
  /// one of the hundred most popular titles.
  List<Search> anywhere() => [
    for (final c in ([
      ...categoriesFor(widget.mode, adult: false),
    ]..shuffle()).take(3))
      find(
        Surprise.liked(cleared.copyWith(categories: {c.name})),
        adult: false,
      ),
  ];

  List<Search> hereabouts() => [
    find(Surprise.liked(filters.copyWith(sort: () => null))),
  ];

  void editQuery(FocusNode focus) {
    if (!widget.isTV) return;
    setState(() => editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && focus.hasFocus && editing) {
        focus.context
            ?.findAncestorStateOfType<EditableTextState>()
            ?.requestKeyboard();
      }
    });
  }

  Widget field() {
    final hint = switch (widget.mode) {
      ContentMode.anime => 'Search anime',
      ContentMode.movies => 'Search movies and shows',
      ContentMode.both => 'Search anime, movies and shows',
    };
    return RemoteTextInput(
      isTV: widget.isTV,
      focusNode: widget.fieldFocus,
      onUp: widget.onNavigateUp,
      onActivate: remote ? editQuery : null,
      onFocusChanged: (focused) {
        if (mounted && !focused && editing) setState(() => editing = false);
      },
      // Rebuilt as the text changes, for the clear button.
      builder: (focus) => ListenableBuilder(
        listenable: query,
        builder: (context, _) => FieldName(
          hint,
          controller: query,
          child: TextField(
            focusNode: focus,
            // Desktop has a keyboard, so the field is always editable.
            readOnly: remote && !editing,
            onTap: remote ? () => editQuery(focus) : null,
            key: const Key('catalog-search'),
            controller: query,
            decoration: InputDecoration(
              // Beside the Filters button a phone has room for little more.
              hintText: widget.isTV || widget.mode == ContentMode.anime
                  ? hint
                  : 'Search titles',
              prefixIcon: const Icon(LucideIcons.search),
              suffixIcon: query.text.isNotEmpty && !remote
                  ? IconButton(
                      key: const Key('catalog-search-clear'),
                      tooltip: 'Clear search',
                      icon: const Icon(LucideIcons.x),
                      onPressed: () {
                        debounce?.cancel();
                        query.clear();
                        unawaited(load());
                        focus.requestFocus();
                      },
                    )
                  : widget.isTV && voiceAvailable
                  ? IconButton(
                      tooltip: 'Voice search',
                      icon: const Icon(LucideIcons.mic),
                      onPressed: () async {
                        final text = await widget.onVoice();
                        if (text != null && mounted) {
                          query.text = text;
                          await load();
                        }
                      },
                    )
                  : null,
            ),
            textInputAction: TextInputAction.search,
            onEditingComplete: widget.isTV ? () {} : null,
            onSubmitted: (_) async {
              debounce?.cancel();
              final loaded = load();
              if (!widget.isTV) return;
              setState(() => editing = false);
              await loaded;
              if (!mounted || items.isEmpty) return;
              await WidgetsBinding.instance.endOfFrame;
              if (mounted && focus.hasFocus) {
                focus.focusInDirection(TraversalDirection.down);
              }
            },
            onChanged: (_) {
              debounce?.cancel();
              debounce = Timer(const Duration(milliseconds: 450), load);
            },
          ),
        ),
      ),
    );
  }

  /// Columns, card width and grid layout for poster cards across [width].
  (int, double, SliverGridDelegate) gridFor(
    BuildContext context,
    double width,
  ) {
    final gap = isDesktop ? 26.0 : 12.0;
    final columns =
        (width /
                (isDesktop
                    ? 226
                    : widget.isTV
                    ? 180
                    : (MediaQuery.textScalerOf(context).scale(1) > 1.2
                          ? 150
                          : 116)))
            .floor()
            .clamp(2, 9);
    final card = (width - (columns - 1) * gap) / columns;
    return (
      columns,
      card,
      SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: gap,
        mainAxisSpacing: isDesktop ? 26 : 14,
        mainAxisExtent:
            card * 1.5 + 108 * MediaQuery.textScalerOf(context).scale(1),
      ),
    );
  }

  Widget resultGrid() => SliverLayoutBuilder(
    builder: (context, box) {
      final (_, width, layout) = gridFor(context, box.crossAxisExtent);
      return SliverGrid.builder(
        itemCount: items.length,
        gridDelegate: layout,
        itemBuilder: (_, i) => PosterCard(
          key: ValueKey('search-${items[i].key}'),
          anime: items[i],
          width: width,
          isTV: widget.isTV,
          caption: isOtakaseMovie(items[i]) ? null : caption(items[i]),
          onOpen: () => widget.onOpen(items[i]),
        ),
      );
    },
  );

  Widget trendingRow(double side) => trendingBusy
      ? Padding(
          padding: EdgeInsets.fromLTRB(side, 28, side, 4),
          child: Semantics(
            liveRegion: true,
            label: 'Loading trending titles',
            excludeSemantics: true,
            child: const SkeletonBlock(height: 260),
          ),
        )
      : trendingError != null
      ? FailureView(
          message: trendingError!,
          onRetry: loadTrending,
          isTV: widget.isTV,
        )
      : PosterRow(
          title: 'Trending',
          kanji: '熱',
          items: trending,
          isTV: widget.isTV,
          captions: caption,
          onOpen: widget.onOpen,
          trailing: AppButton(
            key: const Key('search-trending-all'),
            label: 'See all',
            variant: ButtonVariant.text,
            isTV: widget.isTV,
            onPressed: () =>
                unawaited(openDoor(filters.copyWith(sort: () => 'TRENDING'))),
          ),
        );

  Widget surpriseDoor() => SurpriseDoor(
    isTV: widget.isTV,
    focusNode: doorFocus.putIfAbsent('', FocusNode.new),
    onPressed: () {
      door = '';
      unawaited(surprise(anywhere));
    },
  );

  Widget doorGrid() => SliverLayoutBuilder(
    builder: (context, box) {
      final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
      final columns =
          (box.crossAxisExtent / (widget.isTV ? 340 : (large ? 280 : 170)))
              .floor()
              .clamp(1, 6);
      final shown = categories;
      // On a phone Surprise me stands above, across the whole page.
      final lead = widget.isTV ? 1 : 0;
      return SliverGrid.builder(
        itemCount: shown.length + lead,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: widget.isTV ? 20 : 10,
          mainAxisSpacing: widget.isTV ? 18 : 10,
          mainAxisExtent: doorHeight(context, widget.isTV),
        ),
        itemBuilder: (_, i) {
          if (i < lead) return surpriseDoor();
          final category = shown[i - lead];
          return SearchDoor(
            key: ValueKey('door-${category.name}'),
            category: category,
            art: doors.art[category.name] ?? '',
            isTV: widget.isTV,
            focusNode: doorFocus.putIfAbsent(category.name, FocusNode.new),
            onPressed: () => unawaited(
              openDoor(
                filters.copyWith(categories: {category.name}),
                category.name,
              ),
            ),
          );
        },
      );
    },
  );

  /// What the results are called: the categories picked, or what else
  /// brought the viewer here.
  (String, String) get heading {
    final picked = filters.picked;
    if (picked.isNotEmpty) {
      final name = picked.length > 2
          ? '${picked.first.name} + ${picked.length - 1} more'
          : picked.map((c) => c.name).join(', ');
      return (picked.first.kanji, name);
    }
    if (filters.count == 0 && filters.sort == 'TRENDING') {
      return ('熱', 'Trending');
    }
    return ('棚', searchKinds[filters.kind] ?? 'All titles');
  }

  Future<void> chooseSort() async {
    final now = searchSorts[filters.sort] ?? searchSorts['POPULAR']!;
    final value = await chooseValue(context, 'Sort', [
      ...searchSorts.values,
    ], selected: now);
    if (value == null || value == now || !mounted) return;
    await apply(
      filters.copyWith(
        sort: () => searchSorts.entries.firstWhere((e) => e.value == value).key,
      ),
    );
  }

  /// Above the results of a door or filters: where they come from, the order
  /// and Surprise me. What else is picked only shows in Filters.
  List<Widget> resultsHeader(double side) {
    final (kanji, title) = heading;
    final sort = AppButton(
      key: const Key('search-sort'),
      label: searchSorts[filters.sort] ?? searchSorts['POPULAR']!,
      trailingIcon: LucideIcons.chevronDown,
      variant: widget.isTV ? ButtonVariant.secondary : ButtonVariant.text,
      isTV: widget.isTV,
      onPressed: chooseSort,
    );
    final surpriseMe = SurpriseButton(
      isTV: widget.isTV,
      focusNode: surpriseFocus,
      onPressed: () => unawaited(surprise(hereabouts)),
    );
    return [
      Padding(
        padding: EdgeInsets.fromLTRB(
          widget.isTV ? side : side - 12,
          widget.isTV ? 24 : 12,
          side,
          0,
        ),
        child: Row(
          children: [
            if (!remote)
              AppBackButton(
                key: const Key('search-back'),
                onPressed: () => leave(),
              ),
            KanjiMark(kanji, size: widget.isTV ? 48 : 36),
            SizedBox(width: widget.isTV ? 18 : 12),
            Expanded(
              child: Heading(
                child: Text(
                  title,
                  key: const Key('search-heading'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: uiStyle(
                    context,
                    size: widget.isTV ? 32 : 26,
                    weight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
              ),
            ),
            if (widget.isTV) ...[sort, const SizedBox(width: 14), surpriseMe],
          ],
        ),
      ),
      if (!widget.isTV)
        Padding(
          // The label lines up with the page, not the button around it.
          padding: EdgeInsets.fromLTRB(side - 16, 10, side, 0),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [sort, surpriseMe],
          ),
        ),
    ];
  }

  /// What stands in for the grid while there is nothing in it.
  Widget? get placeholder {
    if (items.isNotEmpty) return null;
    if (busy) {
      return Semantics(
        liveRegion: true,
        label: 'Searching',
        excludeSemantics: true,
        child: const SkeletonBlock(height: 180),
      );
    }
    if (error case final message?) {
      return FailureView(
        message: message,
        onRetry: () => load(more: true),
        isTV: widget.isTV,
      );
    }
    return EmptyState(
      message: typed.isEmpty
          ? 'Nothing matches these filters.'
          : filters.count > 0
          ? 'No title like that matches these filters.'
          : 'Nothing found. Try another title or spelling.',
      action: filters.count == 0
          ? null
          : AppButton(
              label: 'Clear filters',
              isTV: widget.isTV,
              onPressed: () => unawaited(apply(cleared)),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final side = widget.isTV ? 48.0 : 20.0;
    return NotificationListener<ScrollNotification>(
      onNotification: nearEnd,
      child: CustomScrollView(
        controller: scroll,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, isDesktop ? 16 : 20, side, 0),
            sliver: SliverList.list(
              children: [
                if (isDesktop || browsing)
                  const SizedBox.shrink()
                else
                  const Padding(
                    padding: EdgeInsets.only(bottom: 18),
                    child: PageHeading('Search', '探'),
                  ),
                IntrinsicHeight(
                  key: const Key('search-bar'),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: field()),
                      SizedBox(width: widget.isTV ? 14 : 10),
                      FilterButton(
                        count: filters.count,
                        isTV: widget.isTV,
                        onPressed: openFilters,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (onDoors) ...[
            if (!remote) SliverToBoxAdapter(child: trendingRow(side)),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 24, side, 0),
              sliver: SliverList.list(
                children: [
                  if (!remote)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 14),
                      child: SectionLabel('Browse', kanji: '棚'),
                    ),
                  if (!widget.isTV)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SizedBox(
                        height: doorHeight(context, false),
                        child: surpriseDoor(),
                      ),
                    ),
                ],
              ),
            ),
          ] else
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 16),
              sliver: SliverList.list(
                children: [
                  if (browsing) ...resultsHeader(side),
                  if (placeholder case final shown?)
                    Padding(
                      padding: EdgeInsets.fromLTRB(side, 22, side, 0),
                      child: shown,
                    ),
                ],
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
            sliver: onDoors ? doorGrid() : resultGrid(),
          ),
          if (onDoors && remote) SliverToBoxAdapter(child: trendingRow(side)),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 0, side, contentBottom(context)),
            sliver: SliverList.list(
              children: [
                if (busy && items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        'Loading more…',
                        style: uiStyle(context, color: muted),
                      ),
                    ),
                  ),
                if (error != null && items.isNotEmpty)
                  FailureView(
                    message: error!,
                    onRetry: () => load(more: true),
                    isTV: widget.isTV,
                  )
                else if (items.isNotEmpty && (search?.hasMore ?? false))
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: AppButton(
                      label: 'Load more',
                      disabledReason: busy ? 'More results are loading.' : null,
                      onPressed: busy ? null : () => load(more: true),
                      isTV: widget.isTV,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The height of a door, with room for large text.
double doorHeight(BuildContext context, bool isTV) =>
    (isTV ? 114 : 76) + roomForText(context, 24);

/// A way into one category: its kanji and name over a title from it.
class SearchDoor extends StatelessWidget {
  const SearchDoor({
    super.key,
    required this.category,
    required this.art,
    required this.isTV,
    required this.onPressed,
    this.focusNode,
  });
  final SearchCategory category;
  final String art;
  final bool isTV;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => FocusBox(
    isTV: isTV,
    focusNode: focusNode,
    radius: KageRadius.tile,
    outsideFrame: true,
    lift: true,
    onPressed: onPressed,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(KageRadius.tile),
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          fit: StackFit.expand,
          children: [
            CoverImage(
              art,
              width: box.maxWidth,
              height: box.maxHeight,
              banner: true,
              alignment: const Alignment(0, -.4),
            ),
            if (art.isNotEmpty)
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [bgDeep90, bgDeep70, bgDeepClear],
                    stops: [.08, .52, 1],
                  ),
                ),
              ),
            _DoorName(category.kanji, category.name, isTV: isTV),
          ],
        ),
      ),
    ),
  );
}

/// The first door: Otakase picks one title from everything.
class SurpriseDoor extends StatelessWidget {
  const SurpriseDoor({
    super.key,
    required this.isTV,
    required this.onPressed,
    this.focusNode,
  });
  final bool isTV;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => FocusBox(
    key: const Key('door-surprise'),
    isTV: isTV,
    focusNode: focusNode,
    radius: KageRadius.tile,
    outsideFrame: true,
    onPressed: onPressed,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: shu,
        borderRadius: BorderRadius.circular(KageRadius.tile),
      ),
      child: _DoorName(
        '任',
        'Surprise me',
        note: isTV ? null : 'We pick one title for you',
        isTV: isTV,
        color: bgDeep,
      ),
    ),
  );
}

class _DoorName extends StatelessWidget {
  const _DoorName(
    this.kanji,
    this.name, {
    required this.isTV,
    this.note,
    this.color,
  });
  final String kanji, name;
  final String? note;
  final bool isTV;

  /// For both the kanji and the name; red and white without one.
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: isTV ? 20 : 14),
    child: Row(
      children: [
        KanjiMark(kanji, size: isTV ? 48 : 32, color: color ?? shu),
        SizedBox(width: isTV ? 16 : 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  name,
                  maxLines: 1,
                  style: uiStyle(
                    context,
                    size: isTV ? 22 : 16,
                    weight: FontWeight.w700,
                    color: color ?? fgBright,
                  ),
                ),
              ),
              if (note case final note?)
                Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: uiStyle(context, size: 14, color: color ?? muted),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Surprise me above the results: a pick from what they show.
class SurpriseButton extends StatelessWidget {
  const SurpriseButton({
    super.key,
    required this.isTV,
    required this.onPressed,
    this.focusNode,
  });
  final bool isTV;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => FocusBox(
    key: const Key('search-surprise'),
    isTV: isTV,
    focusNode: focusNode,
    radius: KageRadius.button,
    outsideFrame: true,
    onPressed: onPressed,
    child: Container(
      constraints: BoxConstraints(
        minHeight: AppButton.heightOf(ButtonSize.md, isTV),
      ),
      padding: EdgeInsets.symmetric(horizontal: isTV ? 18 : 14),
      decoration: BoxDecoration(
        color: panelRaised,
        borderRadius: BorderRadius.circular(KageRadius.button),
        border: Border.all(color: shu),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KanjiMark('任', size: isTV ? 26 : 22),
          const SizedBox(width: 8),
          Text('Surprise me', style: uiStyle(context, weight: FontWeight.w600)),
        ],
      ),
    ),
  );
}
