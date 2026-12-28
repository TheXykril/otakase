import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/world.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/look_arrival.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/ruler_door.dart';
import 'package:otakase/ui/ruler_editor.dart';
import 'package:otakase/ui/year_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accessibility_test.dart' show expectReadable;
import 'site_fixture.dart';
import 'tv_focus_test.dart' show key;
import 'world_test.dart'
    show FakeSession, hold, nowhere, open, room, said, shut;

int at(int year, int month, int day, [int hour = 0]) =>
    DateTime(year, month, day, hour).millisecondsSinceEpoch;

Json days(String name, Duration from, Duration until) {
  final now = DateTime.now();
  return {
    'name': name,
    'from': now.add(from).millisecondsSinceEpoch,
    'until': now.add(until).millisecondsSinceEpoch,
  };
}

const hour = Duration(hours: 1), week = Duration(days: 7);

Future<void> pass(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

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

    test('wears a look on its days, the later one over the earlier', () {
      final app = world();
      expect(app.look, isNull);
      app.hear(
        said(
          null,
          looks: [
            days('winter', -week, week),
            days('newyear', -hour, hour),
            days('spring', week, week * 2),
            {'name': 'broken', 'from': 5},
          ],
        ),
      );
      expect(app.looks, hasLength(3));
      expect(app.look, 'newyear');
      // The next start has no connection yet.
      expect(world().look, 'newyear');

      app.trying = 'spring';
      expect(app.look, 'spring');
      expect(world().look, 'newyear', reason: 'only tried in one app');
      app.trying = null;

      app.hear(said(null, looks: [days('winter', -week, week)]));
      expect(app.look, 'winter');
      app.hear(said(null));
      expect(app.look, isNull);
      expect(world().looks, isEmpty);
    });

    test('changes at the minute, with nobody telling it', () async {
      final app = world()..start();
      app.hear(
        said(
          null,
          looks: [
            days(
              'winter',
              const Duration(milliseconds: 60),
              const Duration(milliseconds: 160),
            ),
          ],
        ),
      );
      final seen = <String?>[app.look];
      app.addListener(() => seen.add(app.look));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(seen, [null, 'winter', null]);
    });

    testWidgets('changes its colours with the look and back', (tester) async {
      final app = await open(tester);
      Color accent() =>
          Theme.of(tester.element(find.byType(AppShell))).colorScheme.primary;
      expect(accent(), shu);
      app.world.hear(said(null, looks: [days('winter', -hour, hour)]));
      await tester.pumpAndSettle();
      expect(accent(), WinterColors.accent);
      app.world.hear(said(null, looks: [days('of 2030', -hour, hour)]));
      await tester.pumpAndSettle();
      expect(accent(), shu, reason: 'a look only newer apps have');
      await shut(tester, app);
    });

    testWidgets('things fall until nobody has touched it for a while', (
      tester,
    ) async {
      final app = await open(tester);
      app.world.hear(said(null, looks: [days('winter', -hour, hour)]));
      await tester.pumpAndSettle();
      final falls = find.descendant(
        of: find.byType(LookFall),
        matching: find.byType(CustomPaint),
      );
      expect(falls, findsNothing, reason: 'the device asks for less motion');
      expect(tester.hasRunningAnimations, isFalse);

      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(falls, findsOneWidget);
      final ticker = tester.state(
        find.byWidgetPredicate((w) => w is LookFall && !w.behind),
      ) as TickerProvider;
      bool falling() => (ticker as dynamic).ticker.isActive as bool;
      expect(falling(), isTrue);
      await tester.pump(KageMotion.drift);
      await tester.pump(KageMotion.driftSink);
      expect(falling(), isFalse);
      await tester.tapAt(const Offset(200, 5));
      await tester.pump();
      expect(falling(), isTrue);
      await tester.pumpWidget(const SizedBox());
      await shut(tester, app);
    });

    for (final look in AppLook.all) {
      testWidgets('reads well in ${look.label}', (tester) async {
        for (final (size, wide) in [
          (const Size(412, 915), false),
          (const Size(1280, 720), true),
        ]) {
          setUpView(tester, size, desktop: wide);
          final app = await services(shows.first);
          app.world = World(app.store.preferences, connect: nowhere)
            ..hear(said(null, looks: [days(look.name, -hour, hour)]));
          await tester.pumpWidget(art(OtakaseApp(services: app, isTV: wide)));
          await tester.pumpAndSettle();
          for (final tab in ['Home', 'Search', 'More']) {
            await tester.tap(find.byKey(ValueKey('nav-$tab')));
            await tester.pumpAndSettle();
            await expectReadable(
              tester,
              specks: .2,
              bar: wide ? null : find.byKey(const Key('phone-bottom-bar')),
            );
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          app.world.dispose();
        }
      });
    }
  });

  group('the year', () {
    setUp(() => AppLook.clock = () => DateTime(2026, 12, 25, 10));
    tearDown(() => AppLook.clock = DateTime.now);

    test('suggests the days that end next', () {
      (int, int) usual(String name) {
        final days = AppLook.named(name)!.usual;
        return (days.from, days.until);
      }

      expect(usual('christmas'), (at(2026, 12, 1), at(2026, 12, 27)));
      expect(usual('newyear'), (at(2026, 12, 31, 18), at(2027, 1, 8)));
      expect(usual('winter'), (at(2027, 1, 8), at(2027, 3, 1)));
      AppLook.clock = () => DateTime(2027, 1, 3);
      expect(usual('newyear'), (at(2026, 12, 31, 18), at(2027, 1, 8)));
      AppLook.clock = () => DateTime(2027, 1, 8);
      expect(usual('newyear'), (at(2027, 12, 31, 18), at(2028, 1, 8)));
    });

    Future<FakeSession> page(
      WidgetTester tester, {
      Size size = const Size(412, 915),
      double scale = 1,
      bool desktop = false,
      LookTrier? onTry,
      AppLook? look,
    }) async {
      final session = await room(
        tester,
        size: size,
        scale: scale,
        desktop: desktop,
        onTry: onTry,
        look: look,
      );
      if (look == null) {
        final power = find.byKey(const Key('power-theme'));
        await tester.ensureVisible(power);
        await tester.pump();
        await tester.tap(power);
      }
      await tester.pumpAndSettle();
      return session;
    }

    Future<void> press(WidgetTester tester, String name) async {
      final button = find.byKey(Key(name));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('a look gets its days, and is taken back', (tester) async {
      final session = await page(tester);
      expect(find.text('New Year'), findsOneWidget, reason: 'comes next');
      expect(find.text('31 Dec, 18:00'), findsOneWidget);
      expect(find.text('7 Jan, 23:59'), findsOneWidget);
      expect(find.text('Starts by itself in 6 days'), findsOneWidget);

      await press(tester, 'year-spring');
      expect(find.text('Spring'), findsOneWidget);
      await press(tester, 'year-newyear');
      final send = find.byKey(const Key('year-hold'));
      await tester.tap(send);
      await tester.pump(const Duration(seconds: 2));
      expect(session.asked, hasLength(1), reason: 'a tap is not enough');
      await hold(tester, send, const Duration(seconds: 2));
      final (method, path, body) = session.asked.last;
      expect((method, path), ('POST', '/owner/world/looks/newyear'));
      expect((body! as Json)['from'], at(2026, 12, 31, 18));
      expect((body as Json)['until'], at(2027, 1, 8));
      await tester.pumpAndSettle();
      expect(find.byType(YearPage), findsNothing);
      expect(find.text('apps wear it from 31 Dec'), findsOneWidget);

      await tester.tap(find.byKey(const Key('power-theme')));
      await tester.pumpAndSettle();
      expect(find.text('Set for everybody'), findsOneWidget);
      expect(send, findsNothing, reason: 'nothing to change');
      await press(tester, 'ruler-take-back');
      expect(session.asked.last.$1, 'DELETE');
      expect(session.asked.last.$2, '/owner/world/looks/newyear');
      expect(find.text('Set for everybody'), findsNothing);
      expect(send, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the ends of its days are dragged around the ring', (
      tester,
    ) async {
      final session = await page(tester);
      await press(tester, 'year-spring');
      final ring = tester.getRect(find.byKey(const Key('year-ring')));
      final radius = ring.shortestSide / 2 - 34;
      // Spring ends on 31 May, 151 days into the year.
      Offset day(int day) =>
          ring.center +
          Offset.fromDirection((day / 365 - .25) * 2 * 3.14159265, radius);
      final finger = await tester.startGesture(day(151));
      for (final to in [154, 158, 165, 171]) {
        await finger.moveTo(day(to));
        await tester.pump();
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('20 Mar, 00:00'), findsOneWidget);
      expect(find.text('20 Jun, 23:59'), findsOneWidget);

      // Past the other end it stops a day short.
      final back = await tester.startGesture(day(79));
      for (var to = 90; to < 200; to += 10) {
        await back.moveTo(day(to));
        await tester.pump();
      }
      await back.up();
      await tester.pumpAndSettle();
      expect(find.text('20 Jun, 00:00'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(session.asked, hasLength(1));
      await tester.tap(find.byKey(const Key('power-theme')));
      await tester.pumpAndSettle();
      await press(tester, 'year-spring');
      expect(find.text('20 Jun, 00:00'), findsOneWidget, reason: 'kept');
      await hold(
        tester,
        find.byKey(const Key('year-hold')),
        const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      expect(session.looks.single['from'], at(2027, 6, 20));
      expect(session.looks.single['until'], at(2027, 6, 21));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('it starts now, or on a day of the calendar', (tester) async {
      await page(tester, look: AppLook.named('summer'));
      expect(find.text('10 Jun, 00:00'), findsOneWidget);
      await press(tester, 'year-from');
      await tester.tap(find.text('15'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('15 Jun, 00:00'), findsOneWidget);
      await press(tester, 'year-until');
      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('20 Aug, 23:59'), findsOneWidget);

      await press(tester, 'year-now');
      expect(find.text('25 Dec, 10:00'), findsOneWidget);
      expect(find.text('1 Mar, 23:59'), findsOneWidget, reason: '67 days');
      expect(find.text('Starts at once'), findsOneWidget);
      expect(find.byKey(const Key('year-now')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a look is tried', (tester) async {
      final tried = <(String, String)>[];
      await page(
        tester,
        look: AppLook.named('autumn'),
        onTry: (look, days) => tried.add((look.name, days)),
      );
      await press(tester, 'year-try');
      expect(tried, [('autumn', '10 Sep to 20 Oct')]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('it works with the arrows of a remote', (tester) async {
      await page(tester, size: const Size(1280, 720), desktop: true);
      final reached = <Key?>{};
      for (final arrow in [
        ...List.filled(4, LogicalKeyboardKey.arrowUp),
        ...List.filled(4, LogicalKeyboardKey.arrowLeft),
        ...List.filled(9, LogicalKeyboardKey.arrowDown),
        ...List.filled(6, LogicalKeyboardKey.arrowRight),
        ...List.filled(9, LogicalKeyboardKey.arrowUp),
        ...List.filled(6, LogicalKeyboardKey.arrowRight),
        ...List.filled(9, LogicalKeyboardKey.arrowDown),
      ]) {
        await key(tester, arrow);
        FocusManager.instance.primaryFocus!.context!.visitAncestorElements((e) {
          if (e.widget.key case ValueKey<String>(:final value)
              when value.startsWith('year-')) {
            reached.add(e.widget.key);
            return false;
          }
          return true;
        });
      }
      expect(
        reached,
        containsAll([
          for (final name in ['spring', 'summer', 'autumn', 'from', 'hold'])
            Key('year-$name'),
        ]),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('it fits every screen, with large text too', (tester) async {
      for (final (size, scale, desktop) in [
        (const Size(320, 568), 1.0, false),
        (const Size(360, 640), 2.0, false),
        (const Size(740, 360), 1.3, false),
        (const Size(1000, 640), 1.0, true),
        (const Size(1600, 900), 1.6, true),
      ]) {
        await page(tester, size: size, scale: scale, desktop: desktop);
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        if (!desktop) {
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        }
        for (final look in AppLook.all) {
          await press(tester, 'year-${look.name}');
          // The rounds around the kanji are as close as a star.
          await expectReadable(tester, specks: .2);
        }
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('a look that starts', () {
    final comes = find.byType(LookArrival);
    Color accent(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(AppShell))).colorScheme.primary;

    /// The whole app with its animations.
    Future<AppServices> moving(WidgetTester tester, {bool tv = false}) async {
      final app = await open(tester, tv: tv);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      return app;
    }

    testWidgets('covers the page, dresses it and is gone', (tester) async {
      final app = await moving(tester);
      app.world.hear(said(null, looks: [days('winter', -hour, hour)]));
      await pass(tester, 1700);
      expect(comes, findsOneWidget);
      expect(find.text('Winter is here.'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Winter is here. From the $rulerName. Close'),
        findsOneWidget,
      );
      expect(accent(tester), shu);
      await pass(tester, 1000);
      expect(comes, findsOneWidget);
      expect(accent(tester), WinterColors.accent);
      await pass(tester, 1900);
      expect(comes, findsNothing);

      // The next one comes too. The one before it is back without a word.
      app.world.hear(
        said(
          null,
          looks: [
            days('winter', -hour, hour),
            days('newyear', -hour ~/ 2, hour),
          ],
        ),
      );
      await pass(tester, 1000);
      expect(find.text('New Year is here.'), findsOneWidget);
      await pass(tester, 4100);
      expect(comes, findsNothing);
      app.world.hear(said(null, looks: [days('winter', -hour, hour)]));
      await pass(tester, 1000);
      expect(comes, findsNothing);
      expect(accent(tester), WinterColors.accent);
      await shut(tester, app);
    });

    testWidgets('is closed with a tap, OK or Back', (tester) async {
      for (final tv in [false, true]) {
        final app = await moving(tester, tv: tv);
        for (final (look, close) in [
          ('winter', () => tester.tapAt(const Offset(200, 300))),
          ('spring', () => tester.sendKeyEvent(LogicalKeyboardKey.select)),
          ('autumn', tester.binding.handlePopRoute),
        ]) {
          app.world.hear(said(null, looks: [days(look, -hour, hour)]));
          await pass(tester, 500);
          await close();
          await pass(tester, 100);
          expect(comes, findsOneWidget, reason: 'meant for the page before');
          expect(accent(tester), isNot(AppLook.named(look)!.accent));
          await pass(tester, 400);
          await close();
          await pass(tester, 800);
          expect(comes, findsNothing, reason: look);
          expect(accent(tester), AppLook.named(look)!.accent);
          app.world.hear(said(null));
          await pass(tester, 800);
          expect(accent(tester), shu);
        }
        await shut(tester, app);
      }
    });

    testWidgets('changes the app and nothing more over a video, for its ruler '
        'or without animations', (tester) async {
      final app = await open(tester);
      Future<void> quietly(String look) async {
        app.world.hear(said(null, looks: [days(look, -hour, hour)]));
        await pass(tester, 1000);
        expect(comes, findsNothing);
        expect(accent(tester), AppLook.named(look)!.accent);
        app.world.hear(said(null));
        await pass(tester, 800);
      }

      await quietly('winter');
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      app.playerStatus = () => {};
      await quietly('spring');
      app.playerStatus = null;
      RulerEditor.taken = true;
      addTearDown(() => RulerEditor.taken = false);
      await quietly('autumn');
      RulerEditor.taken = false;
      app.world.hear(said(null, looks: [days('winter', -hour, hour)]));
      await pass(tester, 1000);
      expect(comes, findsOneWidget);
      await pass(tester, 4100);
      await shut(tester, app);
    });

    testWidgets('may be over before it is seen', (tester) async {
      final app = await moving(tester);
      app.world.hear(said(null, looks: [days('winter', -hour, hour)]));
      await pass(tester, 1000);
      app.world.hear(said(null));
      await pass(tester, 4800);
      expect(comes, findsNothing);
      expect(accent(tester), shu);
      await shut(tester, app);
    });

    testWidgets('fits every screen, with large text too', (tester) async {
      for (final (size, scale, wide) in [
        (const Size(320, 480), 1.0, false),
        (const Size(360, 640), 2.0, false),
        (const Size(740, 360), 2.0, false),
        (const Size(1000, 640), 1.0, true),
        (const Size(1920, 1080), 1.6, true),
      ]) {
        setUpView(tester, size, desktop: wide);
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        final navigator = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          art(
            MaterialApp(
              navigatorKey: navigator,
              theme: buildOtakaseTheme(isTV: wide),
              builder: (context, child) => MediaQuery.withClampedTextScaling(
                minScaleFactor: scale,
                maxScaleFactor: scale,
                child: child!,
              ),
              home: const SizedBox(),
            ),
          ),
        );
        var covered = 0;
        unawaited(
          showLookArrival(
            navigator.currentState!,
            AppLook.named('christmas')!,
            onCovered: () => covered++,
          ),
        );
        await pass(tester, 2800);
        final words = tester.getRect(find.text('Christmas is here.'));
        expect((Offset.zero & size).deflate(16).contains(words.topLeft), true);
        expect(
          (Offset.zero & size).deflate(16).contains(words.bottomRight),
          true,
          reason: '$size x$scale',
        );
        await pass(tester, 2300);
        expect(comes, findsNothing);
        expect(covered, 1);
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  /// Tries it from the year of the editor.
  Future<void> trySpring(WidgetTester tester) async {
    tester
        .widget<RulerDoor>(find.byType(RulerDoor))
        .onEnter(FakeSession(), const Offset(40, 40));
    await pass(tester, 1500);
    await tester.tap(find.byType(RulerDoor));
    await pass(tester, 1000);
    await tester.ensureVisible(find.byKey(const Key('contents-力')));
    await pass(tester, 100);
    await tester.tap(find.byKey(const Key('contents-力')));
    await pass(tester, 1000);
    await tester.ensureVisible(find.byKey(const Key('power-theme')));
    await pass(tester, 100);
    await tester.tap(find.byKey(const Key('power-theme')));
    await pass(tester, 1000);
    for (final step in ['year-spring', 'year-try']) {
      await tester.ensureVisible(find.byKey(Key(step)));
      await pass(tester, 100);
      await tester.tap(find.byKey(Key(step)));
    }
  }

  testWidgets('a tried look comes as everybody will see it', (tester) async {
    final app = await open(tester);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    await trySpring(tester);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Spring is here.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(find.byType(LookArrival), findsNothing);
    expect(find.text('Only you see this'), findsOneWidget);
    await shut(tester, app);
  });

  testWidgets('a tried look says that only its ruler sees it', (tester) async {
    final app = await open(tester);
    await tester.tap(find.byKey(const ValueKey('nav-More')));
    await tester.pumpAndSettle();
    await trySpring(tester);
    await tester.pumpAndSettle();
    expect(app.world.look, 'spring');
    expect(find.text('Only you see this'), findsOneWidget);
    expect(find.text('20 Mar to 31 May'), findsOneWidget);
    await expectReadable(tester, bar: find.byType(TryingBar));
    await tester.tap(find.byKey(const Key('trying-back')));
    await tester.pumpAndSettle();
    expect(find.byType(YearPage), findsOneWidget);
    expect(find.byType(TryingBar), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // To the first page of the book, out of the book, out of the editor.
    for (var i = 0; i < 3; i++) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(app.world.look, isNull);
    await shut(tester, app);
  });
}
