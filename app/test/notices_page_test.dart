// The page behind the bell: what is new, then the rest of the week.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  testWidgets('a swipe takes one away and Undo brings it back', (tester) async {
    setUpView(tester, const Size(412, 1400));
    final app = await bell();
    await app.discord.handleInbox([
      {'id': 'q', 'kind': 'queue', 'anilist_id': 42, 'title': 'A friend’s tip'},
    ]);
    await openBell(tester, app);
    final snow = find.text('Snow on Home');
    for (final row in [
      snow,
      find.text(shows.first.title),
      find.text('New in Otakase $appVersion'),
      find.text('A friend’s tip'),
    ]) {
      await tester.drag(row, const Offset(-400, 0));
      await settle(tester);
      expect(row, findsNothing);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(row, findsOneWidget);
    }
    // Gone for good, also when the lists are read again.
    await tester.drag(snow, const Offset(400, 0));
    await tester.drag(find.text(shows.first.title), const Offset(400, 0));
    await settle(tester);
    final alerts = EpisodeAlerts(
      app.store.preferences,
      namespace: app.episodeAlerts.namespace,
    );
    expect(alerts.out.map((e) => e.title), isNot(contains(shows.first.title)));
    expect(alerts.tells(shows.first.id, 6), true);
    expect(app.store.preferences.getStringList('Notices.removed'), ['n1']);
    await check(tester);
  });

  testWidgets('Remove all empties the page', (tester) async {
    setUpView(tester, const Size(412, 1400));
    final app = await bell();
    await openBell(tester, app);
    await tester.tap(find.byKey(const Key('notices-remove-all')));
    await settle(tester);
    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.byKey(const Key('notices-remove-all')), findsNothing);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.text('Snow on Home'), findsOneWidget);
    expect(find.text('Severance'), findsOneWidget);
  });

  testWidgets('a remote takes one away and goes on to the next', (
    tester,
  ) async {
    setUpView(tester, const Size(960, 1400));
    final app = await bell();
    await openBell(tester, app, isTV: true);
    expect(find.text('Hold OK on one to remove it.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await settle(tester);
    expect(find.text(shows.first.title), findsNothing);
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      focused.findAncestorWidgetOfExactType<BookTile>() != null ||
          focused.findAncestorWidgetOfExactType<FocusBox>() != null,
      true,
    );
    expect(find.text('Snow on Home'), findsOneWidget);
  });

  test('old and doubled messages from Discord are left out', () async {
    final app = await services(shows.first);
    final now = DateTime.now();
    String before(int days) =>
        now.subtract(Duration(days: days)).toUtc().toIso8601String();
    // As versions before 27.1.0 kept them.
    await app.store.set('DiscordInbox', [
      {
        'id': 'v',
        'kind': 'notice',
        'title': 'Otakase 26.4.0 is out',
        'at': before(1),
      },
      {'id': 'r', 'kind': 'notice', 'title': 'A reply', 'at': before(2)},
      {'id': 'o', 'kind': 'notice', 'title': 'Old reply', 'at': before(40)},
      {'id': 'q', 'kind': 'queue', 'title': 'A tip', 'at': before(40)},
    ]);
    expect([for (final i in app.discord.inbox) i['id']], ['r', 'q']);
    final told = <String>[];
    app.discord.notify = told.add;
    await app.discord.handleInbox([
      {'id': 'w', 'kind': 'notice', 'title': 'Otakase 27.1.0 is out'},
    ]);
    expect(told, isEmpty);
    await app.discord.close();
  });
}
