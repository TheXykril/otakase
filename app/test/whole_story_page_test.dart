import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/player.dart';
import 'package:otakase/player/ending.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/end_screen.dart';
import 'package:otakase/ui/show_page.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/whole_story_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'site_fixture.dart' show art, fonts, setUpView;
import 'whole_story_test.dart' show media, walk;

/// AniList with the made-up series, or none at all.
class _Catalog extends Catalog {
  factory _Catalog({bool down = false}) {
    final asked = <List<int>>[];
    return _Catalog._(
      asked,
      MockClient((request) async {
        final ids =
            ((jsonDecode(request.body) as Map)['variables'] as Map)['ids'];
        asked.add((ids as List).cast<int>());
        if (down) return http.Response('', 500);
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'data': {
                'Page': {
                  'media': [for (final id in asked.last) media(id)],
                },
              },
            }),
          ),
          200,
        );
      }),
    );
  }
  _Catalog._(this.asked, MockClient client) : super(client: client);
  final List<List<int>> asked;

  @override
  Future<Anime> detail(Anime anime, {required bool adult}) async =>
      Anime.fromJson(media(anime.id, 1));
}

/// Someone who has seen so many episodes of each part.
Future<AppServices> someone(Map<int, int> seen, {Catalog? catalog}) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore(await SharedPreferences.getInstance());
  await store.applyResume([
    for (final MapEntry(key: id, value: count) in seen.entries)
      WatchEntry(
        anime: Anime.fromJson(media(id, 0)),
        episode: count,
        watched: [for (var ep = 1; ep <= count; ep++) ep],
        updated: DateTime.now().millisecondsSinceEpoch,
      ),
  ]);
  return AppServices(
    catalog: catalog ?? _Catalog(),
    store: store,
    core: CoreClient(),
    auth: AuthService(storage: MemoryTokens()),
  );
}

class _Pushes extends NavigatorObserver {
  Route<dynamic>? last;
  @override
  void didPush(Route route, Route? previousRoute) => last = route;
}

final pushes = _Pushes();
final opened = <int>[];

/// The page itself, or the page of [show] that leads to it.
Future<void> open(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  bool desktop = false,
  double text = 1,
  Map<int, int> seen = const {1: 26, 2: 1},
  int? show,
}) async {
  setUpView(tester, size, desktop: desktop);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  opened.clear();
  final isTV = size.width > 900;
  final services = (await tester.runAsync(() => someone(seen)))!;
  await tester.pumpWidget(
    art(
      AppLayout(
        isTV: isTV,
        child: MaterialApp(
          theme: buildOtakaseTheme(isTV: isTV),
          navigatorObservers: [pushes],
          home: show != null
              ? ShowPage(
                  services: services,
                  anime: Anime.fromJson(media(show, 1)),
                  isTV: isTV,
                )
              : WholeStoryPage(
                  services: services,
                  story: walk(1).$1!,
                  from: Anime.fromJson(media(1, 0)),
                  isTV: isTV && !desktop,
                  onOpen: (a) => opened.add(a.id),
                ),
        ),
      ),
    ),
  );
  await settle(tester);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }
}

FocusBox part(WidgetTester tester, int id) =>
    tester.widget<FocusBox>(find.byKey(Key('part-$id')));

