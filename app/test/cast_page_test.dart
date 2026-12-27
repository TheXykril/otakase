// The page of a show or film: where its screen is picked, and what it turns
// into while it plays there.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/cast/screens.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/play_request.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/to_play.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/main.dart';
import 'package:otakase/player/cast_session.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/movies_pages.dart';
import 'package:otakase/ui/open_book.dart';
import 'package:otakase/ui/play.dart';
import 'package:otakase/ui/playing_card.dart';
import 'package:otakase/ui/playing_page.dart';
import 'package:otakase/ui/show_page.dart';
import 'package:otakase/ui/theme.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'cast_fixture.dart';
import 'site_fixture.dart' show art, loadArt, readShows, setUpView, shows;

late CastCore core;
late AppServices app;

Anime get show => shows.first;

const series = MediaTitle(
  kind: 'show',
  trakt: 7,
  title: 'Severance',
  overview: 'Mark leads a team whose memories are divided.',
);

/// One season of five episodes.
Future<http.Response> _trakt(http.Request request) async => http.Response(
  request.url.path.endsWith('/seasons')
      ? jsonEncode([
          {
            'number': 1,
            'episodes': [
              for (var ep = 1; ep <= 5; ep++)
                {
                  'number': ep,
                  'title': 'Part $ep',
                  'first_aired': '2022-02-18T00:00:00Z',
                },
            ],
          },
        ])
      : '[]',
  200,
);

Finder key(String name) => find.byKey(Key(name));
bool shown(String name) => key(name).evaluate().isNotEmpty;

Future<void> settle(WidgetTester tester, [int seconds = 1]) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 1010));
  }
}

Future<void> press(WidgetTester tester, Finder found) async {
  await Scrollable.ensureVisible(tester.element(found), alignment: .5);
  await tester.pump();
  await tester.tap(found);
  await settle(tester);
}

Future<void> tap(WidgetTester tester, String name) => press(tester, key(name));

Future<void> open(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  bool desktop = false,
  double text = 1,
  Widget Function(AppServices app)? page,
}) async {
  setUpView(tester, size, desktop: desktop);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  core = CastCore();
  app = await castServices(core, show);
  await tester.pumpWidget(
    art(
      MaterialApp(
        theme: buildOtakaseTheme(isTV: desktop),
        builder: (_, child) => AppLayout(isTV: desktop, child: child!),
        home:
            page?.call(app) ??
            ShowPage(services: app, anime: show, isTV: desktop),
      ),
    ),
  );
  await settle(tester);
}

/// Every timer has to be over before a test ends.
Future<void> end(WidgetTester tester) async {
  await app.casting.value?.close();
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 6));
}

/// The show plays on the TV, 13 minutes into episode 3.
Future<void> plays(WidgetTester tester, {int episode = 3}) async {
  app.screens.choose(PlayOnCast(tv));
  await tester.pump();
  await CastSession.start(app, tv, ToPlay(show, episode, mode: 'sub'));
  core.plays(780);
  await settle(tester, 2);
  core.asked.clear();
}

