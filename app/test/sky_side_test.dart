// The weather that the ruler puts over every app.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/sky.dart';
import 'package:otakase/ui/floating_world.dart';
import 'package:otakase/ui/ruler_parts.dart';
import 'package:otakase/ui/sky_side.dart';
import 'package:otakase/ui/world_windows.dart';

import 'accessibility_test.dart' show expectReadable;
import 'search_test.dart' show codePoints;
import 'site_fixture.dart';
import 'tv_focus_test.dart' show key;
import 'world_test.dart' show FakeSession, hold, room;

const _sky = '/owner/world/sky';
final island = find.byKey(const Key('sky-island'));
final send = find.byKey(const Key('sky-hold'));

/// The Sky page, with the weather that [says] calls.
Future<FakeSession> page(
  WidgetTester tester, {
  String says = 'sky',
  Json? stands,
  Size size = const Size(412, 915),
  double scale = 1,
  bool desktop = false,
  bool tv = false,
  bool still = true,
}) async {
  final session = await room(
    tester,
    size: size,
    scale: scale,
    desktop: desktop,
    tv: tv || desktop,
    still: still,
    owner: FakeSession()..sky = stands,
  );
  final command = find.byKey(const Key('throne-command'));
  await tester.ensureVisible(command);
  await tester.enterText(command, says);
  await tester.testTextInput.receiveAction(TextInputAction.go);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  expect(find.byType(SkyPage), findsOneWidget, reason: says);
  return session;
}

