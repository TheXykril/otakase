import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/sounds.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/rate_prompt.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final heard = <String>[];
  final sounds = Sounds.instance;

  setUp(() {
    heard.clear();
    sounds.output = (file) async => heard.add(file);
  });
  tearDown(() {
    sounds
      ..on = true
      ..output = null;
  });

  test('every sound has its file, and no file is left over', () {
    final files = {
      for (final file in Directory('assets/sounds').listSync())
        file.uri.pathSegments.last,
    };
    expect(files, {
      for (final sound in Sound.values)
        for (var take = 0; take < sound.takes; take++)
          '${sound.file(take)}.ogg',
    });
  });

  test('off stays off after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final before = Sounds(output: (file) async => heard.add(file))
      ..remember(preferences);
    before.play(Sound.tap);
    expect(heard, ['tap']);
    before
      ..on = false
      ..play(Sound.tap);
    expect(heard, ['tap']);
    expect((Sounds()..remember(preferences)).on, isFalse);
  });

  test('silent while a video has the room', () {
    var over = false;
    sounds.hush(heard, () => !over);
    sounds.play(Sound.tap);
    expect(heard, isEmpty);
    over = true;
    sounds.play(Sound.finish);
    expect(heard, ['finish']);
    over = false;
    sounds
      ..unhush(heard)
      ..play(Sound.tap);
    expect(heard, ['finish', 'tap']);
  });

  test('a device that cannot play goes on without', () async {
    sounds.output = (_) async => throw MissingPluginException();
    sounds.play(Sound.tap);
    await Future<void>.delayed(Duration.zero);
  });

  test('each arrow of a code goes up a step, whichever arrow it is', () {
    for (var count = 1; count <= 4; count++) {
      sounds.tear(count);
    }
    expect(heard, [
      'tear_1', 'note_1', 'tear_2', 'note_2', //
      'tear_3', 'note_3', 'tear_1', 'note_4',
    ]);
  });

  testWidgets('a button taps, unless what it does has its own sound', (
    tester,
  ) async {
    Widget button(VoidCallback action) => MaterialApp(
      home: Center(
        child: FocusBox(onPressed: action, child: const Text('Go')),
      ),
    );
    await tester.pumpWidget(button(() {}));
    await tester.tap(find.text('Go'));
    expect(heard, ['tap']);
    heard.clear();
    await tester.pumpWidget(button(() => sounds.play(Sound.stamp)));
    await tester.tap(find.text('Go'));
    expect(heard, ['stamp']);
  });

  testWidgets('a better score sounds higher, the best one no more', (
    tester,
  ) async {
    var score = 8;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => ScoreDial(
            score: score,
            height: 200,
            isTV: true,
            onPressed: () {},
            onStep: (by) => setState(() => score = scoreAfter(score, by)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(heard, ['note_9', 'note_10']);
  });
}
