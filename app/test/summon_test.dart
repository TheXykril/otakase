import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/search.dart';
import 'package:otakase/data/trakt.dart' show MediaTitle;
import 'package:otakase/data/world.dart';
import 'package:otakase/desktop/desktop_core.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/home_page.dart';
import 'package:otakase/ui/ruler_page.dart';
import 'package:otakase/ui/summoned.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'site_fixture.dart';
import 'tv_focus_test.dart' show key;
import 'tv_navigation_audit_test.dart' show focusedWithin;
import 'world_test.dart' show FakeSession, hold, nowhere, open, said, shut;

/// A title as the server hands it out.
Json summons(
  String id, {
  Anime? anime,
  MediaTitle? title,
  Duration time = const Duration(hours: 1),
}) => {
  'id': id,
  'anime': ?anime?.toJson(),
  'title': ?title?.toJson(),
  'until': DateTime.now().add(time).millisecondsSinceEpoch,
};

const film = MediaTitle(
  kind: 'movie',
  trakt: 16662,
  title: 'Interstellar',
  year: 2014,
  runtime: 169,
);

final gold = find.byType(SummonedLine);
final play = find.byKey(const Key('home-resume'));
Finder inBanner(String text) => find.descendant(
  of: find.byKey(const Key('resume-card')),
  matching: find.text(text),
);

