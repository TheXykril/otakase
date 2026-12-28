// The phone's pages for screens: the ones there are, one that plays, one that
// plays nothing, and adding one.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/cast/screens.dart';
import 'package:otakase/data/evening.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/tv_install.dart';
import 'package:otakase/data/tv_remote.dart';
import 'package:otakase/player/cast_session.dart';
import 'package:otakase/ui/add_tv_page.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/movies_pages.dart';
import 'package:otakase/ui/screens_page.dart';
import 'package:otakase/ui/show_page.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/tv_page.dart';

import 'cast_fixture.dart' show CastCore;
import 'cast_page_test.dart' show key, settle, shown;
import 'site_fixture.dart' show art, loadArt, readShows, setUpView, shows;
import 'tv_fixture.dart';

late HomeRemote remote;
late HomeServices app;
late CastCore core;

HomeLink get link => app.remoteLink.value! as HomeLink;
Anime get show => shows.first;
Anime get other => shows[1];

Future<List<Dish>> dishes(_, {bool ongoing = false}) async => [
  Dish.ofAnime(show, 6, position: 760, length: 1440),
  Dish.ofAnime(other, 2),
];

/// Opens [page] over a first page, in a home where the living room's TV does
/// [living], the computer nothing, and the bedroom's TV is off.
Future<void> open(
  WidgetTester tester,
  Widget Function()? page, {
  Json living = idle,
  List<TVDevice>? paired,
  double width = 412,
}) async {
  setUpView(tester, Size(width, 915));
  remote = HomeRemote({
    livingRoom: living,
    desk: {...idle, 'computer': true},
    bedroom: null,
  }, paired: paired);
  core = CastCore();
  app = await homeServices(remote, show, core: core);
  await tester.pumpWidget(
    art(
      MaterialApp(
        theme: buildOtakaseTheme(isTV: false),
        builder: (_, child) => AppLayout(isTV: false, child: child!),
        home: const Scaffold(body: Text('First')),
      ),
    ),
  );
  if (page != null) await push(tester, page());
}

Object? answer;
Future<void> push(WidgetTester tester, Widget page) async {
  answer = null;
  unawaited(
    Navigator.push(
      tester.element(find.byType(Scaffold).last),
      MaterialPageRoute<Object?>(builder: (_) => page),
    ).then((value) => answer = value),
  );
  await settle(tester);
}

Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pump();
  await tester.tap(key(name));
  await settle(tester);
}

Future<void> end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await app.casting.value?.close();
  await app.remoteLink.value?.close();
  await tester.pump(const Duration(seconds: 6));
}

Finder within(String name, String text) =>
    find.descendant(of: key(name), matching: find.text(text));

