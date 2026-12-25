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
import 'package:otakase/data/movies.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/player.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/movies_pages.dart';
import 'package:otakase/ui/show_page.dart';
import 'package:otakase/ui/story_page.dart';
import 'package:otakase/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'site_fixture.dart' show art, images, setUpView;

const severance = MediaTitle(
  kind: 'show',
  trakt: 7,
  title: 'Severance',
  overview: 'Mark leads a team whose memories are divided.',
  fanart: 'https://fixture.invalid/b.jpg',
);

/// Someone who left a show of 12 episodes after [seen] of them, [days] ago.
Future<AppServices> comingBack({
  int seen = 8,
  int days = 36,
  int resumeAt = 0,
  Anime? show,
  Json Function(int season, int episode)? words,
}) async {
  final then = DateTime.now()
      .subtract(Duration(days: days))
      .millisecondsSinceEpoch;
  final film = MovieEntry(
    title: severance,
    season: 2,
    episode: 2,
    watched: {for (var e = 1; e <= 5; e++) 'S1E$e', 'S2E1', 'S2E2'},
    updated: then,
  );
  SharedPreferences.setMockInitialValues({
    'movies.v1': jsonEncode({
      'entries': [film.toJson()],
    }),
  });
  final store = AppStore(await SharedPreferences.getInstance());
  final anime = show ?? frieren();
  await store.applyResume([
    WatchEntry(
      anime: anime,
      episode: resumeAt > 0 ? seen + 1 : seen,
      position: resumeAt,
      duration: resumeAt > 0 ? 1440 : 0,
      watched: [for (var ep = 1; ep <= seen; ep++) ep],
      updated: then,
    ),
  ]);
  return AppServices(
    catalog: _Catalog(anime),
    store: store,
    core: CoreClient(),
    auth: AuthService(storage: MemoryTokens()),
  );
}

Json summary(int season, int ep) => {
  'title': 'Episode $ep',
  'overview': 'Season $season has the hero find clue number $ep in a tower.',
};

Anime frieren({int episodes = 12, bool stills = true}) => Anime(
  id: 154587,
  title: 'Frieren',
  status: 'FINISHED',
  episodes: episodes,
  duration: 24,
  episodeArt: [
    for (var ep = 1; ep <= episodes; ep++)
      {
        'episode': ep,
        'title': 'Name $ep',
        if (stills) 'thumbnail': 'https://fixture.invalid/$ep.jpg',
        'description': 'The hero finds clue number $ep in an old tower.',
      },
  ],
);

class _Catalog extends Catalog {
  _Catalog(this.anime) : super(client: MockClient(_trakt));
  final Anime anime;
  @override
  Future<Anime> detail(Anime anime, {required bool adult}) async => this.anime;

  static Future<http.Response> _trakt(http.Request request) async =>
      http.Response(
        request.url.path.endsWith('/seasons')
            ? jsonEncode([
                for (final season in [1, 2])
                  {
                    'number': season,
                    'episodes': [
                      for (var ep = 1; ep <= 5; ep++)
                        {
                          'number': ep,
                          ...summary(season, ep),
                          'first_aired': '2022-02-18T00:00:00Z',
                          'images': {
                            'screenshot': ['fixture.invalid/s$season-$ep.jpg'],
                          },
                        },
                    ],
                  },
              ])
            : '[]',
        200,
      );
}

const strip = Key('story-so-far');
final pushes = _Pushes();

