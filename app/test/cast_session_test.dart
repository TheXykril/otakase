// What plays on a cast device goes on by itself, without a player page.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/cast/screens.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/play_request.dart';
import 'package:otakase/data/to_play.dart';
import 'package:otakase/player/cast_session.dart';
import 'package:otakase/services.dart';

import 'cast_fixture.dart';
import 'site_fixture.dart' show readShows, setUpView, shows;

late CastCore core;
late AppServices app;

Anime get show => shows.first;
CastSession get cast => app.casting.value!;
int? kept(int episode) => app.store.entry(show)?.resumes['$episode'];

Future<void> open(WidgetTester tester) async {
  setUpView(tester, const Size(412, 915));
  core = CastCore();
  app = await castServices(core, show);
}

/// Lets what was asked for happen, with one look at the device.
Future<void> settle(WidgetTester tester, [int seconds = 1]) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(const Duration(milliseconds: 1010));
  }
}

Future<void> start(WidgetTester tester, {int episode = 3, int at = 0}) async {
  await CastSession.start(
    app,
    tv,
    ToPlay(show, episode, mode: 'sub', startAt: at),
  );
  await settle(tester);
}

/// Lets the device play [from] one spot [to] another.
Future<void> watch(WidgetTester tester, double from, double to) async {
  for (var at = from; at <= to; at++) {
    core.plays(at);
    await settle(tester);
  }
}

/// Every timer has to be over before a test ends.
Future<void> end(WidgetTester tester) async {
  if (app.casting.value case final cast?) await cast.close();
  await tester.pump(const Duration(seconds: 5));
}

PlayRequest film({List<String> found = const ['one', 'two']}) => PlayRequest(
  title: 'A Film',
  subtitle: '',
  length: 5400,
  open: (failed, scope, status) async {
    final copy = found.where((c) => !failed.contains(c)).firstOrNull;
    if (copy == null) throw const CoreFailure('no_stream', 'No copy.');
    return PlayableMedia(url: 'https://cdn.invalid/$copy.mp4', copy: copy);
  },
);