void main() {
  readShows();
  setUpAll(loadArt);
  setUp(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('otakase/device'),
          (_) async => null,
        ),
  );

  testWidgets('every screen says what it does', (tester) async {
    await open(
      tester,
      () => ScreensPage(
        services: app,
        findTVs: () async => [screenAt('tv9', 'Kitchen tablet')],
      ),
    );
    expect(within('screen-tv-tv1', 'Nothing playing'), findsOneWidget);
    expect(within('screen-tv-tv2', 'Nothing playing'), findsOneWidget);
    expect(
      within('screen-tv-tv3', 'Off, or Otakase is closed'),
      findsOneWidget,
    );
    expect(within('screen-new-tv9', 'Kitchen tablet'), findsOneWidget);
    expect(shown('screen-cast-chromecast:abc'), isTrue);
    IconData? icon(String name) => tester
        .widgetList<Icon>(
          find.descendant(of: key(name), matching: find.byType(Icon)),
        )
        .first
        .icon;
    expect(icon('screen-tv-tv1'), LucideIcons.tv);
    expect(icon('screen-tv-tv2'), LucideIcons.monitor);
    await end(tester);
  });

  testWidgets('a TV without Otakase can get it right there', (tester) async {
    await open(
      tester,
      () => ScreensPage(
        services: app,
        findTVs: () async => [screenAt('tv9', 'Kitchen tablet')],
        findBare: () async => [
          for (final (name, host, old) in [
            ('Bedroom', '192.168.1.77', false),
            ('Attic', '192.168.1.78', true),
            ('Kitchen', screenAt('tv9', '').host, false),
            ('Living room', livingRoom.host, false),
          ])
            HomeTV.fromJson({
              'kind': 'samsung',
              'name': name,
              'address': host,
              'too_old': old,
            }),
        ],
      ),
    );
    expect(
      within('screen-bare-192.168.1.77', 'Press to put Otakase on it'),
      findsOneWidget,
    );
    expect(
      find.text('Press to put Otakase on it'),
      findsOneWidget,
      reason: 'the others have it, or are too old for it',
    );
    await tap(tester, 'screen-bare-192.168.1.77');
    expect(find.text('Put Otakase on this TV?'), findsOneWidget);
    expect(find.text('Bedroom'), findsOneWidget);
    await end(tester);
  });

  testWidgets('what plays leads the page and is paused there', (tester) async {
    await open(
      tester,
      () => ScreensPage(services: app, findTVs: () async => []),
    );
    app.controlTV(livingRoom);
    link.says(playingOf(other, 7));
    await settle(tester);
    expect(find.text('${other.title}, episode 7'), findsOneWidget);
    await tap(tester, 'screen-toggle-tv-tv1');
    expect(link.sent, ['pause']);
    await tap(tester, 'screen-tv-tv1');
    expect(tester.widget<ShowPage>(find.byType(ShowPage)).anime.id, other.id);
    await end(tester);
  });

  testWidgets('titles play on this phone again', (tester) async {
    await open(
      tester,
      () => ScreensPage(services: app, findTVs: () async => []),
    );
    app.screens.choose(PlayOnTV(livingRoom));
    await settle(tester);
    expect(within('screen-here', 'Titles play here'), findsNothing);
    await tap(tester, 'screen-here');
    expect(app.screens.chosen, isA<PlayHere>());
    expect(within('screen-here', 'Titles play here'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a TV is picked for another page', (tester) async {
    await open(
      tester,
      () => ScreensPage(services: app, findTVs: () async => [], pick: true),
    );
    expect(shown('screen-cast-chromecast:abc'), isFalse);
    expect(shown('screen-here'), isFalse);
    await tap(tester, 'screen-tv-tv2');
    expect(answer, desk);
    expect(app.remoteLink.value, isNull);
    await end(tester);
  });

  testWidgets('a title starts on a TV that plays nothing', (tester) async {
    await open(tester, null);
    app.controlTV(livingRoom);
    await push(
      tester,
      NothingPlayingPage(
        services: app,
        target: PlayOnTV(livingRoom),
        dishes: dishes,
      ),
    );
    expect(find.text('Nothing playing'), findsOneWidget);
    expect(find.text('Episode 6, 12 min left'), findsOneWidget);
    expect(find.text('Episode 2'), findsOneWidget);
    await tap(tester, 'dish-${show.key}');
    expect(link.sent, ['start']);
    expect(link.args['anilist_id'], show.id);
    expect(link.args['episode'], 6);
    expect(app.screens.chosen, isA<PlayOnTV>());
    await end(tester);
  });

  testWidgets('the page of a TV follows what plays there', (tester) async {
    await open(tester, null);
    app.controlTV(livingRoom);
    await push(tester, TVPage(services: app));
    expect(find.byType(NothingPlayingPage), findsOneWidget);

    link.says(playingOf(show, 3));
    await settle(tester);
    final page = tester.widget<ShowPage>(find.byType(ShowPage));
    expect(page.anime.id, show.id);
    expect(find.text('10 min left'), findsOneWidget);

    // A second later only the times change.
    link.says(playingOf(show, 3, at: 870));
    await settle(tester);
    expect(tester.widget<ShowPage>(find.byType(ShowPage)), same(page));
    expect(find.text('9 min left'), findsOneWidget);

    link.says(playingOf(other, 1));
    await settle(tester);
    expect(tester.widget<ShowPage>(find.byType(ShowPage)).anime.id, other.id);

    link.says({
      'has_player': true,
      'playing': true,
      'title': 'Severance',
      'start': {
        'title': {'kind': 'show', 'trakt': 7, 'title': 'Severance'},
        'season': 2,
        'episode': 4,
      },
      'position': 60,
      'duration': 3000,
    });
    await settle(tester);
    expect(find.byType(TitlePage), findsOneWidget);
    expect(shown('playing-stop'), isTrue);

    link.says(idle);
    await settle(tester);
    expect(find.byType(NothingPlayingPage), findsOneWidget);

    final old = app.remoteLink.value;
    app.remoteLink.value = null;
    await settle(tester);
    expect(find.byType(TVPage), findsNothing);
    await old?.close();
    await end(tester);
  });

  testWidgets('its buttons reach the TV', (tester) async {
    await open(tester, null);
    app.controlTV(livingRoom);
    link.says(playingOf(show, 3));
    await push(tester, TVPage(services: app));

    await tap(tester, 'remote-skip');
    expect(link.sent, isEmpty, reason: 'there is no opening right now');
    link.says({...playingOf(show, 3, at: 100), 'skip': 'Skip Intro'});
    await settle(tester);
    await tap(tester, 'remote-skip');
    expect(link.sent, ['party_skip']);

    await tap(tester, 'playing-more');
    await tap(tester, 'playing-more-quality');
    await tester.tap(find.text('1080p'));
    await settle(tester);
    expect(link.sent.last, 'quality');

    await tap(tester, 'playing-queue');
    expect(shown('remote-queue'), isTrue);
    await tester.tapAt(const Offset(200, 40));
    await settle(tester);
    await tap(tester, 'playing-stop');
    expect(link.sent.last, 'stop');
    await end(tester);
  });

  for (final width in [360.0, 400.0, 412.0]) {
    testWidgets('its buttons are read in full at $width', (tester) async {
      await open(tester, null, width: width);
      app.controlTV(livingRoom);
      link.says({...playingOf(show, 3), 'skip': 'Skip Ending'});
      await push(tester, TVPage(services: app));
      for (final name in [
        'playing-subtitles',
        'playing-audio',
        'playing-queue',
        'remote-skip',
        'playing-stop',
        'playing-more',
      ]) {
        final words = tester.renderObject<RenderParagraph>(
          find.descendant(of: key(name), matching: find.byType(RichText)).last,
        );
        expect(words.didExceedMaxLines, isFalse, reason: name);
      }
      await end(tester);
    });
  }

  testWidgets('a TV found playing leaves the page of a show alone', (
    tester,
  ) async {
    await open(tester, null);
    app.controlTV(livingRoom);
    app.autoLink = link;
    link.says(playingOf(show, 3));
    await push(tester, ShowPage(services: app, anime: show, isTV: false));
    expect(shown('playing-stop'), isFalse);
    await end(tester);
  });

  testWidgets('what plays moves on to a cast device', (tester) async {
    await open(tester, null);
    app.controlTV(livingRoom);
    link.says(playingOf(show, 3));
    await app.screens.search();
    await push(tester, TVPage(services: app));
    await tap(tester, 'playing-screen');
    await tap(tester, 'screen-cast-chromecast:abc');
    expect(link.sent, ['stop']);
    expect(app.screens.chosen, isA<PlayOnCast>());
    expect(app.casting.value, isA<CastSession>());
    expect(app.casting.value!.episode, 3);
    await end(tester);
  });

  testWidgets('what cannot leave a TV stays there and says why', (
    tester,
  ) async {
    await open(tester, null);
    app.controlTV(livingRoom);
    link.says(playingOf(show, 3));
    link.refuses = true;
    await app.screens.search();
    await push(tester, TVPage(services: app));
    await tap(tester, 'playing-screen');
    await tap(tester, 'screen-cast-chromecast:abc');
    expect(find.text('The TV is off.'), findsOneWidget);
    expect(app.casting.value, isNull);
    await end(tester);
  });

  testWidgets('a TV is added by the number on both screens', (tester) async {
    await open(
      tester,
      () => AddTVPage(services: app, findTVs: () async => [livingRoom]),
      paired: [],
    );
    expect(remote.asked, ['tv1 ask']);
    expect(find.bySemanticsLabel(RegExp(r'(?<!:)47')), findsOneWidget);
    expect(find.text('Living room TV'), findsOneWidget);
    remote.answer.complete();
    await settle(tester);
    expect(answer, livingRoom);
    await end(tester);
  });

  testWidgets('a TV that says no can be asked again', (tester) async {
    await open(
      tester,
      () =>
          AddTVPage(services: app, findTVs: () async => [livingRoom, bedroom]),
      paired: [],
    );
    expect(remote.asked, isEmpty, reason: 'there are two to choose from');
    await tap(tester, 'add-tv-tv3');
    expect(remote.asked, ['tv3 ask']);
    remote.answer.completeError(StateError('Not allowed on the TV.'));
    await settle(tester);
    expect(find.textContaining('Not allowed on the TV.'), findsOneWidget);
    remote.answer = Completer();
    await tap(tester, 'add-tv-again');
    expect(remote.asked, ['tv3 ask', 'tv3 ask']);
    expect(find.textContaining('Not allowed'), findsNothing);
    await end(tester);
  });
}
