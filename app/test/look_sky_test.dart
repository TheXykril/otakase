import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/sky.dart';
import 'package:otakase/data/world.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/look_sky.dart';
import 'package:otakase/ui/look_stage.dart';
import 'package:otakase/ui/look_winter.dart';
import 'package:otakase/ui/tab_note.dart';

import 'accessibility_test.dart' show expectReadable;
import 'looks_test.dart' show days, hour;
import 'site_fixture.dart';
import 'world_test.dart' show nowhere, said;

const phone = Size(412, 915), wide = Size(1280, 720);

Map<String, Object?> sky(SkyKind? kind, {double? at}) => {
  'kind': kind?.name,
  'hour': at,
  'until': null,
};

Future<AppServices> home(
  WidgetTester tester, {
  Object? sky,
  String? look,
  bool tv = false,
}) async {
  setUpView(tester, tv ? wide : phone);
  final app = await services(shows.first);
  app.world = World(app.store.preferences, connect: nowhere)
    ..hear(
      said(null, looks: [if (look != null) days(look, -hour, hour)], sky: sky),
    );
  await tester.pumpWidget(art(OtakaseApp(services: app, isTV: tv)));
  await tester.pumpAndSettle();
  return app;
}

Future<void> leave(WidgetTester tester, AppServices app) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  app.outside.dispose();
  app.world.dispose();
}

LookStageState stageOf(WidgetTester tester) =>
    tester.state(find.byType(LookStage));

Scenery sceneryOf(WidgetTester tester) =>
    Scenery.of(tester.element(find.byType(LookFall)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);

  for (final (look, tv, lies) in [
    ('winter', false, true),
    ('summer', false, false),
    ('winter', true, false),
  ]) {
    testWidgets(
      'a note comes up behind what lies on the tabs in $look, tv: $tv',
      (tester) async {
        final app = await home(tester, look: look, tv: tv);
        ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
            .showSnackBar(const TabNote(content: Text('Hello')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<CustomPaint>(find.byKey(const Key('before-note')))
              .foregroundPainter,
          lies ? isNotNull : isNull,
        );
        await leave(tester, app);
      },
    );
  }

  testWidgets('the page is plain while no sky is known', (tester) async {
    final app = await home(tester);
    final scenery = sceneryOf(tester);
    expect(scenery.back, isNull);
    expect(scenery.falling, isNull);
    expect(scenery.lying, isNull);
    await leave(tester, app);
  });

  for (final kind in SkyKind.values) {
    testWidgets('reads well in ${kind.label.toLowerCase()}', (tester) async {
      for (final tv in [false, true]) {
        for (final at in [2.0, skyDawn, 9.0, skyNoon, 15.0, skyDusk]) {
          final app = await home(
            tester,
            sky: sky(kind, at: at),
            tv: tv,
          );
          for (final tab in [
            'Home',
            if (at == skyDusk) ...['Search', 'More'],
          ]) {
            await tester.tap(find.byKey(ValueKey('nav-$tab')));
            await tester.pumpAndSettle();
            await expectReadable(
              tester,
              specks: .2,
              bar: tv ? null : find.byKey(const Key('phone-bottom-bar')),
            );
          }
          await leave(tester, app);
        }
      }
    });
  }

  testWidgets('weather goes over a look only where something falls', (
    tester,
  ) async {
    final app = await home(tester, look: 'winter', sky: sky(null, at: 12));
    Object? falling() => sceneryOf(tester).falling;
    expect(sceneryOf(tester).back, isA<WinterScene>());
    expect(falling(), isA<WinterScene>(), reason: 'a dry sky changes nothing');

    Future<void> hear(SkyKind kind) async {
      app.world.hear(
        said(null, looks: [days('winter', -hour, hour)], sky: sky(kind)),
      );
      await tester.pumpAndSettle();
    }

    await hear(SkyKind.rain);
    expect(sceneryOf(tester).back, isA<WinterScene>());
    expect(falling(), isA<PrintScene>());
    await hear(SkyKind.clear);
    expect(falling(), isNull, reason: 'the ruler wants a dry sky');
    expect(sceneryOf(tester).lying, isA<WinterScene>());
    await leave(tester, app);
  });

  testWidgets('rain knows where the cards are', (tester) async {
    final app = await home(tester, sky: sky(SkyKind.rain, at: 21));
    final page = stageOf(tester).page(phone, cards: true);
    final card = tester.getRect(find.byKey(const Key('resume-card')));
    expect(page.cards.map((c) => c.edge.outerRect), contains(card));
    expect(
      page.bar!.edge.outerRect,
      tester.getRect(find.byKey(const Key('phone-bottom-bar'))),
    );
    expect(page.cards.length, greaterThan(2));

    await tester.tap(find.byKey(const ValueKey('nav-More')));
    await tester.pumpAndSettle();
    final more = stageOf(tester).page(phone, cards: true);
    expect(more.cards, isEmpty, reason: 'Home is not on screen');
    expect(more.bar, isNotNull);
    await leave(tester, app);
  });

  testWidgets('lightning flickers once and is gone', (tester) async {
    final app = await home(tester, sky: sky(SkyKind.thunder, at: 21));
    final bolt = find.descendant(
      of: find.byType(LookBolt),
      matching: find.byType(CustomPaint),
    );
    void strike() => app.world.hear('{"t":"strike","at":1}');
    Future<List<double>> light() async {
      final seen = <double>[];
      for (var i = 0; i < 9; i++) {
        seen.add(stageOf(tester).bolt.light);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 100));
      return seen;
    }

    int brighter(List<double> light) => [
      for (var i = 1; i < light.length; i++)
        if (light[i] > light[i - 1]) i,
    ].length;

    strike();
    await tester.pump();
    expect(bolt, findsOneWidget);
    expect(brighter(await light()), 0, reason: 'less motion is asked for');
    expect(bolt, findsNothing);

    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    strike();
    await tester.pump();
    final number = stageOf(tester).bolt.seed;
    strike();
    expect(stageOf(tester).bolt.seed, number, reason: 'too soon after it');
    expect(brighter(await light()), lessThanOrEqualTo(2));
    expect(bolt, findsNothing);
    await leave(tester, app);
  });
}
