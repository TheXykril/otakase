import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/synced_resume.dart';
import 'package:otakase/desktop/desktop_home.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/home_page.dart';
import 'package:otakase/ui/show_page.dart';

import 'auth_test.dart' show MemoryTokens, account, json;
import 'list_shelf_test.dart' show spine;
import 'tv_focus_test.dart' show key, navigation;
import 'tv_navigation_audit_test.dart' show focusedWithin;
import 'widget_test.dart' as fixture;

const seasonal = Anime(id: 2, title: 'Seasonal story', episodes: 12);
const finished = Anime(id: 3, title: 'Finished story', episodes: 12);
const restricted = Anime(id: 99, title: 'Restricted story', isAdult: true);

class HomeCatalog extends fixture.TestCatalog {
  int calls = 0;
  final adultFlags = <bool>[];
  HomeData data = const HomeData(
    trending: [fixture.anime, restricted],
    season: [seasonal],
  );
  Object? error;
  Completer<HomeData>? pending;
  @override
  Future<HomeData> home({required bool adult}) async {
    calls++;
    adultFlags.add(adult);
    if (pending != null) return pending!.future;
    if (error != null) throw error!;
    return data;
  }

  @override
  Future<Anime> detail(Anime anime, {required bool adult}) async => anime;
}

Future<AppServices> launchHome(
  WidgetTester tester, {
  bool tv = false,
  required HomeCatalog catalog,
  AuthService? auth,
}) async {
  await fixture.launch(tester, tv: tv);
  await tester.pumpWidget(const SizedBox());
  final base = await fixture.services();
  await base.store.set('SyncAniListMAL', false);
  final services = AppServices(
    catalog: catalog,
    store: base.store,
    core: base.core,
    auth: auth ?? AuthService(storage: MemoryTokens()),
  );
  await tester.pumpWidget(OtakaseApp(services: services, isTV: tv));
  await tester.pumpAndSettle();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await services.close();
  });
  return services;
}

