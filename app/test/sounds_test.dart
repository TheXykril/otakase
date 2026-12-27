import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/sounds.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/rate_prompt.dart';
import 'package:otakase/ui/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final heard = <String>[];
  final sounds = Sounds.instance;

  setUp(() {
    heard.clear();
    sounds.output = (file, _) async => heard.add(file);
  });
  tearDown(() {
    sounds
      ..on = true
      ..level = 40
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
    final before = Sounds(output: (file, _) async => heard.add(file))
      ..remember(preferences);
    before.play(Sound.tap);
    expect(heard, ['tap_1']);
    before
      ..on = false
      ..play(Sound.tap);
    expect(heard, ['tap_1']);
    expect((Sounds()..remember(preferences)).on, isFalse);
  });

  test('the loudness turns every sound down and is kept', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final volumes = <double>[];
    final sounds = Sounds(output: (_, volume) async => volumes.add(volume))
      ..remember(preferences);
    for (final level in [100, 50, 0]) {
      sounds
        ..level = level
        ..play(Sound.tap);
    }
    expect(volumes, [Sound.tap.volume, Sound.tap.volume / 4]);
    sounds.level = 25;
    expect((Sounds()..remember(preferences)).level, 25);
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
    expect(heard, ['finish', 'tap_1']);
  });

  test('a device that cannot play goes on without', () async {
    sounds.output = (_, _) async => throw MissingPluginException();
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
    expect(heard.single, startsWith('tap_'));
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

  testWidgets('what a press leads to is what it sounds like', (tester) async {
    late BuildContext page;
    var on = false;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [PageSounds()],
        home: StatefulBuilder(
          builder: (context, setState) {
            page = context;
            return Column(
              children: [
                FocusBox(
                  onPressed: () => Navigator.push(
                    context,
                    OtakaseRoute<void>(builder: (_) => const Text('page')),
                  ),
                  child: const Text('Open'),
                ),
                FocusBox(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => Center(
                      child: FocusBox(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Choose'),
                      ),
                    ),
                  ),
                  child: const Text('Ask'),
                ),
                FocusBox(
                  toggled: on,
                  onPressed: () => setState(() => on = !on),
                  child: const Text('Switch'),
                ),
              ],
            );
          },
        ),
      ),
    );
    Future<void> press(String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    await press('Open');
    Navigator.pop(page);
    await tester.pumpAndSettle();
    await press('Ask');
    await press('Choose');
    await press('Switch');
    await press('Switch');
    expect(heard, ['into', 'back', 'sheet', startsWith('tap_'), 'on', 'off']);
    heard.clear();
    // Nobody pressed anything, so nothing knocks.
    unawaited(
      Navigator.push(
        page,
        OtakaseRoute<void>(builder: (_) => const Text('page')),
      ),
    );
    await tester.pumpAndSettle();
    expect(heard, isEmpty);
  });

  testWidgets('presses in a row are not the same sound', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: FocusBox(onPressed: () {}, child: const Text('Go')),
        ),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Go'));
    }
    expect(heard.toSet(), {'tap_1', 'tap_2', 'tap_3'});
  });

  testWidgets('a remote sets the loudness and hears it', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SoundLevel())),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.text('35%'), findsOneWidget);
    expect(heard, hasLength(1));
    await tester.drag(find.byType(Slider), const Offset(-900, 0));
    await tester.pump();
    expect(find.text('0%'), findsOneWidget);
  });
}
