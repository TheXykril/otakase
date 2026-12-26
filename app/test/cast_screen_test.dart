// The phone while it steers a cast: upright, with the phone remote's buttons.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/cast/cast.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/ui/cast_screen.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'site_fixture.dart' show art, loadArt, readShows, setUpView, shows, u;

final tv = CastDevice.fromJson({
  'id': 'chromecast:abc',
  'name': 'Living room',
  'kind': 'Chromecast',
});

CastStatus playing([Json more = const {}]) => CastStatus.fromJson({
  'active': true,
  'device': 'Living room',
  'state': 'playing',
  'position': 426,
  'duration': 1440,
  'volume': .45,
  ...more,
});

final episode = <String, dynamic>{
  'title': shows.first.title,
  'cover': u('195516-c.jpg'),
  'episode': 3,
  'episodes': 12,
  'position': 426,
  'duration': 1440,
  'playing': true,
  'volume': 45,
  'can_next': true,
  'can_previous': true,
  'skip': 'Skip opening',
  'subtitles': [
    {'id': 'no', 'label': 'Off', 'on': false},
    {'id': 'file:0', 'label': 'English', 'on': true},
  ],
};

final film = <String, dynamic>{
  'kind': 'movie',
  'title': 'A Film · 2023',
  'cover': u('176314-c.jpg'),
  'position': 700,
  'duration': 5400,
  'playing': true,
  'volume': 45,
  'can_next': false,
};

/// Everything the screen asked for, in order.
final asked = <String>[];

Future<void> open(
  WidgetTester tester, {
  Json? status,
  CastStatus? cast,
  Size size = const Size(412, 915),
  double text = 1,
  bool others = true,
  Widget? offer,
}) async {
  asked.clear();
  setUpView(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    art(
      MaterialApp(
        home: CastScreen(
          status: status ?? episode,
          device: tv,
          cast: cast,
          send: (action, {args = const {}}) async =>
              asked.add(args.isEmpty ? action : '$action $args'),
          onBack: () => asked.add('back'),
          onStop: () => asked.add('stop'),
          onDevices: () => asked.add('devices'),
          onOtherCopy: others ? () => asked.add('copy') : null,
          onSkipTimes: others ? () => asked.add('times') : null,
          offer: offer,
        ),
      ),
    ),
  );
}

Future<void> tap(WidgetTester tester, String key) async {
  final found = find.byKey(Key(key));
  await tester.ensureVisible(found);
  await tester.tap(found);
  await tester.pumpAndSettle();
}