void main() {
  readShows();
  setUpAll(loadArt);

  testWidgets('a screen is picked once and Play goes there from then on', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('This phone'), findsOneWidget);
    await tap(tester, 'show-screen');
    // This phone is on; what the network has comes after it.
    for (final row in [
      'screen-here',
      'screen-cast-chromecast:abc',
      'screen-cast-dlna:def',
      'screen-cast-browser:browser',
      'screen-pair',
    ]) {
      expect(key(row), findsOneWidget, reason: row);
    }
    await tap(tester, 'screen-cast-chromecast:abc');
    expect(find.text('Play on Living room TV'), findsOneWidget);
    await tap(tester, 'show-play');
    core.plays(3);
    await settle(tester);
    // The same page, with the controls where the buttons were.
    expect(find.byType(ShowPage), findsOneWidget);
    expect(core.asked, ['start chromecast:abc 0']);
    expect(shown('show-play'), isFalse);
    expect(shown('remote-play'), isTrue);
    await tap(tester, 'playing-stop');
    expect(app.casting.value, isNull);
    expect(find.text('Resume on Living room TV'), findsOneWidget);
    // Back to this phone.
    await tap(tester, 'show-screen');
    await tap(tester, 'screen-here');
    expect(app.screens.chosen, isA<PlayHere>());
    expect(find.text('This phone'), findsOneWidget);
    await end(tester);
  });

  testWidgets('the page says what plays, and where', (tester) async {
    await open(tester);
    await plays(tester);
    expect(key('playing-screen'), findsOneWidget);
    expect(find.text('Living room TV'), findsOneWidget);
    expect(find.text('11 min left'), findsOneWidget);
    expect(find.text('13:00'), findsOneWidget);
    expect(find.textContaining('11:00'), findsOneWidget);
    expect(
      tester.widget<EpisodeStill>(find.byKey(const ValueKey('episode-3'))),
      isA<EpisodeStill>()
          .having((e) => e.playing, 'playing', isTrue)
          .having((e) => e.state, 'state', 'On the TV now'),
    );
    await end(tester);
  });

  testWidgets('every button steers the TV', (tester) async {
    await open(tester);
    await plays(tester);
    for (final button in [
      'remote-play',
      'remote-play',
      'remote-forward',
      'remote-back',
    ]) {
      await tap(tester, button);
    }
    expect(core.asked, ['pause', 'play', 'seek 790', 'seek 780']);
    await tap(tester, 'playing-subtitles');
    await tester.tap(find.text('Lithuanian'));
    await settle(tester);
    expect(core.sent['subtitle'], 'https://cdn.invalid/lt.vtt');
    core.plays();
    await settle(tester);
    await tap(tester, 'remote-next');
    expect(app.casting.value!.episode, 4);
    core.plays();
    await settle(tester);
    await tap(tester, 'remote-previous');
    expect(app.casting.value!.episode, 3);
    await end(tester);
  });

  testWidgets('pressing an episode plays it there, or pauses it', (
    tester,
  ) async {
    await open(tester);
    await plays(tester);
    await press(tester, find.byKey(const ValueKey('episode-4')));
    expect(app.casting.value!.episode, 4);
    core.plays(5);
    await settle(tester);
    core.asked.clear();
    await press(tester, find.byKey(const ValueKey('episode-4')));
    expect(core.asked, ['pause']);
    await end(tester);
  });

  testWidgets('the name of the TV moves it to another one', (tester) async {
    await open(tester);
    await plays(tester);
    await tap(tester, 'playing-screen');
    await tap(tester, 'screen-cast-dlna:def');
    expect(core.asked, ['stop', 'start dlna:def 780']);
    expect(find.text('Kitchen TV'), findsOneWidget);
    expect(app.screens.chosenName, 'Kitchen TV');
    await end(tester);
  });

  testWidgets('leaving the page does not end the cast', (tester) async {
    await open(
      tester,
      page: (app) => Builder(
        builder: (context) => TextButton(
          onPressed: () => openPlaying(context, app, isTV: false),
          child: const Text('go'),
        ),
      ),
    );
    await plays(tester);
    await tester.tap(find.text('go'));
    await settle(tester);
    expect(shown('remote-play'), isTrue);
    await tap(tester, 'show-back');
    expect(find.byType(ShowPage), findsNothing);
    expect(app.casting.value, isNotNull);
    expect(core.asked, isEmpty);
    await end(tester);
  });

  testWidgets('an error is said in full, with a way on', (tester) async {
    await open(tester);
    await plays(tester);
    const error = 'The device could not play this stream. Try another copy.';
    core
      ..error = error
      ..state = 'error';
    await settle(tester);
    expect(find.text(error), findsOneWidget);
    expect(shown('cast-allow'), isFalse);
    await tap(tester, 'cast-other-copy');
    core.plays();
    await settle(tester);
    expect(core.asked, ['start chromecast:abc 780']);
    expect(find.text(error), findsNothing);
    // The firewall of this computer was in the way.
    core
      ..error = 'The device could not reach this computer.'
      ..blocked = true
      ..state = 'error';
    await settle(tester);
    expect(shown('cast-allow'), isTrue);
    await end(tester);
  });

  testWidgets('a browser gets a link until a screen has opened it', (
    tester,
  ) async {
    await open(tester);
    await plays(tester);
    core.link = 'http://192.168.1.5:8012/abcde';
    await settle(tester);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text(core.link), findsOneWidget);
    core.viewers = 2;
    await settle(tester);
    expect(find.byType(QrImageView), findsNothing);
    expect(shown('remote-play'), isTrue);
    expect(find.textContaining('2 screens'), findsOneWidget);
    await end(tester);
  });

  testWidgets('the next episode is offered in place of the controls', (
    tester,
  ) async {
    await open(tester);
    await plays(tester);
    for (var at = 1430.0; at < 1438; at++) {
      core.plays(at);
      await settle(tester);
    }
    core
      ..state = 'ended'
      ..position = 1440;
    await settle(tester);
    expect(find.text('Next: Episode 4'), findsOneWidget);
    await tap(tester, 'cast-play-next');
    expect(app.casting.value!.episode, 4);
    await end(tester);
  });

  testWidgets('a series marks its episode, a film has none', (tester) async {
    SharedPreferences.setMockInitialValues({});
    setUpView(tester, const Size(412, 915));
    core = CastCore();
    app = AppServices(
      catalog: Catalog(client: MockClient(_trakt)),
      store: AppStore(await SharedPreferences.getInstance()),
      core: core,
      auth: AuthService(storage: MemoryTokens()),
    );
    await tester.pumpWidget(
      art(
        MaterialApp(
          theme: buildOtakaseTheme(isTV: false),
          home: TitlePage(services: app, title: series, isTV: false),
        ),
      ),
    );
    await settle(tester, 2);
    app.screens.choose(PlayOnCast(tv));
    await tester.pump();
    await tap(tester, 'title-play');
    core.plays(60);
    await settle(tester);
    expect(core.asked, ['start chromecast:abc 0']);
    expect(shown('remote-play'), isTrue);
    expect(
      tester
          .widget<EpisodeStill>(find.byKey(const ValueKey('episode-S1E1')))
          .playing,
      isTrue,
    );
    await tap(tester, 'remote-next');
    core.plays(3);
    await settle(tester);
    expect(
      tester
          .widget<EpisodeStill>(find.byKey(const ValueKey('episode-S1E2')))
          .playing,
      isTrue,
    );
    await end(tester);
  });

  testWidgets('a file has a page of its own, which ends with it', (
    tester,
  ) async {
    await open(
      tester,
      page: (app) => Builder(
        builder: (context) => TextButton(
          onPressed: () => startPlaying(
            context,
            app,
            ToPlay.title(
              PlayRequest(
                title: 'My film',
                subtitle: '',
                length: 5400,
                open: (_, _, _) async =>
                    const PlayableMedia(url: 'https://cdn.invalid/f.mp4'),
              ),
            ),
            isTV: false,
          ),
          child: const Text('go'),
        ),
      ),
    );
    app.screens.choose(PlayOnCast(tv));
    await tester.tap(find.text('go'));
    await settle(tester);
    core.plays(60);
    await settle(tester);
    expect(find.byType(PlayingPage), findsOneWidget);
    expect(find.text('My film'), findsWidgets);
    await tap(tester, 'playing-stop');
    await settle(tester);
    expect(find.byType(PlayingPage), findsNothing);
    expect(find.text('go'), findsOneWidget);
    await end(tester);
  });

  testWidgets('its card pauses it and leads back to its page', (tester) async {
    await open(
      tester,
      page: (app) => Scaffold(
        body: ValueListenableBuilder(
          valueListenable: app.casting,
          builder: (_, cast, _) => cast == null
              ? const SizedBox()
              : SizedBox(
                  height: 76,
                  child: CastCard(services: app, cast: cast, isTV: false),
                ),
        ),
      ),
    );
    await plays(tester);
    expect(find.text(show.title), findsOneWidget);
    expect(find.text('Living room TV'), findsOneWidget);
    await tap(tester, 'remote-mini-play');
    expect(core.asked, ['pause']);
    await tester.tap(find.text(show.title));
    await settle(tester);
    expect(find.byType(ShowPage), findsOneWidget);
    await end(tester);
  });

  testWidgets('a computer has no pile, so the card lies in a corner', (
    tester,
  ) async {
    setUpView(tester, const Size(1280, 800), desktop: true);
    core = CastCore();
    app = await castServices(core, show);
    await tester.pumpWidget(art(OtakaseApp(services: app, isTV: true)));
    await settle(tester);
    expect(find.byType(CastCard), findsNothing);
    await plays(tester);
    await tester.tap(find.byType(CastCard));
    await settle(tester);
    expect(find.byType(ShowPage), findsOneWidget);
    expect(shown('remote-play'), isTrue);
    await tap(tester, 'show-back');
    expect(find.byType(CastCard), findsOneWidget);
    await app.casting.value!.stop();
    await settle(tester);
    expect(find.byType(CastCard), findsNothing);
    await end(tester);
  });

  for (final (name, size, desktop, text) in [
    ('a narrow phone', const Size(360, 740), false, 1.0),
    ('a narrow phone with the largest text', const Size(360, 640), false, 2.0),
    ('a small window', const Size(960, 600), true, 1.0),
  ]) {
    testWidgets('everything fits $name', (tester) async {
      await open(tester, size: size, desktop: desktop, text: text);
      await tap(tester, 'show-screen');
      expect(tester.takeException(), isNull);
      await tap(tester, 'screen-cast-chromecast:abc');
      expect(tester.takeException(), isNull);
      await plays(tester);
      expect(tester.takeException(), isNull);
      final back = tester.getRect(key('remote-previous')),
          next = tester.getRect(key('remote-next'));
      expect(back.left, greaterThanOrEqualTo(0));
      expect(next.right, lessThanOrEqualTo(size.width));
      core.note = 'The TV is resting. Press play to go on.';
      await settle(tester);
      core
        ..link = 'http://192.168.100.150:8012/abcde'
        ..viewers = 0;
      await settle(tester);
      expect(tester.takeException(), isNull);
      core
        ..link = ''
        ..error =
            'Play: Post "http://192.168.0.141:1917/AVTransport/control.xml": '
            'context deadline exceeded (Client.Timeout exceeded while '
            'awaiting headers)'
        ..blocked = true
        ..state = 'error';
      await settle(tester);
      expect(tester.takeException(), isNull);
      await tap(tester, 'playing-stop');
      expect(app.casting.value, isNull);
      await end(tester);
    });
  }
}
