// The book of a year: what counts as watched in it, from which source, and
// what its pages say.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/movies.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/tracking.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/data/watch_stats.dart';
import 'package:otakase/data/your_year.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens, account, json;

int seconds(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;

Json media(int id, {int episodes = 12, String format = 'TV', bool r = false}) =>
    {
      'id': id,
      'idMal': id + 1000,
      'title': {'romaji': 'Show $id'},
      'format': format,
      'duration': format == 'MOVIE' ? 100 : 24,
      'episodes': episodes,
      'isAdult': r,
      'coverImage': {'large': 'https://art.invalid/$id.jpg'},
    };

Json line(
  Json media,
  DateTime at, {
  String status = 'watched episode',
  String? progress,
}) => {
  'createdAt': seconds(at),
  'status': status,
  'progress': progress,
  'media': media,
};

const show = YearTitle('al:1', 'Show 1');
const film = YearTitle('al:2', 'Film 2', film: true);

class _Core extends CoreClient {
  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async => {};
}

Future<YearReader> reader(
  Future<http.Response> Function(http.Request) answer, {
  bool aniList = true,
  bool trakt = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore(await SharedPreferences.getInstance());
  final auth = AuthService(storage: MemoryTokens(), client: MockClient(answer));
  addTearDown(auth.dispose);
  if (aniList) auth.accounts['AniList'] = account('AniList');
  final tokens = MemoryTokens();
  if (trakt) {
    await tokens.write(
      traktTokenKey,
      jsonEncode({'access_token': 'tok', 'expires_in': 0}),
    );
  }
  final films = Trakt(client: MockClient(answer), storage: tokens);
  addTearDown(films.dispose);
  await films.load();
  return YearReader(
    auth: auth,
    tracking: TrackingService(auth),
    trakt: films,
    movies: MovieService(trakt: films, core: _Core(), store: store),
    store: store,
    wait: Duration.zero,
  );
}

Map<String, dynamic> log(List<Json> lines) => {
  'data': {
    for (var i = 0; i < 4; i++)
      'p$i': {
        'pageInfo': {'hasNextPage': false},
        'activities': i == 0 ? lines : const [],
      },
  },
};

Map<String, dynamic> lists(List<Json> entries) => {
  'data': {
    'Viewer': {
      'options': {'displayAdultContent': true},
    },
    'MediaListCollection': {
      'lists': [
        {'entries': entries},
      ],
    },
  },
};

void main() {
  test('the book of a year is there from December until the next one', () {
    expect(bookYear(DateTime(2026, 12)), 2026);
    expect(bookYear(DateTime(2027, 11, 30)), 2026);
    expect(bookSeason(DateTime(2026, 12, 25)), isFalse);
    expect(bookSeason(DateTime(2026, 12, 26)), isTrue);
    expect(bookSeason(DateTime(2027, 1, 7, 23)), isTrue);
    expect(bookSeason(DateTime(2027, 1, 8)), isFalse);
  });

  test('the log counts each episode once, and rewatches again', () {
    final day = DateTime(2026, 3, 1, 20);
    final watched = watchedInLog([
      line(media(1), day, progress: '1'),
      line(media(1), day.add(const Duration(days: 1)), progress: '1 - 3'),
      line(media(1), day.add(const Duration(days: 9)), status: 'completed'),
      line(
        media(1),
        day.add(const Duration(days: 20)),
        status: 'rewatched episode',
        progress: '1 - 2',
      ),
      line(media(2), day, status: 'plans to watch'),
      line(media(2, format: 'MOVIE', episodes: 1), day, status: 'completed'),
      line(media(3), day, status: 'paused watching'),
      {'createdAt': 1, 'status': 'watched episode', 'media': null},
    ]);
    expect([for (final w in watched) w.count], [1, 2, 1, 2, 1]);
    expect(watched.last.title.film, isTrue);
    expect(watched.last.minutes, 100);
  });

  test('a finished show whose last episode has a line is not one more', () {
    final day = DateTime(2026, 3, 1, 20);
    final watched = watchedInLog([
      line(media(1, episodes: 3), day, progress: '1 - 3'),
      line(media(1, episodes: 3), day, status: 'completed'),
    ]);
    expect([for (final w in watched) w.count], [3]);
  });

  test('an evening of filling the list does not count as watching', () {
    final evening = DateTime(2026, 2, 3, 20);
    final watched = watchedInLog([
      line(media(1), evening, progress: '1 - 2'),
      line(media(9, episodes: 900), evening, progress: '1 - 800'),
      for (var id = 20; id < 30; id++)
        line(media(id, format: 'MOVIE'), evening, status: 'completed'),
      // A long day of watching, and a film at the end of it.
      line(
        media(40, episodes: 40),
        evening.add(const Duration(days: 5)),
        progress: '1 - 30',
      ),
      line(
        media(41, format: 'MOVIE', episodes: 1),
        evening.add(const Duration(days: 5)),
        status: 'completed',
      ),
    ]);
    final book = YearBook.of(2026, [
      ...watched,
      // The list says so too, with that evening's date.
      ...watchedInLists(
        2026,
        [
          ListEntry(
            Anime.fromJson(media(9, episodes: 900)),
            'CURRENT',
            800,
            startedAt: const FuzzyDate(year: 2026, month: 2, day: 3),
          ),
        ],
        watched,
        alone: false,
      ),
    ]);
    expect(book.episodes, 2 + 30);
    expect(book.films, 1);
  });

  test('a list fills in what the log does not have', () {
    final anime = Anime.fromJson(media(1));
    ListEntry entry({
      FuzzyDate started = const FuzzyDate(),
      FuzzyDate completed = const FuzzyDate(),
      int progress = 12,
    }) => ListEntry(
      anime,
      'COMPLETED',
      progress,
      startedAt: started,
      completedAt: completed,
    );
    final have = [Watched(show, DateTime(2026, 5, 1, 20), count: 4)];
    int added(ListEntry e, {bool alone = false}) => watchedInLists(
      2026,
      [e],
      have,
      alone: alone,
    ).fold(0, (sum, w) => sum + w.count);

    expect(added(entry(started: const FuzzyDate(year: 2026, month: 4))), 8);
    // Started before: nobody knows how much of it was this year.
    expect(
      added(
        entry(
          started: const FuzzyDate(year: 2025, month: 12),
          completed: const FuzzyDate(year: 2026, month: 6),
        ),
      ),
      0,
    );
    // Finished without a start only counts where there is no log to say more.
    const ended = FuzzyDate(year: 2026, month: 6, day: 2);
    expect(added(entry(completed: ended)), 0);
    expect(added(entry(completed: ended), alone: true), 8);
  });

  test('this device is believed where it saw as much as the tracker', () {
    final night = DateTime(2026, 5, 2, 1, 30);
    final have = [
      Watched(show, DateTime(2026, 4, 1, 20), count: 2, length: 24),
      Watched(show, DateTime(2026, 5, 2, 9), count: 3, length: 24),
      Watched(film, DateTime(2026, 5, 3, 21), length: 100),
    ];
    ShowStats stats(int count) => ShowStats(
      episodes: count,
      seconds: count * 23 * 60,
      nights: {
        '2026-05-01': [count, seconds(night)],
        '2025-05-01': [7, seconds(DateTime(2025, 5, 1, 22))],
      },
    );
    final more = withDevice(2026, have, {'al:1': stats(3)}, (_) => null);
    expect(more, hasLength(3));
    expect(more.last.at, night);
    expect(more.last.day, DateTime(2026, 5));
    expect(more.last.length, 23);

    // It saw only one of the three: another device has the rest.
    expect(withDevice(2026, have, {'al:1': stats(1)}, (_) => null), have);

    // Unknown to the trackers, it needs a name to be in the book.
    expect(withDevice(2026, have, {'al:8': stats(3)}, (_) => null), have);
    expect(
      withDevice(2026, have, {
        'al:8': stats(3),
      }, (key) => YearTitle(key, 'Show 8')).last.title.name,
      'Show 8',
    );
  });

  test('the night over New Year stays in the year it began', () {
    final book = YearBook.of(2026, [
      Watched(show, DateTime(2026, 1, 1, 2), length: 24),
      Watched(show, DateTime(2026, 1, 1, 20), length: 24),
      Watched(show, DateTime(2027, 1, 1, 3), count: 4, length: 24),
      Watched(show, DateTime(2027, 1, 1, 12), length: 24),
    ]);
    expect(book.episodes, 5);
    expect(book.months.first?.name, 'Show 1');
    expect(book.months.last?.name, 'Show 1');
    expect(book.months[5], isNull);
    expect(book.night!.night, DateTime(2026, 12, 31));
    expect(book.night!.until, DateTime(2027, 1, 1, 3));
  });

  test('what is private or 18+ counts, but is never named', () {
    const quiet = YearTitle('al:5', 'Secret', quiet: true);
    final book = YearBook.of(
      2026,
      [
        Watched(quiet, DateTime(2026, 5, 1, 20), count: 6, length: 24),
        Watched(show, DateTime(2026, 6, 1, 20), length: 24),
      ],
      scores: {'al:5': 10},
    );
    expect(book.episodes, 7);
    expect(jsonEncode(book.toJson()), isNot(contains('Secret')));
    expect(book.night!.count, 6);
    expect(book.night!.title, isNull);
    expect(
      watchedInLog(
        [
          line(media(1), DateTime(2026, 5), progress: '1'),
          line(media(2, r: true), DateTime(2026, 5), progress: '1'),
          line(media(3), DateTime(2026, 5), progress: '1'),
        ],
        private: {'al:3'},
      ).map((w) => w.title.quiet),
      [false, true, true],
    );
  });

  test('scores and weekdays need enough to say something', () {
    final titles = [for (var i = 0; i < 8; i++) YearTitle('al:$i', 'Show $i')];
    Watched one(int i) => Watched(
      titles[i % 8],
      // Saturdays, then the days after them.
      DateTime(2026, 1, 3 + i ~/ 2 * 7 + i % 2, 20),
      count: i.isEven ? 3 : 1,
      length: 24,
    );
    final little = YearBook.of(
      2026,
      [for (var i = 0; i < 6; i++) one(i)],
      scores: {'al:1': 9, 'al:2': 8, 'al:77': 10},
    );
    expect(little.week, isEmpty);
    expect(little.best, isEmpty);
    final much = YearBook.of(
      2026,
      [for (var i = 0; i < 20; i++) one(i)],
      scores: {for (var i = 0; i < 8; i++) 'al:$i': i.toDouble()},
    );
    expect(much.week.indexOf(much.week.reduce((a, b) => a > b ? a : b)), 5);
    expect(much.best.first.score, 7);
    expect(much.best, hasLength(6));
    expect(much.most, hasLength(5));
  });

  test('a book is the same after it was kept', () {
    final book = YearBook.of(
      2026,
      [
        for (var d = 0; d < 40; d++)
          Watched(show, DateTime(2026, 2, 1 + d, 21), count: 2, length: 24),
        Watched(film, DateTime(2026, 9, 5, 22), length: 100),
      ],
      scores: {'al:1': 8.5, 'al:2': 7},
    );
    final again = YearBook.fromJson(
      jsonDecode(jsonEncode(book.toJson())) as Json,
    );
    expect(again.toJson(), book.toJson());
    expect(again.hours, book.hours);
  });

  test('AniList is read for the year, and rests when it asks to', () async {
    final asked = <Json>[];
    var busy = true;
    final year = await reader((r) async {
      final body = jsonDecode(r.body) as Json;
      if ('${body['query']}'.contains('MediaListCollection')) {
        return json(
          lists([
            {
              'status': 'CURRENT',
              'progress': 3,
              'score': 90,
              'private': true,
              'media': media(1),
            },
          ]),
        );
      }
      if (busy) {
        busy = false;
        return json({'errors': []}, 429);
      }
      asked.add((body['variables'] as Map).cast<String, dynamic>());
      return json(
        log([
          line(media(1), DateTime(2026, 5, 1, 20), progress: '1 - 3'),
          line(media(2), DateTime(2026, 5, 2, 20), progress: '1'),
        ]),
      );
    });
    final book = await year.read(2026);
    expect(book.missing, isEmpty);
    expect(book.episodes, 4);
    expect([for (final s in book.most) s.title.name], ['Show 2']);
    expect(asked.single['from'], seconds(DateTime(2026, 1, 1, 6)) - 1);
    expect(asked.single['to'], seconds(DateTime(2027, 1, 1, 6)));
    expect(year.saved(2026)!.toJson(), book.toJson());

    // Someone else's sign-in does not get it.
    year.auth.accounts.clear();
    expect(year.saved(2026), isNull);
  });

  test('without its tracker a book is not kept', () async {
    final year = await reader((_) async => json({}, 500));
    final book = await year.read(2026);
    expect(book.empty, isTrue);
    expect(book.missing, ['AniList']);
    expect(year.saved(2026), isNull);
  });

  test('Trakt gives films and series, and leaves what was added in bulk '
      'without a time', () async {
    final asked = <Uri>[];
    Json movie(int id) => {
      'title': 'Film $id',
      'year': 2020,
      'runtime': 120,
      'ids': {'trakt': id},
    };
    final year = await reader(aniList: false, trakt: true, (r) async {
      asked.add(r.url);
      if (r.url.path == '/sync/history') {
        return json([
          for (var i = 0; i < 4; i++)
            {
              'watched_at': '2026-02-01T10:00:00.000Z',
              'type': 'movie',
              'movie': movie(i),
            },
          {
            'watched_at': '2026-08-01T19:00:00.000Z',
            'type': 'episode',
            'episode': {'season': 1, 'number': 2, 'runtime': 44},
            'show': {
              'title': 'Series',
              'runtime': 40,
              'ids': {'trakt': 9},
            },
          },
        ]);
      }
      if (r.url.path == '/sync/ratings/movies') {
        return json([
          for (var i = 0; i < 4; i++) {'rating': 10 - i, 'movie': movie(i)},
        ]);
      }
      return json([]);
    });
    final book = await year.read(2026);
    final history = asked.firstWhere((u) => u.path == '/sync/history');
    expect(
      DateTime.parse(history.queryParameters['start_at']!),
      DateTime(2026, 1, 1, 6).toUtc(),
    );
    expect(
      DateTime.parse(history.queryParameters['end_at']!),
      DateTime(2027, 1, 1, 6).toUtc(),
    );
    expect(book.films, 4);
    expect(book.episodes, 1);
    expect(book.minutes, 4 * 120 + 44);
    expect(book.first!.title.name, 'Series');
    expect(
      [for (final b in book.best) b.title.name],
      ['Film 0', 'Film 1', 'Film 2', 'Film 3'],
    );
  });
}