/// TVs and computers lay the app out larger and shrink it to fit.
Widget canvas(bool wide, Widget child) =>
    wide ? TVViewport(child: child) : child;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);

  group('the app', () {
    late SharedPreferences preferences;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
    });
    World world() {
      final world = World(preferences, connect: nowhere);
      addTearDown(world.dispose);
      return world;
    }

    test('knows the title at the next start, until its time is over or it is '
        'taken back', () {
      world().hear(said(null, summon: summons('a', title: film)));
      final next = world();
      expect(next.summoned?.id, 'a');
      expect(next.summoned?.hit.title?.title, 'Interstellar');

      next.hear(said(null));
      expect(next.summoned, isNull);
      expect(world().summoned, isNull);

      const over = Duration(seconds: -1);
      final late = world()
        ..hear(
          said(
            'm',
            summon: summons('b', anime: shows.first, time: over),
          ),
        );
      expect(late.summoned, isNull);
      expect(late.message?.id, 'm');
    });

    test('leaves out what Home never shows', () {
      final home = world();
      for (final summon in [
        {'id': 'a', 'until': 99999999999999},
        summons(
          'a',
          anime: Anime.fromJson({...shows.first.toJson(), 'isAdult': true}),
        ),
      ]) {
        home.hear(said(null, summon: summon));
        expect(home.summoned, isNull);
      }
    });
  });

  group("everybody's Home", () {
    final opened = <Anime>[], played = <WatchEntry>[];
    late AppServices app;

    Future<void> home(
      WidgetTester tester, {
      Size size = const Size(412, 915),
      double scale = 1,
      bool tv = false,
      bool signedIn = false,
      bool guest = false,
    }) async {
      setUpView(tester, size);
      opened.clear();
      played.clear();
      app = await services(shows.first, signedIn: signedIn);
      if (guest) {
        for (final e in [...app.store.history]) {
          await app.store.hideContinue(e.anime.key, e.episode, e.updated);
        }
      }
      app.world = World(app.store.preferences, connect: nowhere);
      await tester.pumpWidget(
        art(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: canvas(
                tv || isDesktop,
                Material(
                  child: HomePage(
                    services: app,
                    isTV: tv,
                    topInset: tv ? 100 : 0,
                    onOpen: opened.add,
                    onResume: played.add,
                    onSearch: () {},
                    onAccounts: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> away(WidgetTester tester) async {
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      app.world.dispose();
      await tester.pump(const Duration(minutes: 1));
    }

    testWidgets('has it on top at once, and what was there behind it', (
      tester,
    ) async {
      await home(tester);
      expect(gold, findsNothing);
      expect(inBanner(shows.first.title), findsOneWidget);

      app.world.hear(said(null, summon: summons('a', title: film)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(gold, findsOneWidget);
      await tester.tap(play, warnIfMissed: false);
      expect(played, isEmpty, reason: 'the finger was on its way to Resume');
      await tester.pumpAndSettle();
      expect(inBanner('Interstellar'), findsOneWidget);
      expect(inBanner('Play movie'), findsOneWidget);
      await tester.tap(play);
      expect(played.single.anime.title, 'Interstellar');
      await tester.tap(inBanner('Interstellar'));
      expect(opened.single.title, 'Interstellar');

      await tester.fling(
        find.byKey(const Key('resume-card')),
        const Offset(-200, 0),
        900,
      );
      await tester.pumpAndSettle();
      expect(gold, findsNothing);
      expect(inBanner(shows.first.title), findsOneWidget);

      app.world.hear(said(null, summon: summons('b', anime: shows[1])));
      await tester.pumpAndSettle();
      expect(gold, findsOneWidget);
      app.world.hear(said(null));
      await tester.pumpAndSettle();
      expect(gold, findsNothing);
      expect(inBanner(shows.first.title), findsOneWidget);
      await away(tester);
    });

    testWidgets('carries on where the viewer is, and has it once', (
      tester,
    ) async {
      await home(tester);
      app.world.hear(said(null, summon: summons('a', anime: shows.first)));
      await tester.pumpAndSettle();
      expect(inBanner('Resume episode $resumeAt'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('section-Continue watching')),
          matching: find.text(shows.first.title),
        ),
        findsNothing,
      );
      await tester.tap(play);
      expect(played.single.episode, resumeAt);
      expect(played.single.position, 426);
      await away(tester);
    });

    testWidgets('starts what is new, and only opens what is not out', (
      tester,
    ) async {
      await home(tester, guest: true);
      final unseen = Anime.fromJson({
        ...shows.first.toJson(),
        'id': 777,
        'idMal': 778,
        'title': {'romaji': 'Brand new'},
      });
      app.world.hear(said(null, summon: summons('a', anime: unseen)));
      await tester.pumpAndSettle();
      expect(inBanner('Play episode 1'), findsOneWidget);
      app.world.hear(
        said(
          null,
          summon: summons(
            'b',
            anime: Anime.fromJson({
              ...unseen.toJson(),
              'status': 'NOT_YET_RELEASED',
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(inBanner('Details'), findsOneWidget);
      await tester.tap(play);
      expect(played, isEmpty);
      expect(opened, hasLength(1));
      await away(tester);
    });

    testWidgets('a TV gets back to it after the remote moved on', (
      tester,
    ) async {
      await home(tester, size: const Size(1280, 720), tv: true);
      app.world.hear(said(null, summon: summons('a', title: film)));
      await tester.pumpAndSettle();
      expect(gold, findsOneWidget);
      final back = find.byKey(const Key('desktop-hero-summoned'));
      expect(back, findsNothing);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(gold, findsNothing);
      expect(back, findsOneWidget);
      await key(tester, LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedWithin(back), isTrue);
      await key(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(gold, findsOneWidget);
      expect(focusedWithin(find.byKey(const Key('desktop-hero-play'))), isTrue);
      await key(tester, LogicalKeyboardKey.enter);
      expect(played.single.anime.title, 'Interstellar');
      await away(tester);
    });

    testWidgets('fits every screen, with large text too', (tester) async {
      addTearDown(() => debugDesktopOverride = null);
      for (final (size, scale, tv, desktop) in [
        (const Size(320, 568), 1.0, false, false),
        (const Size(360, 640), 2.0, false, false),
        (const Size(740, 360), 1.3, false, false),
        (const Size(960, 540), 1.0, true, false),
        (const Size(1280, 720), 1.6, true, false),
        (const Size(1000, 640), 1.0, false, true),
        (const Size(1600, 900), 1.3, false, true),
      ]) {
        debugDesktopOverride = desktop;
        for (final guest in [false, true]) {
          await home(tester, size: size, scale: scale, tv: tv, guest: guest);
          app.world.hear(
            said(
              null,
              summon: summons(
                'a',
                anime: Anime.fromJson({
                  ...shows.first.toJson(),
                  'title': {
                    'romaji': List.filled(12, 'Extraordinarily').join(' '),
                  },
                }),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(gold, findsOneWidget, reason: '$size guest: $guest');
          expect(
            tester.takeException(),
            isNull,
            reason: '$size x$scale guest: $guest',
          );
          await away(tester);
        }
      }
      debugDesktopOverride = null;
    });

    testWidgets('has it in the whole app of a new guest', (tester) async {
      final app = await open(tester);
      app.world.hear(said(null, summon: summons('a', title: film)));
      await tester.pumpAndSettle();
      expect(gold, findsOneWidget);
      await shut(tester, app);
    });
  });

  group("the owner's side", () {
    Future<List<SearchHit>> look(String name) async => [
      if ('interstellar'.startsWith(name.toLowerCase()))
        const SearchHit.title(film),
      if (name.isEmpty) SearchHit.anime(shows.first),
    ];

    Future<FakeSession> page(
      WidgetTester tester, {
      Size size = const Size(412, 915),
      double scale = 1,
    }) async {
      setUpView(tester, size);
      final session = FakeSession();
      await tester.pumpWidget(
        art(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: RulerPage(Throne(session), key: UniqueKey(), find: look),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Summon'));
      await tester.pumpAndSettle();
      return session;
    }

    testWidgets('a title is found, seen as others will and summoned', (
      tester,
    ) async {
      final session = await page(tester);
      expect(find.text(shows.first.title), findsOneWidget);
      await tester.enterText(find.byKey(const Key('summon-search')), 'inter');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text(shows.first.title), findsNothing);
      await tester.tap(find.byKey(const ValueKey('summon-movie:16662')));
      await tester.pumpAndSettle();
      expect(gold, findsOneWidget);

      await tester.tap(find.text('1 week'));
      await tester.pump();
      final button = find.byKey(const Key('summon-hold'));
      await tester.tap(button);
      await tester.pump(const Duration(seconds: 2));
      expect(session.asked, hasLength(1), reason: 'a tap is not enough');
      await hold(tester, button, const Duration(seconds: 2));
      final (method, path, body) = session.asked.last;
      expect((method, path), ('POST', '/owner/world/summon'));
      expect(body, {'title': film.toJson(), 'hours': 168});
      expect(find.text('On Home in 12 open apps'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ruler-take-back')));
      await tester.pump();
      await tester.pump();
      expect(session.asked.last.$1, 'DELETE');
      expect(session.asked.last.$2, '/owner/world/summon');
      expect(find.byKey(const Key('ruler-take-back')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('it fits small, sideways and wide screens', (tester) async {
      for (final (size, scale) in [
        (const Size(320, 568), 1.0),
        (const Size(360, 640), 2.0),
        (const Size(740, 360), 1.3),
        (const Size(1000, 640), 1.0),
        (const Size(1600, 900), 1.6),
      ]) {
        await page(tester, size: size, scale: scale);
        expect(tester.takeException(), isNull, reason: 'looking at $size');
        final cover = find.byKey(ValueKey('summon-${shows.first.key}'));
        await tester.ensureVisible(cover);
        await tester.pump();
        await tester.tap(cover);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'picked at $size');
        expect(gold, findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