void main() {
  readShows();
  setUpAll(loadArt);

  testWidgets('the buttons of the phone remote steer the cast', (tester) async {
    await open(tester, cast: playing());
    expect(find.text('Living room'), findsOneWidget);
    expect(find.text('EPISODE 3'), findsOneWidget);
    for (final key in [
      'remote-play',
      'remote-forward',
      'remote-back',
      'remote-next',
      'remote-previous',
      'remote-skip',
      'remote-tool-Stop casting',
      'cast-back',
    ]) {
      await tap(tester, key);
    }
    expect(asked, [
      'pause',
      'seek {seconds: 10}',
      'seek {seconds: -10}',
      'next',
      'previous',
      'party_skip',
      'stop',
      'back',
    ]);
    await tap(tester, 'remote-tool-Subtitles');
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(asked.last, 'subtitle {id: no}');
    // The device plays the best quality it gets, so there is none to pick.
    expect(find.byKey(const Key('remote-tool-Quality')), findsNothing);
  });

  testWidgets('a film has the same screen without episodes', (tester) async {
    await open(tester, status: film, cast: playing());
    expect(find.text('A Film · 2023'), findsOneWidget);
    expect(find.byKey(const Key('remote-tool-Episodes')), findsNothing);
    await tap(tester, 'remote-play');
    expect(asked, ['pause']);
  });

  testWidgets('More offers another device, another copy and skip times', (
    tester,
  ) async {
    await open(tester, cast: playing());
    for (final (key, says) in [
      ('player-cast', 'devices'),
      ('cast-other-copy', 'copy'),
      ('cast-skip-times', 'times'),
    ]) {
      await tap(tester, 'remote-menu');
      await tap(tester, key);
      expect(asked.last, says);
    }
    await open(tester, cast: playing(), others: false);
    await tap(tester, 'remote-menu');
    expect(find.byKey(const Key('player-cast')), findsOneWidget);
    expect(find.byKey(const Key('cast-other-copy')), findsNothing);
    expect(find.byKey(const Key('cast-skip-times')), findsNothing);
  });

  testWidgets('says what the device does until it plays', (tester) async {
    Finder volume() => find.byKey(const Key('remote-volume'));
    await open(tester);
    expect(find.text('Connecting to Living room'), findsOneWidget);
    // Nobody knows yet how loud the device is.
    expect(tester.widget<Slider>(volume()).onChanged, isNull);
    await open(tester, cast: playing({'state': 'buffering'}));
    expect(find.text('Buffering on Living room'), findsOneWidget);
    await open(tester, cast: playing());
    expect(find.textContaining('on Living room'), findsNothing);
    expect(tester.widget<Slider>(volume()).onChanged, isNotNull);
    expect(tester.widget<Slider>(volume()).value, 45);
    const note = 'The TV is resting. Press play to go on.';
    await open(tester, cast: playing({'state': 'paused', 'note': note}));
    expect(find.text(note), findsOneWidget);
  });

  testWidgets('an error is said in full, with another copy beside it', (
    tester,
  ) async {
    const error = 'The device could not play this stream. Try another copy.';
    await open(tester, cast: playing({'state': 'error', 'error': error}));
    expect(find.text(error), findsOneWidget);
    await tap(tester, 'cast-retry-copy');
    await tap(tester, 'remote-play');
    expect(asked, ['copy', 'play']);
  });

  testWidgets('a browser cast shows its link in place of the cover', (
    tester,
  ) async {
    const link = 'http://192.168.1.5:8012/abcde';
    await open(tester, cast: playing({'link': link}));
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text(link), findsOneWidget);
    await open(tester, cast: playing({'link': link, 'viewers': 2}));
    expect(find.text('2 screens watching'), findsOneWidget);
  });

  testWidgets('the next episode takes the line above the buttons', (
    tester,
  ) async {
    await open(
      tester,
      cast: playing({'state': 'ended'}),
      offer: const SizedBox(key: Key('offer'), height: 56),
    );
    final offer = tester.getRect(find.byKey(const Key('offer')));
    final play = tester.getRect(find.byKey(const Key('remote-play')));
    expect(offer.bottom, lessThanOrEqualTo(play.top));
    expect(find.byKey(const Key('remote-skip')), findsNothing);
  });

  testWidgets('every button of a 360 wide phone is in sight', (tester) async {
    await open(tester, cast: playing(), size: const Size(360, 740));
    final stop = tester.getRect(
      find.byKey(const Key('remote-tool-Stop casting')),
    );
    expect(stop.bottom, lessThanOrEqualTo(740));
    expect(tester.takeException(), isNull);
  });

  for (final (name, more) in [
    ('playing', <String, dynamic>{}),
    (
      'an error',
      {
        'state': 'error',
        'error':
            'Play: Post "http://192.168.0.141:1917/AVTransport/control.xml": '
            'context deadline exceeded (Client.Timeout exceeded while '
            'awaiting headers)',
      },
    ),
    ('a browser link', {'link': 'http://192.168.1.5:8012/abcde'}),
  ]) {
    testWidgets('$name fits a small phone at the largest text', (tester) async {
      await open(
        tester,
        cast: playing(more),
        size: const Size(360, 640),
        text: 2,
      );
      await tap(tester, 'remote-tool-Stop casting');
      expect(asked, ['stop']);
      expect(tester.takeException(), isNull);
    });
  }
}