Future<void> press(WidgetTester tester, String name) async {
  final button = find.byKey(Key(name));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// What was sent, without the first look at the world.
List<(String, String, Object?)> sent(FakeSession session) =>
    session.asked.skip(1).toList();

/// The weather and hour that was sent last.
(Object?, Object?) last(FakeSession session) {
  final (method, path, body) = session.asked.last;
  expect((method, path), ('POST', _sky));
  return ((body! as Json)['kind'], (body as Json)['hour']);
}

/// Where the world floats on the page.
Rect floating(WidgetTester tester) =>
    tester.getRect(find.byType(FloatingWorld));

/// Moves the sun from [from] to [to] o'clock with a finger.
Future<void> moveSun(WidgetTester tester, double from, double to) async {
  final world = floating(tester);
  Offset at(double hour) =>
      world.topLeft + FloatingWorld.bodyAt(world.size, hour);
  final finger = await tester.startGesture(at(from));
  for (var i = 1; i <= 8; i++) {
    await finger.moveTo(at(from + (to - from) * i / 8));
    await tester.pump();
  }
  await finger.up();
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);

  testWidgets('the ring is turned by a finger, and only the ruler sees it', (
    tester,
  ) async {
    final session = await page(tester);
    expect(find.text('Real sky'), findsOneWidget);
    await hold(tester, island, const Duration(seconds: 2));
    expect(sent(session), isEmpty, reason: 'there is nothing to send');

    final ring = find.byKey(const Key('sky-ring'));
    // Weathers stand a seventh of the ring apart.
    final step = FloatingWorld.ringOf(floating(tester).size).width * 3.14 / 7;
    await tester.drag(ring, Offset(-step - kDragSlopDefault, 0));
    await tester.pumpAndSettle();
    expect(find.text('Clear'), findsOneWidget);
    await tester.drag(ring, Offset(2 * step + kDragSlopDefault, 0));
    await tester.pumpAndSettle();
    expect(find.text('Fog'), findsOneWidget, reason: 'it goes all around');
    expect(sent(session), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the island is held to send it, a tap is not enough', (
    tester,
  ) async {
    final session = await page(tester, says: 'rain');
    expect(find.text('Rain'), findsOneWidget);
    expect(find.textContaining('Only you see it'), findsOneWidget);
    await tester.tap(island);
    await tester.tap(send);
    await tester.pump(const Duration(seconds: 2));
    expect(sent(session), isEmpty);

    final before = DateTime.now();
    await hold(tester, island, const Duration(seconds: 2));
    expect(last(session), ('rain', null), reason: 'at each app’s own hour');
    final until = (session.asked.last.$3! as Json)['until'] as int;
    expect(
      DateTime.fromMillisecondsSinceEpoch(until).difference(before).inMinutes,
      inInclusiveRange(59, 60),
    );
    expect(find.text('Over 12 apps'), findsOneWidget);
    expect(send, findsNothing, reason: 'from now on it goes out by itself');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('every turn is felt at once while a sky stands', (tester) async {
    final session = await page(
      tester,
      stands: {'kind': 'rain', 'hour': null, 'until': null},
    );
    expect(find.text('Rain'), findsOneWidget);
    expect(find.text('As long as you want'), findsOneWidget);

    // The kanji to the right of the front.
    final ring = FloatingWorld.ringOf(floating(tester).size);
    await tester.tapAt(
      floating(tester).topLeft +
          ring.center +
          Offset(ring.width * .5 * .78, ring.height * .5 * .62),
    );
    await tester.pumpAndSettle();
    expect(find.text('Thunder'), findsOneWidget);
    expect(last(session), ('thunder', null));
    expect((session.asked.last.$3! as Json)['until'], isNull);

    await press(tester, 'sky-hour-18.3');
    expect(last(session), ('thunder', 18.3));
    await press(tester, 'sky-stay-hour');
    expect(last(session), ('thunder', 18.3));
    expect((session.asked.last.$3! as Json)['until'], isNotNull);
    expect(sent(session), hasLength(3));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap is lightning in every app once the storm is theirs', (
    tester,
  ) async {
    final session = await page(tester, says: 'storm', still: false);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    Future<void> strike() async {
      await tester.tap(island);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    await strike();
    expect(sent(session), isEmpty, reason: 'the storm is only here');
    await tester.pump(const Duration(seconds: 1));

    session.sky = {'kind': 'thunder', 'hour': null, 'until': null};
    await tester.pumpWidget(const SizedBox());
    final ruling = await page(
      tester,
      says: 'sky',
      stands: session.sky,
      still: false,
    );
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await strike();
    expect(sent(ruling), hasLength(1));
    expect(ruling.asked.last.$2, '$_sky/strike');
    await strike();
    expect(sent(ruling), hasLength(1), reason: 'one bolt at a time');
    await tester.pump(const Duration(seconds: 1));
    await strike();
    expect(sent(ruling), hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the sun is dragged to the hour of every app', (tester) async {
    final session = await page(tester);
    await press(tester, 'sky-hour-12.4');
    await moveSun(tester, 12.4, 18);
    expect(find.text('Sunset'), findsNWidgets(2), reason: 'name and button');
    expect(sent(session), isEmpty);

    // Also over each app's own weather.
    await hold(tester, island, const Duration(seconds: 2));
    final (kind, hour) = last(session);
    expect(kind, isNull);
    expect(hour, isA<double>().having((it) => it, 'hour', closeTo(18, .5)));

    await tester.pumpAndSettle();
    await moveSun(tester, hour! as double, 9);
    expect(last(session).$2, closeTo(9, .6));
    expect(sent(session), hasLength(2), reason: 'once, as the finger lifts');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the real sky gives every app its own back', (tester) async {
    final stands = {'kind': 'fog', 'hour': 12.4, 'until': null};
    var session = await page(tester, stands: stands);
    await press(tester, 'ruler-take-back');
    expect(sent(session), [('DELETE', _sky, null)]);
    expect(find.text('Real sky'), findsOneWidget);
    expect(find.text('Each app’s own'), findsOneWidget);
    expect(find.text('Your sky is on'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    session = await page(tester, stands: stands);
    final ring = FloatingWorld.ringOf(floating(tester).size);
    await tester.tapAt(
      floating(tester).topLeft +
          ring.center +
          Offset(ring.width * .5 * .78, ring.height * .5 * .62),
    );
    await tester.pumpAndSettle();
    expect(find.text('Real sky'), findsOneWidget);
    expect(sent(session), [('DELETE', _sky, null)]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('what did not get through is kept and can be sent again', (
    tester,
  ) async {
    final session = await page(tester, says: 'snow');
    session.failure = 'no network';
    await hold(tester, send, const Duration(seconds: 2));
    expect(find.text('Snow'), findsOneWidget);
    expect(find.text('Over 12 apps'), findsNothing);
    session.failure = null;
    await hold(tester, send, const Duration(seconds: 2));
    expect(find.text('Over 12 apps'), findsOneWidget);

    session.failure = 'no network';
    await press(tester, 'sky-hour-23.0');
    await hold(tester, send, const Duration(seconds: 2));
    expect(send, findsOneWidget);
    session.failure = null;
    await hold(tester, send, const Duration(seconds: 2));
    expect(last(session), ('snow', 23.0));
    expect(send, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('everybody’s windows get it as the seal comes down', (
    tester,
  ) async {
    final session = await page(tester, says: 'snow', still: false);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    final wall = find.descendant(
      of: find.byType(WorldWindows),
      matching: find.byType(CustomPaint),
    );
    expect(wall, paintsNothing);
    await hold(tester, island, const Duration(seconds: 2));
    expect(sent(session), hasLength(1));
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(wall, paints..drawImageRect());
    for (var i = 0; i < 140; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(wall, paintsNothing, reason: 'the windows are gone again');
    expect(find.byType(SkyPage), findsOneWidget, reason: 'to go on ruling');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a remote turns it, holds it and reaches everything', (
    tester,
  ) async {
    final session = await page(tester, size: const Size(1280, 720), tv: true);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HoldToFill>()
          ?.key,
      const Key('sky-island'),
    );
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Clear'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Fog'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(seconds: 1));
    expect(last(session), ('fog', null));

    final seen = <Key?>{};
    void look() {
      FocusManager.instance.primaryFocus?.context?.visitAncestorElements((it) {
        seen.add(it.widget.key);
        return true;
      });
    }

    for (var i = 0; i < 6; i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
      look();
    }
    expect(seen, contains(const Key('sky-hour-null')));
    expect(seen, contains(const Key('sky-stay-hour')));
    expect(seen, contains(const Key('ruler-take-back')));
    seen.clear();
    for (var i = 0; i < 4; i++) {
      await key(tester, LogicalKeyboardKey.arrowLeft);
    }
    look();
    expect(seen, contains(const Key('sky-island')));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a weather is called by its name', (tester) async {
    for (final (says, label) in [
      ('Clear', 'Clear'),
      ('clouds', 'Clouds'),
      ('lightning', 'Thunder'),
      ('fog', 'Fog'),
      ('weather', 'Real sky'),
    ]) {
      final session = await page(tester, says: says);
      expect(find.text(label), findsOneWidget, reason: says);
      expect(sent(session), isEmpty, reason: 'nothing goes out unheld');
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('says what the apps are under', () {
    const decree = Decree(sky: RuledSky(kind: SkyKind.rain));
    expect(decree.onApps(12), 'apps are under your sky');
    expect(decree.onApps(1), 'app is under your sky');
  });

  test('every weather is in the font that draws it', () async {
    final font = codePoints(
      await rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
    );
    for (final kanji in ['天', '空', for (final it in SkyKind.values) it.kanji]) {
      expect(font, contains(kanji.runes.single), reason: kanji);
    }
  });

  testWidgets('it fits every screen, with large text too', (tester) async {
    for (final (size, scale, desktop) in [
      (const Size(320, 568), 1.0, false),
      (const Size(360, 640), 2.0, false),
      (const Size(740, 360), 1.3, false),
      (const Size(1280, 720), 1.0, false),
      (const Size(1000, 640), 1.0, true),
      (const Size(1600, 900), 1.6, true),
    ]) {
      final tv = size.width == 1280;
      for (final stands in [
        null,
        {'kind': 'thunder', 'hour': 18.3, 'until': null},
      ]) {
        await page(
          tester,
          size: size,
          scale: scale,
          desktop: desktop,
          tv: tv,
          stands: stands,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        if (!desktop && !tv) {
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        }
        await expectReadable(tester);
        for (final name in [
          'sky-stay-mine',
          stands == null ? 'sky-hold' : 'ruler-take-back',
        ]) {
          await tester.ensureVisible(find.byKey(Key(name)));
          await tester.pumpAndSettle();
        }
        await expectReadable(tester);
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
