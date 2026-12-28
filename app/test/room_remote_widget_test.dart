import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:otakase/cast/screens.dart';
import 'package:otakase/cast/cast.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/tv_remote.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/play_on.dart';
import 'package:otakase/ui/screen_orientation.dart';
import 'package:otakase/ui/screens_page.dart';
import 'package:otakase/ui/tv_page.dart';
import 'package:otakase/ui/tv_remote_page.dart';
import 'package:otakase/ui/movie_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens, json;
import 'cast_fixture.dart' show CastCore;
import 'widget_test.dart' as fixture;

const tv = TVDevice(
  id: 'tv-1',
  name: 'Living room',
  host: '192.168.1.8',
  port: 12345,
);

class FakeLan extends LanTransport {
  final commands = <String>[], hellos = <String>[];
  bool adult = false;

  /// Plays a film rather than an anime episode.
  bool film = false;

  /// Nothing is playing on the TV.
  bool idle = false;

  /// Answers like a TV from before films could be started from a phone.
  bool oldTV = false;
  int waits = 0;

  /// Answers like a TV on an older Otakase, so the phone asks for status.
  @override
  Future<WebSocket> live(TVDevice tv, Map<String, String> headers) =>
      Future.error(const WebSocketException('not upgraded'));
  @override
  Future<Json> post(
    TVDevice device,
    String path,
    Json body, {
    String token = '',
    Duration connectTimeout = const Duration(seconds: 3),
  }) async {
    hellos.add(device.host);
    if (path == '/hello') {
      return {
        'otakase': 1,
        'kind': 'tv',
        'id': tv.id,
        'name': tv.name,
        'port': tvDiscoveryPort,
      };
    }
    if (path == '/pair') {
      return {
        'id': device.id,
        'name': device.name,
        'token': 'pair-token',
        'client': 'phone',
      };
    }
    if (path == '/ask') {
      return {'request': 'r1', 'digits': '47'};
    }
    if (path == '/ask/wait') {
      return ++waits < 2
          ? {'state': 'waiting'}
          : {
              'state': 'allowed',
              'id': device.id,
              'name': device.name,
              'token': 'ask-token',
              'client': 'phone',
            };
    }
    if (path == '/command') {
      commands.add('${body['action']}:${jsonEncode(body['args'])}');
      if (oldTV && body['action'] == 'start') {
        throw TVRefusal('Choose an episode.');
      }
    }
    if (idle) return {'has_player': false};
    if (film) {
      return {
        'has_player': true,
        'kind': 'movie',
        'title': 'A film',
        'episode': 0,
        'episodes': 0,
        'position': 40,
        'duration': 6000,
        'playing': true,
        'volume': 50,
      };
    }
    return {
      'has_player': true,
      'title': adult ? 'Hidden title' : 'Playing story',
      'adult': adult,
      'episode': 3,
      'episodes': 12,
      'position': 40,
      'duration': 1420,
      'playing': true,
      'volume': 50,
      'skip': 'Skip Intro',
      'spans': [
        {'type': 'op', 'start': 30, 'end': 120},
      ],
      'can_previous': true,
      'subtitles': [
        {'id': 'no', 'label': 'Off', 'on': false},
        {'id': '2', 'label': 'English', 'on': true},
      ],
      'audio': [
        {'id': '1', 'label': 'Japanese', 'on': true},
        {'id': '2', 'label': 'English', 'on': false},
      ],
      'qualities': ['best', '1080', '720', 'worst'],
      'quality': 'best',
    };
  }
}

Future<AppServices> services({FakeLan? lan}) async {
  final tokens = MemoryTokens();
  tokens.values['discord.link'] = jsonEncode({
    'token': 'app-token',
    'discord_name': 'Reader',
  });
  final client = MockClient(
    (r) async => json({
      'rooms': [
        {
          'id': 'room-1',
          'show': 'Shared story',
          'people': 2,
          'max': 8,
          'ep': 4,
          'channel_name': 'Lounge',
        },
        {
          'id': 'hidden',
          'show': 'Hidden room',
          'adult': true,
          'people': 1,
          'max': 8,
        },
      ],
    }),
  );
  final s = AppServices(
    catalog: Catalog(client: client),
    store: AppStore(await SharedPreferences.getInstance()),
    core: CastCore()..found = [],
    auth: AuthService(client: client, storage: tokens),
    remoteControl: TVRemote(storage: tokens, transport: lan ?? FakeLan()),
  );
  await s.discord.initialize(background: false);
  await s.tvRemote.initialize();
  return s;
}

