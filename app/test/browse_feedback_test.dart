import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/movies.dart' show ContentMode;
import 'package:otakase/data/search_filters.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/catalog_pages.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/home_page.dart';
import 'package:otakase/ui/movies_pages.dart';
import 'package:otakase/ui/open_book.dart';
import 'package:otakase/ui/search_page.dart';
import 'package:otakase/ui/show_page.dart';

import 'auth_test.dart' show MemoryTokens;
import 'widget_test.dart' as fixture;
import 'uniform_ui_test.dart' show desktop;

class FeedbackCatalog extends Catalog {
  FeedbackCatalog({super.client});
  final searches = <({String query, int page, String? kind, String? sort})>[];
  Future<CatalogPage> Function(int page)? answer;
  Future<List<Airing>> Function(DateTime day, int page)? calendar;
  @override
  Future<HomeData> home({required bool adult}) async =>
      const HomeData(trending: [], season: []);
  @override
  Future<Anime> detail(Anime anime, {required bool adult}) async => anime;
  @override
  Future<CatalogPage> search(
    String query, {
    required bool adult,
    int page = 1,
    SearchFilters filters = const SearchFilters(),
  }) {
    searches.add((
      query: query,
      page: page,
      kind: filters.kind,
      sort: filters.sort,
    ));
    return answer?.call(page) ?? Future.value(const CatalogPage([]));
  }

  @override
  Future<List<Airing>> schedule(
    DateTime day, {
    required bool adult,
    int page = 1,
  }) => calendar?.call(day, page) ?? Future.value([]);
}

Future<AppServices> mount(
  WidgetTester tester,
  FeedbackCatalog catalog,
  Widget Function(AppServices app) page, {
  bool tv = false,
  double scale = 1,
  Future<void> Function(AppServices)? prepare,
}) async {
  await fixture.launch(tester, tv: tv);
  await tester.pumpWidget(const SizedBox());
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final base = await fixture.services();
  final app = AppServices(
    catalog: catalog,
    store: base.store,
    core: base.core,
    auth: AuthService(storage: MemoryTokens(), client: catalog.client),
  );
  if (prepare != null) await prepare(app);
  await tester.pumpWidget(
    ImageSources(
      provider: (_) => const AssetImage('assets/otakase.png'),
      child: OtakaseApp(services: app, isTV: tv),
    ),
  );
  await tester.pumpAndSettle();
  catalog.searches.clear();
  Navigator.of(tester.element(find.byType(HomePage)))
      .push(MaterialPageRoute<void>(builder: (_) => page(app)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await app.close();
  });
  return app;
}

/// Home of a profile that shows movies and shows only.
Widget moviesHome(AppServices app) => Material(
  child: HomePage(
    services: app,
    isTV: false,
    onOpen: (_) {},
    onResume: (_) {},
    onSearch: () {},
    onAccounts: () {},
  ),
);

Widget search(
  AppServices app, {
  bool tv = false,
  ContentMode mode = ContentMode.anime,
}) => Scaffold(
  key: const Key('page-under-test'),
  body: SearchPage(
    services: app,
    isTV: tv,
    mode: mode,
    onOpen: (_) {},
    onVoice: () async => null,
  ),
);

/// Something in the page under test, not in the shell's own Search below it.
Finder onPage(Finder what) => find.descendant(
  of: find.byKey(const Key('page-under-test')),
  matching: what,
);

/// Looks for a series called Frieren.
Future<void> searchFrieren(WidgetTester tester, FeedbackCatalog catalog) async {
  final page = tester.state<SearchPageState>(onPage(find.byType(SearchPage)));
  catalog.searches.clear();
  page.query.text = 'Frieren';
  unawaited(page.apply(const SearchFilters(kind: 'SERIES')));
  await tester.pump();
}

http.Response reply(Object value, [int status = 200]) =>
    http.Response(jsonEncode(value), status);
const series = MediaTitle(
  kind: 'show',
  trakt: 7,
  title: 'Example series',
  overview: 'A story.',
  fanart: 'https://fixture.invalid/banner.jpg',
);

