// The tour of Home and the notes that turn up once along the way.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/burning_note.dart';
import 'package:otakase/ui/show_page.dart';
import 'package:otakase/ui/tour.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'goldens/screens_golden_test.dart' show framed;
import 'site_fixture.dart';
import 'slow_ticker_test.dart' show asksForPicture;

/// The title of the note on screen, or null.
String? note(WidgetTester tester) {
  final found = find.byType(BurningNote).evaluate();
  return found.isEmpty ? null : (found.single.widget as BurningNote).title;
}

Future<void> open(WidgetTester tester, AppServices app, bool tv) async {
  setUpView(tester, tv ? const Size(1280, 720) : const Size(412, 915));
  await tester.pumpWidget(art(OtakaseApp(services: app, isTV: tv)));
  await wait(tester);
}

/// Home gets the time it takes to load.
Future<void> wait(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> openShow(WidgetTester tester, AppServices app) async {
  unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          OtakaseRoute<void>(
            builder: (_) =>
                ShowPage(services: app, anime: shows.first, isTV: false),
          ),
        ),
  );
  await tester.pumpAndSettle();
}

/// Lets animations run, which [setUpView] turns off.
void moving(WidgetTester tester) =>
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();

/// Where the note at [spot] puts its words, [high] at 300 wide.
NotePlan plan(TypeScreen on, Size size, Rect? spot, double high) => NotePlan.of(
  size: size,
  safe: const EdgeInsets.symmetric(vertical: 24),
  screen: on,
  spot: spot,
  tall: (width) => high * 300 / width,
);