class FakeFirewall implements RemoteFirewall {
  FakeFirewall({this.on = true});
  final bool on;
  int opened = 0;
  @override
  Future<bool> canAllow() async => on;
  @override
  Future<bool> allow() async {
    opened++;
    return true;
  }
}

Widget page(Widget home, {bool tv = false}) => AppLayout(
  isTV: tv,
  child: MaterialApp(theme: ThemeData.dark(), home: home),
);
void main() {
  // Without an answer from the device, closing a remote waits for ever.
  setUp(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('otakase/device'),
          (_) async => null,
        ),
  );
  testWidgets('the film stays hidden from Search while switched off', (
    tester,
  ) async {
    await fixture.launch(tester, tv: true);
    await tester.tap(find.byKey(const Key('nav-Search')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('catalog-search')));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byKey(const Key('catalog-search')), 'Otakase');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Otakase: The Movie'), findsNothing);
  });

  testWidgets('searching otakase opens the film and Back returns to Search', (
    tester,
  ) async {
    otakaseMovieEnabled = true;
    addTearDown(() => otakaseMovieEnabled = false);
    await fixture.launch(tester, tv: true);
    await tester.tap(find.byKey(const Key('nav-Search')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('catalog-search')));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byKey(const Key('catalog-search')), 'Otakase');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Otakase: The Movie'), findsOneWidget);
    final card = find.byKey(const Key('search-mal:-1'));
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(OtakaseMovie), findsOneWidget);
    expect(find.text('Counting the Stars'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('The Voices'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('catalog-search')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('a newer TV is paired by Allow on the TV, no code', (
    tester,
  ) async {
    await fixture.launch(tester);
    await tester.pumpWidget(const SizedBox());
    final lan = FakeLan();
    final active = await services(lan: lan);
    const newer = TVDevice(
      id: 'tv-1',
      name: 'Living room',
      host: '192.168.1.8',
      port: 12345,
      version: 2,
    );
    await tester.pumpWidget(
      page(
        ScreensPage(
          services: active,
          findTVs: () async => [newer],
          findBare: () async => [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('screen-new-tv-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('tv-pair-code')), findsNothing);
    expect(find.byKey(const Key('tv-ask-digits')), findsOneWidget);
    expect(find.text('47'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tv-ask-digits')), findsNothing);
    expect(active.tvRemote.paired.single.id, tv.id);
    expect(find.byType(TVPage), findsOneWidget);
    expect(find.text('Playing story'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(ScreenOrientation.upright, isFalse);
    await active.close();
  });
  testWidgets('the TV asks whoever is watching and Allow lets the phone in', (
    tester,
  ) async {
    final tvSide = TVRemote(storage: MemoryTokens(), name: 'Living room');
    await tvSide.initialize();
    final asked = tvSide.debugAsk('Pixel')!;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => RemoteAskDialog(remote: tvSide, ask: asked),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Pixel wants to control this device'), findsOneWidget);
    expect(find.text(asked.digits), findsOneWidget);
    await tester.tap(find.byKey(const Key('tv-ask-allow')));
    await tester.pumpAndSettle();
    expect(find.byType(RemoteAskDialog), findsNothing);
    expect(tvSide.ask, null);
    expect(asked.state, 'allowed');
    expect(tvSide.hasPhones, isTrue);
    await tvSide.close();
  });
  testWidgets('Play on lists paired TVs, this phone and cast devices', (
    tester,
  ) async {
    await fixture.launch(tester);
    await tester.pumpWidget(const SizedBox());
    final active = await services();
    await active.tvRemote.pair(tv, '012345');
    PlayTarget? picked;
    await tester.pumpWidget(
      page(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await pickPlayTarget(context, active),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Play on'), findsOneWidget);
    expect(find.byKey(const Key('play-on-here')), findsOneWidget);
    expect(find.byKey(const Key('play-on-pair')), findsOneWidget);
    await tester.tap(find.byKey(Key('play-on-tv-${tv.id}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(picked, isA<PlayOnTV>().having((t) => t.tv.id, 'tv', tv.id));
    await tester.pumpWidget(const SizedBox());
    await active.close();
  });
  testWidgets('phone pairs by typing the code when no TV is found', (
    tester,
  ) async {
    await fixture.launch(tester);
    await tester.pumpWidget(const SizedBox());
    final lan = FakeLan();
    final active = await services(lan: lan);
    await tester.pumpWidget(
      page(
        ScreensPage(
          services: active,
          findTVs: () async => [],
          findBare: () async => [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The phone remote stays upright while it is open.
    expect(ScreenOrientation.upright, isTrue);
    expect(find.text('Living room'), findsNothing);
    await tester.tap(find.byKey(const Key('screens-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tv-enter-code')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('tv-code')), '012345');
    await tester.enterText(find.byKey(const Key('tv-address')), '8.8.8.8');
    await tester.pump();
    expect(find.text('Use the numbers shown under the code'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('tv-address')), '192.168.1.8');
    await tester.pump();
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();
    expect(lan.hellos.first, '192.168.1.8');
    expect(active.tvRemote.paired.single.id, tv.id);
    expect(find.text('Playing story'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await active.close();
  });
  testWidgets('phone pairs and exposes playback, episode and volume controls', (
    tester,
  ) async {
    await fixture.launch(tester);
    await tester.pumpWidget(const SizedBox());
    final lan = FakeLan();
    final active = await services(lan: lan);
    await tester.pumpWidget(
      page(
        ScreensPage(
          services: active,
          findTVs: () async => [tv],
          findBare: () async => [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Living room'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('tv-pair-code')), '012345');
    await tester.pump();
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();
    expect(find.byType(TVPage), findsOneWidget);
    expect(find.text('Playing story'), findsOneWidget);
    expect(find.text('Episode 3', findRichText: true), findsOneWidget);
    for (final key in [
      'remote-play',
      'remote-forward',
      'remote-back',
      'remote-next',
      'remote-previous',
      'remote-skip',
    ]) {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }
    expect(lan.commands, [
      'pause:{}',
      'seek:{"seconds":10}',
      'seek:{"seconds":-10}',
      'next:{}',
      'previous:{}',
      'party_skip:{}',
    ]);
    await tester.ensureVisible(find.byKey(const Key('playing-subtitles')));
    await tester.tap(find.byKey(const Key('playing-subtitles')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('remote-choice-no')));
    await tester.pumpAndSettle();
    expect(lan.commands.last, 'subtitle:{"id":"no"}');
    await tester.tap(find.byKey(const Key('playing-audio')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('remote-choice-2')));
    await tester.pumpAndSettle();
    expect(lan.commands.last, 'audio:{"id":"2"}');
    await tester.tap(find.byKey(const Key('playing-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('playing-more-quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('720p').last);
    await tester.pumpAndSettle();
    expect(lan.commands.last, 'quality:{"value":"720"}');
    await tester.tap(find.byKey(const Key('playing-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('playing-more-episodes')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4').last);
    await tester.pumpAndSettle();
    expect(lan.commands.last, 'episode:{"episode":4}');
    // A picked volume is sent once, and the slider keeps it while the TV,
    // still at 50 here, walks there.
    final volume = find.byKey(const Key('remote-volume'));
    await tester.ensureVisible(volume);
    final box = tester.getRect(volume);
    await tester.tapAt(Offset(box.left + box.width * .3, box.center.dy));
    await tester.pump(const Duration(seconds: 3));
    expect(lan.commands.last, startsWith('volume:'));
    final sent = tester.widget<Slider>(volume).value;
    expect(sent, lessThan(45));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<Slider>(volume).value, sent);
    // The TV never got there: after a while the slider shows the TV's level.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(volume).value, 50);
    await tester.pumpWidget(const SizedBox());
    await active.close();
  });
  testWidgets(
    'phone remote hides restricted title and episode picker when AniList is off',
    (tester) async {
      await fixture.launch(tester);
      await tester.pumpWidget(const SizedBox());
      final lan = FakeLan()..adult = true;
      final active = await services(lan: lan);
      await active.tvRemote.pair(tv, '012345');
      await tester.pumpWidget(
        page(
          ScreensPage(
            services: active,
            findTVs: () async => [tv],
            findBare: () async => [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      // What plays there is on the card, without its name.
      expect(find.text('Hidden title'), findsNothing);
      await tester.tap(find.byKey(const Key('screen-tv-tv-1')));
      await tester.pumpAndSettle();
      expect(find.byType(TVPage), findsOneWidget);
      expect(find.text('Hidden title'), findsNothing);
      expect(find.text('Playing on Living room'), findsOneWidget);
      expect(find.textContaining('Episode'), findsNothing);
      await tester.tap(find.byKey(const Key('playing-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('playing-more-quality')), findsOneWidget);
      expect(find.byKey(const Key('playing-more-episodes')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await active.close();
    },
  );

  testWidgets(
    'a computer behind a firewall offers to let the phone remote in',
    (tester) async {
      await fixture.launch(tester);
      await tester.pumpWidget(const SizedBox());
      final active = await services();
      final firewall = FakeFirewall();
      await tester.pumpWidget(
        page(PhoneRemotePage(services: active, firewall: firewall), tv: true),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (!Platform.isLinux && !Platform.isWindows) {
        expect(find.byKey(const Key('tv-remote-allow')), findsNothing);
      } else {
        await tester.ensureVisible(find.byKey(const Key('tv-remote-allow')));
        await tester.tap(find.byKey(const Key('tv-remote-allow')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(firewall.opened, 1);
        expect(
          find.text(
            'Phones can reach this computer now. Pair again on the phone.',
          ),
          findsOneWidget,
        );
      }
      await tester.pumpWidget(const SizedBox());
      await active.close();
    },
  );

  testWidgets('a film on the TV shows no episode number or episode picker', (
    tester,
  ) async {
    await fixture.launch(tester);
    await tester.pumpWidget(const SizedBox());
    final lan = FakeLan()..film = true;
    final active = await services(lan: lan);
    await active.tvRemote.pair(tv, '012345');
    final link = active.controlTV(tv);
    await tester.pumpWidget(page(TVPage(services: active)));
    await tester.runAsync(link.ready);
    await tester.pumpAndSettle();
    expect(find.text('A film'), findsOneWidget);
    expect(find.textContaining('Episode'), findsNothing);
    expect(find.byKey(const Key('playing-more')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await active.close();
  });

  testWidgets('the phone says it is starting until the TV player opens', (
    tester,
  ) async {
    await fixture.launch(tester);
    await tester.pumpWidget(const SizedBox());
    final lan = FakeLan()..idle = true;
    final active = await services(lan: lan);
    await active.tvRemote.pair(tv, '012345');
    final link = active.controlTV(tv);
    link.expect('A film (2020)');
    await tester.pumpWidget(page(TVPage(services: active)));
    await tester.runAsync(link.ready);
    await tester.pump();
    expect(find.text('Starting on Living room'), findsOneWidget);
    expect(find.text('A film (2020)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 61));
    expect(find.text('Nothing playing'), findsOneWidget);
    expect(find.text('A film (2020)'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await active.close();
  });

  testWidgets('screen readers follow the remote from idle to playing', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await fixture.launch(tester);
    await tester.pumpWidget(const SizedBox());
    final lan = FakeLan()..idle = true;
    final active = await services(lan: lan);
    await active.tvRemote.pair(tv, '012345');
    final link = active.controlTV(tv);
    await tester.pumpWidget(page(TVPage(services: active)));
    await tester.runAsync(link.ready);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Nothing playing')), findsOneWidget);
    lan.idle = false;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Playing story'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Nothing playing')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Playing story')), findsOneWidget);
    for (final label in [
      'Pause',
      'Back 10 seconds',
      'Forward 10 seconds',
      'Stop',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    await tester.pumpWidget(const SizedBox());
    await active.close();
    semantics.dispose();
  });

  test('an older TV asked to play a film says to update it', () async {
    final lan = FakeLan()..oldTV = true;
    final active = await services(lan: lan);
    await active.tvRemote.pair(tv, '012345');
    final link = active.controlTV(tv);
    await link.ready();
    await expectLater(
      link.send(
        'start',
        args: {
          'title': {'kind': 'movie', 'trakt': 7, 'title': 'A film'},
          'season': 0,
          'episode': 0,
        },
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'Update Otakase on Living room to play films there.',
        ),
      ),
    );
    await expectLater(
      link.send('start', args: {'anilist_id': 1, 'episode': 0}),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'Choose an episode.',
        ),
      ),
    );
    await active.close();
  });
}