/// Poster cards whose key starts with [prefix], built or not.
/// Only the page under test counts, not the shell's own Search tab below.
Finder cardsKeyed(String prefix) => find.descendant(
  of: find.byKey(const Key('page-under-test'), skipOffstage: false),
  matching: find.byWidgetPredicate(
    (w) =>
        w is PosterCard &&
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith(prefix),
    skipOffstage: false,
  ),
  skipOffstage: false,
);

List<Map<String, Object>> traktRows(String kind, int count) => [
  for (var i = 1; i <= count; i++)
    {
      kind: {
        'title': 'Trending $kind $i',
        'year': 2020,
        'ids': {'trakt': (kind == 'movie' ? 1000 : 2000) + i},
      },
    },
];

void main() {
  testWidgets('an empty search mixes what is trending above the doors', (
    tester,
  ) async {
    final paths = <Uri>[];
    final catalog =
        FeedbackCatalog(
            client: MockClient((request) async {
              paths.add(request.url);
              return switch (request.url.path) {
                '/media/trending' => reply([
                  ...traktRows('movie', 20),
                  ...traktRows('show', 20),
                ]),
                '/search/movie,show' => reply([
                  for (final r in traktRows('movie', 3))
                    {'type': 'movie', ...r},
                ]),
                _ => reply([]),
              };
            }),
          )
          ..answer = (page) async => CatalogPage([
            for (var i = 1; i <= 30; i++)
              Anime(id: page * 100 + i, title: 'Anime $page-$i'),
          ], hasMore: true);
    await mount(tester, catalog, (app) => search(app, mode: ContentMode.both));
    // A tall phone, so the whole page is built.
    tester.view.physicalSize = const Size(412, 4000);
    await tester.pumpAndSettle();
    expect(catalog.searches.first.query, '');
    expect(catalog.searches.first.sort, 'TRENDING');
    expect(paths.map((u) => u.path), contains('/media/trending'));
    expect(find.text('Trending'), findsOneWidget);
    // One anime, then two films or series, in one row.
    expect(onPage(find.text('Anime 1-1')), findsOneWidget);
    expect(onPage(find.text('Trending movie 1')), findsOneWidget);
    expect(onPage(find.byKey(const Key('door-surprise'))), findsOneWidget);
    for (final c in ['Action', 'Crime', 'Isekai', 'Zombies']) {
      expect(onPage(find.byKey(ValueKey('door-$c'))), findsOneWidget);
    }

    // Typing swaps the doors for results of all kinds in one list; clearing
    // the field brings them back.
    final field = onPage(find.byKey(const Key('catalog-search')));
    await tester.enterText(field, 'movie');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(catalog.searches.last.query, 'movie');
    expect(catalog.searches.last.sort, isNull);
    expect(onPage(find.byKey(const ValueKey('door-Action'))), findsNothing);
    // The names that hold what was typed come first.
    final cards = cardsKeyed('search-').evaluate().toList();
    expect((cards[0].widget as PosterCard).anime.title, 'Trending movie 1');
    expect((cards[3].widget as PosterCard).anime.title, 'Anime 1-1');
    await tester.enterText(field, '');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(onPage(find.byKey(const ValueKey('door-Action'))), findsOneWidget);
    expect(cardsKeyed('search-').evaluate(), isEmpty);
  });
  testWidgets('a category holds anime, films and series in one list', (
    tester,
  ) async {
    final paths = <Uri>[];
    final catalog =
        FeedbackCatalog(
            client: MockClient((request) async {
              paths.add(request.url);
              return request.url.path == '/media/watched/all'
                  ? reply([
                      for (final kind in ['movie', 'show'])
                        for (final r in traktRows(kind, 3))
                          {
                            kind: {
                              ...r[kind]! as Map,
                              'genres': ['action', 'crime'],
                            },
                          },
                    ])
                  : reply([]);
            }),
          )
          ..answer = (page) async => CatalogPage([
            for (var i = 1; i <= 5; i++)
              Anime(id: page * 100 + i, title: 'Anime $page-$i'),
          ]);
    await mount(tester, catalog, (app) => search(app, mode: ContentMode.both));
    tester.view.physicalSize = const Size(412, 4000);
    await tester.pumpAndSettle();
    await tester.tap(onPage(find.byKey(const ValueKey('door-Crime'))));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(onPage(find.byKey(const Key('search-heading')))).data,
      'Crime',
    );
    expect(cardsKeyed('search-').evaluate().length, 11);
    expect(paths.last.queryParameters['genres'], 'crime,-anime,-donghua');
    for (final kind in ['Anime', 'Movie · 2020', 'Series · 2020']) {
      expect(onPage(find.text(kind)), findsWidgets);
    }
    // What is picked shows in Filters and nowhere else on the page.
    expect(onPage(find.byType(AppChip)), findsNothing);

    // Mixed with a second one, the title says so and the count goes up.
    final filters = onPage(find.byKey(const Key('search-filters')));
    await tester.tap(filters);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('category-Action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('filters-apply')));
    await tester.pumpAndSettle();
    expect(onPage(find.text('Action, Crime')), findsOneWidget);
    expect(
      find.descendant(of: filters, matching: find.text('2')),
      findsOneWidget,
    );

    // Pressed again it is left out instead: every film here is one.
    await tester.tap(filters);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('category-Action')));
    await tester.pumpAndSettle();
    expect(find.text('No Action'), findsOneWidget);
    await tester.tap(find.byKey(const Key('filters-apply')));
    await tester.pumpAndSettle();
    expect(cardsKeyed('search-').evaluate().length, 5);
    expect(
      paths.last.queryParameters['genres'],
      'crime,-anime,-donghua,-action',
    );

    // Back goes to the doors.
    await tester.tap(onPage(find.byKey(const Key('search-back'))));
    await tester.pumpAndSettle();
    expect(onPage(find.byKey(const ValueKey('door-Crime'))), findsOneWidget);
    expect(find.byKey(const Key('search-filters-count')), findsNothing);
  });
  testWidgets('a title typed inside a category is looked for everywhere', (
    tester,
  ) async {
    final catalog = FeedbackCatalog()
      ..answer = (_) async => const CatalogPage([Anime(id: 1, title: 'One')]);
    await mount(tester, catalog, search);
    tester.view.physicalSize = const Size(412, 4000);
    await tester.pumpAndSettle();
    await tester.tap(onPage(find.byKey(const ValueKey('door-Horror'))));
    await tester.pumpAndSettle();
    expect(onPage(find.byKey(const Key('search-filters-count'))), findsOne);
    await tester.enterText(
      onPage(find.byKey(const Key('catalog-search'))),
      'Frieren',
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(catalog.searches.last.query, 'Frieren');
    expect(onPage(find.byKey(const Key('search-filters-count'))), findsNothing);
  });
  testWidgets('seen titles are left out until a title is typed', (
    tester,
  ) async {
    final catalog = FeedbackCatalog()
      ..answer = (_) async => const CatalogPage([
        Anime(id: 1, title: 'Seen before'),
        Anime(id: 2, title: 'New to me'),
      ]);
    final app = await mount(
      tester,
      catalog,
      search,
      prepare: (app) => app.store.setLocalStatus(
        const Anime(id: 1, title: 'Seen before'),
        'COMPLETED',
      ),
    );
    tester.view.physicalSize = const Size(412, 4000);
    await tester.pumpAndSettle();
    await tester.tap(onPage(find.byKey(const ValueKey('door-Horror'))));
    await tester.pumpAndSettle();
    expect(onPage(find.text('New to me')), findsOneWidget);
    expect(onPage(find.text('Seen before')), findsNothing);

    // Switched off in Filters, it stays off.
    await tester.tap(onPage(find.byKey(const Key('search-filters'))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('filter-hide-seen')));
    await tester.tap(find.byKey(const Key('filter-hide-seen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('filters-apply')));
    await tester.pumpAndSettle();
    expect(onPage(find.text('Seen before')), findsOneWidget);
    expect(app.store.flag('SearchHideSeen'), isFalse);
    await app.store.set('SearchHideSeen', true);

    await tester.enterText(
      onPage(find.byKey(const Key('catalog-search'))),
      'seen',
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(onPage(find.text('Seen before')), findsOneWidget);
  });
  testWidgets('Surprise me picks a title, then another, then opens it', (
    tester,
  ) async {
    Anime? opened;
    final catalog = FeedbackCatalog()
      ..answer = (_) async => const CatalogPage([
        Anime(id: 1, title: 'First'),
        Anime(id: 2, title: 'Second'),
      ]);
    await mount(
      tester,
      catalog,
      (app) => Scaffold(
        key: const Key('page-under-test'),
        body: SearchPage(
          services: app,
          isTV: false,
          onOpen: (a) => opened = a,
          onVoice: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    String pick() =>
        tester.widget<Text>(find.byKey(const Key('surprise-title'))).data!;
    await tester.ensureVisible(onPage(find.byKey(const Key('door-surprise'))));
    await tester.tap(onPage(find.byKey(const Key('door-surprise'))));
    await tester.pumpAndSettle();
    final first = pick();
    await tester.tap(find.byKey(const Key('surprise-another')));
    await tester.pumpAndSettle();
    final second = pick();
    expect({first, second}, {'First', 'Second'});
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(opened?.title, second);
  });
  testWidgets('results page on by themselves as they are scrolled', (
    tester,
  ) async {
    final catalog = FeedbackCatalog()
      ..answer = (page) async => CatalogPage([
        for (var i = 1; i <= 30; i++)
          Anime(id: page * 100 + i, title: 'Anime $page-$i'),
      ], hasMore: true);
    await mount(tester, catalog, search);
    await tester.pumpAndSettle();
    expect(catalog.searches.first.sort, 'TRENDING');
    expect(find.text('Trending'), findsOneWidget);
    await tester.tap(onPage(find.byKey(const Key('search-trending-all'))));
    await tester.pumpAndSettle();
    // The grid is lazy: only cards near the screen are built.
    expect(cardsKeyed('search-').evaluate().length, lessThan(30));
    catalog.searches.clear();
    // Scrolling near the end loads the next page without a button.
    final scrollable = onPage(find.byType(Scrollable)).first;
    for (var i = 0; i < 6 && catalog.searches.isEmpty; i++) {
      await tester.drag(scrollable, const Offset(0, -1500));
      await tester.pumpAndSettle();
    }
    expect(catalog.searches.first.page, 2);
    expect(catalog.searches.first.sort, 'TRENDING');
  });
  testWidgets('a films-only profile searches films and series alone', (
    tester,
  ) async {
    final paths = <String>[];
    final catalog = FeedbackCatalog(
      client: MockClient((request) async {
        paths.add(request.url.path);
        return request.url.path == '/media/trending'
            ? reply([...traktRows('movie', 1), ...traktRows('show', 1)])
            : reply([]);
      }),
    );
    await mount(
      tester,
      catalog,
      (app) => search(app, mode: ContentMode.movies),
    );
    await tester.pumpAndSettle();
    expect(catalog.searches, isEmpty);
    expect(onPage(find.text('Trending movie 1')), findsOneWidget);
    expect(onPage(find.text('Trending show 1')), findsOneWidget);
    final asked = paths.length;
    final field = onPage(find.byKey(const Key('catalog-search')));
    await tester.enterText(field, 'Arrival');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(onPage(find.text('Trending movie 1')), findsNothing);
    expect(find.textContaining('Nothing found.'), findsOneWidget);
    await tester.enterText(field, '');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(onPage(find.text('Trending movie 1')), findsOneWidget);
    // Clearing the field reuses the titles already fetched.
    expect(paths.length, asked + 1);
    expect(catalog.searches, isEmpty);
  });
  for (final tv in [false, true]) {
    testWidgets(
      'anime failure is distinct from empty and retry retains query/filters on ${tv ? 'TV' : 'phone'}',
      (tester) async {
        final gate = Completer<CatalogPage>();
        final catalog = FeedbackCatalog()..answer = (_) => gate.future;
        await mount(tester, catalog, (app) => search(app, tv: tv), tv: tv);
        await searchFrieren(tester, catalog);
        expect(find.byType(SkeletonBlock), findsWidgets);
        expect(find.byType(FailureView), findsNothing);
        expect(find.textContaining('No title like that'), findsNothing);
        gate.completeError(
          const CatalogFailure(
            'ExampleProvider https://source.example.invalid/api?token=hidden failed.',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FailureView), findsOneWidget);
        expect(find.textContaining('ExampleProvider'), findsNothing);
        expect(find.textContaining('source.example.invalid'), findsNothing);
        expect(find.textContaining('No title like that'), findsNothing);
        catalog.answer = (_) async => const CatalogPage([]);
        await tester.ensureVisible(find.text('Retry'));
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(catalog.searches.map((r) => (r.query, r.page, r.kind)), [
          ('Frieren', 1, 'SERIES'),
          ('Frieren', 1, 'SERIES'),
        ]);
        expect(find.byType(FailureView), findsNothing);
        expect(find.textContaining('No title like that'), findsOneWidget);
        expect(find.text('Clear filters'), findsOneWidget);
      },
    );
  }
  testWidgets(
    'failed Load more retains cards and retries the same page before advancing',
    (tester) async {
      var fail = true;
      final catalog = FeedbackCatalog()
        ..answer = (page) async {
          if (page == 2 && fail) {
            throw const CatalogFailure(
              'ExampleProvider https://source.example.invalid/page failed.',
            );
          }
          return CatalogPage([
            for (var i = 0; i < 30; i++)
              Anime(id: page + i * 10, title: 'Result $page-$i'),
          ], hasMore: page < 3);
        };
      await mount(tester, catalog, search);
      // Tall enough for every page, so nothing loads by scrolling.
      tester.view.physicalSize = const Size(412, 12000);
      await searchFrieren(tester, catalog);
      await tester.pumpAndSettle();
      final original = tester.element(find.byKey(const Key('search-al:1')));
      await tester.ensureVisible(find.text('Load more'));
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(find.byType(FailureView), findsOneWidget);
      expect(find.textContaining('ExampleProvider'), findsNothing);
      expect(find.textContaining('source.example.invalid'), findsNothing);
      expect(
        identical(
          tester.element(find.byKey(const Key('search-al:1'))),
          original,
        ),
        isTrue,
      );
      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(catalog.searches.map((r) => r.page), [1, 2, 2]);
      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('search-al:1')), findsOneWidget);
      expect(find.byKey(const Key('search-al:2')), findsOneWidget);
      await tester.ensureVisible(find.text('Load more'));
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(catalog.searches.map((r) => r.page), [1, 2, 2, 2, 3]);
      expect(
        catalog.searches.every(
          (r) => r.query == 'Frieren' && r.kind == 'SERIES',
        ),
        isTrue,
      );
      expect(find.byKey(const Key('search-al:3')), findsOneWidget);
    },
  );
  testWidgets(
    'movie search retries the same query, distinguishes empty and clears failed/loading state',
    (tester) async {
      final gates = <Completer<http.Response>>[];
      final queries = <String?>[];
      final catalog = FeedbackCatalog(
        client: MockClient((request) async {
          if (request.url.path.startsWith('/search/')) {
            queries.add(request.url.queryParameters['query']);
            final gate = Completer<http.Response>();
            gates.add(gate);
            return gate.future;
          }
          return reply([]);
        }),
      );
      await mount(
        tester,
        catalog,
        (app) => search(app, mode: ContentMode.movies),
      );
      await tester.pumpAndSettle();
      final field = onPage(find.byKey(const Key('catalog-search')));
      await tester.enterText(field, 'Arrival');
      await tester.pump(const Duration(milliseconds: 500));
      expect(onPage(find.byType(SkeletonBlock)), findsOneWidget);
      gates[0].complete(reply({}, 503));
      await tester.pumpAndSettle();
      expect(find.byType(FailureView), findsOneWidget);
      expect(find.textContaining('ExampleProvider'), findsNothing);
      expect(find.textContaining('source.example.invalid'), findsNothing);
      expect(find.textContaining('Nothing found.'), findsNothing);
      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(queries, ['Arrival', 'Arrival']);
      gates[1].complete(reply([]));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing found.'), findsOneWidget);
      await tester.enterText(field, 'Pending');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(field, '');
      await tester.pump(const Duration(milliseconds: 500));
      expect(onPage(find.byType(SkeletonBlock)), findsNothing);
      expect(onPage(find.byKey(const Key('door-surprise'))), findsOneWidget);
      gates[2].complete(
        reply([
          {
            'type': 'movie',
            'movie': {
              'title': 'Stale result',
              'ids': {'trakt': 42},
            },
          },
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Stale result'), findsNothing);
    },
  );
  testWidgets(
    'successful empty movie shelves are not reported as a network failure',
    (tester) async {
      final catalog = FeedbackCatalog(
        client: MockClient((_) async => reply([])),
      );
      await mount(
        tester,
        catalog,
        moviesHome,
        prepare: (app) => app.store.set('Content', 'movies'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No movies or shows to display right now.'),
        findsOneWidget,
      );
      expect(find.byType(FailureView), findsNothing);
    },
  );
  testWidgets(
    'failed movie shelves offer retry and preserve success/error distinction',
    (tester) async {
      var failed = true;
      final catalog = FeedbackCatalog(
        client: MockClient((_) async => failed ? reply({}, 503) : reply([])),
      );
      await mount(
        tester,
        catalog,
        moviesHome,
        prepare: (app) => app.store.set('Content', 'movies'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FailureView), findsOneWidget);
      expect(find.textContaining('ExampleProvider'), findsNothing);
      expect(find.textContaining('source.example.invalid'), findsNothing);
      expect(
        find.text('No movies or shows to display right now.'),
        findsNothing,
      );
      failed = false;
      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(
        find.text('No movies or shows to display right now.'),
        findsOneWidget,
      );
      expect(find.byType(FailureView), findsNothing);
    },
  );
  for (final tv in [false, true]) {
    testWidgets(
      'unreleased anime explains disabled playback/downloads on ${tv ? 'TV' : 'phone'}',
      (tester) async {
        await mount(
          tester,
          FeedbackCatalog(),
          (app) => ShowPage(
            services: app,
            anime: const Anime(
              id: 8,
              title: 'Upcoming',
              status: 'NOT_YET_RELEASED',
            ),
            isTV: tv,
          ),
          tv: tv,
          scale: tv ? 1.8 : 1,
        );
        await tester.pumpAndSettle();
        final play = tester.widget<AppButton>(
          find.byKey(const Key('show-play')),
        );
        expect(play.onPressed, isNull);
        expect(play.disabledReason, 'No episodes have aired yet.');
        expect(
          find.byKey(const Key('show-action-explanation')),
          findsOneWidget,
        );
        if (!tv) {
          expect(
            tester
                .widget<AppButton>(find.byKey(const Key('show-download')))
                .disabledReason,
            play.disabledReason,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'series distinguishes loading, failure and no aired episodes with a working retry',
    (tester) async {
      final gates = <Completer<http.Response>>[];
      final catalog = FeedbackCatalog(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/seasons')) {
            final gate = Completer<http.Response>();
            gates.add(gate);
            return gate.future;
          }
          return reply([]);
        }),
      );
      await mount(
        tester,
        catalog,
        (app) => TitlePage(services: app, title: series, isTV: true),
        tv: true,
      );
      expect(
        tester
            .widget<AppButton>(find.byKey(const Key('title-play')))
            .disabledReason,
        'Episode information is loading.',
      );
      gates[0].complete(reply({}, 503));
      await tester.pumpAndSettle();
      expect(find.byType(FailureView), findsOneWidget);
      expect(find.textContaining('ExampleProvider'), findsNothing);
      expect(find.textContaining('source.example.invalid'), findsNothing);
      expect(
        tester.widget<AppButton>(find.byKey(const Key('title-play'))).label,
        'Episodes unavailable',
      );
      expect(find.text('No episodes to display yet.'), findsNothing);
      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text('Episodes could not be loaded.'), findsNothing);
      gates[1].complete(reply([]));
      await tester.pumpAndSettle();
      expect(find.byType(FailureView), findsNothing);
      expect(find.text('No episodes to display yet.'), findsOneWidget);
      expect(
        tester
            .widget<AppButton>(find.byKey(const Key('title-play')))
            .disabledReason,
        'No aired episodes are available.',
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'episode retry restores the saved season when the first load failed',
    (tester) async {
      var failed = true;
      final catalog = FeedbackCatalog(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/seasons')) {
            if (failed) return reply({}, 503);
            return reply([
              for (final season in [1, 2])
                {
                  'number': season,
                  'episodes': [
                    {
                      'number': 1,
                      'title': 'First',
                      'first_aired': '2020-01-01T00:00:00Z',
                    },
                  ],
                },
            ]);
          }
          return reply([]);
        }),
      );
      await mount(
        tester,
        catalog,
        (app) => TitlePage(services: app, title: series, isTV: false),
        prepare: (app) =>
            app.movies.progress(series, 90, 1400, season: 2, episode: 1),
      );
      await tester.pumpAndSettle();
      failed = false;
      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(tester.widget<SeasonSpine>(find.byType(SeasonSpine)).season, 2);
      expect(
        tester.widget<AppButton>(find.byKey(const Key('title-play'))).onPressed,
        isNotNull,
      );
    },
  );
  testWidgets(
    'Schedule keeps the selected day and loaded rows when an extra page fails',
    (tester) async {
      final requested = <(DateTime, int)>[];
      var failed = true;
      final catalog = FeedbackCatalog()
        ..calendar = (day, page) async {
          requested.add((day, page));
          if (page == 2 && failed) {
            throw const CatalogFailure(
              'ExampleProvider https://source.example.invalid/calendar failed.',
            );
          }
          return List.generate(
            page == 1 ? 50 : 1,
            (i) => Airing(
              Anime(id: page * 100 + i, title: 'Airing $page-$i'),
              1,
              DateTime(day.year, day.month, day.day, 18),
            ),
          );
        };
      await mount(
        tester,
        catalog,
        (app) => Scaffold(
          body: SchedulePage(services: app, isTV: false, onOpen: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Load more'),
        600,
        scrollable: find
            .descendant(
              of: find.byType(SchedulePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.text('Load more')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(find.text('Airing 1-49'), findsOneWidget);
      expect(find.text('Nothing airs this day.'), findsNothing);
      failed = false;
      await tester.scrollUntilVisible(
        find.text('Retry'),
        -600,
        scrollable: find
            .descendant(
              of: find.byType(SchedulePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.text('Retry')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(requested.map((r) => r.$2), [1, 2, 2]);
      expect(requested.map((r) => r.$1).toSet(), hasLength(1));
      await tester.scrollUntilVisible(
        find.text('Airing 2-0'),
        600,
        scrollable: find
            .descendant(
              of: find.byType(SchedulePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Airing 1-49'), findsOneWidget);
      expect(find.text('Airing 2-0'), findsOneWidget);
      expect(find.byType(FailureView), findsNothing);
    },
  );
  testWidgets(
    'partial movie-list failure keeps available titles and offers retry',
    (tester) async {
      var failed = true;
      final catalog = FeedbackCatalog(
        client: MockClient((request) async {
          if (request.url.path == '/movies/trending') {
            return reply([
              {
                'movie': {
                  'title': 'Available movie',
                  'ids': {'trakt': 99},
                },
              },
            ]);
          }
          return failed ? reply({}, 503) : reply([]);
        }),
      );
      await mount(
        tester,
        catalog,
        moviesHome,
        prepare: (app) => app.store.set('Content', 'movies'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Available movie'), findsWidgets);
      expect(
        find.textContaining('Some movie and show lists could not be loaded.'),
        findsOneWidget,
      );
      failed = false;
      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.text('Retry')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Available movie'), findsWidgets);
      expect(find.byType(FailureView), findsNothing);
    },
  );
  testWidgets('weekly Schedule keeps upstream errors out of visible copy', (
    tester,
  ) async {
    final catalog = FeedbackCatalog()
      ..calendar = (_, page) async {
        throw const CatalogFailure(
          'ExampleProvider https://source.example.invalid/calendar failed.',
        );
      };
    await mount(
      tester,
      catalog,
      (app) => Scaffold(
        body: SchedulePage(services: app, isTV: true, onOpen: (_) {}),
      ),
      tv: true,
      prepare: (_) async => desktop(),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FailureView), findsOneWidget);
    expect(
      find.text(
        'Airing times could not be loaded. Check your connection and retry.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('ExampleProvider'), findsNothing);
    expect(find.textContaining('source.example.invalid'), findsNothing);
  });

  testWidgets('rate-limit guidance does not name the catalog service', (
    tester,
  ) async {
    final catalog = FeedbackCatalog()
      ..answer = (_) async {
        throw const CatalogFailure(
          'ExampleProvider limit at https://source.example.invalid',
          statusCode: 429,
        );
      };
    await mount(tester, catalog, search);
    await tester.pumpAndSettle();
    expect(
      find.text('Too many requests. Wait a moment and retry.'),
      findsOneWidget,
    );
    expect(find.textContaining('ExampleProvider'), findsNothing);
    expect(find.textContaining('source.example.invalid'), findsNothing);
  });
}