void main() {
  setUpAll(fonts);

  testWidgets('the page of a part leads to the whole story and back', (
    tester,
  ) async {
    await open(tester, show: 2);
    final strip = find.byKey(const Key('whole-story'));
    expect(
      find.descendant(of: strip, matching: find.text('Part 2 of 6')),
      findsOneWidget,
    );
    // The parts are not listed a second time.
    expect(
      tester
          .widgetList<PosterCard>(find.byType(PosterCard))
          .map((c) => c.anime.id),
      isNot(anyOf(contains(1), contains(3), contains(4))),
    );
    tester.widget<FocusBox>(strip).onPressed!();
    await settle(tester);
    expect(find.textContaining('part 4 of 6'), findsOneWidget);
    part(tester, 2).onPressed!();
    await settle(tester);
    expect(find.byType(WholeStoryPage), findsNothing);
    expect(find.byType(ShowPage), findsOneWidget);
  });

  testWidgets('it says what was seen, what to skip and what is to come', (
    tester,
  ) async {
    await open(tester);
    expect(
      [
        for (final id in [1, 10, 2, 3, 4, 6, 5]) part(tester, id).semanticLabel,
      ],
      [
        'Part 1. Demon Hunter: Yaiba. TV, 26 episodes, 2019. Watched',
        'Side story. Hot Springs. OVA, 25 min, 2020',
        'Part 2. Night Train. Film, 1 h 57 min, 2020. Watched',
        'Part 3. Night Train Arc. Same story, you saw the film',
        'Part 4. Lantern Arc. TV, 11 episodes, 2021',
        'Part 5. Saigo. Comes in 2027',
        'Part 6. Castle. No date yet',
      ],
    );
    expect(find.text('4 h 24 min to the end of what is out'), findsOneWidget);
    expect(find.text('11 episodes'), findsOneWidget);
    part(tester, 4).onPressed!();
    expect(opened, [4]);
  });

  testWidgets('it plays the next part where that one was left', (tester) async {
    await open(tester, seen: {1: 26, 2: 1, 4: 3});
    await tester.tap(find.text('Play part 4, episode 4'));
    final context = tester.element(find.byType(WholeStoryPage));
    const still = AlwaysStoppedAnimation<double>(1);
    final player = (pushes.last! as OtakaseRoute).pageBuilder(
      context,
      still,
      still,
    ) as PlayerPage;
    await tester.pumpWidget(const SizedBox());
    expect((player.anime!.id, player.episode), (4, 4));
  });

  testWidgets('side stories can be put away', (tester) async {
    await open(tester);
    await tester.ensureVisible(find.byKey(const Key('whole-story-sides')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('whole-story-sides')));
    await tester.pump();
    expect(find.byKey(const Key('part-10')), findsNothing);
    expect(find.byKey(const Key('part-3')), findsOneWidget);
  });

  testWidgets('with everything seen there is nothing left to play', (
    tester,
  ) async {
    await open(tester, seen: {1: 26, 2: 1, 4: 11});
    expect(find.text('You have seen all of it that is out'), findsOneWidget);
    expect(find.byKey(const Key('whole-story-play')), findsNothing);
  });

  testWidgets('a remote reaches every book and button', (tester) async {
    await open(tester, size: const Size(1280, 720));
    bool on(Key key) => find
        .ancestor(
          of: find.byElementPredicate(
            (e) => e == FocusManager.instance.primaryFocus!.context,
          ),
          matching: find.byKey(key),
        )
        .evaluate()
        .isNotEmpty;
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }

    expect(on(const Key('whole-story-play')), isTrue);
    await press(LogicalKeyboardKey.arrowRight);
    expect(on(const Key('whole-story-sides')), isTrue);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowUp);
    while (!on(const Key('part-1'))) {
      await press(LogicalKeyboardKey.arrowLeft);
    }
    for (final id in [10, 2, 3, 4, 6, 5]) {
      await press(LogicalKeyboardKey.arrowRight);
      expect(on(Key('part-$id')), isTrue, reason: 'part $id');
    }
    await press(LogicalKeyboardKey.select);
    expect(opened, [5]);
    await press(LogicalKeyboardKey.arrowDown);
    expect(
      on(const Key('whole-story-sides')) || on(const Key('whole-story-play')),
      isTrue,
    );
  });

  for (final (name, size, desktop, text) in [
    ('a phone', const Size(412, 915), false, 1.0),
    ('a small phone with large text', const Size(360, 640), false, 1.6),
    ('a TV', const Size(1280, 720), false, 1.0),
    ('a TV with large text', const Size(1280, 720), false, 1.5),
    ('a small window', const Size(960, 600), true, 1.0),
    ('a big window', const Size(1920, 1080), true, 1.0),
    ('a window with large text', const Size(1280, 800), true, 1.6),
  ]) {
    testWidgets('it fits $name', (tester) async {
      await open(tester, size: size, desktop: desktop, text: text);
      expect(tester.takeException(), isNull);
      await open(tester, size: size, desktop: desktop, text: text, show: 1);
      expect(tester.takeException(), isNull);
      // Nothing of a book's words reaches under the button.
      if (size.width < 900) return;
      await open(tester, size: size, desktop: desktop, text: text);
      final button = tester.getRect(find.byKey(const Key('whole-story-play')));
      for (final words in ['11 episodes', 'Same story, you saw the film']) {
        final text = tester.getRect(find.textContaining(words).first);
        expect(text.bottom, lessThanOrEqualTo(button.top), reason: words);
      }
    });
  }

  test('one story is asked for once, whichever part asks', () async {
    final catalog = _Catalog();
    Future<List<int>> parts(int id) async => [
      for (final p in (await catalog.wholeStory(
        Anime.fromJson(media(id, 0)),
        adult: false,
      ))!.parts)
        p.anime.id,
    ];
    final first = await parts(1);
    final requests = catalog.asked.length;
    expect(await parts(4), first);
    expect(await parts(10), first);
    expect(catalog.asked, hasLength(requests));
  });

  group('at the end of a part', () {
    Future<(EndingInfo, List<(int, int)>)> after(
      int id,
      Map<int, int> seen, {
      bool down = false,
    }) async {
      final services = await someone(seen, catalog: _Catalog(down: down));
      final played = <(int, int)>[];
      final anime = Anime.fromJson(media(id, 1));
      final info = await animeEnding(
        services,
        anime,
        anime.episodes,
        open: (_) {},
        play: (a, episode) => played.add((a.id, episode)),
        whole: (_) {},
      );
      return (info, played);
    }

    test('the arc that repeats the film is passed over, and why', () async {
      final (info, played) = await after(2, {1: 26, 2: 1});
      expect(
        (
          info.picks.first.card.id,
          info.picks.first.note,
          info.picks.first.name,
        ),
        (4, 'Part 4', 'Lantern Arc'),
      );
      expect(
        info.why,
        'Night Train Arc tells the same story again, so part 4 is next.',
      );
      expect(info.play!.$1, 'Play part 4');
      info.play!.$2();
      expect(played, [(4, 1)]);
      expect(info.whole, isNotNull);
    });

    testWidgets('OK on a remote plays it, the story is beside it', (
      tester,
    ) async {
      setUpView(tester, const Size(1280, 720));
      final done = <String>[];
      final info = EndingInfo(
        title: 'Night Train',
        why: 'Night Train Arc tells the same story again, so part 4 is next.',
        play: ('Play part 4', () => done.add('play')),
        whole: () => done.add('whole'),
        picks: [
          EndPick(
            card: Anime.fromJson(media(4, 0)),
            name: 'Lantern Arc',
            note: 'Part 4',
            follows: true,
            open: () => done.add('open'),
          ),
        ],
      );
      await tester.pumpWidget(
        AppLayout(
          isTV: true,
          child: MaterialApp(
            home: Scaffold(
              body: EndPicksView(
                info: info,
                isTV: true,
                heading: 'Where to next?',
                onAgain: () {},
                onBack: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(info.why), findsOneWidget);
      expect(find.text('Lantern Arc'), findsOneWidget);
      for (final key in [
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.enter,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(done, ['play', 'whole', 'open']);
    });

    test('a plain next part needs no reason', () async {
      final (info, _) = await after(1, {1: 26});
      expect((info.picks.first.note, info.why), ('Part 2', ''));
    });

    test('nothing after it is out, so nothing plays', () async {
      final (info, _) = await after(4, {1: 26, 2: 1, 4: 11});
      expect(info.play, isNull);
      expect(info.picks, isEmpty);
      expect(info.whole, isNotNull);
    });

    test('without the story it is the sequel, as before', () async {
      final (info, _) = await after(3, {3: 7}, down: true);
      expect((info.picks.first.card.id, info.picks.first.note), (4, 'Sequel'));
      expect((info.play, info.whole), (null, null));
    });
  });
}
