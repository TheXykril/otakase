import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/effects.dart';
import 'package:otakase/data/house.dart' show readColor;
import 'package:otakase/ui/finish.dart';
import 'package:otakase/ui/home_blocks.dart';

import 'site_fixture.dart';
import 'vote_test.dart' as vote;
import 'world_test.dart' show close, open, room, said, shut;

final finish = {
  'ink': '#40e0ff',
  'ground': '#102030',
  'effect': readyEffects['Hearts']!.toJson(),
  'words': {'en': 'Come and look', 'lt': 'Ateik ir pažiūrėk'},
};

final inked = find.byWidgetPredicate(
  (widget) => widget is Inked && widget.ink == readColor(finish['ink']),
);

void main() {
  readShows();
  setUpAll(loadArt);

  testWidgets('a message comes in the colours it was sent in', (tester) async {
    final app = await open(tester);
    final text = said('a').replaceFirst(
      '"text":"Hello"',
      '"text":"Hello","finish":${jsonEncode(finish)}',
    );
    app.world.hear(text);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(EffectView), findsOneWidget);
    expect(inked, findsOneWidget);
    await close(tester);
    expect(find.byType(EffectView), findsNothing);
    await shut(tester, app);
  });

  testWidgets('a question comes in the colours it was asked in', (
    tester,
  ) async {
    final app = await vote.open(
      tester,
      asked: {...vote.question(), 'finish': finish},
    );
    expect(inked, findsWidgets);
    await shut(tester, app);
  });

  for (final power in ['message', 'ask', 'festival', 'fireworks']) {
    for (final size in const [Size(360, 640), Size(1280, 800)]) {
      testWidgets('$power can be dressed at ${size.width.round()}', (
        tester,
      ) async {
        await room(
          tester,
          size: size,
          scale: size.width < 400 ? 1.3 : 1,
          desktop: size.width > 400,
        );
        await tester.tap(find.byKey(Key('power-$power')));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        final open = find.byKey(const Key('finish-open'), skipOffstage: false);
        await tester.scrollUntilVisible(
          open,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(open);
        await tester.pump();
        await tester.tap(open);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('color-wheel'), skipOffstage: false),
          findsWidgets,
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 1));
      });
    }
  }
}
