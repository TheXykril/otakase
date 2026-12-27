import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/continuation.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/end_screen.dart';
import 'package:otakase/ui/gold.dart';
import 'package:otakase/ui/gold_fire.dart';
import 'package:otakase/ui/next_episodes.dart';

import 'site_fixture.dart';
import 'slow_ticker_test.dart' show asksForPicture;

/// Lets animations run, or not.
Widget page(Widget child, {bool still = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Material(child: child),
  ),
);

UpcomingEpisode airing(int id, Duration left) => UpcomingEpisode(
  Anime(id: id, title: 'Show $id'),
  7,
  DateTime.now().add(left).millisecondsSinceEpoch ~/ 1000,
);

void main() {
  testWidgets('molten gold flows inside a bar and nowhere else', (
    tester,
  ) async {
    await tester.runAsync(MoltenGold.load);
    expect(
      MoltenGold.shader(const Rect.fromLTWH(0, 0, 9, 9), seconds: 1, grain: 9),
      isA<ui.FragmentShader>(),
    );
    setUpView(tester, const Size(200, 100));
    await tester.pumpWidget(
      page(
        const Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: Key('bar'),
            child: GoldBar(.5, height: 10, burning: true),
          ),
        ),
      ),
    );
    Future<ByteData> pixels() async => (await tester.runAsync(() async {
      final bar = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('bar')),
      );
      return (await (await bar.toImage()).toByteData())!;
    }))!;
    Color at(ByteData all, int x) =>
        Color(all.getUint32((5 * 200 + x) * 4) >> 8 | 0xff000000);
    final first = await pixels();
    await tester.pump(const Duration(seconds: 1));
    final later = await pixels();
    for (var x = 2; x < 98; x += 6) {
      final Color(:r, :g, :b) = at(first, x);
      expect(r, greaterThan(.5), reason: 'gold at $x');
      expect(r, greaterThan(g), reason: 'gold at $x');
      expect(g, greaterThan(b), reason: 'gold at $x');
    }
    for (var x = 120; x < 200; x += 10) {
      expect(at(first, x), line, reason: 'nothing at $x');
    }
    expect([
      for (var x = 2; x < 98; x += 6) at(first, x),
    ], isNot([for (var x = 2; x < 98; x += 6) at(later, x)]));
  });

  testWidgets('the last day before an episode burns down', (tester) async {
    final spoken = tester.ensureSemantics();
    await tester.pumpWidget(
      page(
        NextEpisodes(
          episodes: [
            airing(1, const Duration(hours: 6, minutes: 5, seconds: 30)),
            airing(2, const Duration(hours: 7)),
          ],
          onOpen: (_) {},
        ),
      ),
    );
    expect(find.text('Episode 7 · in 6 h 5 min'), findsOneWidget);
    expect(find.text('Episode 7'), findsOneWidget, reason: 'only the first');
    expect(
      tester.widget<GoldBar>(find.byType(GoldBar)).value,
      closeTo(.746, .001),
    );
    expect(find.bySemanticsLabel(RegExp('in 6 h 5 min')), findsOneWidget);
    spoken.dispose();

    await tester.pumpWidget(
      page(
        NextEpisodes(
          episodes: [airing(3, const Duration(hours: 25))],
          onOpen: (_) {},
        ),
      ),
    );
    expect(find.byType(GoldBar), findsNothing);
  });

  testWidgets('the loading mark burns for as long as it takes', (tester) async {
    final spoken = tester.ensureSemantics();
    await tester.pumpWidget(page(const LoadingMark(size: 76)));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    await tester.pump(KageMotion.fireBurn * 3);
    await tester.pump(KageMotion.fireSink);
    expect(await asksForPicture(tester), isTrue);
    expect(find.byType(WorkingLine), findsNothing);

    await tester.pumpWidget(page(const LoadingMark(size: 76), still: true));
    expect(find.byType(WorkingLine), findsOneWidget);
    spoken.dispose();
  });

  testWidgets('gold mends the cover of a finished show', (tester) async {
    for (final cover in ['https://film.invalid/a.jpg', '']) {
      await tester.pumpWidget(
        page(
          EndStamp(
            key: ValueKey(cover),
            info: EndingInfo(title: 'Show 1', cover: cover),
          ),
        ),
      );
      await tester.pump(KageMotion.stamp);
      // Without a cover the seams run over an empty page.
      expect(find.byType(MendedCover), findsOneWidget);
      expect(find.byType(GoldStamp), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
