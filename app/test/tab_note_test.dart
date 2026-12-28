import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/sounds.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/tab_note.dart';

import 'widget_test.dart' as fixture;

void main() {
  void say(WidgetTester tester, TabNote note) =>
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .showSnackBar(note);

  testWidgets('a note comes out of the tabs, which can be pressed under it', (
    tester,
  ) async {
    await fixture.launch(tester, tv: false);
    final bar = tester.getRect(find.byKey(const Key('phone-bottom-bar')));
    say(tester, const TabNote(content: Text('Hello')));
    await tester.pumpAndSettle();
    final words = tester.getRect(find.text('Hello'));
    expect(words.bottom, lessThan(bar.top));
    expect(words.bottom, greaterThan(bar.top - 24));
    await tester.tap(find.text('MORE'));
    await tester.pumpAndSettle();
    expect(find.text('Accounts').hitTestable(), findsWidgets);
    // It leaves by itself, down again.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final tv in [false, true]) {
    testWidgets('${tv ? 'a TV' : 'a page without tabs'} lets a note out of '
        'the edge', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => AppLayout(isTV: tv, child: child!),
          home: const Scaffold(),
        ),
      );
      say(tester, const TabNote(content: Text('Hello')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final rising = tester.getRect(find.text('Hello'));
      await tester.pumpAndSettle();
      final words = tester.getRect(find.text('Hello'));
      expect(words.top, lessThan(rising.top));
      expect(words.bottom, lessThan(600 - (tv ? 27 : 0)));
      expect(words.bottom, greaterThan(540));
      expect(words.center.dx, closeTo(400, 40));
      await tester.fling(find.text('Hello'), const Offset(0, 200), 1200);
      await tester.pumpAndSettle();
      expect(find.text('Hello'), findsNothing);
    });
  }

  testWidgets('the internet going and coming back each have a sound', (
    tester,
  ) async {
    final heard = <String>[];
    Sounds.instance.output = (file, _) async => heard.add(file);
    addTearDown(() => Sounds.instance.output = null);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => AppLayout(isTV: false, child: child!),
        home: const Scaffold(),
      ),
    );
    for (final mark in [TabNote.usual, TabNote.lost, TabNote.found]) {
      say(tester, TabNote(mark: mark, content: Text(mark)));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }
    expect(heard, ['fail', 'on']);
  });

  testWidgets('the button of a note works and closes it', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => AppLayout(isTV: false, child: child!),
        home: const Scaffold(),
      ),
    );
    var pressed = 0;
    say(
      tester,
      TabNote(
        content: const Text('Somebody knocks and has quite a long name'),
        action: SnackBarAction(label: 'Wave', onPressed: () => pressed++),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wave'));
    await tester.pumpAndSettle();
    expect(pressed, 1);
    expect(find.text('Wave'), findsNothing);
  });
}
