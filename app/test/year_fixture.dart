// A year of watching on this device, for the tests of the book of a year.
import 'dart:convert';

import 'package:otakase/data/models.dart';
import 'package:otakase/data/watch_stats.dart';
import 'package:otakase/services.dart';

import 'site_fixture.dart';

/// Has [s] watch the site's shows and a film all through 2026: something
/// every third day, nothing in July, and nine episodes on the night of
/// 14 March.
Future<void> watchThrough2026(AppServices s) async {
  final film = Anime.fromJson({
    ...shows[1].toJson(),
    'id': 990001,
    'idMal': 0,
    'format': 'MOVIE',
    'duration': 104,
  });
  for (final show in [...shows, film]) {
    await s.store.progress(show, 1, 60, 1440);
  }
  final stats = <String, ShowStats>{};
  void watch(Anime show, DateTime until, int count) {
    final minutes = show.format == 'MOVIE' ? 104 : 24;
    final of = stats.putIfAbsent(show.key, ShowStats.new)
      ..episodes += count
      ..seconds += count * minutes * 60;
    of.nights[nightOf(until)] = [count, until.millisecondsSinceEpoch ~/ 1000];
  }

  for (var day = 2; day < 364; day += 3) {
    final at = DateTime(2026, 1, 1 + day, 22, 40);
    if (at.month == 7) continue;
    final show = shows[(at.month * 5) % shows.length];
    watch(show, at, at.weekday >= 6 ? 4 : 2);
    if (day % 30 == 2) watch(film, at.add(const Duration(hours: 1)), 1);
  }
  watch(shows[4], DateTime(2026, 3, 15, 4, 20), 9);
  await s.store.preferences.setString(
    '${s.store.namespace}watchstats.v1',
    jsonEncode({for (final e in stats.entries) e.key: e.value.toJson()}),
  );
}
