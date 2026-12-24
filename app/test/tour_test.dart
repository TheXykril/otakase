// The tour of Home and the notes that turn up once along the way.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/paper_note.dart';
import 'package:otakase/ui/show_page.dart';
import 'package:otakase/ui/tour.dart';

import 'site_fixture.dart';

/// The title of the note on screen, or null.
String? note(WidgetTester tester) {
  final found = find.byType(PaperNote).evaluate();
  return found.isEmpty ? null : (found.single.widget as PaperNote).title;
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

void main() {
  for (final side in NoteSide.values) {
    testWidgets('a note and its pointer on the ${side.name} are one piece', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: PaperNote(
              kanji: '続',
              title: 'Title',
              text: 'Text',
              footer: const SizedBox(),
              side: side,
            ),
          ),
        ),
      );
      final paper = find
          .descendant(
            of: find.byType(PaperNote),
            matching: find.byType(CustomPaint),
          )
          .first;
      final size = tester.getSize(paper);
      expect(
        paper,
        paints
          ..shadow()
          ..path(
            color: sealPaper,
            includes: [
              // From the tip of the pointer into the paper.
              for (var inward = 1.0; inward < 20; inward += .5)
                switch (side) {
                  NoteSide.top => Offset(size.width / 2, inward),
                  NoteSide.bottom => Offset(
                    size.width / 2,
                    size.height - inward,
                  ),
                  NoteSide.right => Offset(
                    size.width - inward,
                    size.height / 2,
                  ),
                },
            ],
          ),
      );
    });
  }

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
    final app = await services(shows.first);
    await app.store.bringNotes();
    await app.store.set('Tour', true);
    await open(tester, app, false);
    expect(note(tester), 'Continue watching');
    expect(find.text('1 of 3'), findsOneWidget);
    await press(tester, 'note-stop');
    expect(note(tester), isNull);
    expect(app.store.flag('Tour'), isFalse);
    // What it did not get to still says what it is when it turns up.
    expect(app.store.noteWaits('continue'), isFalse);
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
