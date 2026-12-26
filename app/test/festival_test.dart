import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/festival.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/notices.dart';
import 'package:otakase/data/profiles.dart';
import 'package:otakase/data/search.dart';
import 'package:otakase/data/trakt.dart' show MediaTitle;
import 'package:otakase/data/world.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/fireworks.dart';
import 'package:otakase/ui/fireworks_side.dart';
import 'package:otakase/ui/look_arrival.dart';
import 'package:otakase/ui/market.dart';
import 'package:otakase/ui/market_side.dart';
import 'package:otakase/ui/ruler_parts.dart';
import 'package:otakase/ui/stalls.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/throne_room.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'profiles_test.dart' show manager;
import 'search_test.dart' show codePoints;
import 'site_fixture.dart';
import 'world_test.dart' show FakeSession, hold, nowhere, room, said, shut;

int ahead(Duration time) => DateTime.now().add(time).millisecondsSinceEpoch;

/// A street with these [stalls], as the server sends it, and the fireworks
/// that begin [fireworks] from now.
List<Json> street({
  Iterable<Stall> stalls = Stall.values,
  Duration since = const Duration(hours: 1),
  Duration lasts = const Duration(days: 2),
  Duration? fireworks,
}) => [
  for (final name in [festivalName, for (final stall in stalls) stall.name])
    LookDays(name, from: ahead(-since), until: ahead(lasts)).toJson(),
  if (fireworks != null) lit(fireworks),
];

Json lit(Duration time) => LookDays(
  fireworksName,
  from: ahead(time),
  until: ahead(time + fireworksLast),
).toJson();

Finder keyed(String key) => find.byKey(Key(key));

Future<void> tap(WidgetTester tester, String key) async {
  if (keyed(key).hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(keyed(key));
    await tester.pumpAndSettle();
  }
  await tester.tap(keyed(key));
  await tester.pumpAndSettle();
}

/// Lets [milliseconds] pass where something always moves.
Future<void> pass(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The whole app of somebody whose ruler planned these [looks].
Future<AppServices> open(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  bool wide = false,
  bool desktop = false,
  List<Json>? looks,
  Json? question,
  bool profiles = true,
}) async {
  setUpView(tester, size, desktop: desktop);
  noticesEnabled = true;
  addTearDown(() => noticesEnabled = false);
  final app = (await tester.runAsync(
    () => services(
      shows.first,
      profiles: profiles ? (kept) => manager(preferences: kept) : null,
    ),
  ))!;
  app.world = World(app.store.preferences, connect: nowhere);
  app.discord.initialized = true;
  app.world.hear(said(null, looks: looks ?? street(), question: question));
  await tester.pumpWidget(art(OtakaseApp(services: app, isTV: wide)));
  await tester.pumpAndSettle();
  return app;
}

