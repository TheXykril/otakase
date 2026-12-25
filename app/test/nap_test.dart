// Falling asleep in front of the player: how it is noticed, and how a show
// goes back to where somebody was still awake.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/account_sync.dart' show sameSynced;
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/nap.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/synced_resume.dart';
import 'package:otakase/data/trakt.dart' show MediaTitle;
import 'package:otakase/data/watch_stats.dart';
import 'package:otakase/player/awake.dart';
import 'package:otakase/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens, account, json;
import 'widget_test.dart' show TestCatalog;

const show = Anime(id: 42, title: 'Story', episodes: 12);
final series = MediaTitle.fromJson(const {
  'kind': 'show',
  'trakt': 5,
  'title': 'Series',
});

NapSpot spot(int episode, {int position = 0, bool seen = false}) => NapSpot(
  episode: episode,
  position: position,
  length: 1440,
  at: nightClock().millisecondsSinceEpoch,
  seen: seen,
);

/// Awake in 5 at 12:40, then 6 and 7 to their ends, stopped in 8.
Nap night({Anime? anime = show, MediaTitle? title, bool ended = false}) {
  final at = DateTime.now().subtract(const Duration(hours: 10));
  NapSpot of(int episode, {int position = 0, bool done = true}) => NapSpot(
    season: title == null ? 0 : 1,
    episode: episode,
    position: position,
    length: 1440,
    at: at.millisecondsSinceEpoch,
    done: done,
  );
  return Nap(
    anime: title == null ? anime : null,
    title: title,
    before: 4,
    screen: 'tv',
    ended: ended,
    spots: [
      of(5, position: 760),
      of(6),
      of(7),
      of(8, position: ended ? 1440 : 190, done: ended),
    ],
  );
}

Future<AppServices> app({AuthService? auth}) async {
  SharedPreferences.setMockInitialValues({});
  return AppServices(
    catalog: TestCatalog(),
    store: AppStore(await SharedPreferences.getInstance()),
    core: CoreClient(),
    auth: auth,
  );
}

