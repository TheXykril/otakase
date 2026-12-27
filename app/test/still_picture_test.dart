// A paused picture is covered before it burns in, and comes back at a touch.
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/player/still_picture.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/gold_things.dart';
import 'package:otakase/ui/liquid_gold.dart';
import 'package:otakase/ui/still_cover.dart';

import 'search_test.dart' show codePoints;
import 'site_fixture.dart';

void main() {
  readShows();
  setUpAll(loadArt);
  setUp(() => FireflyPause.tallest = 720);

  var stands = true;
  late StillPicture picture;
  late FocusNode surface;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 720),
    bool tv = true,
    double text = 1,
    bool moves = false,
    String title = 'Shows',
  }) async {
    stands = true;
    setUpView(tester, size);
    if (moves) {
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    }
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    picture = StillPicture(still: () => stands);
    surface = FocusNode();
    await tester.pumpWidget(
      AppLayout(
        isTV: tv,
        child: MaterialApp(
          home: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: TextButton(
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('Next'),
                ),
              ),
              Focus(focusNode: surface, child: const SizedBox()),
              StillCover(
                picture: picture,
                words: () => (title: title, line: 'Episode 5, paused at 12:34'),
                isTV: tv,
                onWake: picture.wake,
                focus: surface,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    picture.dispose();
    surface.dispose();
  }

  testWidgets('it takes two minutes without a touch', (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 100));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump(const Duration(seconds: 100));
    expect(find.byType(GoldenPause), findsNothing);
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(find.text('Episode 5, paused at 12:34'), findsOneWidget);
    stands = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.byType(GoldenPause), findsNothing);
    await tester.pump(const Duration(minutes: 5));
    expect(picture.covered, isFalse);
    await close(tester);
  });

  testWidgets('it has the keys, and gives them back', (tester) async {
    await open(tester);
    final next = FocusManager.instance.primaryFocus;
    expect(next, isNot(surface));
    await tester.pump(StillPicture.after);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus!.debugLabel, 'Covered picture');
    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    expect(find.byType(GoldenPause), findsNothing);
    expect(FocusManager.instance.primaryFocus, next);
    await close(tester);
  });

  testWidgets('nothing is lit in one place for long', (tester) async {
    for (final (size, tv, text) in [
      (const Size(1280, 720), true, 1.0),
      (const Size(960, 600), true, 1.5),
      (const Size(780, 360), false, 1.0),
      (const Size(360, 740), false, 2.0),
    ]) {
      await open(
        tester,
        size: size,
        tv: tv,
        text: text,
        title: 'The Apothecary Diaries Season 3, the longest name there is',
      );
      await tester.pump(StillPicture.after);
      await tester.pump();
      Rect? last;
      final seen = <Rect>{};
      for (var minute = 0; minute < 12; minute++) {
        final kanji = tester.getRect(find.text('間'));
        for (final words in ['間', 'Episode 5, paused at 12:34']) {
          final box = tester.getRect(find.text(words));
          expect(
            (Offset.zero & size).expandToInclude(box),
            Offset.zero & size,
            reason: '$words at $size',
          );
        }
        // Large text leaves too little room for that.
        if (last != null && text == 1) {
          expect(kanji.overlaps(last), isFalse, reason: '$size');
        }
        last = kanji;
        seen.add(kanji);
        await tester.pump(GoldenPause.stay);
        await tester.pump();
      }
      expect(seen, hasLength(12));
      expect(tester.takeException(), isNull);
      await close(tester);
    }
  });

  testWidgets('the words fade out before they move', (tester) async {
    FireflyPause.tallest = 0;
    await open(tester, moves: true);
    await tester.pump(StillPicture.after);
    await tester.pump(KageMotion.arrive);
    double lit() => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text('Shows'),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    final first = tester.getRect(find.text('Shows'));
    await tester.pump(GoldenPause.stay);
    await tester.pump(KageMotion.arrive * .9);
    expect(tester.getRect(find.text('Shows')), first);
    expect(lit(), lessThan(.2));
    await tester.pump(KageMotion.arrive * .2);
    await tester.pump(KageMotion.arrive);
    await tester.pump(KageMotion.arrive);
    expect(tester.getRect(find.text('Shows')), isNot(first));
    expect(lit(), 1);
    await close(tester);
  });

  testWidgets('fireflies draw, and the words come and go', (tester) async {
    await open(tester, moves: true);
    await tester.pump(StillPicture.after);
    await tester.pump();
    expect(find.byType(GoldenPause), findsNothing);
    final words = find.text('Episode 5, paused at 12:34');
    double lit() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(of: words, matching: find.byType(AnimatedOpacity)),
        )
        .opacity;
    final places = <Rect>[];
    for (var round = 0; round < 3; round++) {
      final steps = [
        for (var i = 0; i * .4 < GoldDrawing.every; i++)
          await () async {
            await tester.pump(const Duration(milliseconds: 400));
            return lit();
          }(),
      ];
      expect(steps.first, 0);
      expect(
        steps.where((lit) => lit == 1),
        hasLength(inInclusiveRange(9, 13)),
      );
      expect(steps.last, 0);
      places.add(tester.getRect(words));
    }
    expect(places.toSet(), hasLength(3));
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    await tester.pump(KageMotion.arrive);
    await tester.pump();
    expect(find.byType(FireflyPause), findsNothing);
    await close(tester);
  });

  test('gold and words fit on every screen, away from each other', () {
    for (final (screen, words, margin) in [
      (const Size(1280, 720), const Size(440, 120), 40.0),
      (const Size(960, 600), const Size(440, 180), 40.0),
      (const Size(780, 360), const Size(280, 84), 24.0),
      (const Size(360, 740), const Size(280, 168), 24.0),
    ]) {
      final seen = <Offset>{};
      for (var round = 0; round < 40; round++) {
        final thing = round == 39 ? goldSeal : goldThing(round, 3);
        final place = goldPlace(
          thing,
          round,
          screen,
          words: words,
          margin: margin,
        );
        final gold =
            thing.bounds.topLeft * place.scale + place.shift &
            thing.bounds.size * place.scale;
        final inside = (Offset.zero & screen).deflate(margin - .01);
        expect(inside.expandToInclude(gold), inside, reason: '$screen $round');
        expect(inside.expandToInclude(place.words), inside);
        expect(gold.overlaps(place.words), isFalse);
        expect(gold.shortestSide, greaterThan(screen.shortestSide * .2));
        seen.add(gold.topLeft);
      }
      expect(seen, hasLength(40), reason: '$screen');
    }
  });

  test('the seal is rare and never first', () {
    var seals = 0;
    for (var luck = 0; luck < 200; luck++) {
      expect(goldThing(0, luck), isNot(goldSeal));
      for (var round = 1; round <= 20; round++) {
        if (goldThing(round, luck * 5003) == goldSeal) seals++;
      }
    }
    expect(seals, inInclusiveRange(120, 280));
  });

  testWidgets('a slow device draws smaller, then only the kanji', (
    tester,
  ) async {
    await open(tester, moves: true);
    await tester.pump(StillPicture.after);
    await tester.pump();
    Future<void> frames(int milliseconds) async {
      await tester.pump(const Duration(seconds: 4));
      SchedulerBinding.instance.platformDispatcher.onReportTimings!([
        for (var i = 0; i < 72; i++)
          FrameTiming(
            vsyncStart: 0,
            buildStart: 0,
            buildFinish: 0,
            rasterStart: 0,
            rasterFinish: milliseconds * 1000,
            rasterFinishWallTime: 0,
          ),
      ]);
      await tester.pump();
    }

    await frames(15);
    expect(FireflyPause.tallest, 720);
    await frames(60);
    expect(FireflyPause.tallest, 400);
    expect(find.byType(FireflyPause), findsOneWidget);
    await frames(60);
    expect(find.byType(FireflyPause), findsNothing);
    expect(find.text('間'), findsOneWidget);
    await close(tester);
  });

  test('its kanji is in the font', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(
      codePoints(await rootBundle.load('assets/fonts/NotoSerifJP.ttf')),
      contains('間'.runes.single),
    );
  });
}