void main() {
  readShows();

  testWidgets('an episode goes to the device from the kept spot', (
    tester,
  ) async {
    await open(tester);
    await app.store.progress(show, 3, 300, 1440);
    await start(tester);
    expect(core.asked, ['start chromecast:abc 300']);
    expect(core.sent['subtitle'], 'https://cdn.invalid/en.vtt');
    expect(cast.busy, isFalse);
    expect(cast.playing, isTrue);
    core.plays(302);
    await settle(tester);
    expect(cast.position.inSeconds, 302);
    expect(cast.duration.inSeconds, 1440);
    expect(cast.volume, 45);
    await end(tester);
  });

  testWidgets('leaving keeps the spot, and stopping frees the device', (
    tester,
  ) async {
    await open(tester);
    CastSession? over;
    app.castOver = (cast) => over = cast;
    await start(tester);
    await watch(tester, 420, 423);
    final playing = cast;
    await playing.stop();
    await settle(tester);
    expect(core.asked.last, 'stop');
    expect(app.casting.value, isNull);
    expect(over, playing);
    expect(kept(3), 423);
    // Nothing asks the device any more.
    core.asked.clear();
    await end(tester);
    expect(core.asked, isEmpty);
  });

  testWidgets('an episode seen to its end is followed by the next', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    await watch(tester, 1430, 1438);
    core
      ..state = 'ended'
      ..position = 1440;
    await settle(tester);
    expect(app.store.entry(show)?.watched, contains(3));
    expect(cast.upcoming.showing, isTrue);
    expect(cast.nextName, contains('4'));
    await settle(tester, 11);
    expect(cast.episode, 4);
    expect(core.asked.last, 'start chromecast:abc 0');
    await end(tester);
  });

  testWidgets('no next episode ends the cast', (tester) async {
    await open(tester);
    await start(tester);
    core
      ..state = 'ended'
      ..position = 1440;
    await settle(tester);
    await cast.cancelNext();
    expect(app.casting.value, isNull);
    await end(tester);
  });

  testWidgets('a stop in the middle is not the end of an episode', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    core.plays(500);
    await settle(tester);
    core.state = 'ended';
    await settle(tester);
    expect(cast.problem, 'The cast stopped before the end of the episode.');
    expect(app.store.entry(show)?.watched ?? const {}, isNot(contains(3)));
    await cast.tryAgain();
    expect(core.asked.last, 'start chromecast:abc 500');
    expect(cast.problem, isEmpty);
    await end(tester);
  });

  testWidgets('another copy goes on at the same spot', (tester) async {
    await open(tester);
    await start(tester);
    core.plays(700);
    await settle(tester);
    core
      ..error = 'The TV could not play this.'
      ..state = 'error';
    await settle(tester);
    expect(cast.problem, 'The TV could not play this.');
    await cast.tryAnotherCopy();
    expect(core.sent['url'], 'https://cdn.invalid/1/master.m3u8');
    expect(core.asked.last, 'start chromecast:abc 700');
    await end(tester);
  });

  testWidgets('a device that is off is said by name', (tester) async {
    await open(tester);
    core.found = [browser];
    await start(tester);
    expect(cast.problem, startsWith('Living room TV was not found.'));
    expect(core.asked, isEmpty);
    // It is looked for again.
    core.found = [browser, tv];
    await cast.tryAgain();
    expect(cast.problem, isEmpty);
    expect(core.asked, ['start chromecast:abc 0']);
    await end(tester);
  });

  testWidgets('it moves to another screen, or back to this one', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    core.plays(640);
    await settle(tester);
    await cast.moveTo(kitchen);
    expect(core.asked.sublist(1), ['stop', 'start dlna:def 640']);
    expect(cast.device.id, kitchen.id);
    core.plays(660);
    await settle(tester);
    final what = await cast.letGo();
    expect(what.anime, show);
    expect(what.episode, 3);
    expect(what.startAt, 660);
    expect(app.casting.value, isNull);
    await end(tester);
  });

  testWidgets('every button of the controls reaches the device', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    core.plays(600);
    await settle(tester);
    core.asked.clear();
    await cast.control('pause');
    expect(cast.playing, isFalse);
    await cast.control('toggle');
    expect(cast.playing, isTrue);
    await cast.control('seek', {'seconds': 10});
    await cast.control('seek_to', {'position': 99999});
    await cast.control('seek_to', {'position': 60});
    await cast.control('volume', {'volume': 80});
    expect(core.asked, [
      'pause',
      'play',
      'seek 610',
      'seek 1440',
      'seek 60',
      'volume 0.8',
    ]);
    core.asked.clear();
    final choices = cast.toJson()['subtitles'] as List;
    expect(choices.map((c) => c['label']), ['Off', 'English', 'Lithuanian']);
    await cast.control('subtitle', {'id': choices.last['id']});
    expect(core.sent['subtitle'], 'https://cdn.invalid/lt.vtt');
    await cast.control('subtitle', {'id': 'no'});
    expect(core.sent['subtitle'], '');
    await cast.control('next');
    expect(cast.episode, 4);
    await cast.control('previous');
    expect(cast.episode, 3);
    await end(tester);
  });

  testWidgets('a film plays too, and tries each of its copies once', (
    tester,
  ) async {
    await open(tester);
    await CastSession.start(app, tv, ToPlay.title(film()));
    await settle(tester);
    expect(core.sent['url'], 'https://cdn.invalid/one.mp4');
    expect(cast.canNext, isFalse);
    await cast.tryAnotherCopy();
    expect(core.sent['url'], 'https://cdn.invalid/two.mp4');
    await cast.tryAnotherCopy();
    expect(cast.problem, isNotEmpty);
    await end(tester);
  });

  testWidgets('another show takes the place of what plays', (tester) async {
    await open(tester);
    await start(tester);
    core.plays(500);
    await settle(tester);
    final first = cast;
    await CastSession.start(app, tv, ToPlay(shows[1], 1, mode: 'sub'));
    expect(cast, first);
    expect(cast.anime, shows[1]);
    expect(kept(3), 500);
    await end(tester);
  });

  testWidgets('the picked screen is remembered', (tester) async {
    await open(tester);
    expect(app.screens.chosen, isA<PlayHere>());
    app.screens.choose(PlayOnCast(tv));
    await tester.pump();
    final again = Screens(app);
    expect(again.chosenName, 'Living room TV');
    again.choose(const PlayHere());
    await tester.pump();
    expect(Screens(app).chosen, isA<PlayHere>());
  });
}
