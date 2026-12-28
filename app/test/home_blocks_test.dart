import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/blocks.dart';
import 'package:otakase/data/house.dart';
import 'package:otakase/data/watch_stats.dart';
import 'package:otakase/services.dart';
import 'package:otakase/main.dart';
import 'package:otakase/ui/block_cards.dart';
import 'package:otakase/ui/home_blocks.dart';
import 'package:otakase/ui/more_page.dart';

import 'site_fixture.dart';
import 'world_test.dart' show nowhere, shut;

import 'package:otakase/data/world.dart';

void main() {
  readShows();
  setUpAll(loadArt);

  late AppServices app;
  Future<void> home(
    WidgetTester tester,
    House house, {
    bool tv = false,
    Size? size,
    bool desktop = false,
    double scale = 1,
  }) async {
    setUpView(
      tester,
      size ?? (tv ? const Size(960, 2400) : const Size(412, 2600)),
      desktop: desktop,
    );
    app = await services(shows.first);
    app.world = World(app.store.preferences, connect: nowhere)..draft = house;
    app.discord.initialized = true;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(art(OtakaseApp(services: app, isTV: tv)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  List<Block> only(List<Block> blocks) => [
    for (final kind in homeParts)
      if (!blocks.any((block) => block.id == kind)) Block(kind, off: true),
    ...blocks,
  ];

  final titles = {
    'shows': [
      for (final show in shows.take(8)) {'anime': show.toJson()},
    ],
  };

  /// Something to show in each kind that has nothing by itself.
  Map<String, Object?> filled(String kind) => switch (kind) {
    'shelf' || 'picture' => titles,
    'countdown' => {
      'to': DateTime.now().add(const Duration(days: 2)).millisecondsSinceEpoch,
      'title': 'New Year',
    },
    'note' ||
    'ticker' ||
    'words' => {'say': 'Servers get new shoes tonight, all of them at once.'},
    'hello' => {'say': 'Hello {name}', 'more': 'What now?'},
    'button' => {'say': 'Surprise me'},
    _ => const {},
  };

  final screens = {
    'phone': (const Size(412, 9000), false, false, 1.0),
    'small phone with big text': (const Size(320, 14000), false, false, 1.6),
    'TV': (const Size(960, 9000), true, false, 1.0),
    'computer': (const Size(1440, 16000), false, true, 1.0),
  };
  testWidgets('a second row of a kind Home has by itself is drawn too', (
    tester,
  ) async {
    await home(
      tester,
      House(
        home: only([
          Block('trending'),
          Block('trending', id: 'own-trending'),
          Block('lists', id: 'own-lists', options: const {'look': 'tabs'}),
        ]),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Trending'), findsNWidgets(2));
    expect(find.text('Your list'), findsOneWidget);
    await shut(tester, app);
  });

  for (final MapEntry(:key, value: (size, tv, desktop, scale))
      in screens.entries) {
    testWidgets('every kind fits on a $key', (tester) async {
      await home(
        tester,
        House(
          home: only([
            for (final MapEntry(:key, value: kind) in blockKinds.entries) ...[
              Block(
                key,
                id: homeParts.contains(key) ? key : 'own-$key',
                options: filled(key),
              ),
              if (kind.setting('look') case ChoiceSetting(:final choices))
                if (!homeParts.contains(key))
                  for (final look in choices.keys.skip(1))
                    Block(
                      key,
                      id: 'own-$key-$look',
                      options: {...filled(key), 'look': look, 'back': 'card'},
                    ),
            ],
          ]),
        ),
        tv: tv,
        size: size,
        desktop: desktop,
        scale: scale,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(HomeBlock), findsAtLeastNWidgets(20));
      await shut(tester, app);
    });
  }

  for (final tv in [false, true]) {
    testWidgets('every card in every layout fits on a ${tv ? 'TV' : 'phone'}', (
      tester,
    ) async {
      await home(
        tester,
        House(
          home: only([
            for (final card in const [
              'cover',
              'wide',
              'spine',
              'round',
              'name',
            ])
              for (final flow in const ['row', 'two', 'grid'])
                Block(
                  'shelf',
                  id: '$card-$flow',
                  options: {
                    ...titles,
                    'card': card,
                    'flow': flow,
                    'size': .7,
                    'score': true,
                    'ranked': true,
                  },
                ),
          ]),
        ),
        tv: tv,
        size: tv ? const Size(960, 7000) : const Size(412, 9000),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(BlockCards), findsNWidgets(15));
      await shut(tester, app);
    });
  }

  testWidgets('Home follows the ruler’s order and leaves out what is hidden', (
    tester,
  ) async {
    await home(
      tester,
      House(
        home: [
          Block('trending'),
          Block('note', id: 'n', options: const {'say': 'Look here'}),
          Block('continue', options: const {'title': 'Go on'}),
          Block('picked', off: true),
        ],
      ),
    );
    double top(Finder what) => tester.getTopLeft(what).dy;
    expect(find.text('Picked for you'), findsNothing);
    expect(top(find.text('Trending')), lessThan(top(find.text('Look here'))));
    // The app's own names stay, or they could not be translated.
    expect(find.text('Go on'), findsNothing);
    expect(
      top(find.text('Look here')),
      lessThan(top(find.text('Continue watching'))),
    );
    await shut(tester, app);
  });

  testWidgets('a remote reaches the ruler’s shelf and button', (tester) async {
    await home(
      tester,
      House(
        home: only([
          Block('shelf', id: 's', options: titles),
          Block('button', id: 'b', options: const {'say': 'Press me'}),
        ]),
      ),
      tv: true,
      size: const Size(960, 540),
    );
    bool within(Finder what) {
      final at = FocusManager.instance.primaryFocus?.context;
      return at != null &&
          find
              .descendant(of: what, matching: find.byWidget(at.widget))
              .evaluate()
              .isNotEmpty;
    }

    final visited = <String>{};
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 400));
      for (final id in ['s', 'b']) {
        if (within(find.byKey(ValueKey('block-$id')))) visited.add(id);
      }
    }
    expect(visited, {'s', 'b'});
    await shut(tester, app);
  });

  testWidgets('the ruler cannot hide the way out on More', (tester) async {
    await home(tester, House(hidden: {'Downloads', ...fixedDestinations}));
    await tester.tap(find.text('MORE').last);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(MorePage), findsOneWidget);
    expect(find.text('Playback'), findsOneWidget);
    expect(find.text('Report a problem'), findsOneWidget);
    expect(find.text('Downloads'), findsNothing);
    await shut(tester, app);
  });

  testWidgets('their numbers count what was finished', (tester) async {
    setUpView(tester, const Size(412, 915));
    final app = await services(shows.first);
    final stats = WatchStats.of(app.store);
    final now = DateTime(2026, 12, 20, 21);
    for (final (key, ago) in [('a', 0), ('a', 1), ('b', 2), ('b', 9)]) {
      await stats.finished(
        key,
        seconds: 1800,
        screen: 'phone',
        at: now.subtract(Duration(days: ago)),
      );
    }
    expect(stats.totals(now: now), (
      episodes: 4,
      hours: 2,
      titles: 2,
      nights: 4,
      streak: 3,
    ));
    expect(stats.totals(days: 7, now: now).episodes, 3);
    expect(stats.lit(4, now: now), [false, true, true, true]);
  });
}
