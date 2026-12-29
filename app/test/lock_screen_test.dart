// What an Android phone shows of a TV on its lock screen, and what its
// buttons there do. PlayingOn.kt draws them.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/to_play.dart';
import 'package:otakase/player/cast_session.dart';
import 'package:otakase/player/lock_screen.dart';

import 'cast_fixture.dart';
import 'site_fixture.dart' show readShows, shows;
import 'tv_fixture.dart' show HomeRemote, HomeServices, homeServices, idle;
import 'tv_fixture.dart' as home;

late HomeRemote remote;
late HomeServices app;
late CastCore core;
late LockScreen screen;

/// What Android was told, null when it should show nothing.
final told = <Json?>[];
Json? get now => told.lastOrNull;
bool? took;

const _playing = MethodChannel('otakase/playing');
home.HomeLink get link => app.remoteLink.value! as home.HomeLink;

Json frieren({int at = 797, Json more = const {}}) => {
  ...home.playingOf(shows.first, 7, at: at),
  'title': 'Frieren',
  'episode_name': 'Like a Fairy Tale',
  'still': 'still',
  'can_previous': true,
  'can_next': true,
  ...more,
};

Future<void> open(WidgetTester tester, {Json living = idle}) async {
  told.clear();
  took = true;
  core = CastCore();
  remote = HomeRemote({home.livingRoom: living});
  app = await homeServices(remote, shows.first, core: core);
  screen = LockScreen(app);
  app.controlTV(home.livingRoom);
  await tester.pump();
}

Future<void> end(WidgetTester tester) async {
  screen.dispose();
  await app.casting.value?.close();
  await app.remoteLink.value?.close();
  await tester.pump(const Duration(seconds: 6));
}

/// A button there is pressed.
Future<void> press(WidgetTester tester, String action, [int? value]) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    _playing.name,
    _playing.codec.encodeMethodCall(
      MethodCall('pressed', {'action': action, 'value': value}),
    ),
    (_) {},
  );
  await tester.pump();
}

void main() {
  test('a film stands under its own name, an episode under its show', () {
    (Object?, Object?) lines(String title) {
      final note = playingNote({'kind': 'movie', 'title': title});
      return (note['title'], note['text']);
    }

    expect(lines('Fatman · 2020'), ('Fatman', '2020'));
    expect(lines('2012 · 2009'), ('2012', '2009'));
    expect(lines('Fatman'), ('Fatman', ''));
    expect(lines('Dark · S2 E4 · The Travelers'), (
      'S2 E4 · The Travelers',
      'Dark',
    ));
  });

  readShows();
  setUp(() {
    LockScreen.debugPhone = true;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger
      ..setMockMethodCallHandler(
        const MethodChannel('otakase/device'),
        (_) async => null,
      )
      ..setMockMethodCallHandler(_playing, (call) async {
        told.add((call.arguments as Map?)?.cast<String, dynamic>());
        return took;
      });
  });
  tearDown(() => LockScreen.debugPhone = null);

  testWidgets('the next profile keeps the controls as the last one closes', (
    tester,
  ) async {
    await open(tester);
    link.says(frieren());
    final last = screen;
    screen = LockScreen(app);
    await tester.pump();
    last.dispose();
    await tester.pump();
    expect(now?['text'], 'Frieren');
    await press(tester, 'close');
    expect(now, isNull);
    await end(tester);
  });

  testWidgets('shows what the TV plays, and nothing while it plays nothing', (
    tester,
  ) async {
    await open(tester);
    expect(now, isNull);
    link.says(frieren());
    expect(now, {
      'title': '7. Like a Fairy Tale',
      'text': 'Frieren',
      'picture': 'still',
      'screen': 'Living room TV',
      'playing': true,
      'loading': false,
      'position': 797000,
      'duration': 1440000,
      'previous': true,
      'next': true,
      'volume': 45,
      'cast': false,
    });
    // The time runs on by itself there.
    link.says(frieren(at: 798));
    expect(told, hasLength(1));
    link.says(frieren(at: 1000));
    expect(told, hasLength(2));
    link.says(idle);
    expect(now, isNull);
    await end(tester);
  });

  testWidgets('a title for adults has no name there', (tester) async {
    await open(tester, living: frieren(more: {'adult': true}));
    expect((now!['title'], now!['text'], now!['picture']), ('Playing', '', ''));
    await end(tester);
  });

  testWidgets('its buttons steer the TV', (tester) async {
    await open(tester, living: frieren());
    for (final (action, value, sent) in [
      ('pause', null, 'pause {}'),
      ('back', null, 'seek {seconds: -10}'),
      ('forward', null, 'seek {seconds: 10}'),
      ('seek_to', 61000, 'seek_to {position: 61.0}'),
      ('volume', 30, 'volume {volume: 30}'),
      ('next', null, 'next {}'),
    ]) {
      await press(tester, action, value);
      expect('${link.sent.last} ${link.args}', sent);
    }
    await end(tester);
  });

  testWidgets('closed there, it stays away until something else plays', (
    tester,
  ) async {
    await open(tester, living: frieren());
    await press(tester, 'close');
    expect(now, isNull);
    expect(link.sent, isEmpty, reason: 'The TV plays on.');
    link.says(frieren(at: 1200));
    expect(now, isNull);
    link
      ..says(idle)
      ..says(frieren());
    expect(now, isNotNull);
    await end(tester);
  });

  testWidgets('a TV left paused is let go', (tester) async {
    final paused = frieren(more: {'playing': false});
    await open(tester, living: paused);
    expect(now!['playing'], isFalse);
    await tester.pump(LockScreen.forgotten);
    expect(now, isNull);
    link.says(frieren());
    expect(now!['playing'], isTrue);
    await end(tester);
  });

  testWidgets('Android that did not take it is asked again', (tester) async {
    await open(tester);
    took = false;
    link.says(frieren());
    await tester.pump();
    took = true;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(told, hasLength(2));
    expect(now, isNotNull);
    await end(tester);
  });

  testWidgets('a cast comes before a TV, and Close stops it', (tester) async {
    await open(tester, living: frieren());
    await CastSession.start(app, kitchen, ToPlay(shows.first, 3, mode: 'sub'));
    core.plays(780);
    await tester.pump(const Duration(seconds: 2));
    expect((now!['screen'], now!['cast']), (kitchen.screenName, true));
    expect(now!['title'], startsWith('3. '));
    expect(now!['position'], greaterThanOrEqualTo(780000));
    await press(tester, 'close');
    await tester.pump(const Duration(seconds: 2));
    expect(app.casting.value, isNull);
    expect(now!['screen'], 'Living room TV');
    await end(tester);
  });
}
