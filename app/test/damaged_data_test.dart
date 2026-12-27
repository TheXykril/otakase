import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/in_season.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/tracking.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;

Json show(int id) => {
  'id': id,
  'idMal': id,
  'title': {'romaji': 'Show $id', 'english': null, 'native': '作品'},
  'synonyms': ['Other $id'],
  'coverImage': {'large': 'https://e.com/$id.jpg'},
  'bannerImage': null,
  'description': 'About <i>this</i>',
  'format': 'TV',
  'status': 'RELEASING',
  'seasonYear': 2026,
  'episodes': 12,
  'duration': 24,
  'averageScore': 80,
  'isAdult': false,
  'genres': ['Action'],
  'nextAiringEpisode': {'episode': 5, 'airingAt': 1800000000},
  'startDate': {'year': 2026, 'month': 10, 'day': 1},
};

/// [value] with one thing in it broken: gone, of another kind, or empty.
dynamic damaged(dynamic value, Random dice) {
  if (value is Map && value.isNotEmpty && dice.nextInt(4) > 0) {
    final key = value.keys.elementAt(dice.nextInt(value.length));
    return <String, dynamic>{
      ...value.cast<String, dynamic>(),
      key: damaged(value[key], dice),
    };
  }
  if (value is List && value.isNotEmpty && dice.nextInt(4) > 0) {
    final i = dice.nextInt(value.length);
    return [...value]..[i] = damaged(value[i], dice);
  }
  return [
    null,
    7,
    -1,
    'x',
    '',
    true,
    <dynamic>[],
    <String, dynamic>{},
    2.5,
  ][dice.nextInt(9)];
}

Catalog catalog(dynamic data) => Catalog(
  client: MockClient(
    (_) async => http.Response(
      jsonEncode({'data': data}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('one damaged show does not take the others along', () async {
    final home = await catalog({
      'trending': {
        'media': [
          show(1),
          {...show(2), 'coverImage': 'broken'},
          null,
          show(3),
        ],
      },
      'recent': {
        'airingSchedules': [
          {'episode': 1, 'airingAt': 1, 'media': null},
          {'episode': 1, 'airingAt': 1, 'media': show(4)},
        ],
      },
    }).home(adult: false);
    expect(home.trending.map((a) => a.id), [1, 3]);
    expect(home.recent.map((a) => a.anime.id), [4]);
  });

  test('whatever is broken in a row, the page is there', () async {
    final dice = Random(27);
    for (var i = 0; i < 1500; i++) {
      final rows = damaged([show(1), show(2), show(3)], dice);
      final airing = damaged([
        {'episode': 1, 'airingAt': 5, 'media': show(4)},
      ], dice);
      final c = catalog({
        'trending': {'media': rows},
        'popular': {'media': rows},
        'recent': {'airingSchedules': airing},
        'Page': {
          'pageInfo': {'hasNextPage': false},
          'media': rows,
          'airingSchedules': airing,
        },
      });
      for (final ask in <Future<Object?> Function()>[
        () => c.home(adult: false),
        () => c.search('x', adult: false),
        () => c.schedule(DateTime(2026), adult: false),
        () => c.newAnime(const Season(2027, 0)),
      ]) {
        try {
          await ask();
        } catch (e) {
          fail('$e for ${jsonEncode(rows)} ${jsonEncode(airing)}');
        }
      }
    }
  });

  test('a damaged entry does not take a whole list along', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'data': {
            'MediaListCollection': {
              'lists': [
                null,
                {
                  'entries': [
                    {'status': 'CURRENT', 'progress': 1, 'media': show(1)},
                    {'status': 'CURRENT', 'progress': 1, 'media': null},
                    null,
                    {'status': 'PLANNING', 'progress': 0, 'media': show(2)},
                  ],
                },
              ],
            },
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    final auth = AuthService(storage: MemoryTokens(), client: client)
      ..accounts['AniList'] = Account(
        service: 'AniList',
        token: 'x',
        refresh: '',
        expires: DateTime.now().add(const Duration(days: 30)),
        username: 'viewer',
        userId: 7,
      );
    final store = AppStore(await SharedPreferences.getInstance());
    final tracking = TrackingService(auth, store: store);
    final page = await tracking.list('AniList', adult: false);
    expect(page.entries.map((e) => e.anime.id), [1, 2]);
    tracking.dispose();
  });

  test('a damaged row of the history leaves the rest of it', () async {
    SharedPreferences.setMockInitialValues({});
    final before = AppStore(await SharedPreferences.getInstance());
    for (var i = 1; i < 4; i++) {
      await before.progress(Anime.fromJson(show(i)), 2, 100, 1440);
    }
    final rows =
        jsonDecode(before.preferences.getString('history.v1')!) as List;
    rows.insert(1, {'anime': 'gone'});
    rows.insert(0, null);
    await before.preferences.setString('history.v1', jsonEncode(rows));
    final after = AppStore(before.preferences);
    expect(after.allHistory.map((e) => e.anime.id).toSet(), {1, 2, 3});
  });
}
