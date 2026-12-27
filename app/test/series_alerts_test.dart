// New episodes of series: from the Trakt calendar to the bell, and one card
// after the other on a TV.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/episode_alerts.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/host.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/episode_out.dart';
import 'package:otakase/ui/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'goldens/screens_golden_test.dart' show settle;
import 'site_fixture.dart';

void main() {
  readShows();
  setUpAll(loadArt);

  test('Trakt is asked for them now and then, with alerts on', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final asked = <String>[];
    final client = MockClient((r) async {
      asked.add(r.url.path);
      final at = DateTime.now().toUtc();
      return http.Response(
        jsonEncode([
          for (final (n, hours) in [(1, -1), (2, 160)])
            {
              'first_aired': at.add(Duration(hours: hours)).toIso8601String(),
              'show': {
                'title': 'Severance',
                'ids': {'trakt': 7},
              },
              'episode': {'season': 2, 'number': n},
            },
        ]),
        200,
      );
    });
    final storage = MemoryTokens();
    await storage.write(
      traktTokenKey,
      jsonEncode({
        'access_token': 'token',
        'refresh_token': 'again',
        'expires_at': 1 << 40,
      }),
    );
    final app = AppServices(
      catalog: Catalog(client: client),
      store: AppStore(await SharedPreferences.getInstance()),
      core: CoreClient(),
      auth: AuthService(storage: storage),
    );
    await app.trakt.load();
    expect(app.trakt.signedIn, isTrue);
    bool calendar(String path) => path.contains('/calendars/my/shows/');

    await app.lookForSeries();
    expect(asked.where(calendar), isEmpty, reason: 'Nobody asked for alerts.');
    await app.store.set('Content', 'both');
    await app.store.set('EpisodeAlerts', true);
    await app.lookForSeries();
    await app.lookForSeries();
    expect(asked.where(calendar), hasLength(1));
    expect(app.episodeAlerts.fresh.single.words, 'S2 E1 is out');
  });

  testWidgets('a TV shows one card after the other', (tester) async {
    setUpView(tester, const Size(1280, 720));
    Host.tv = true;
    addTearDown(() => Host.tv = false);
    final app = await services(shows.first);
    await tester.pumpWidget(art(OtakaseApp(services: app, isTV: true)));
    await settle(tester);
    app.episodeAlerts.show!(EpisodeOut(shows[0], 6, 0));
    app.episodeAlerts.show!(EpisodeOut(shows[1], 2, 0));
    String? told() =>
        tester.widgetList<EpisodeOutCard>(find.byType(EpisodeOutCard)).map((c) {
          return c.out.title;
        }).singleOrNull;
    await tester.pump();
    expect(told(), shows[0].title);
    await tester.pump(KageMotion.told);
    await tester.pump(const Duration(milliseconds: 100));
    expect(told(), shows[1].title);
    await tester.pump(KageMotion.told);
    await tester.pump(const Duration(milliseconds: 100));
    expect(told(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