/// Scrolls Home to [what].
Future<void> reach(WidgetTester tester, Finder what, {bool up = false}) async {
  await tester.scrollUntilVisible(
    what,
    up ? -200 : 200,
    scrollable: find
        .descendant(
          of: find.byKey(const PageStorageKey('home-scroll')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

/// Home thinks [away] has gone by.
void later(Duration away) => HomePage.clock = () => DateTime.now().add(away);

void main() {
  tearDown(() => HomePage.clock = DateTime.now);

  for (final content in ['anime', 'both']) {
    testWidgets('small phone shows the featured button above the tab bar '
        '($content)', (tester) async {
      await fixture.launch(tester);
      await tester.pumpWidget(const SizedBox());
      // 720x1280 at 2x, like the smallest phones in the QA run.
      tester.view.physicalSize = const Size(720, 1280);
      tester.view.devicePixelRatio = 2;
      tester.view.padding = const FakeViewPadding(top: 48, bottom: 96);
      addTearDown(tester.view.resetPadding);
      final base = await fixture.services();
      await base.store.set('SyncAniListMAL', false);
      await base.store.set('Content', content);
      final services = AppServices(
        catalog: HomeCatalog(),
        store: base.store,
        core: base.core,
        auth: AuthService(storage: MemoryTokens()),
      );
      await tester.pumpWidget(OtakaseApp(services: services, isTV: false));
      await tester.pumpAndSettle();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await services.close();
      });
      final button = tester.getRect(find.byKey(const Key('discovery-open')));
      final bar = tester.getRect(find.byKey(const ValueKey('nav-Home')));
      expect(button.bottom, lessThanOrEqualTo(bar.top - 8));
    });
  }
  for (final tv in [false, true]) {
    testWidgets('unlinked ${tv ? 'TV' : 'phone'} Home offers safe discovery', (
      tester,
    ) async {
      final catalog = HomeCatalog();
      await launchHome(tester, tv: tv, catalog: catalog);
      final banner = find.byKey(
        Key(tv ? 'desktop-hero' : 'discovery-featured'),
      );
      expect(banner, findsOneWidget);
      expect(find.byKey(const Key('home-refresh')), findsNothing);
      expect(find.byTooltip('Refresh lists'), findsNothing);
      expect(find.byType(AccountBlock), findsNothing);
      expect(find.text('Back to your story'), findsNothing);
      expect(find.text('Restricted story'), findsNothing);
      expect(catalog.adultFlags, [false]);
      expect(find.text('Accounts'), findsNothing);
      await reach(tester, find.text('Trending'));
      await reach(tester, find.text('Popular this season'));
      final poster = find.byKey(const ValueKey('Popular this season-al:2'));
      await tester.ensureVisible(poster);
      await tester.pumpAndSettle();
      await tester.tap(poster);
      await tester.pumpAndSettle();
      expect(find.byType(ShowPage), findsOneWidget);
      expect(find.text('Seasonal story'), findsWidgets);
      later(const Duration(minutes: 11));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(catalog.calls, 2);
      await reach(tester, banner, up: true);
      expect(tester.takeException(), isNull);
    });
  }

  for (final tv in [false, true]) {
    testWidgets('Home banner opens show details on ${tv ? 'TV' : 'phone'}', (
      tester,
    ) async {
      final services = await launchHome(tester, tv: tv, catalog: HomeCatalog());
      final feature = find.byKey(
        Key(tv ? 'desktop-hero' : 'discovery-featured'),
      );
      await tester.tapAt(
        tv
            ? tester.getRect(feature).centerRight - const Offset(80, 0)
            : tester.getTopRight(feature) + const Offset(-24, 24),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ShowPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await services.store.progress(fixture.anime, 5, 720, 1440);
      await tester.pumpAndSettle();
      // TV shares the desktop hero.
      final resume = find.byKey(Key(tv ? 'desktop-hero' : 'resume-card'));
      await tester.tapAt(
        tv
            ? tester.getRect(resume).centerRight - const Offset(80, 0)
            : tester.getTopRight(resume) + const Offset(-24, 24),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ShowPage), findsOneWidget);
    });
  }

  testWidgets('desktop banner opens details and Play still starts playback', (
    tester,
  ) async {
    var opened = 0;
    var played = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopHero(
            picks: [
              HeroPick(
                anime: fixture.anime,
                kicker: 'Trending',
                action: 'Play episode 1',
                onPlay: () => played++,
                onDetails: () => opened++,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(
      tester.getTopRight(find.byKey(const Key('desktop-hero'))) +
          const Offset(-24, 24),
    );
    expect(opened, 1);
    expect(played, 0);
    await tester.tap(find.byKey(const Key('desktop-hero-play')));
    expect(opened, 1);
    expect(played, 1);
  });

  testWidgets('unlinked Home retains local resume above discovery', (
    tester,
  ) async {
    final services = await launchHome(tester, catalog: HomeCatalog());
    await services.store.progress(fixture.anime, 5, 720, 1440);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('resume-card')), findsOneWidget);
    expect(find.text('EP 05 · 12 MIN LEFT'), findsOneWidget);
    expect(find.byKey(const Key('discovery-featured')), findsNothing);
    expect(find.byKey(const Key('home-refresh')), findsNothing);
    await reach(tester, find.text('Popular this season'));
    // What is being watched is no news.
    expect(find.text('Trending'), findsNothing);
  });

  testWidgets(
    'discovery refreshes on Home return without stealing header focus',
    (tester) async {
      final catalog = HomeCatalog();
      final services = await launchHome(tester, tv: true, catalog: catalog);
      navigation(tester, 'Home').requestFocus();
      await tester.pumpAndSettle();
      expect(catalog.calls, 1);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(catalog.calls, 1, reason: 'nothing had time to change');
      await key(tester, LogicalKeyboardKey.arrowRight);
      later(const Duration(minutes: 11));
      catalog.pending = Completer<HomeData>();
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(catalog.calls, 2);
      expect(navigation(tester, 'Home').hasPrimaryFocus, isTrue);
      catalog.pending!.complete(catalog.data);
      await tester.pumpAndSettle();
      expect(navigation(tester, 'Home').hasPrimaryFocus, isTrue);
      await services.store.set('Volume', 80);
      await tester.pumpAndSettle();
      expect(catalog.calls, 2);
    },
  );

  testWidgets('a remote that rests on a show changes only the big picture', (
    tester,
  ) async {
    final auth = AuthService(
      storage: MemoryTokens(),
      client: MockClient((request) async {
        if (!request.body.contains('MediaListCollection')) {
          return json({'data': <String, dynamic>{}});
        }
        return json({
          'data': {
            'MediaListCollection': {
              'lists': [
                {
                  'entries': [
                    for (final (i, a) in [seasonal, finished].indexed)
                      {
                        'status': 'PLANNING',
                        'progress': i,
                        'media': {...a.toJson(), 'airedEpisodes': 12},
                      },
                  ],
                },
              ],
            },
          },
        });
      }),
    );
    auth.accounts['AniList'] = account('AniList');
    await launchHome(tester, tv: true, catalog: HomeCatalog(), auth: auth);
    String shown() => tester
        .widget<DesktopHero>(find.byType(DesktopHero))
        .picks
        .first
        .anime
        .title;
    for (var i = 0; i < 6 && !focusedWithin(spine('Planning')); i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    await key(tester, LogicalKeyboardKey.arrowRight);
    final before = shown();
    var homes = 0, heroes = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is HomePage) homes++;
      if (element.widget is DesktopHero) heroes++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    debugOnRebuildDirtyWidget = null;
    expect(shown(), isNot(before));
    expect(heroes, greaterThan(0));
    expect(homes, 0);
  });

  testWidgets('a list waits while a video plays over Home', (tester) async {
    var requests = 0;
    final auth = AuthService(
      storage: MemoryTokens(),
      client: MockClient((request) async {
        if (request.body.contains('MediaListCollection')) requests++;
        return json({
          'data': {
            'MediaListCollection': {'lists': <Object>[]},
          },
        });
      }),
    );
    auth.accounts['AniList'] = account('AniList');
    final services = await launchHome(
      tester,
      catalog: HomeCatalog(),
      auth: auth,
    );
    expect(requests, 1);
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    unawaited(
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
    );
    await tester.pumpAndSettle();
    // What a player does every minute.
    for (var minute = 1; minute <= 3; minute++) {
      await services.tracking.pushResume(
        fixture.anime,
        SyncedResume(4, minute * 60),
      );
      await tester.pumpAndSettle();
    }
    expect(requests, 1);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(requests, 2);
  });

  testWidgets('discovery failure says so and supports Retry', (tester) async {
    final catalog = HomeCatalog()
      ..error = const CatalogFailure('Catalog unavailable');
    await launchHome(tester, catalog: catalog);
    expect(find.text('Catalog unavailable'), findsOneWidget);
    catalog.error = null;
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(catalog.calls, 2);
    expect(find.text('Catalog unavailable'), findsNothing);
    expect(find.byKey(const Key('discovery-featured')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty discovery says where to look', (tester) async {
    await launchHome(tester, catalog: HomeCatalog()..data = const HomeData());
    expect(
      find.text(
        'No featured anime right now. Search for a title to start watching.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('discovery-featured')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home keeps 18+ titles off even when allowed and watched', (
    tester,
  ) async {
    final auth = AuthService(
      storage: MemoryTokens(),
      client: MockClient((request) async {
        if (!request.body.contains('MediaListCollection')) {
          return json({'data': <String, dynamic>{}});
        }
        return json({
          'data': {
            'MediaListCollection': {
              'lists': [
                {
                  'entries': [
                    for (final a in [fixture.anime, restricted])
                      {'status': 'CURRENT', 'progress': 2, 'media': a.toJson()},
                  ],
                },
              ],
            },
          },
        });
      }),
    );
    auth.accounts['AniList'] = Account(
      service: 'AniList',
      token: 'token',
      expires: DateTime.now().add(const Duration(days: 30)),
      username: 'viewer',
      userId: 7,
      displayAdultContent: true,
    );
    final catalog = HomeCatalog();
    final services = await launchHome(tester, catalog: catalog, auth: auth);
    await services.store.progress(restricted, 3, 600, 1440);
    await tester.pumpAndSettle();
    expect(services.store.adultAllowed, isTrue);
    expect(services.store.continuing.map((h) => h.anime.id), [99]);
    expect(find.text(fixture.anime.title), findsWidgets);
    expect(find.text('Restricted story'), findsNothing);
    expect(catalog.adultFlags.every((adult) => !adult), isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final service in ['AniList', 'MAL']) {
    testWidgets('$service refreshes on Home return and keeps the picked list', (
      tester,
    ) async {
      var requests = 0;
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((request) async {
          final list = service == 'AniList'
              ? request.body.contains('MediaListCollection')
              : request.url.path.endsWith('/animelist');
          if (!list) return json({'data': <String, dynamic>{}});
          requests++;
          return service == 'AniList'
              ? json({
                  'data': {
                    'MediaListCollection': {
                      'lists': [
                        {
                          'entries': [
                            {
                              'status': 'CURRENT',
                              'progress': 3,
                              'media': fixture.anime.toJson(),
                            },
                            {
                              'status': 'PLANNING',
                              'progress': 0,
                              'media': seasonal.toJson(),
                            },
                            {
                              'status': 'COMPLETED',
                              'progress': 12,
                              'media': finished.toJson(),
                            },
                          ],
                        },
                      ],
                    },
                  },
                })
              : json({
                  'data': [
                    {
                      'node': {
                        'id': fixture.anime.malId,
                        'title': fixture.anime.title,
                        'num_episodes': 28,
                      },
                      'list_status': {
                        'status': 'watching',
                        'num_episodes_watched': 3,
                      },
                    },
                    {
                      'node': {
                        'id': 2,
                        'title': seasonal.title,
                        'num_episodes': 12,
                      },
                      'list_status': {
                        'status': 'plan_to_watch',
                        'num_episodes_watched': 0,
                      },
                    },
                    {
                      'node': {
                        'id': 3,
                        'title': finished.title,
                        'num_episodes': 12,
                      },
                      'list_status': {
                        'status': 'completed',
                        'num_episodes_watched': 12,
                      },
                    },
                  ],
                });
        }),
      );
      auth.accounts[service] = account(service);
      final catalog = HomeCatalog();
      final services = await launchHome(
        tester,
        tv: true,
        catalog: catalog,
        auth: auth,
      );
      // Only the banner's trending picks, never 18+; no discovery rows.
      expect(catalog.calls, 1);
      expect(catalog.adultFlags, [false]);
      expect(find.byKey(const Key('discovery-featured')), findsNothing);
      expect(requests, 1);
      expect(find.byKey(const Key('home-refresh')), findsNothing);
      expect(find.byTooltip('Refresh lists'), findsNothing);
      navigation(tester, 'Search').requestFocus();
      await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(requests, 1, reason: 'nothing had time to change');
      navigation(tester, 'Search').requestFocus();
      await tester.pumpAndSettle();
      later(const Duration(minutes: 3));
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(requests, 2);
      expect(navigation(tester, 'Home').hasPrimaryFocus, isTrue);
      for (var i = 0; i < 6 && !focusedWithin(spine('Planning')); i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(focusedWithin(spine('Planning')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      expect(requests, 2);
      expect(focusedWithin(spine('Completed')), isTrue);
      final chosen = service == 'MAL' ? 'completed' : 'COMPLETED';
      expect(services.store.text('ListCategory.$service'), chosen);
      final poster = find.byKey(
        ValueKey('$service-COMPLETED-${service == 'MAL' ? 'mal:3' : 'al:3'}'),
      );
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedWithin(poster), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      expect(find.byType(ShowPage), findsOneWidget);
      later(const Duration(minutes: 6));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(requests, 3);
      expect(focusedWithin(poster), isTrue);
      expect(services.store.text('ListCategory.$service'), chosen);
      expect(tester.takeException(), isNull);
    });
  }
}
