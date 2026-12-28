import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/finish.dart';
import 'package:otakase/data/house.dart';
import 'package:otakase/data/effects.dart';
import 'package:otakase/data/tongues.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/block_sample.dart';
import 'package:otakase/ui/finish.dart';
import 'package:otakase/ui/fireworks.dart';
import 'package:otakase/ui/look_arrival.dart';
import 'package:otakase/ui/ruler_book.dart';
import 'package:otakase/ui/ruler_door.dart';
import 'package:otakase/ui/ruler_pile.dart';

import 'search_test.dart' show codePoints;
import 'site_fixture.dart' show loadArt, readShows;
import 'world_test.dart' show FakeSession, open, shut;

Finder k(String key) => find.byKey(Key(key));

Future<void> pass(WidgetTester tester, [int milliseconds = 900]) async {
  await tester.pump();
  for (var i = 0; i < milliseconds; i += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The whole app with its ruler in it.
Future<(AppServices, _Ruler)> enter(WidgetTester tester) async {
  final app = await open(tester);
  tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  final ruler = _Ruler();
  tester
      .widget<RulerDoor>(find.byType(RulerDoor))
      .onEnter(ruler, const Offset(40, 40));
  await pass(tester, 1600);
  return (app, ruler);
}

/// Its server keeps the arrangement too.
class _Ruler extends FakeSession {
  final houses = <Map<String, Object?>>[];
  Object? refuses;

  @override
  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Object? body,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (!path.endsWith('/house')) {
      return super.request(method, path, body: body, timeout: timeout);
    }
    if (refuses case final refuses?) throw refuses;
    if (method == 'POST') houses.add(body! as Map<String, Object?>);
    return {'house': houses.lastOrNull, 'before': const []};
  }
}

Future<void> book(WidgetTester tester, String leaf) async {
  await tester.tap(k('book-open'));
  await pass(tester);
  await tester.tap(k('contents-$leaf'));
  await pass(tester);
}

Future<void> back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await pass(tester);
}