/// Moves the clock of the fireworks on.
void turnClock(Duration by) {
  FireworkSky.clock = () => DateTime.now().add(by);
  addTearDown(() => FireworkSky.clock = DateTime.now);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);

  group('the nights', () {
    test('last until six in the morning', () {
      expect(nightOf(DateTime(2026, 12, 31, 23)), DateTime(2026, 12, 31));
      expect(nightOf(DateTime(2027, 1, 1, 5, 59)), DateTime(2026, 12, 31));
      expect(nightOf(DateTime(2027, 1, 1, 6)), DateTime(2027));
    });

    test('are counted down, also where the clocks change', () {
      for (final (now, nights) in [
        (DateTime(2026, 12, 31, 20), 1),
        (DateTime(2026, 12, 31, 2), 3),
        // Clocks go forward and back on these nights.
        (DateTime(2027, 3, 27, 20), 3),
        (DateTime(2027, 10, 30, 20), 7),
      ]) {
        final until = afterNights(now, nights);
        expect(until.hour, 6);
        expect(nightsLeft(now, until.millisecondsSinceEpoch), nights);
        expect(
          nightsLeft(
            until.subtract(const Duration(hours: 3)),
            until.millisecondsSinceEpoch,
          ),
          1,
        );
      }
    });

    test('have a fortune for the coming year from December on', () {
      expect(fortuneYear(DateTime(2026, 11, 30)), 2026);
      expect(fortuneYear(DateTime(2026, 12)), 2027);
      expect(fortuneYear(DateTime(2027)), 2027);
    });
  });

  group('the purse', () {
    late AppServices app;
    late DateTime now;
    Purse purse([int street = 1]) =>
        Purse(app.store, street: street, now: () => now);
    setUp(() async {
      app = await services(shows.first);
      now = DateTime(2026, 12, 31, 21);
    });

    test('has new tries every night', () async {
      expect(purse().left(Stall.goldfish), 3);
      expect(purse().left(Stall.shooting), 5);
      await purse().use(Stall.goldfish);
      await purse().use(Stall.goldfish);
      await purse().use(Stall.shooting);
      now = DateTime(2027, 1, 1, 2);
      expect(purse().left(Stall.goldfish), 1);
      expect(purse().left(Stall.shooting), 4);
      now = DateTime(2027, 1, 1, 19);
      expect(purse().left(Stall.goldfish), 3);
    });

    test('keeps the slip until the street is gone', () async {
      final show = SearchHit.anime(shows[1]);
      await purse().keep((luck: Luck.great, show: show));
      await purse().use(Stall.goldfish);
      now = DateTime(2027, 1, 2, 19);
      expect(purse().slip?.luck, Luck.great);
      expect(purse().slip?.show.anime?.key, shows[1].key);
      expect(purse(2).slip, isNull);
      expect(purse(2).left(Stall.goldfish), 3);
    });

    test('keeps a film too', () async {
      final film = MediaTitle.fromJson(const {
        'kind': 'movie',
        'ids': {'trakt': 5, 'slug': 'a-film'},
        'title': 'A film',
        'year': 2020,
      });
      await purse().keep((luck: Luck.small, show: SearchHit.title(film)));
      expect(purse().slip?.show.title?.title, 'A film');
    });

    test('knows who has been on the street tonight', () async {
      expect(purse().seen, isFalse);
      await purse().see();
      expect(purse().seen, isTrue);
      now = DateTime(2027, 1, 1, 21);
      expect(purse().seen, isFalse);
    });
  });

  group('the world', () {
    late SharedPreferences preferences;
    World world() {
      final world = World(preferences, connect: nowhere);
      addTearDown(world.dispose);
      return world;
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
    });

    test('keeps the street apart from the looks of the year', () {
      final app = world()
        ..hear(
          said(
            null,
            looks: [
              ...street(stalls: [Stall.masks, Stall.goldfish]),
              LookDays(
                'winter',
                from: ahead(const Duration(days: -9)),
                until: ahead(const Duration(days: 9)),
              ).toJson(),
            ],
          ),
        );
      expect(app.looks.map((look) => look.name), ['winter']);
      expect(app.stalls, [Stall.goldfish, Stall.masks]);
      expect(app.street, isNotNull);
      // Its lanterns hang over the snow.
      expect(app.look, festivalName);
      // A start without a connection still finds the street.
      expect(world().stalls, [Stall.goldfish, Stall.masks]);

      app.hear(said(null));
      expect(app.street, isNull);
      expect(app.stalls, isEmpty);
      expect(app.look, isNull);
    });

    test('says when the countdown begins', () async {
      final app = world()..start();
      final seen = <bool>[];
      app.hear(
        said(null, looks: [lit(countdown + const Duration(milliseconds: 120))]),
      );
      expect(app.fireworks, isNotNull);
      expect(app.sky, isNull);
      app.addListener(() => seen.add(app.sky != null));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(seen, [true]);
    });

    test(
      'opens the stalls before the street, and closes them after it',
      () async {
        final session = FakeSession(), throne = Throne(session);
        final days = LookDays(festivalName, from: 5, until: 9);
        final opened = await throne.openStreet({Stall.masks}, days);
        expect(session.asked.last.$2, endsWith('/$festivalName'));
        expect(session.asked.last.$3, days.toJson());
        expect(opened.market.map((days) => days.name), ['masks', festivalName]);
        session.asked.clear();
        final closed = await throne.closeStreet();
        expect(session.asked.map((ask) => ask.$2.split('/').last), [
          festivalName,
          'masks',
        ]);
        expect(closed.market, isEmpty);
      },
    );
  });

  test('every kanji of the market is in the font that draws it', () async {
    final covered = codePoints(
      await rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
    );
    for (final kanji in [
      for (final luck in Luck.values) luck.kanji,
      for (final power in Power.values) power.kanji,
      '祭夜市',
    ]) {
      for (final rune in kanji.runes) {
        expect(covered, contains(rune), reason: kanji);
      }
    }
  });

  test('the fireworks of a second are the same in every app', () {
    final one = fireworkShow(42), other = fireworkShow(42);
    expect(one.length, greaterThan(30));
    expect(
      [for (final shell in one) (shell.at, shell.place, shell.seed)],
      [for (final shell in other) (shell.at, shell.place, shell.seed)],
    );
    expect(one.every((it) => it.over <= fireworksLast.inSeconds), isTrue);
  });

  group('Home', () {
    for (final (name, size, wide, desktop) in const [
      ('a phone', Size(412, 915), false, false),
      ('a TV', Size(1280, 720), true, false),
      ('a small window', Size(960, 600), true, true),
    ]) {
      testWidgets('of $name is the street, and its stalls open', (
        tester,
      ) async {
        final app = await open(
          tester,
          size: size,
          wide: wide,
          desktop: desktop,
          looks: street(fireworks: const Duration(hours: 1)),
        );
        expect(keyed('night-market'), findsOneWidget);
        expect(find.text('Night market'), findsOneWidget);
        expect(find.textContaining('then the street is gone'), findsOneWidget);
        expect(find.byType(StallFront), findsNWidgets(4));
        expect(find.byType(FireworksLine), findsOneWidget);
        for (final stall in Stall.values) {
          await tap(tester, 'stall-${stall.name}');
          expect(find.byType(StallPage), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        app.world.hear(said(null));
        await tester.pumpAndSettle();
        expect(keyed('night-market'), findsNothing);
        await shut(tester, app);
      });
    }

    testWidgets('shows only the open stalls, and no masks without a book', (
      tester,
    ) async {
      final app = await open(
        tester,
        looks: street(stalls: [Stall.fortune, Stall.masks]),
        profiles: false,
      );
      expect(find.byType(StallFront), findsOneWidget);
      expect(keyed('stall-fortune'), findsOneWidget);
      app.world.hear(said(null, looks: street(stalls: [Stall.masks])));
      await tester.pumpAndSettle();
      expect(keyed('night-market'), findsNothing);
      await shut(tester, app);
    });

    testWidgets('folds the street, and starts folded later that night', (
      tester,
    ) async {
      final app = await open(tester);
      await tap(tester, 'fold-market');
      expect(find.byType(StallFront), findsNothing);
      expect(find.text('Night market'), findsOneWidget);
      await tap(tester, 'fold-market');
      expect(find.byType(StallFront), findsNWidgets(4));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(art(OtakaseApp(services: app, isTV: false)));
      await tester.pumpAndSettle();
      expect(find.byType(StallFront), findsNothing);
      await tap(tester, 'fold-market');
      expect(find.byType(StallFront), findsNWidgets(4));
      await shut(tester, app);
    });

    testWidgets('leaves a question of the ruler on top', (tester) async {
      final app = await open(
        tester,
        question: {
          'id': 'q1',
          'text': 'What next?',
          'answers': [
            {'kanji': '漫', 'name': 'Manga'},
            {'kanji': '速', 'name': 'Speed'},
          ],
          'votes': [0, 0],
          'until': ahead(const Duration(days: 1)),
        },
      );
      expect(
        tester.getTopLeft(find.text('What next?')).dy,
        lessThan(tester.getTopLeft(keyed('night-market')).dy),
      );
      await shut(tester, app);
    });

    testWidgets('tells of fireworks without a street, but not days before', (
      tester,
    ) async {
      final app = await open(tester, looks: [lit(const Duration(hours: 5))]);
      expect(find.byType(FireworksLine), findsOneWidget);
      expect(keyed('night-market'), findsNothing);
      app.world.hear(said(null, looks: [lit(const Duration(days: 3))]));
      await tester.pumpAndSettle();
      expect(find.byType(FireworksLine), findsNothing);
      await shut(tester, app);
    });

    testWidgets('gets its lanterns with a word that they are there', (
      tester,
    ) async {
      final app = await open(tester, looks: const []);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      app.world.hear(said(null, looks: street()));
      await pass(tester, 2900);
      expect(find.byType(LookArrival), findsOneWidget);
      expect(find.text('The night market is here.'), findsOneWidget);
      await pass(tester, 2400);
      expect(find.byType(LookArrival), findsNothing);
      expect(keyed('night-market'), findsOneWidget);
      await shut(tester, app);
    });

    testWidgets('fits every screen, with large text too', (tester) async {
      for (final (size, scale, wide) in const [
        (Size(320, 568), 1.0, false),
        (Size(360, 640), 2.0, false),
        (Size(740, 360), 1.3, false),
        (Size(960, 540), 1.0, true),
        (Size(1920, 1080), 1.3, true),
      ]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        final app = await open(
          tester,
          size: size,
          wide: wide,
          looks: street(fireworks: const Duration(hours: 1)),
        );
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        for (final stall in Stall.values) {
          final front = tester.getSize(keyed('stall-${stall.name}'));
          expect(front.shortestSide, greaterThan(100), reason: '$size');
        }
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await shut(tester, app);
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  });

  group('a stall', () {
    late Purse purse;
    late List<Anime> watched;
    ProfileManager? profiles;

    Future<void> visit(
      WidgetTester tester,
      Stall stall, {
      Size size = const Size(412, 915),
      double scale = 1,
      int nights = 3,
    }) async {
      final wide = size.width >= 900;
      setUpView(tester, size);
      final app = await services(shows.first);
      profiles = await tester.runAsync(
        () => manager(tv: wide, preferences: app.store.preferences),
      );
      purse = Purse(app.store, street: 1, now: DateTime.now);
      watched = [];
      await tester.pumpWidget(
        art(
          MaterialApp(
            theme: buildOtakaseTheme(isTV: wide),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: AppLayout(isTV: wide, child: child!),
            ),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => openStall(
                  context,
                  stall,
                  Visit(
                    purse: purse,
                    nights: nights,
                    shows: shows.skip(1).take(8).toList(),
                    hitOf: SearchHit.anime,
                    cardOf: (hit) => hit.anime!,
                    watch: watched.add,
                    profiles: profiles,
                  ),
                ),
                child: const Text('In'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('In'));
      await tester.pumpAndSettle();
    }

    /// What a screen reader does with the board.
    Future<void> lucky(WidgetTester tester, String board) async {
      tester.semantics.tap(find.semantics.byLabel(RegExp('^$board')));
      await tester.pumpAndSettle();
    }

    testWidgets('has fish to scoop, watch and put back', (tester) async {
      final handle = tester.ensureSemantics();
      await visit(tester, Stall.goldfish);
      expect(find.text('Scoop a show'), findsOneWidget);
      // Nothing swims under the scoop yet.
      await tester.tapAt(const Offset(206, 390));
      await tester.pumpAndSettle();
      expect(find.text('It slipped away'), findsOneWidget);
      expect(find.text('Two more scoops tonight.'), findsOneWidget);
      expect(purse.left(Stall.goldfish), 2);

      await lucky(tester, 'A pond');
      expect(find.textContaining('You caught '), findsOneWidget);
      await tap(tester, 'stall-watch');
      expect(watched, hasLength(1));
      expect(find.text('You caught ${watched.single.title}'), findsOneWidget);
      await tap(tester, 'stall-back');
      expect(find.text('Scoop a show'), findsOneWidget);

      await lucky(tester, 'A pond');
      await tap(tester, 'stall-back');
      expect(find.text('The paper is gone'), findsOneWidget);
      expect(find.textContaining('Come back tomorrow night.'), findsOneWidget);
      // A touch does nothing without paper.
      await tester.tapAt(const Offset(206, 390));
      await tester.pumpAndSettle();
      expect(purse.left(Stall.goldfish), 0);
      await tap(tester, 'stall-leave');
      expect(find.byType(StallPage), findsNothing);
      handle.dispose();
    });

    testWidgets('has shelves to shoot at, five times a night', (tester) async {
      final handle = tester.ensureSemantics();
      await visit(tester, Stall.shooting, nights: 1);
      expect(find.textContaining('Five corks tonight.'), findsOneWidget);
      await lucky(tester, 'Two shelves');
      expect(find.textContaining('You hit '), findsOneWidget);
      expect(find.text('Four more corks tonight.'), findsOneWidget);
      await tap(tester, 'stall-watch');
      expect(watched, hasLength(1));
      await tap(tester, 'stall-back');
      // Over the upper shelf hangs nothing.
      for (var i = 0; i < 4; i++) {
        await tester.tapAt(const Offset(206, 90));
        await tester.pumpAndSettle();
        expect(find.text('Just missed'), findsOneWidget);
      }
      expect(find.textContaining('the last night'), findsOneWidget);
      expect(keyed('stall-leave'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('is played with the arrows and OK of a remote', (tester) async {
      await visit(tester, Stall.shooting, size: const Size(1280, 720));
      expect(find.textContaining('Aim'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      await pass(tester, 3000);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('Just missed'), findsOneWidget);
      expect(purse.left(Stall.shooting), 4);
      // The board has the remote again.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(purse.left(Stall.shooting), 3);
    });

    testWidgets('gives everybody one slip, which is kept', (tester) async {
      await visit(tester, Stall.fortune);
      for (var i = 0; i < 2; i++) {
        await hold(
          tester,
          keyed('fortune-box'),
          KageMotion.hold + const Duration(milliseconds: 100),
        );
        await tester.pumpAndSettle();
        if (keyed('stall-tie').evaluate().isEmpty) break;
        // Bad luck stays here, and never comes twice.
        expect(find.text(Luck.bad.label), findsOneWidget);
        expect(purse.slip, isNull);
        await tap(tester, 'stall-tie');
        expect(find.text('Draw again'), findsOneWidget);
      }
      final slip = purse.slip!;
      expect(slip.luck, isNot(Luck.bad));
      expect(find.text(slip.luck.label), findsOneWidget);
      await tap(tester, 'stall-watch');
      expect(watched.single.key, slip.show.anime!.key);
      await tap(tester, 'stall-leave');
      await tester.tap(find.text('In'));
      await tester.pumpAndSettle();
      expect(find.text(slip.luck.label), findsOneWidget);
      expect(keyed('fortune-box'), findsNothing);
    });

    testWidgets('has masks that stay on the book', (tester) async {
      await visit(tester, Stall.masks);
      await tap(tester, 'mask-oni');
      expect(find.text('Oni'), findsOneWidget);
      expect(profiles!.active.mask, '');
      await tap(tester, 'stall-wear');
      expect(find.text('You wear the oni'), findsOneWidget);
      expect(profiles!.active.mask, 'oni');
      await tap(tester, 'stall-wear');
      expect(profiles!.active.mask, '');
      expect(keyed('stall-leave'), findsNothing);
    });

    testWidgets('fits every screen, with large text too', (tester) async {
      for (final stall in Stall.values) {
        for (final (size, scale) in const [
          (Size(320, 568), 1.0),
          (Size(360, 640), 2.0),
          (Size(740, 360), 1.0),
          (Size(960, 540), 1.0),
          (Size(1920, 1080), 1.3),
        ]) {
          await visit(tester, stall, size: size, scale: scale);
          expect(
            tester.takeException(),
            isNull,
            reason: '${stall.name} $size x$scale',
          );
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });

  test('a mask is saved with its profile', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final book = await manager(preferences: preferences);
    await book.wear(book.active.id, Mask.fox);
    final again = await manager(preferences: preferences);
    expect(again.active.mask, 'fox');
    await again.wear(again.active.id, null);
    expect(again.active.toJson(), isNot(contains('mask')));
  });

  group('fireworks', () {
    final page = find.byType(FireworksPage);

    testWidgets('are counted down in every app and leave by themselves', (
      tester,
    ) async {
      final app = await open(
        tester,
        looks: [lit(const Duration(milliseconds: 8500))],
      );
      expect(page, findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d$')), findsOneWidget);
      expect(find.text('Lit by the $rulerName'), findsOneWidget);
      turnClock(const Duration(seconds: 10));
      await pass(tester, 300);
      expect(find.byType(FireworkSky), findsOneWidget);
      expect(find.textContaining('right now'), findsOneWidget);
      turnClock(const Duration(seconds: 10) + fireworksLast);
      await pass(tester, 1000);
      expect(page, findsNothing);
      // They don't come twice.
      app.world.hear(
        said(null, looks: app.world.market.map((d) => d.toJson()).toList()),
      );
      await pass(tester, 1000);
      expect(page, findsNothing);
      await shut(tester, app);
    });

    testWidgets('are closed with a press, but not at once', (tester) async {
      // The clock stands still, or a busy machine takes so long to open the
      // page that the first press is no longer an early one.
      final start = DateTime.now();
      FireworkSky.clock = () => start;
      addTearDown(() => FireworkSky.clock = DateTime.now);
      final app = await open(tester, looks: [lit(const Duration(seconds: 5))]);
      await tester.tapAt(const Offset(200, 300));
      await pass(tester, 300);
      expect(page, findsOneWidget);
      turnClock(const Duration(seconds: 6));
      await pass(tester, 300);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await pass(tester, 1000);
      expect(page, findsNothing);
      await shut(tester, app);
    });

    testWidgets('go when they are taken back', (tester) async {
      final app = await open(tester, looks: [lit(const Duration(seconds: 5))]);
      expect(page, findsOneWidget);
      app.world.hear(said(null));
      await pass(tester, 1000);
      expect(page, findsNothing);
      await shut(tester, app);
    });

    testWidgets('wait until the player is closed', (tester) async {
      final app = await open(tester, looks: const []);
      app.playerStatus = () => const {};
      app.world.hear(said(null, looks: [lit(const Duration(seconds: 9))]));
      await pass(tester, 1500);
      expect(page, findsNothing);
      app.playerStatus = null;
      await pass(tester, 1500);
      expect(page, findsOneWidget);
      app.world.hear(said(null));
      await pass(tester, 1000);
      await shut(tester, app);
    });

    testWidgets('of midnight say the new year', (tester) async {
      final from = DateTime(2027).millisecondsSinceEpoch;
      FireworkSky.clock = () => DateTime(2027, 1, 1, 0, 0, 3);
      addTearDown(() => FireworkSky.clock = DateTime.now);
      SharedPreferences.setMockInitialValues({});
      final world = World(
        await SharedPreferences.getInstance(),
        connect: nowhere,
      );
      setUpView(tester, const Size(412, 915));
      await tester.pumpWidget(
        art(MaterialApp(home: FireworksPage(from, world: world))),
      );
      expect(find.text('2027'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      world.dispose();
    });
  });

  group("the ruler's side", () {
    Iterable<String> planned(FakeSession session) =>
        session.looks.map((look) => look['name'] as String);

    testWidgets('opens the market with the stalls that were left open', (
      tester,
    ) async {
      final session = await room(tester);
      await tester.ensureVisible(keyed('power-festival'));
      await tester.tap(keyed('power-festival'));
      await pass(tester, 1000);
      expect(find.byType(MarketPage), findsOneWidget);
      await tap(tester, 'stall-masks');
      expect(find.text('Closed'), findsOneWidget);
      await tap(tester, 'market-nights-1');
      await tester.ensureVisible(keyed('market-hold'));
      await hold(tester, keyed('market-hold'), const Duration(seconds: 2));
      await pass(tester, 1000);
      expect(planned(session), [
        'goldfish',
        'fortune',
        'shooting',
        festivalName,
      ]);
      final until = session.looks.last['until'] as int;
      expect(nightsLeft(DateTime.now(), until), 1);
      expect(find.text('Homes are your night market'), findsOneWidget);
      expect(find.text('Until ${untilLabel(until)}'), findsOneWidget);

      // It is changed without starting over, and taken back.
      final from = session.looks.last['from'];
      await tester.tap(keyed('power-festival'));
      await pass(tester, 1000);
      expect(keyed('market-hold'), findsNothing);
      await tap(tester, 'market-nights-7');
      await tap(tester, 'stall-masks');
      await tester.ensureVisible(keyed('market-hold'));
      await hold(tester, keyed('market-hold'), const Duration(seconds: 2));
      await pass(tester, 1000);
      expect(session.looks.last['from'], from);
      expect(planned(session), hasLength(5));
      await tester.tap(keyed('power-festival'));
      await pass(tester, 1000);
      await tap(tester, 'ruler-take-back');
      expect(session.looks, isEmpty);
      expect(keyed('market-hold'), findsOneWidget);
    });

    testWidgets('has no market without a stall', (tester) async {
      final session = await room(tester);
      await tester.ensureVisible(keyed('power-festival'));
      await tester.tap(keyed('power-festival'));
      await pass(tester, 1000);
      for (final stall in Stall.values) {
        await tap(tester, 'stall-${stall.name}');
      }
      expect(find.text('Open at least one stall'), findsOneWidget);
      await tester.ensureVisible(keyed('market-hold'));
      await hold(tester, keyed('market-hold'), const Duration(seconds: 2));
      expect(session.looks, isEmpty);
      expect(find.byType(MarketPage), findsOneWidget);
    });

    testWidgets('lights the fireworks after a count of ten', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final world = World(
        await SharedPreferences.getInstance(),
        connect: nowhere,
      );
      final session = await room(tester, world: world);
      await tester.ensureVisible(keyed('power-fireworks'));
      await tester.tap(keyed('power-fireworks'));
      await pass(tester, 1000);
      // One of their own first, which nobody else sees.
      await tester.tap(keyed('light-one'));
      await pass(tester, 500);
      expect(session.looks, isEmpty);
      final pressed = DateTime.now().millisecondsSinceEpoch;
      await tester.ensureVisible(keyed('light-hold'));
      await hold(tester, keyed('light-hold'), const Duration(seconds: 2));
      final {'from': int from, 'until': int until} = session.looks.single;
      expect(from - pressed, inInclusiveRange(10000, 14000));
      expect(until - from, fireworksLast.inMilliseconds);

      // The room counts down with everybody, and its sky burns.
      world.hear(said(null, looks: session.looks));
      await pass(tester, 300);
      expect(find.text('until every sky lights up'), findsOneWidget);
      expect(find.byType(FireworkSky), findsOneWidget);
      turnClock(const Duration(seconds: 14));
      await pass(tester, 300);
      expect(find.text('apps see your fireworks'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      world.dispose();
    });

    testWidgets('sets them for a later moment', (tester) async {
      final session = await room(tester);
      await tester.ensureVisible(keyed('power-fireworks'));
      await tester.tap(keyed('power-fireworks'));
      await pass(tester, 1000);
      await tap(tester, 'light-later');
      await tester.ensureVisible(keyed('light-hold'));
      await hold(tester, keyed('light-hold'), const Duration(seconds: 2));
      await pass(tester, 1000);
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day + 1);
      expect(session.looks.single['from'], midnight.millisecondsSinceEpoch);
      expect(find.text('Tomorrow 00:00'), findsOneWidget);

      await tester.tap(keyed('power-fireworks'));
      await pass(tester, 1000);
      expect(find.textContaining('take the place'), findsOneWidget);
      await tap(tester, 'light-later');
      await tap(tester, 'light-day');
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tap(tester, 'light-time');
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tap(tester, 'ruler-take-back');
      expect(session.looks, isEmpty);
    });

    testWidgets('answers to its names', (tester) async {
      await room(tester);
      for (final (words, page) in [
        ('festival', MarketPage),
        ('open', MarketPage),
        ('fireworks', LightPage),
        ('light', LightPage),
      ]) {
        await tester.enterText(keyed('throne-command'), words);
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await pass(tester, 1000);
        expect(find.byType(page), findsOneWidget, reason: words);
        await tester.binding.handlePopRoute();
        await pass(tester, 1000);
      }
    });

    test('the number says what the apps have now', () {
      Decree lights(Duration time) => Decree(
        fireworks: LookDays(
          fireworksName,
          from: ahead(time),
          until: ahead(time + fireworksLast),
        ),
      );
      expect(
        lights(const Duration(seconds: 9)).onApps(1),
        endsWith(
          'sees '
          'your fireworks',
        ),
      );
      expect(
        lights(const Duration(days: 40)).onApps(12),
        startsWith('apps light up '),
      );
      expect(
        lights(-const Duration(minutes: 2)).onApps(12),
        'apps saw your fireworks',
      );
      expect(
        Decree(
          dressed: LookDays(festivalName, from: 0, until: 1),
          stalls: const {Stall.masks},
        ).onApps(1),
        'Home is your night market',
      );
    });

    testWidgets('fits every screen, with large text too', (tester) async {
      for (final power in [Power.festival, Power.fireworks]) {
        for (final (size, scale) in const [
          (Size(320, 480), 1.0),
          (Size(360, 640), 2.0),
          (Size(740, 360), 1.3),
          (Size(1000, 640), 1.0),
          (Size(1600, 900), 1.6),
        ]) {
          await room(tester, size: size, scale: scale);
          final way = keyed('power-${power.name}');
          await tester.ensureVisible(way);
          await tester.pump();
          await tester.tap(way);
          await pass(tester, 1000);
          if (power == Power.fireworks) await tap(tester, 'light-later');
          expect(
            tester.takeException(),
            isNull,
            reason: '${power.name} $size x$scale',
          );
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });
}