void main() {
  for (final (name, on, size) in [
    ('phone', TypeScreen.phone, const Size(412, 915)),
    ('small phone', TypeScreen.phone, const Size(360, 640)),
    ('phone on its side', TypeScreen.phone, const Size(915, 412)),
    ('TV', TypeScreen.tv, const Size(1600, 900)),
    ('computer', TypeScreen.desktop, const Size(1920, 1080)),
    ('small window', TypeScreen.desktop, const Size(960, 600)),
  ]) {
    test('$name: words, kanji and the thing keep clear of each other', () {
      final screen = Offset.zero & size;
      for (final part in [
        const Size(48, 48),
        const Size(64, 280),
        const Size(180, 56),
        Size(size.width * .8, 72),
        Size(size.width - 8, 290),
      ]) {
        for (final high in [140.0, 260.0, 900.0]) {
          for (var x = 0.0; x <= 1; x += .25) {
            for (var y = 0.0; y <= 1; y += .25) {
              final spot =
                  Offset(
                    4 + (size.width - 8 - part.width) * x,
                    4 + (size.height - 8 - part.height) * y,
                  ) &
                  part;
              final at = plan(on, size, spot, high);
              final about = '$spot, words $high';
              expect(screen.intersect(at.words), at.words, reason: about);
              if (at.lit) {
                expect(at.words.overlaps(spot), isFalse, reason: about);
                expect(at.kanji?.overlaps(spot), isNot(true), reason: about);
              }
              expect(at.kanji?.overlaps(at.words), isNot(true), reason: about);
            }
          }
        }
      }
    });
  }

  testWidgets('fire runs all round the thing', (tester) async {
    setUpView(tester, const Size(412, 915));
    moving(tester);
    const spot = Rect.fromLTWH(20, 400, 64, 280);
    await tester.pumpWidget(
      framed(
        MaterialApp(
          home: Material(
            child: BurningNote(
              kanji: '棚',
              title: 'Title',
              text: 'Text',
              go: 'Next',
              onGo: () {},
              spot: spot,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1300));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 370));
      final root = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('site-render')),
      );
      final (width, pixels) = (await tester.runAsync(() async {
        final image = await root.toImage();
        return (image.width, (await image.toByteData())!);
      }))!;
      final edge = spot.inflate(1), middle = spot.center;
      for (final Offset(:dx, :dy) in [
        for (var x = -16.0; x <= 16; x += 4) ...[
          Offset(middle.dx + x, edge.top),
          Offset(middle.dx + x, edge.bottom),
        ],
        for (var y = -100.0; y <= 100; y += 20) ...[
          Offset(edge.left, middle.dy + y),
          Offset(edge.right, middle.dy + y),
        ],
      ]) {
        final at = (dy.floor() * width + dx.floor()) * 4;
        expect(pixels.getUint8(at), greaterThan(150), reason: 'at $dx, $dy');
        expect(pixels.getUint8(at + 1), greaterThan(90), reason: '$dx, $dy');
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the fire burns down to a glow, and stands still without '
      'animations', (tester) async {
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(home: JumpNote(isTV: false, onDone: () {})),
      );
      await tester.pump(const Duration(seconds: 1));
    }

    setUpView(tester, const Size(915, 412));
    await show();
    expect(await asksForPicture(tester), isFalse);
    await tester.pumpWidget(const SizedBox());

    moving(tester);
    await show();
    expect(await asksForPicture(tester), isTrue);
    await tester.pump(KageMotion.fireBurn);
    await tester.pump(KageMotion.fireSink);
    expect(await asksForPicture(tester), isFalse);
  });

  readShows();
  setUpAll(loadArt);

  testWidgets('the tour names what is on Home, then is over', (tester) async {
    final app = await services(shows.first, signedIn: true);
    await app.store.set('Tour', true);
    await open(tester, app, false);
    final seen = <String?>[];
    for (var i = 0; i < 4; i++) {
      seen.add(note(tester));
      expect(find.text('${i + 1} of 4'), findsOneWidget);
      await press(tester, 'note-next');
    }
    expect(seen, [
      'Continue watching',
      'Your lists',
      'Search and More',
      'This phone is a TV remote',
    ]);
    expect(note(tester), isNull);
    expect(app.store.flag('Tour'), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('it leaves out lists a viewer does not have, and can be '
      'stopped', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final app = AppServices(
      catalog: SiteCatalog(shows.first),
      store: AppStore(await SharedPreferences.getInstance()),
      core: CoreClient(),
    );
    await app.store.bringNotes();
    await app.store.set('Tour', true);
    await open(tester, app, false);
    expect(note(tester), 'Start with any cover');
    expect(find.text('1 of 3'), findsOneWidget);
    await press(tester, 'note-stop');
    expect(note(tester), isNull);
    expect(app.store.flag('Tour'), isFalse);
    // What it did not get to still says what it is when it turns up.
    expect(app.store.noteWaits('continue'), isTrue);
    expect(app.store.noteWaits('lists'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('More, Help & app starts it again', (tester) async {
    final app = await services(shows.first);
    await open(tester, app, false);
    expect(note(tester), isNull);
    await press(tester, 'nav-More');
    final row = find.text('Show me around');
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('more-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // Clear of the bar with the tabs, which floats over the list.
    await Scrollable.ensureVisible(tester.element(row), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await wait(tester);
    expect(note(tester), 'Continue watching');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a TV goes on with OK and stops with Back', (tester) async {
    final app = await services(shows.first, signedIn: true);
    await app.store.set('Tour', true);
    await open(tester, app, true);
    expect(note(tester), 'Continue watching');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(note(tester), 'Your lists');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(note(tester), 'Your lists');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(note(tester), isNull);
    expect(find.byKey(const Key('nav-Home')), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pressing OK again while the page scrolls skips no note', (
    tester,
  ) async {
    final app = await services(shows.first, signedIn: true);
    await app.store.set('Tour', true);
    await open(tester, app, true);
    moving(tester);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 40));
    expect(note(tester), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(note(tester), 'Your lists');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a note in the moment comes once', (tester) async {
    final app = await services(shows.first);
    await app.store.bringNotes();
    // Home has its own to give first.
    await app.store.noteSeen('continue');
    await open(tester, app, false);
    expect(note(tester), isNull);
    await openShow(tester, app);
    expect(note(tester), 'Save it for later');
    expect(find.text('Got it'), findsOneWidget);
    await press(tester, 'note-next');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await openShow(tester, app);
    expect(note(tester), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('who used the app before is shown no notes', (tester) async {
    final app = await services(shows.first, signedIn: true);
    await open(tester, app, false);
    expect(note(tester), isNull);
    await openShow(tester, app);
    expect(note(tester), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the player note goes away by its button', (tester) async {
    setUpView(tester, const Size(915, 412));
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(child: JumpNote(isTV: false, onDone: () => closed++)),
      ),
    );
    expect(note(tester), 'Double tap here');
    await press(tester, 'jump-note-done');
    expect(closed, 1);
  });
}
