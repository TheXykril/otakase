// The page behind the bell: what is new, then the rest of the week.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/continuation.dart';
import 'package:otakase/data/discord.dart' show appVersion;
import 'package:otakase/data/episode_alerts.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/notices_page.dart';
import 'package:otakase/ui/theme.dart';

import 'accessibility_test.dart' show check;
import 'goldens/screens_golden_test.dart' show settle;
import 'site_fixture.dart';

int ago(Duration time) =>
    DateTime.now().subtract(time).millisecondsSinceEpoch ~/ 1000;

/// The bell with an anime and a series that came out, a version that just
/// went on, and a few days old things.
Future<AppServices> bell() async {
  final app = await services(shows.first);
  await app.store.preferences.setString(
    'Notices.updated',
    jsonEncode({
      'version': appVersion,
      'notes': '### Added\n\n- **Controls with a seal.** Toggles move it.',
      'at': DateTime.now()
          .subtract(const Duration(hours: 3))
          .millisecondsSinceEpoch,
    }),
  );
  await app.store.preferences.setStringList('Notices.read', ['n1']);
  final series = MediaTitle.fromJson({
    'kind': 'show',
    'trakt': 7,
    'title': 'Severance',
    'fanart': shows[2].banner,
    'poster': shows[2].cover,
  });
  final alerts = app.episodeAlerts;
  void airs(Anime anime, int episode, Duration time) =>
      alerts.watch([UpcomingEpisode(anime, episode, ago(time))], on: true);
  airs(shows[6], 2, const Duration(days: 4));
  airs(shows[7], 9, const Duration(days: 12));
  alerts
    ..markRead()
    ..watch([], on: true, watched: (out) => out.anime?.id == shows[6].id);
  airs(shows.first, 6, const Duration(minutes: 9));
  alerts.watchSeries([
    EpisodeOut.series(series, 2, 1, ago(const Duration(hours: 5))),
  ], watched: (_) => false);
  app.notices.load([
    {
      'id': 'n1',
      'title': 'Snow on Home',
      'text': 'It snows on Home until the new year.',
      'at': DateTime.now()
          .subtract(const Duration(days: 3))
          .millisecondsSinceEpoch,
      'expires': DateTime.now()
          .add(const Duration(days: 9))
          .millisecondsSinceEpoch,
      'action': {'kind': 'link', 'url': 'https://otakase.com'},
    },
  ]);
  return app;
}

Future<void> openBell(
  WidgetTester tester,
  AppServices app, {
  bool isTV = false,
}) async {
  await tester.pumpWidget(
    art(
      MaterialApp(
        theme: buildOtakaseTheme(isTV: isTV),
        builder: (_, child) => AppLayout(isTV: isTV, child: child!),
        home: NoticesPage(services: app, isTV: isTV),
      ),
    ),
  );
  await settle(tester);
}

double top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  readShows();
  setUpAll(loadArt);

  testWidgets('what is new stands first, then the week, then the rest', (
    tester,
  ) async {
    setUpView(tester, const Size(412, 1200));
    final app = await bell();
    await openBell(tester, app);
    final order = [
      'New',
      shows.first.title,
      'New in Otakase $appVersion',
      'Severance',
      'Earlier this week',
      'Snow on Home',
      shows[6].title,
      'Earlier',
      shows[7].title,
    ];
    final places = [for (final text in order) top(tester, text)];
    expect(places, [...places]..sort(), reason: '$order');
    expect(find.text('S2 E1 is out'), findsOneWidget);
    // What was watched since has the stamp in place of Play.
    expect(find.byType(WatchedStamp), findsOneWidget);
    expect(find.byTooltip('Play ${shows[6].title}'), findsNothing);
    expect(find.byTooltip('Play ${shows.first.title}'), findsOneWidget);
    // Seen once, all of it is read.
    expect((app.notices.unread, app.episodeAlerts.unread), (0, 0));
    await check(tester);
  });

  testWidgets('it fits a small phone with large text', (tester) async {
    setUpView(tester, const Size(360, 740));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openBell(tester, await bell());
    expect(tester.takeException(), isNull);
  });
}
