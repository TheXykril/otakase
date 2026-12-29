import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/outside.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/settings.dart';
import 'package:otakase/ui/sky_town.dart';
import 'package:otakase/ui/theme.dart';

import 'site_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);

  late List<Uri> asked;
  late bool answers;

  http.Response say(Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

  Future<AppServices> open(
    WidgetTester tester,
    Widget Function(AppServices) page, {
    bool tv = false,
  }) async {
    setUpView(tester, tv ? const Size(1280, 720) : const Size(360, 740));
    asked = [];
    answers = true;
    final app = await services(shows.first);
    app.outside = Outside(
      app.store.preferences,
      app.world,
      hosts: ['https://account'],
      client: MockClient((request) async {
        asked.add(request.url);
        if (!answers) return http.Response('no', 500);
        return switch (request.url.path) {
          '/v1/sky/towns' => say({
            'towns': [
              if (request.url.queryParameters['name'] != 'Nowhere') ...[
                {
                  'name': 'Kaunas',
                  'land': 'Kauno apskritis, Lithuania',
                  'at': [55, 24],
                },
                {
                  'name': 'Kaunata',
                  'land': 'Latvia',
                  'at': [56.5, 27.5],
                },
              ],
            ],
          }),
          _ => say({
            'at': [54.5, 25.5],
            'place': 'Vilnius',
            'sky': {'kind': 'rain', 'much': .5, 'cloud': 1, 'wind': 3},
          }),
        };
      }),
    );
    await tester.pumpWidget(
      art(
        AppLayout(
          isTV: tv,
          child: MaterialApp(
            theme: buildOtakaseTheme(isTV: tv),
            home: page(app),
          ),
        ),
      ),
    );
    await app.outside.refresh();
    await tester.pumpAndSettle();
    return app;
  }

  Finder row(String title) =>
      find.byWidgetPredicate((w) => w is AppRow && w.title == title);

  for (final tv in [false, true]) {
    testWidgets('Settings turn the sky outside off and on, tv: $tv', (
      tester,
    ) async {
      final app = await open(
        tester,
        (s) => SettingsPage(services: s, isTV: tv, section: 'Look & sound'),
        tv: tv,
      );
      expect(tester.widget<AppRow>(row('Your town')).value, 'Vilnius');
      expect(app.outside.now, isNotNull);

      await tester.tap(row('Sky outside'));
      await tester.pumpAndSettle();
      expect(app.outside.now, isNull);
      expect(tester.widget<AppRow>(row('Sky outside')).toggle, isFalse);
      // Without the sky there is no town to pick.
      expect(row('Your town'), findsNothing);

      await tester.tap(row('Sky outside'));
      await tester.pumpAndSettle();
      expect(app.outside.now, isNotNull);
      expect(tester.takeException(), isNull);
      app.outside.dispose();
    });

    testWidgets('a town is typed in and taken back, tv: $tv', (tester) async {
      final app = await open(
        tester,
        (s) => SettingsPage(services: s, isTV: tv, section: 'Look & sound'),
        tv: tv,
      );
      await tester.tap(row('Your town'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AppRow>(find.byKey(const Key('town-connection'))).value,
        'Vilnius',
      );
      expect(find.textContaining(weatherSource), findsWidgets);

      // On a TV the box takes no letters before it is pressed.
      await tester.tap(find.byKey(const Key('town-name')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('town-name')), 'Kau');
      await tester.pump(KageMotion.typing);
      await tester.pumpAndSettle();
      expect(asked.last.queryParameters, {'name': 'Kau'});
      await tester.ensureVisible(row('Kaunas'));
      await tester.tap(row('Kaunas'));
      await tester.pumpAndSettle();
      // Back in Settings, with the weather of that place.
      expect(find.byType(SkyTownPage), findsNothing);
      expect(tester.widget<AppRow>(row('Your town')).value, 'Kaunas');
      expect(asked.last.queryParameters, {'at': '55.0,24.0'});

      await tester.tap(row('Your town'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('town-connection')));
      await tester.pumpAndSettle();
      expect(app.outside.town, isNull);
      expect(tester.widget<AppRow>(row('Your town')).value, 'Vilnius');
      expect(tester.takeException(), isNull);
      app.outside.dispose();
    });
  }

  testWidgets('says when a town is not there, or could not be looked for', (
    tester,
  ) async {
    final app = await open(
      tester,
      (s) => SkyTownPage(services: s, isTV: false),
    );
    Future<void> type(String name) async {
      await tester.enterText(find.byKey(const Key('town-name')), name);
      await tester.pump(KageMotion.typing);
      await tester.pumpAndSettle();
    }

    await type('Nowhere');
    expect(find.text('No town by that name.'), findsOneWidget);
    answers = false;
    await type('Kau');
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    // One letter is not looked for.
    final before = asked.length;
    await type('K');
    expect(asked, hasLength(before));
    expect(find.textContaining('could not be loaded'), findsNothing);
    app.outside.dispose();
  });
}