Future<AppServices> open(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  bool desktop = false,
  bool series = false,
  int seen = 8,
  int days = 36,
  int resumeAt = 0,
  Anime? show,
}) async {
  setUpView(tester, size, desktop: desktop);
  final isTV = !desktop && size.width > 900;
  final services = (await tester.runAsync(
    () => comingBack(seen: seen, days: days, resumeAt: resumeAt, show: show),
  ))!;
  await tester.pumpWidget(
    art(
      AppLayout(
        isTV: isTV,
        child: MaterialApp(
          theme: buildOtakaseTheme(isTV: isTV),
          navigatorObservers: [pushes],
          home: series
              ? TitlePage(services: services, title: severance, isTV: isTV)
              : ShowPage(
                  services: services,
                  anime: show ?? frieren(),
                  isTV: isTV,
                ),
        ),
      ),
    ),
  );
  await settle(tester);
  return services;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> toStory(WidgetTester tester) async {
  tester.widget<FocusBox>(find.byKey(strip)).onPressed!();
  await settle(tester);
}

/// What a screen reader says for each panel, in order.
List<String> told(WidgetTester tester) => [
  for (var i = 0; find.byKey(ValueKey('scene-$i')).evaluate().isNotEmpty; i++)
    tester
        .widget<FocusBox>(
          find.descendant(
            of: find.byKey(ValueKey('scene-$i')),
            matching: find.byType(FocusBox),
          ),
        )
        .semanticLabel!,
];

/// The player a button opens. It is not built: that takes a real one.
class _Pushes extends NavigatorObserver {
  Route<dynamic>? last;
  @override
  void didPush(Route route, Route? previousRoute) => last = route;
}

void main() {
  setUpAll(() async {
    final still = await createTestImage(width: 16, height: 9);
    for (final name in [
      'b',
      for (var ep = 1; ep <= 12; ep++) '$ep',
      for (var ep = 1; ep <= 5; ep++) ...['s1-$ep', 's2-$ep'],
    ]) {
      images['/$name.jpg'] = still;
    }
  });

  /// Presses [button] and says what would play from where.
  Future<(int, String, int)> plays(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    final context = tester.element(find.byType(StoryPage));
    expect(ModalRoute.of(context)!.isActive, isFalse);
    const still = AlwaysStoppedAnimation<double>(1);
    final player = (pushes.last! as OtakaseRoute).pageBuilder(
      context,
      still,
      still,
    ) as PlayerPage;
    await tester.pumpWidget(const SizedBox());
    return (player.episode, player.request?.subtitle ?? '', player.startAt);
  }

  testWidgets('a show left for weeks tells what was seen, nothing later', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('5 weeks since episode 8'), findsOneWidget);
    await toStory(tester);
    expect(told(tester), [
      for (final ep in [1, 4, 7, 8])
        'Episode $ep. The hero finds clue number $ep in an old tower.',
    ]);
    expect(
      find.text(
        'You stopped 5 weeks ago, after episode 8. Only what you have seen '
        'is on this page.',
      ),
      findsOneWidget,
    );
    expect(await plays(tester, find.text('Play episode 9')), (9, '', 0));
  });

  testWidgets('it can start over', (tester) async {
    await open(tester);
    await toStory(tester);
    expect(await plays(tester, find.text('From episode 1')), (1, '', 1));
  });

  testWidgets('an episode left in the middle goes on or starts again', (
    tester,
  ) async {
    await open(tester, resumeAt: 600);
    await toStory(tester);
    expect(find.textContaining('in the middle of episode 9'), findsOneWidget);
    expect(find.text('Resume episode 9'), findsOneWidget);
    expect(await plays(tester, find.text('Episode 9 from its start')), (
      9,
      '',
      1,
    ));
  });

  for (final (name, seen, days, show) in [
    ('seen lately', 8, 20, null),
    ('hardly begun', 2, 90, null),
    ('seen to its end', 12, 90, null),
    ('without pictures', 8, 90, frieren(stills: false)),
  ]) {
    testWidgets('a show $name has no story', (tester) async {
      await open(tester, seen: seen, days: days, show: show);
      expect(find.byType(ShowPage), findsOneWidget);
      expect(find.byKey(strip), findsNothing);
    });
  }

  testWidgets('a panel opens its episode, and playing it leaves the page', (
    tester,
  ) async {
    await open(tester);
    await toStory(tester);
    await tester.tap(find.byKey(const ValueKey('scene-1')));
    await settle(tester);
    expect(find.text('4. Name 4'), findsOneWidget);
    final story = ModalRoute.of(
      tester.element(find.byType(StoryPage, skipOffstage: false)),
    )!;
    await tester.tap(find.text('Play episode 4'));
    expect(story.isActive, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a series tells it across its seasons', (tester) async {
    await open(tester, series: true);
    expect(find.text('5 weeks since S2E2'), findsOneWidget);
    await toStory(tester);
    expect(told(tester), [
      'S1E1. Season 1 has the hero find clue number 1 in a tower.',
      'S1E4. Season 1 has the hero find clue number 4 in a tower.',
      'S2E1. Season 2 has the hero find clue number 1 in a tower.',
      'S2E2. Season 2 has the hero find clue number 2 in a tower.',
    ]);
    expect(find.text('From S1E1'), findsOneWidget);
    expect(await plays(tester, find.text('Play S2E3')), (
      0,
      'S2E3 · Episode 3',
      0,
    ));
  });

  testWidgets('a remote reaches the strip and every panel', (tester) async {
    await open(tester, size: const Size(1280, 720));
    FocusNode focus() => FocusManager.instance.primaryFocus!;
    bool on(Key key) =>
        find
            .descendant(
              of: find.byKey(key),
              matching: find.byElementPredicate((e) => e == focus().context),
            )
            .evaluate()
            .isNotEmpty ||
        find
            .ancestor(
              of: find.byElementPredicate((e) => e == focus().context),
              matching: find.byKey(key),
            )
            .evaluate()
            .isNotEmpty;
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }

    await press(LogicalKeyboardKey.arrowUp);
    expect(on(strip), isTrue);
    await press(LogicalKeyboardKey.select);
    expect(on(const Key('story-play')), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    expect(on(const Key('story-again')), isTrue);
    await press(LogicalKeyboardKey.arrowRight);
    final reached = <int>{};
    for (final move in [
      null,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowLeft,
    ]) {
      if (move != null) await press(move);
      for (var i = 0; i < 5; i++) {
        if (on(ValueKey('scene-$i'))) reached.add(i);
      }
    }
    expect(reached, {0, 1, 2, 3, 4});
    await tester.pumpWidget(const SizedBox());
  });

  for (final (size, desktop, text) in [
    (const Size(360, 640), false, 1.0),
    (const Size(360, 640), false, 2.0),
    (const Size(412, 915), false, 1.3),
    (const Size(915, 412), false, 1.0),
    (const Size(960, 600), true, 1.0),
    (const Size(960, 600), true, 1.5),
    (const Size(1920, 1080), true, 1.0),
    (const Size(1280, 720), false, 1.3),
  ]) {
    testWidgets('it fits ${size.width}x${size.height} at text size $text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, size: size, desktop: desktop);
      expect(tester.takeException(), isNull);
      await toStory(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('scene-3')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
