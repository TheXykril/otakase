import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/continuation.dart';
import 'package:otakase/data/episode_alerts.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/trakt.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('computers say once that a followed episode is out', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var now = DateTime.utc(2026, 11, 12, 12);
    final alerts = EpisodeAlerts(prefs, now: () => now);
    addTearDown(alerts.dispose);
    final said = <String>[];
    void say(EpisodeOut out) => said.add(out.headline);
    alerts.show = say;
    final at = now.millisecondsSinceEpoch ~/ 1000 + 3600;
    final upNext = [
      UpcomingEpisode(Anime(id: 5, title: 'Show'), 4, at),
      // Only AniList shows are followed.
      UpcomingEpisode(Anime(id: 0, malId: 9, title: 'Other'), 2, at),
    ];
    alerts.watch(upNext, on: true);
    expect(said, isEmpty);
    now = now.add(const Duration(hours: 2));
    alerts.check();
    expect(said, ['Episode 4 of Show is out']);
    alerts.check();
    // A restart remembers it was said.
    final again = EpisodeAlerts(prefs, now: () => now)..show = say;
    addTearDown(again.dispose);
    again.watch(upNext, on: true);
    expect(said, hasLength(1));
    // Off stops it.
    alerts.watch([
      UpcomingEpisode(Anime(id: 6, title: 'New'), 1, at),
    ], on: false);
    alerts.check();
    expect(said, hasLength(1));
  });

  test('what came out waits until it was seen or watched', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var now = DateTime.utc(2026, 11, 12, 12);
    EpisodeAlerts start({String profile = ''}) {
      final alerts = EpisodeAlerts(prefs, namespace: profile, now: () => now);
      addTearDown(alerts.dispose);
      return alerts;
    }

    UpcomingEpisode soon(int id, int episode) => UpcomingEpisode(
      Anime(id: id, title: 'Show $id', cover: 'c$id', description: 'Long'),
      episode,
      now.millisecondsSinceEpoch ~/ 1000 + 3600 * id,
    );

    final first = start();
    var told = 0;
    first.addListener(() => told++);
    first.watch([soon(1, 4), soon(2, 9)], on: true);
    expect(first.out, isEmpty);

    // Both came out while the app was closed. The lists know the next ones
    // by now, so only what was kept tells.
    now = now.add(const Duration(hours: 3));
    final second = start();
    second.watch([soon(1, 5)], on: true);
    expect(second.out.map((e) => e.id), ['2:9', '1:4']);
    expect(second.out.first.anime!.cover, 'c2');
    expect(second.out.first.anime!.description, isEmpty);
    expect(second.unread, 2);
    expect(told, 0);
    // Another profile has its own.
    expect(start(profile: 'two.').out, isEmpty);

    expect(second.newest, {2: 9, 1: 4});

    second.markRead('2:9');
    expect(start().unread, 1);
    second.markRead();
    expect(start().unread, 0);
    expect(start().out, hasLength(2));

    // Watched on another device, says the tracker.
    second.watch(
      [soon(1, 5)],
      on: true,
      watched: (out) => out.anime!.id == 1 && out.episode == 4,
    );
    expect(
      {for (final e in start().out) e.id: e.watched},
      {'2:9': false, '1:4': true},
    );

    // Two weeks later nobody waits for it any more.
    now = now.add(const Duration(days: 15));
    expect(second.out, isEmpty);
    now = now.subtract(const Duration(days: 15));
    second.watch(const [], on: false);
    expect(start().out, isEmpty);
  });

  test('series from the Trakt calendar come out beside anime', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var now = DateTime.utc(2026, 11, 12, 12);
    final alerts = EpisodeAlerts(prefs, now: () => now);
    addTearDown(alerts.dispose);
    int hours(int n) => now.millisecondsSinceEpoch ~/ 1000 + 3600 * n;
    final severance = MediaTitle.fromJson({
      'kind': 'show',
      'trakt': 7,
      'title': 'Severance',
      'fanart': 'wide',
    });
    alerts.watchSeries([
      EpisodeOut.series(severance, 2, 1, hours(1)),
      EpisodeOut.series(severance, 2, 2, hours(100)),
      EpisodeOut.series(severance, 1, 9, hours(1)),
    ], watched: (out) => out.season == 1);
    // What the lists follow is not lost by that, nor the other way round.
    alerts.watch([
      UpcomingEpisode(Anime(id: 5, title: 'Show'), 4, hours(2)),
    ], on: true);
    now = now.add(const Duration(hours: 3));
    alerts.check();
    expect(
      [for (final e in alerts.fresh) e.headline],
      ['Episode 4 of Show is out', 'S2 E1 of Severance is out'],
    );
    final kept = EpisodeAlerts(prefs, now: () => now).out.last;
    expect((kept.title, kept.wide, kept.season), ('Severance', 'wide', 2));
    expect(kept.words, 'S2 E1 is out');
  });
}
