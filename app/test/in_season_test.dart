import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/continuation.dart';
import 'package:otakase/data/episode_alerts.dart';
import 'package:otakase/data/in_season.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

int epoch(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;

/// One new anime as AniList answers. [airs] is when its episode [next] is on.
Json fresh(
  int id,
  String title, {
  (int, int, int) from = (2027, 1, 6),
  DateTime? airs,
  int next = 1,
  int? after,
}) => {
  'id': id,
  'type': 'ANIME',
  'title': {'english': title},
  'format': 'TV',
  'status': 'NOT_YET_RELEASED',
  'episodes': 12,
  'duration': 24,
  'genres': ['Action', 'Slice of Life', 'Drama'],
  'description': 'About $title.\n\nMore about it.',
  'startDate': {'year': from.$1, 'month': from.$2, 'day': from.$3},
  if (airs != null)
    'nextAiringEpisode': {'episode': next, 'airingAt': epoch(airs)},
  'relations': {
    'edges': [
      {
        'relationType': 'SOURCE',
        'node': {'id': 900, 'type': 'MANGA'},
      },
      if (after != null)
        {
          'relationType': 'PREQUEL',
          'node': {
            'id': after,
            'type': 'ANIME',
            'format': 'TV',
            'episodes': 12,
            'title': {'english': '$title, first season'},
          },
        },
    ],
  },
};

SeasonShow card(
  int id, {
  (int, int, int) from = (2027, 1, 6),
  DateTime? airs,
  int next = 1,
  int? after,
}) => SeasonShow.fromJson(
  fresh(id, 'Show $id', from: from, airs: airs, next: next, after: after),
);

void main() {
  test('a season is due three weeks before it starts', () {
    Season due(int month, int day) => Season.due(DateTime(2026, month, day));
    expect(due(12, 10).name, 'Fall 2026');
    expect(due(12, 11).name, 'Winter 2027');
    expect(due(1, 5).name, 'Winter 2026');
    expect(due(3, 11).name, 'Spring 2026');
    expect(due(6, 30).name, 'Summer 2026');
    expect(due(12, 11).opens, DateTime(2026, 12, 11));
    expect(due(12, 11).code, 'WINTER');
  });

  test('a card knows its day and what came before', () {
    final known = card(1, airs: DateTime(2027, 1, 6, 17, 45), after: 7);
    expect(known.starts, DateTime(2027, 1, 6, 17, 45));
    expect(known.weekday, DateTime.wednesday - 1);
    expect(known.follows?.id, 7);
    expect(card(2).starts, DateTime(2027, 1, 6));
    expect(card(2).follows, isNull);
    final month = card(3, from: (2027, 1, 0));
    expect(month.starts, isNull);
    expect(month.weekday, isNull);
    // Once it runs, the week goes by its next episode.
    final running = card(
      4,
      from: (2027, 1, 6),
      airs: DateTime(2027, 1, 14, 0, 30),
      next: 2,
    );
    expect(running.starts, DateTime(2027, 1, 6));
    expect(running.weekday, DateTime.thursday - 1);
  });

  test('sequels of what was finished come first', () {
    final stack = SeasonStack(
      [card(1), card(2, after: 20), card(3, after: 30), card(4), card(5)],
      SeasonPicks(skipped: {4}, kept: {5}),
      statusOf: (_) => '',
      seen: (a) => (episodes: 12, done: a.id == 30),
    );
    expect(stack.left.map((s) => s.anime.id), [3, 1, 2]);
    expect(stack.kept.map((s) => s.anime.id), [5]);
    expect(stack.answered, 2);
  });

  test('what is on a list needs no card, and dropped is not kept', () {
    const lists = {1: 'CURRENT', 2: 'PLANNING', 3: 'DROPPED'};
    final stack = SeasonStack(
      [for (var id = 1; id <= 4; id++) card(id)],
      SeasonPicks(kept: {3}),
      statusOf: (a) => lists[a.id] ?? '',
      seen: (_) => (episodes: 0, done: false),
    );
    expect(stack.kept.map((s) => s.anime.id), [1, 2]);
    expect(stack.left.map((s) => s.anime.id), [4]);
  });

  test('a week starts on Monday and ends with what has no day', () {
    final week = weekOf([
      card(1, airs: DateTime(2027, 1, 6, 23)),
      card(2, airs: DateTime(2027, 1, 6, 15, 30)),
      card(3),
      card(4, from: (2027, 1, 11)),
      card(5, from: (2027, 0, 0)),
    ]);
    expect(week[0].map((s) => s.anime.id), [4]);
    expect(week[2].map((s) => s.anime.id), [2, 1, 3]);
    expect(week[7].map((s) => s.anime.id), [5]);
  });

  test('answers are kept for three seasons', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    for (var quarter = 0; quarter < 4; quarter++) {
      await SeasonPicks(
        skipped: {quarter},
        kept: {10 + quarter},
        unsent: {10 + quarter},
        count: 85,
        left: 40,
      ).save(store, Season(2027, quarter));
    }
    expect(SeasonPicks.read(store, const Season(2027, 0)).count, 0);
    final last = SeasonPicks.read(store, const Season(2027, 3));
    expect(last.skipped, {3});
    expect(last.kept, {13});
    expect(last.unsent, {13});
    expect((last.count, last.left), (85, 40));
    await store.set(SeasonPicks.key, 'damaged');
    expect(SeasonPicks.read(store, const Season(2027, 3)).kept, isEmpty);
  });

  test('first episodes are followed until two days after they came out', () {
    final now = DateTime(2027, 1, 8, 12);
    final first = firstEpisodes([
      card(1, from: (2027, 1, 9), airs: DateTime(2027, 1, 9, 15)),
      card(2, from: (2027, 1, 8), airs: DateTime(2027, 1, 15, 10), next: 2),
      card(3, from: (2027, 1, 4), airs: DateTime(2027, 1, 11, 10), next: 2),
      card(4, from: (2027, 1, 20)),
      card(5, from: (2027, 1, 0)),
    ], now);
    expect(first.map((e) => (e.anime.id, e.episode, e.airingAt)), [
      (1, 1, epoch(DateTime(2027, 1, 9, 15))),
      (2, 1, epoch(DateTime(2027, 1, 8))),
      (4, 1, 0),
      (5, 1, 0),
    ]);
  });

  test('a first episode without a time is not called out', () async {
    SharedPreferences.setMockInitialValues({});
    final said = <String>[];
    final alerts = EpisodeAlerts(await SharedPreferences.getInstance())
      ..show = (out) => said.add(out.headline);
    addTearDown(alerts.dispose);
    alerts.watch([
      UpcomingEpisode(card(1).anime, 1, 0),
      UpcomingEpisode(card(2).anime, 1, epoch(DateTime(2020))),
    ], on: true);
    expect(said, ['Episode 1 of Show 2 is out']);
  });

  test('AniList is asked for the whole season, page by page', () async {
    final asked = <Map<String, dynamic>>[];
    final catalog = Catalog(
      client: MockClient((request) async {
        final variables = (jsonDecode(request.body) as Map)['variables'] as Map;
        asked.add(variables.cast());
        final page = variables['page'] as int;
        return http.Response(
          jsonEncode({
            'data': {
              'Page': {
                'pageInfo': {'hasNextPage': page < 2},
                // AniList moves shows between pages while it is asked.
                'media': [
                  fresh(page, 'Show $page'),
                  fresh(page + 1, 'Show ${page + 1}'),
                  {...fresh(50 + page, 'Hidden'), 'isAdult': true},
                ],
              },
            },
          }),
          200,
        );
      }),
    );
    final shows = await catalog.newAnime(const Season(2027, 0));
    expect(shows.map((s) => s.anime.id), [1, 2, 3]);
    expect(asked, [
      {'season': 'WINTER', 'year': 2027, 'page': 1},
      {'season': 'WINTER', 'year': 2027, 'page': 2},
    ]);
    await catalog.newAnime(const Season(2027, 0));
    expect(asked, hasLength(2));
  });
}