void main() {
  readShows();
  setUpAll(loadArt);

  testWidgets('a pressed part opens its book, and Back shuts one thing at a '
      'time', (tester) async {
    final (app, _) = await enter(tester);
    expect(find.text('Press any part to change it'), findsOneWidget);
    await tester.tapAt(tester.getCenter(k('spot-continue')));
    await pass(tester);
    expect(find.byType(RulerBook), findsOneWidget);
    for (final leaf in ['姿', '色', '間', '誰', '中']) {
      await tester.ensureVisible(k('leaf-$leaf'));
      await pass(tester, 300);
      await tester.tap(k('leaf-$leaf'));
      await pass(tester);
      expect(tester.takeException(), isNull, reason: leaf);
    }
    await back(tester);
    expect(find.byType(RulerBook), findsNothing);
    await back(tester);
    expect(find.text('Press any part to change it'), findsNothing);
    expect(k('spot-continue'), findsNothing);
    await shut(tester, app);
  });

  testWidgets('a held part is dropped somewhere else', (tester) async {
    final (app, _) = await enter(tester);
    List<String> order() => [
      for (final block in app.world.house.blocks) block.id,
    ];
    final was = order().indexOf('continue');
    final finger = await tester.startGesture(
      tester.getCenter(k('spot-continue')),
    );
    await pass(tester, 400);
    expect(find.byType(RulerPile), findsOneWidget);
    await pass(tester, 600);
    await finger.moveBy(const Offset(8, 60));
    await pass(tester, 300);
    await finger.moveBy(const Offset(0, 60));
    await pass(tester, 300);
    await finger.up();
    await pass(tester);
    expect(order().indexOf('continue'), greaterThan(was));
    expect(find.text('Only you see this'), findsOneWidget);
    await shut(tester, app);
  });

  testWidgets('the page pulled down far enough goes to everybody', (
    tester,
  ) async {
    final (app, ruler) = await enter(tester);
    Future<void> pull(double by) async {
      final finger = await tester.startGesture(const Offset(200, 250));
      for (var i = 0; i < by; i += 12) {
        await finger.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await pass(tester, 300);
    }

    await pull(400);
    expect(ruler.houses, isEmpty, reason: 'nothing was changed');

    await book(tester, '季');
    await tester.tap(k('every-1'));
    await pass(tester);
    await tester.tap(k('book-close'));
    await pass(tester);
    await pull(60);
    expect(ruler.houses, isEmpty, reason: 'not far enough');
    await pull(400);
    expect(ruler.houses, hasLength(1));
    expect(find.byType(LookArrival), findsOneWidget);
    // Around the kanji stands the page as everybody had it, so it is worn
    // again for its picture, and the new one is back before one falls.
    await pass(tester, 100);
    expect(app.world.house.looks, isEmpty);
    await pass(tester, 700);
    expect(app.world.house.looks, isNotEmpty);
    expect(app.world.draft?.looks, isNotEmpty);
    await pass(tester, 5000);
    expect(app.world.preferences.getString('World.draft'), isNull);
    expect(find.byType(LookArrival), findsNothing);
    expect(app.world.house.looks, isNotEmpty);
    // The ruler came out of the editor with it.
    expect(k('book-open'), findsNothing);
    expect(find.text('Press any part to change it'), findsNothing);
    expect(app.world.draft, isNull);

    await tester.tap(find.text('Take it back'));
    await pass(tester);
    expect(ruler.houses, hasLength(2));
    expect(ruler.houses.last['looks'] ?? const [], isEmpty);
    expect(app.world.house.looks, isEmpty);
    await pass(tester, 5000);
    await shut(tester, app);
  });

  testWidgets('the book of the whole app leads to its pages, turns by a swipe '
      'and is pulled up and shut', (tester) async {
    final (app, _) = await enter(tester);
    int leaf() => tester.widget<RulerBook>(find.byType(RulerBook)).leaf;
    double top() => tester.getTopLeft(find.byType(RulerBook)).dy;
    await book(tester, '色');
    expect(leaf(), 3);
    await tester.fling(k('book-head'), const Offset(0, -80), 900);
    await pass(tester);
    final high = top();
    expect(high, lessThan(tester.view.physicalSize.height * .25));
    await tester.fling(k('book-head'), const Offset(0, 80), 900);
    await pass(tester);
    expect(top(), greaterThan(high));
    await back(tester);
    expect(leaf(), 0);
    await tester.fling(k('contents-色'), const Offset(-200, 0), 900);
    await pass(tester);
    expect(leaf(), 1);
    await tester.fling(k('book-head'), const Offset(0, 80), 900);
    await pass(tester);
    expect(find.byType(RulerBook), findsNothing);
    expect(k('book-open'), findsOneWidget);
    await shut(tester, app);
  });

  testWidgets('every new part is shown as it will look, and waits empty for '
      'the ruler only', (tester) async {
    final (app, _) = await enter(tester);
    await tester.tap(k('book-open'));
    await pass(tester);
    await tester.tap(k('end-add'));
    await pass(tester);
    final seen = <String>{};
    for (final leaf in ['棚', '時', '告', '数', '景']) {
      await tester.ensureVisible(k('leaf-$leaf'));
      await pass(tester, 300);
      await tester.tap(k('leaf-$leaf'));
      await pass(tester);
      for (var i = 0; i < 12; i++) {
        for (final sample in tester.widgetList<BlockSample>(
          find.byType(BlockSample),
        )) {
          seen.add(sample.kind);
        }
        expect(tester.takeException(), isNull, reason: leaf);
        if (leaf == '景' && k('kind-words').evaluate().isNotEmpty) break;
        await tester.drag(find.byType(RulerBook), const Offset(0, -200));
        await pass(tester, 200);
      }
    }
    expect(seen, containsAll(['shelf', 'lists', 'countdown', 'note', 'goal']));
    await tester.ensureVisible(k('kind-words'));
    await pass(tester, 300);
    await tester.tap(k('kind-words'));
    await pass(tester);
    expect(find.text('Your words stand here'), findsOneWidget);
    expect(
      app.world.house.blocks.firstWhere((b) => b.kind == 'words').options,
      isEmpty,
    );
    await tester.tap(k('book-close'));
    await pass(tester);
    await shut(tester, app);
  });

  testWidgets('what could not be sent stays, and says why', (tester) async {
    final (app, ruler) = await enter(tester);
    await book(tester, '花');
    await tester.tap(k('ready-Whole blossoms'));
    await pass(tester);
    ruler.refuses = StateError('no');
    await tester.tap(find.text('Send'));
    await pass(tester, 2000);
    expect(find.byType(LookArrival), findsNothing);
    expect(find.text('Only you see this'), findsOneWidget);
    expect(ruler.houses, isEmpty);
    await shut(tester, app);
  });

  test('every kanji of the editor is in the font that draws it', () async {
    final covered = codePoints(
      await rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
    );
    final files = [
      for (final name in ['blocks', 'effects', 'ready_looks'])
        File('lib/data/$name.dart'),
      for (final file in Directory('lib/ui').listSync().whereType<File>())
        if (file.path.contains('/ruler_')) file,
    ];
    final asked = {
      for (final file in files)
        for (final rune in file.readAsStringSync().runes)
          if (rune >= 0x4e00 && rune <= 0x9fff) rune,
    };
    expect(asked.length, greaterThan(50));
    expect(String.fromCharCodes(asked.difference(covered.toSet())), isEmpty);
  });

  test('a finish survives the way to the server and back', () {
    expect(Finish.plain.toJson(), isEmpty);
    final finish = Finish(
      ground: const Color.fromARGB(255, 16, 32, 48),
      ink: const Color.fromARGB(255, 64, 224, 255),
      colors: const [Color.fromARGB(255, 255, 0, 0)],
      effect: readyEffects.values.first,
      words: const Said({'en': 'Look up', 'lt': 'Žiūrėk aukštyn'}),
    );
    final heard = Finish.read(finish.toJson());
    expect(heard.toJson(), finish.toJson());
    expect(heard.empty, isFalse);
    expect(Finish.read('junk').empty, isTrue);
    expect(Finish.read({'ground': 7, 'effect': 1}).empty, isTrue);
    expect(firesOf(heard.colors).single[1], heard.colors.single);
    expect(firesOf(const []), hasLength(4));
  });

  testWidgets('its fields change one thing and give it back', (tester) async {
    var finish = Finish.plain;
    final tongues = Tongues(
      (texts) async => [
        for (final t in texts) Said({'en': t, 'lt': 'LT $t'}),
      ],
    );
    addTearDown(tongues.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (context, set) => SingleChildScrollView(
              child: FinishFields(
                finish,
                parts: FinishPart.values.toSet(),
                tongues: tongues,
                ink: 'Light',
                usualColors: const [Colors.red],
                onChanged: (value) => set(() => finish = value),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(TextField), findsNothing);
    await tester.tap(k('finish-open'));
    await pass(tester);
    await tester.enterText(find.byType(TextField).first, 'Look up');
    await pass(tester, 1500);
    expect(finish.words.by, {'en': 'Look up', 'lt': 'LT Look up'});
    final effect = readyEffects.keys.first;
    await tester.ensureVisible(k('pick-$effect'));
    await tester.tap(k('pick-$effect'));
    await pass(tester);
    expect(finish.effect?.name, effect);
    await tester.drag(k('pick-$effect'), const Offset(300, 0));
    await pass(tester);
    await tester.tap(find.text('Nothing'));
    await pass(tester);
    expect(finish.effect, isNull);
    await tester.ensureVisible(k('finish-plain'));
    await tester.tap(k('finish-plain'));
    await pass(tester);
    expect(finish.empty, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