void main() {
  var time = DateTime(2026, 12, 25, 22);
  void later(int minutes) => time = time.add(Duration(minutes: minutes));
  setUp(() {
    time = DateTime(2026, 12, 25, 22);
    nightClock = () => time;
    addTearDown(() => nightClock = DateTime.now);
  });

  group('noticing sleep', () {
    AwakeWatch watching() =>
        AwakeWatch()..touched(spot(5, position: 760), before: 4);

    test('an hour and two episodes by themselves at night ask', () {
      final w = watching();
      later(12);
      w.began(spot(6), before: 5, done: true);
      later(24);
      w.began(spot(7), before: 6, done: true);
      expect(w.due, isFalse);
      later(23);
      expect(w.due, isFalse);
      later(1);
      expect(w.due, isTrue);
      expect(w.before, 4);
      expect(w.spots.map((s) => (s.episode, s.position, s.done)), [
        (5, 760, true),
        (6, 0, true),
        (7, 0, false),
      ]);
    });

    test('a touch starts it all over', () {
      final w = watching();
      later(12);
      w.began(spot(6), before: 5, done: true);
      later(24);
      w.began(spot(7), before: 6, done: true);
      w.touched(spot(7, position: 30), before: 6);
      later(70);
      expect(w.due, isFalse);
      expect(w.spots.single.position, 30);
    });

    test('one long episode or a film never asks', () {
      final w = watching();
      later(12);
      w.began(spot(6), before: 5, done: true);
      later(180);
      expect(w.due, isFalse);
    });

    test('by day nobody is asked', () {
      time = DateTime(2026, 12, 25, 14);
      final w = watching();
      later(30);
      w.began(spot(6), before: 5, done: true);
      later(30);
      w.began(spot(7), before: 6, done: true);
      later(30);
      expect(w.due, isFalse);
    });

    test('an episode someone just started is where they were awake', () {
      final w = watching();
      later(1);
      w.began(spot(6), before: 5, done: true);
      expect(w.spots.single.episode, 6);
      expect(w.before, 5);
    });
  });

  group('the player at night', () {
    late NapSpot now;
    late List<double> volume;
    late List<bool> stops;
    NightWatch start() {
      now = spot(5, position: 760);
      volume = [];
      stops = [];
      final n = NightWatch(
        here: () => now,
        before: () => 4,
        watched: (s) => s.episode < now.episode,
        volume: volume.add,
        stop: ({required ended}) async => stops.add(ended),
      )..playing(asks: true);
      addTearDown(n.dispose);
      return n;
    }

    /// Three episodes in a row, the last touch at the start.
    NightWatch asleep() {
      final n = start();
      for (final episode in [6, 7]) {
        later(30);
        now = spot(episode);
        n.playing(asks: true);
      }
      return n;
    }

    testWidgets('it fades for two minutes, then stops', (tester) async {
      final n = asleep();
      expect(n.phase, NightPhase.asking);
      await tester.pump(const Duration(seconds: 60));
      expect(n.faded.value, closeTo(.5, .02));
      expect(volume.last, closeTo(.5, .02));
      expect(stops, isEmpty);
      now = spot(7, position: 120);
      await tester.pump(const Duration(seconds: 60));
      expect(n.phase, NightPhase.stopped);
      expect(stops, [false]);
      expect(volume.last, 1);
      expect(n.stoppedAt, time);
      expect(n.spots.map((s) => (s.episode, s.position, s.done)), [
        (5, 760, true),
        (6, 0, true),
        (7, 120, false),
      ]);

      var woken = 0;
      n.onWoken = () => woken++;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      expect(woken, 0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(woken, 1);
    });

    testWidgets('being awake brings the sound back', (tester) async {
      final n = asleep();
      await tester.pump(const Duration(seconds: 30));
      n.wake();
      expect(n.phase, NightPhase.watching);
      expect(n.faded.value, 0);
      expect(volume.last, 1);
      await tester.pump(const Duration(minutes: 5));
      expect(stops, isEmpty);
      expect(n.watch.spots.single.episode, 7);
    });

    testWidgets('any key or finger on the screen counts', (tester) async {
      final n = start();
      later(5);
      now = spot(5, position: 900);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(n.watch.spots.single.position, 900);
      later(5);
      now = spot(5, position: 1000);
      await tester.tapAt(const Offset(20, 20));
      expect(n.watch.spots.single.position, 1000);
    });

    testWidgets('it waits while something else is on screen', (tester) async {
      final n = start();
      for (final episode in [6, 7]) {
        later(40);
        now = spot(episode);
        n.playing(asks: false);
      }
      expect(n.phase, NightPhase.watching);
      n.playing(asks: true);
      expect(n.phase, NightPhase.asking);
      n.wake();
    });

    testWidgets('an end screen nobody takes ends the night', (tester) async {
      final n = start();
      for (final episode in [6, 7]) {
        later(20);
        now = spot(episode);
        n.playing(asks: true);
      }
      n.ended();
      await tester.pump(const Duration(minutes: 9));
      expect(stops, isEmpty);
      await tester.pump(const Duration(minutes: 1));
      expect(stops, [true]);
    });

    testWidgets('someone at the end screen is awake', (tester) async {
      final n = start();
      for (final episode in [6, 7]) {
        later(20);
        now = spot(episode);
        n.playing(asks: true);
      }
      n.ended();
      later(1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(minutes: 11));
      expect(stops, isEmpty);
    });
  });

  group('going back', () {
    test('a night survives being written down', () {
      final nap = Nap.fromJson(jsonDecode(jsonEncode(night().toJson())))!;
      expect(nap.anime!.title, 'Story');
      expect(nap.undone(0).map((s) => s.episode), [5, 6, 7]);
      expect(nap.undone(2).map((s) => s.episode), [7]);
      expect(nap.undone(3), isEmpty);
      expect([for (var i = 0; i < 4; i++) nap.from(i)], [760, 0, 0, 190]);
      expect(night(ended: true).from(3), 0);
      expect(nap.label(nap.awake), 'Episode 5');
      expect(Nap.fromJson('nonsense'), isNull);
      expect(Nap.fromJson(const {'spots': 3}), isNull);
    });

    test('the episodes slept through are unwatched again', () async {
      final s = await app();
      for (var e = 1; e <= 7; e++) {
        await s.store.progress(show, e, 1440, 1440, completed: true);
      }
      await s.store.progress(show, 8, 190, 1440);
      final naps = Naps(s);
      await naps.save(night());
      expect(naps.last!.name, 'Story');

      final gone = await naps.goBack(night(), 0);
      expect(await gone.lists, isNull);
      final entry = s.store.entry(show)!;
      expect(entry.watched, [1, 2, 3, 4]);
      expect((entry.episode, entry.position), (5, 760));
      expect(entry.resumeFor(8), 0);
      expect(naps.last, isNull);
    });

    test('going on with the last one takes nothing back', () async {
      final s = await app();
      for (var e = 1; e <= 7; e++) {
        await s.store.progress(show, e, 1440, 1440, completed: true);
      }
      await Naps(s).goBack(night(), 3);
      final entry = s.store.entry(show)!;
      expect(entry.watched, hasLength(7));
      expect((entry.episode, entry.position), (8, 190));
    });

    test('a series goes back too', () async {
      final s = await app();
      for (final e in [5, 6, 7]) {
        await s.movies.progress(
          series,
          0,
          1440,
          season: 1,
          episode: e,
          completed: true,
        );
      }
      final gone = await Naps(s).goBack(night(title: series), 1);
      await gone.lists;
      final entry = s.movies.entry(series)!;
      expect(entry.watched, {'S1E5'});
      expect((entry.season, entry.episode, entry.position), (1, 6, 0));
    });

    test('it is gone once the show plays on, or after some days', () async {
      final s = await app();
      final naps = Naps(s);
      await naps.save(night());
      await naps.forget('another');
      expect(naps.last, isNotNull);
      await naps.forget(show.key);
      expect(naps.last, isNull);
      expect(
        night().fresh(DateTime.now().add(const Duration(days: 5))),
        isFalse,
      );
    });

    test('stats forget what was slept through, on that device', () async {
      final s = await app();
      final stats = WatchStats.of(s.store);
      final nap = night(), at = nap.stopped.time;
      for (var i = 0; i < 4; i++) {
        await stats.finished(show.key, seconds: 1440, screen: 'tv', at: at);
      }
      await Naps(s).save(nap);
      await Naps(s).goBack(nap, 0);
      final one = stats.show(show.key)!;
      expect((one.episodes, one.seconds), (1, 1440));
      expect(one.screens, {'tv': 1});
      expect(one.nights.values.single.first, 1);

      // The same night, heard of from another device.
      await s.store.set(Naps.key, null);
      await s.store.setCache('NapHere', null);
      await Naps(s).goBack(nap, 0);
      expect(stats.show(show.key)!.episodes, 1);
    });

    test(
      'the trackers go back, and a finished show is watched again',
      () async {
        final sent = <Json>[];
        final auth = AuthService(
          storage: MemoryTokens(),
          client: MockClient((r) async {
            final body = jsonDecode(r.body) as Map;
            if ((body['query'] as String).startsWith('mutation')) {
              sent.add((body['variables'] as Map).cast<String, dynamic>());
              return json({
                'data': {
                  'SaveMediaListEntry': {'id': 1},
                },
              });
            }
            return json({
              'data': {
                'Media': {
                  'mediaListEntry': {
                    'status': 'COMPLETED',
                    'progress': 8,
                    'notes': 'mine',
                  },
                },
              },
            });
          }),
        )..accounts['AniList'] = account('AniList');
        final s = await app(auth: auth);
        s.tracking.remember(show);
        final gone = await Naps(s).goBack(night(ended: true), 0);
        expect(await gone.lists, isNull);
        expect(sent.single['progress'], 4);
        expect(sent.single['status'], 'CURRENT');
        expect(
          parseSyncedResumeTag(sent.single['notes'] as String)!.forEpisode(5),
          760,
        );
        expect(sent.single['notes'], contains('mine'));
      },
    );

    test('a tracker that cannot be told is named in plain words', () async {
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((_) async => json({}, 500)),
      )..accounts['AniList'] = account('AniList');
      final s = await app(auth: auth);
      final gone = await Naps(s).goBack(night(), 0);
      expect(await gone.lists, contains('List status'));
    });
  });

  group('other devices', () {
    WatchEntry entry(List<int> watched, int updated, {Unwatched? back}) =>
        WatchEntry(
          anime: show,
          episode: 5,
          watched: watched,
          updated: updated,
          unwatched: back,
        );
    const back = (from: 5, at: 200);

    test('an older copy does not bring the episodes back', () {
      final here = entry([1, 2, 3, 4], 200, back: back);
      final there = entry([1, 2, 3, 4, 5, 6, 7], 150);
      expect(incomingResume(here, there), isNull);
      // The other device hears of it.
      final heard = incomingResume(there, here)!;
      expect(heard.watched, [1, 2, 3, 4]);
      expect(heard.unwatched, back);
    });

    test('what was watched after going back stays', () {
      final here = entry([1, 2, 3, 4], 200, back: back);
      final there = entry([1, 2, 3, 4, 5], 300, back: back);
      expect(incomingResume(here, there)!.watched, [1, 2, 3, 4, 5]);
      expect(
        incomingResume(
          there,
          entry([1, 2, 3, 4, 5, 6], 250, back: back),
        )!.watched,
        [1, 2, 3, 4, 5, 6],
      );
    });

    test('a count lowered by hand stays lowered', () async {
      final s = await app();
      await s.store.setWatchedProgress(show, 7);
      final old = s.store.entry(show)!;
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await s.store.setWatchedProgress(show, 3);
      await s.store.applyResume([old]);
      expect(s.store.entry(show)!.watched, [1, 2, 3]);
    });

    test('an older app sends the spot back without it, once', () {
      final here = entry([1, 2, 3, 4], 200, back: back).toJson();
      final theirs = {...here}..remove('unwatched');
      expect(sameSynced(theirs, here), isTrue);
      expect(sameSynced(here, here), isTrue);
      expect(sameSynced({...theirs, 'updated': 1}, here), isFalse);
      expect(sameSynced(null, here), isFalse);
    });
  });
}
