import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/downloads.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/movies.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/home_page.dart';
import 'package:otakase/ui/list_shelf.dart';
import 'package:otakase/ui/more_page.dart';
import 'package:otakase/ui/movies_pages.dart';
import 'package:otakase/ui/search_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryTokens implements TokenStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async {
    value == null ? values.remove(key) : values[key] = value;
  }
}

/// Answers the movie operations the way the Go core does.
class MovieCore extends CoreClient {
  final calls = <Json>[];
  final missing = <String>{};
  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    calls.add(input);
    switch (input['operation']) {
      case 'movie_providers':
        return {
          'providers': [
            {
              'name': 'vidsrc',
              'label': 'vidsrc',
              'language': 'en',
              'series': true,
            },
            {
              'name': '8filmai',
              'label': '8Filmai',
              'language': 'lt',
              'series': true,
            },
            {
              'name': 'filmukas',
              'label': 'Filmukas',
              'language': 'lt',
              'series': false,
            },
          ],
        };
      case 'movie_match':
        if (missing.contains(input['provider'])) {
          throw const CoreFailure('not_found', 'No match');
        }
        return {
          'movie': {
            'provider': input['provider'],
            'path': '/p/${input['provider']}',
            'title': 'x',
          },
        };
      case 'movie_resolve':
        return {
          'stream': {
            'url':
                'https://cdn.example/${(input['movie'] as Map)['provider']}.m3u8',
            'hls': true,
            'headers': {'Referer': 'https://site.example/'},
            'server': 'server 3',
            'audio_language': 'lt',
            'subtitles': [],
          },
        };
      case 'download_start':
        return {'id': 7};
      case 'download_status':
        return {
          'downloads': [
            {
              'id': 7,
              'state': 'done',
              'bytes': 2048,
              'total': 2048,
              'path': '${input['path'] ?? '/tmp/x'}.mp4',
            },
          ],
        };
    }
    return {};
  }
}

const film = MediaTitle(
  kind: 'movie',
  trakt: 102156,
  title: 'Interstellar',
  imdb: 'tt0816692',
  year: 2014,
);
const series = MediaTitle(
  kind: 'show',
  trakt: 1388,
  title: 'Breaking Bad',
  imdb: 'tt0903747',
  year: 2008,
);

Future<AppStore> freshStore([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return AppStore(await SharedPreferences.getInstance());
}

Trakt offlineTrakt({http.Client? client}) => Trakt(
  client: client ?? MockClient((r) async => http.Response('[]', 200)),
  storage: MemoryTokens(),
);

void main() {
  test('Trakt titles carry posters as full addresses', () {
    final t = MediaTitle.fromTrakt({
      'title': 'Verity',
      'year': 2026,
      'ids': {'trakt': 1043653, 'imdb': 'tt32261958', 'slug': 'verity-2026'},
      'images': {
        'poster': [
          'media.trakt.tv/images/movies/001/043/653/posters/medium/3440b41fbc.jpg.webp',
        ],
        'fanart': <String>[],
      },
      'genres': ['thriller'],
    }, 'movie');
    expect(t.poster, startsWith('https://media.trakt.tv/'));
    expect(t.fanart, isEmpty);
    expect(t.key, 'movie:1043653');
    expect(MediaTitle.fromJson(t.toJson()).poster, t.poster);
  });

  test('sources follow the language order and the remembered source', () async {
    final store = await freshStore();
    final movies = MovieService(
      trakt: offlineTrakt(),
      core: MovieCore(),
      store: store,
    );
    expect((await movies.sourcesFor(film)).map((s) => s.name), [
      'vidsrc',
      '8filmai',
      'filmukas',
    ]);
    await store.set('MovieLanguages', ['lithuanian', 'english']);
    expect((await movies.sourcesFor(film)).map((s) => s.name), [
      '8filmai',
      'filmukas',
      'vidsrc',
    ]);
    // Filmukas has no series.
    expect((await movies.sourcesFor(series)).map((s) => s.name), [
      '8filmai',
      'vidsrc',
    ]);
    await movies.rememberSource(film, 'vidsrc');
    expect((await movies.sourcesFor(film)).first.name, 'vidsrc');
  });

  test(
    'resolve falls through to the next language and skips failed servers',
    () async {
      final store = await freshStore();
      await store.set('MovieLanguages', ['lithuanian', 'english']);
      final core = MovieCore()..missing.addAll({'8filmai', 'filmukas'});
      final trakt = offlineTrakt(
        client: MockClient(
          (r) async => http.Response.bytes(
            utf8.encode(
              r.url.path.endsWith('/translations/lt')
                  ? jsonEncode([
                      {'title': 'Tarp žvaigždžių'},
                    ])
                  : '[]',
            ),
            200,
          ),
        ),
      );
      final movies = MovieService(trakt: trakt, core: core, store: store);
      final steps = <String>[];
      final p = await movies.resolve(
        film,
        scope: RequestScope(),
        status: steps.add,
        skip: {'vidsrc:server 1', '8filmai:server 2'},
      );
      // The loading screen never names a source.
      expect(steps, isNotEmpty);
      expect(steps.toSet(), {'Finding a copy'});
      expect(p.source.name, 'vidsrc');
      expect(p.stream.url, 'https://cdn.example/vidsrc.m3u8');
      expect(p.server, 'server 3');
      final matches = core.calls
          .where((c) => c['operation'] == 'movie_match')
          .toList();
      expect(matches.first['provider'], '8filmai');
      expect(matches.first['titles'], ['Tarp žvaigždžių', 'Interstellar']);
      final resolve = core.calls.lastWhere(
        (c) => c['operation'] == 'movie_resolve',
      );
      expect(resolve['skip'], ['server 1']);
      // One missing title says nothing of the source, and a copy only
      // found is not yet known to play.
      expect(store.providerHealth['movie:8filmai'], isNull);
      expect(store.providerHealth['movie:vidsrc'], isNull);
      // Nor is it remembered for the title before it has played: a copy that
      // never loads must not go before the viewer's language next time.
      expect(movies.rememberedSource(film), isNull);
    },
  );

  test('diagnostics check finds a film and a stream on each source', () async {
    final store = await freshStore();
    final core = MovieCore()..missing.add('filmukas');
    final movies = MovieService(
      trakt: offlineTrakt(),
      core: core,
      store: store,
    );
    final sources = await movies.sources();
    final scope = RequestScope();
    expect(await movies.check(sources[0], scope), 'Working');
    expect(await movies.check(sources[2], scope), 'No match');
    expect(store.providerHealth['movie:vidsrc'], 'Working');
    expect(store.providerHealth['movie:filmukas'], 'No match');
    final match = core.calls.firstWhere(
      (c) => c['operation'] == 'movie_match' && c['provider'] == 'vidsrc',
    );
    expect(match['imdb'], 'tt1375666');
    expect(
      core.calls.firstWhere((c) => c['operation'] == 'movie_resolve')['probe'],
      isTrue,
    );
    expect(
      core.calls.where((c) => c['operation'] == 'movie_resolve'),
      hasLength(1),
    );
  });

  testWidgets('a film that plays leaves the rest of the app alone', (
    tester,
  ) async {
    final store = (await tester.runAsync(freshStore))!;
    MovieService service() =>
        MovieService(trakt: offlineTrakt(), core: MovieCore(), store: store);
    final movies = service();
    await movies.progress(film, 60, 9000);
    var notified = 0;
    movies.addListener(() => notified++);
    for (var i = 1; i <= 5; i++) {
      await movies.progress(film, 60 + i * 5, 9000, quiet: true);
      await tester.pump(const Duration(seconds: 5));
    }
    expect(movies.entry(film)!.position, 85);
    expect(notified, 0);
    expect(service().entry(film)!.position, 60, reason: 'not written yet');
    await tester.pump(AppStore.historyWriteDelay);
    expect(service().entry(film)!.position, 85);

    // Pausing or leaving announces it once and writes it at once.
    await movies.progress(film, 90, 9000, quiet: true);
    await movies.flush();
    await movies.flush();
    expect(notified, 1);
    expect(service().entry(film)!.position, 90);

    // So does a profile that closes.
    await movies.progress(film, 95, 9000, quiet: true);
    movies.dispose();
    await tester.pump();
    expect(service().entry(film)!.position, 95);
  });

  test('progress, watched episodes and the continue row persist', () async {
    final store = await freshStore();
    final movies = MovieService(
      trakt: offlineTrakt(),
      core: MovieCore(),
      store: store,
    );
    await movies.progress(series, 600, 2700, season: 1, episode: 2);
    await movies.progress(film, 120, 9000);
    expect(movies.continuing.map((e) => e.title.key), [film.key, series.key]);
    await movies.progress(film, 8800, 9000, completed: true);
    expect(movies.watched(film), isTrue);
    await movies.markWatched(series, true, season: 1, episode: 2);
    final again = MovieService(
      trakt: offlineTrakt(),
      core: MovieCore(),
      store: store,
    );
    expect(again.watched(series, season: 1, episode: 2), isTrue);
    expect(again.continuing.map((e) => e.title.key), [series.key]);
    expect(again.entry(series)!.code, 'S1E2');
    // Marking another episode leaves the spot in this one alone.
    await again.progress(series, 900, 2700, season: 1, episode: 3);
    final spot = again.entry(series)!;
    await again.markWatched(series, true, season: 1, episode: 1);
    expect(again.entry(series)!.position, spot.position);
    expect(again.entry(series)!.percent, spot.percent);
  });

  test(
    'a watched film being watched again resumes and stays in Continue',
    () async {
      final movies = MovieService(
        trakt: offlineTrakt(),
        core: MovieCore(),
        store: await freshStore(),
      );
      await movies.progress(film, 8800, 9000, completed: true);
      expect(movies.continuing, isEmpty);
      await movies.progress(film, 300, 9000);
      expect(movies.watched(film), isTrue);
      expect(movies.continuing.map((e) => e.title.key), [film.key]);
      expect(movies.entry(film)!.resumeAt(9000), 300);
    },
  );

  test(
    'the newer spot wins between Trakt and this device, and local spots go up',
    () async {
      final now = DateTime.now();
      var rows = <Json>[];
      final scrobbles = <Json>[];
      final client = MockClient((r) async {
        if (r.url.path == '/sync/playback') {
          return http.Response(jsonEncode(rows), 200);
        }
        if (r.url.path == '/scrobble/pause') {
          scrobbles.add(jsonDecode(r.body) as Json);
          return http.Response('{}', 201);
        }
        return http.Response('[]', 200);
      });
      final tokens = MemoryTokens()
        ..values[traktTokenKey] = jsonEncode({
          'access_token': 'tok',
          'expires_in': 0,
        });
      final movies = MovieService(
        trakt: Trakt(client: client, storage: tokens),
        core: MovieCore(),
        store: await freshStore(),
        pushGap: Duration.zero,
      );
      Json episodeRow(double progress, DateTime at) => {
        'type': 'episode',
        'progress': progress,
        'paused_at': at.toUtc().toIso8601String(),
        'episode': {'season': 1, 'number': 2},
        'show': {
          'title': 'Breaking Bad',
          'ids': {'trakt': 1388},
        },
      };

      // Watched further here than Trakt knows: keep it and send it up.
      await movies.progress(series, 900, 2700, season: 1, episode: 2);
      rows = [
        episodeRow(10, now.subtract(const Duration(days: 1))),
        {
          'type': 'movie',
          'progress': 50,
          'paused_at': now.subtract(const Duration(hours: 2)).toIso8601String(),
          'movie': {
            'title': 'Interstellar',
            'ids': {'trakt': 102156},
          },
        },
      ];
      await movies.sync();
      expect(movies.entry(series)!.position, 900);
      expect(scrobbles, hasLength(1));
      expect(scrobbles.single['progress'], 33.33);
      expect(movies.lastProgressSentAt, isNotNull);
      expect(movies.hasPendingResume, isFalse);
      expect(scrobbles.single['episode'], {'season': 1, 'number': 2});
      // A film paused on another device shows up to resume here.
      expect(movies.entry(film)!.resumeAt(6000), 3000);
      expect(movies.continuing.map((e) => e.title.key), contains(film.key));

      // Nothing new here: nothing sent again.
      await movies.sync();
      expect(scrobbles, hasLength(1));

      // Paused later on another device: that spot wins before playing.
      rows = [episodeRow(60, now.add(const Duration(minutes: 5)))];
      await movies.refreshResume();
      expect(movies.entry(series)!.position, 1620);
      expect(movies.entry(series)!.progress, closeTo(.6, .001));
      expect(scrobbles, hasLength(1));
    },
  );

  test(
    'a film finished here does not come back from an older Trakt pause',
    () async {
      final now = DateTime.now();
      final client = MockClient((r) async {
        if (r.url.path == '/sync/playback') {
          return http.Response(
            jsonEncode([
              {
                'type': 'movie',
                'progress': 85,
                'paused_at': now
                    .subtract(const Duration(hours: 1))
                    .toUtc()
                    .toIso8601String(),
                'movie': {
                  'title': 'Interstellar',
                  'ids': {'trakt': 102156},
                },
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });
      final tokens = MemoryTokens()
        ..values[traktTokenKey] = jsonEncode({
          'access_token': 'tok',
          'expires_in': 0,
        });
      final movies = MovieService(
        trakt: Trakt(client: client, storage: tokens),
        core: MovieCore(),
        store: await freshStore(),
        pushGap: Duration.zero,
      );
      await movies.progress(film, 8800, 9000, completed: true);
      await movies.refreshResume();
      expect(movies.watched(film), isTrue);
      expect(movies.entry(film)!.resumeAt(9000), 0);
      expect(movies.continuing, isEmpty);
    },
  );

  test('a spot Trakt refuses is not sent again on every sync', () async {
    var answer = 503, pauses = 0;
    final movies = MovieService(
      trakt: Trakt(
        client: MockClient((r) async {
          if (r.url.path != '/scrobble/pause') return http.Response('[]', 200);
          pauses++;
          return http.Response('', answer);
        }),
        storage: MemoryTokens()
          ..values[traktTokenKey] = jsonEncode({
            'access_token': 'tok',
            'expires_in': 0,
          }),
      ),
      core: MovieCore(),
      store: await freshStore(),
      pushGap: Duration.zero,
    );
    await movies.trakt.load();
    do {
      await pumpEventQueue();
    } while (movies.syncing);
    await movies.progress(film, 70, 9000);
    pauses = 0;
    // Away for a moment: it waits.
    await movies.sync();
    expect(pauses, 1);
    answer = 422;
    await movies.sync();
    expect(pauses, 2);
    await movies.sync();
    expect(pauses, 2);
    // Watched on, it goes up again.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    answer = 201;
    await movies.progress(film, 900, 9000);
    await movies.sync();
    expect(pauses, 3);
  });

  test('a film finished on another device clears the spot left here', () async {
    final now = DateTime.now();
    Json? watchedRow;
    var episodeWatchedAt = '';
    final scrobbles = <Json>[];
    final client = MockClient((r) async {
      switch (r.url.path) {
        case '/sync/watched/movies':
          return http.Response(jsonEncode([?watchedRow]), 200);
        case '/sync/watched/shows':
          if (episodeWatchedAt.isEmpty) return http.Response('[]', 200);
          return http.Response(
            jsonEncode([
              {
                'show': {
                  'title': 'Breaking Bad',
                  'ids': {'trakt': 1388},
                },
                'seasons': [
                  {
                    'number': 1,
                    'episodes': [
                      {'number': 2, 'last_watched_at': episodeWatchedAt},
                    ],
                  },
                ],
              },
            ]),
            200,
          );
        case '/scrobble/pause':
          scrobbles.add(jsonDecode(r.body) as Json);
          return http.Response('{}', 201);
      }
      return http.Response('[]', 200);
    });
    final tokens = MemoryTokens()
      ..values[traktTokenKey] = jsonEncode({
        'access_token': 'tok',
        'expires_in': 0,
      });
    final movies = MovieService(
      trakt: Trakt(client: client, storage: tokens),
      core: MovieCore(),
      store: await freshStore(),
      pushGap: Duration.zero,
    );
    Json filmRow(DateTime at) => {
      'plays': 2,
      'last_watched_at': at.toUtc().toIso8601String(),
      'movie': {
        'title': 'Interstellar',
        'ids': {'trakt': 102156},
      },
    };

    // Watched once before, now being watched again here.
    await movies.progress(film, 8800, 9000, completed: true);
    await movies.progress(film, 4500, 9000);
    // Trakt only knows the first watch: the rewatch spot stays.
    watchedRow = filmRow(now.subtract(const Duration(days: 3)));
    await movies.sync();
    expect(movies.entry(film)!.resumeAt(9000), 4500);
    expect(movies.continuing.map((e) => e.title.key), [film.key]);
    // The rewatch spot went up to Trakt as a pause.
    expect(scrobbles, hasLength(1));

    // Finished on the phone since: the spot here is gone, and is not sent
    // back up to Trakt as a pause.
    watchedRow = filmRow(DateTime.now().add(const Duration(minutes: 1)));
    await movies.sync();
    expect(movies.watched(film), isTrue);
    expect(movies.entry(film)!.resumeAt(9000), 0);
    expect(movies.continuing, isEmpty);
    expect(scrobbles, hasLength(1));

    // An episode left mid-way here and finished elsewhere later.
    await movies.progress(series, 900, 2700, season: 1, episode: 2);
    episodeWatchedAt = DateTime.now()
        .add(const Duration(minutes: 1))
        .toUtc()
        .toIso8601String();
    await movies.sync();
    expect(movies.watched(series, season: 1, episode: 2), isTrue);
    expect(movies.entry(series)!.resumeAt(2700), 0);
    expect(scrobbles, hasLength(1));
  });

  group('Trakt catches up', () {
    late List<http.Request> calls;
    late bool down;
    late Json activity;
    late List<Json> paused;
    late List<Json> shows;
    late Json? next;
    late MovieService movies;

    setUp(() async {
      calls = [];
      down = false;
      activity = {
        'all': '2026-11-11T09:00:00.000Z',
        'movies': {'watched_at': '2026-11-11T09:00:00.000Z'},
      };
      paused = [];
      shows = [];
      next = null;
      final client = MockClient((r) async {
        calls.add(r);
        if (down) return http.Response('', 503);
        switch (r.url.path) {
          case '/sync/last_activities':
            return http.Response(jsonEncode(activity), 200);
          case '/sync/playback':
            return http.Response(jsonEncode(paused), 200);
          case '/sync/history':
            return http.Response('{}', 201);
          case '/sync/watched/shows':
            return http.Response(jsonEncode(shows), 200);
          case '/shows/1388/progress/watched':
            return http.Response(jsonEncode({'next_episode': next}), 200);
        }
        if (r.method == 'DELETE') return http.Response('', 204);
        if (r.url.path.startsWith('/scrobble/')) {
          return http.Response('{}', 201);
        }
        return http.Response('[]', 200);
      });
      final tokens = MemoryTokens()
        ..values[traktTokenKey] = jsonEncode({
          'access_token': 'tok',
          'expires_in': 0,
        });
      movies = MovieService(
        trakt: Trakt(client: client, storage: tokens),
        core: MovieCore(),
        store: await freshStore(),
        pushGap: Duration.zero,
      );
      // Signing in starts a full sync; let it finish first.
      await movies.trakt.load();
      do {
        await pumpEventQueue();
      } while (movies.syncing);
      calls.clear();
    });

    Iterable<http.Request> named(String path) =>
        calls.where((r) => r.url.path == path);

    test(
      'a finish made while Trakt was away goes up on the next sync',
      () async {
        down = true;
        await movies.progress(film, 8800, 9000, completed: true);
        await movies.scrobble('stop', film, 100);
        await movies.markWatched(series, true, season: 1, episode: 4);
        expect(movies.unsentWatches, hasLength(2));
        // Paused spots are no finish: nothing waits for them.
        await movies.scrobble('pause', film, 40);
        expect(movies.unsentWatches, hasLength(2));

        down = false;
        calls.clear();
        await movies.sync();
        final sent = [
          for (final r in named('/sync/history')) jsonDecode(r.body) as Json,
        ];
        expect(sent, hasLength(2));
        final film0 = (sent[0]['movies'] as List).single as Map;
        expect(film0['ids'], containsPair('trakt', 102156));
        expect(film0['watched_at'], isA<String>());
        final show = (sent[1]['shows'] as List).single as Map;
        final ep =
            ((show['seasons'] as List).single as Map)['episodes'] as List;
        expect((ep.single as Map)['number'], 4);
        expect(movies.unsentWatches, isEmpty);

        // Kept across restarts while waiting.
        down = true;
        await movies.scrobble('stop', film, 100);
        final again = MovieService(
          trakt: movies.trakt,
          core: MovieCore(),
          store: movies.store,
        );
        expect(again.unsentWatches, hasLength(1));
      },
    );

    test(
      'a series watched elsewhere continues from the next episode',
      () async {
        final at = DateTime.now().subtract(const Duration(days: 2));
        shows = [
          {
            'show': {
              'title': 'Breaking Bad',
              'ids': {'trakt': 1388},
            },
            'seasons': [
              {
                'number': 1,
                'episodes': [
                  for (var n = 1; n <= 4; n++)
                    {
                      'number': n,
                      'last_watched_at': at
                          .add(Duration(minutes: n))
                          .toUtc()
                          .toIso8601String(),
                    },
                ],
              },
            ],
          },
        ];
        next = {'season': 1, 'number': 5};
        await movies.sync(force: true);
        expect(movies.entry(series)!.code, 'S1E5');
        expect(movies.continuing.map((e) => e.title.key), [series.key]);
        expect(named('/shows/1388/progress/watched'), hasLength(1));

        // Nothing new: Trakt is not asked again.
        await movies.sync(force: true);
        expect(named('/shows/1388/progress/watched'), hasLength(1));

        // Episode 5 started here later keeps its spot.
        await movies.progress(series, 600, 2700, season: 1, episode: 5);
        await movies.sync(force: true);
        expect(movies.entry(series)!.resumeAt(2700), 600);

        // Caught up on another device: the series leaves Continue.
        (((shows.single['seasons'] as List).single as Map)['episodes'] as List)
            .add({
              'number': 5,
              'last_watched_at': DateTime.now()
                  .add(const Duration(minutes: 1))
                  .toUtc()
                  .toIso8601String(),
            });
        next = null;
        await movies.sync(force: true);
        expect(movies.watched(series, season: 1, episode: 5), isTrue);
        expect(movies.continuing, isEmpty);
      },
    );

    test('nothing new on Trakt skips the full pull', () async {
      // The sign-in sync pulled everything already.
      await movies.sync();
      expect(named('/sync/last_activities'), hasLength(1));
      expect(named('/sync/watched/movies'), isEmpty);

      // Something happened on another device.
      activity = {
        ...activity,
        'movies': {'watched_at': '2026-11-11T10:00:00.000Z'},
      };
      await movies.sync();
      expect(named('/sync/watched/movies'), hasLength(1));
      // Pull to refresh always pulls.
      await movies.sync(force: true);
      expect(named('/sync/watched/movies'), hasLength(2));
    });

    test(
      'a paused spot older than a finish here is removed from Trakt',
      () async {
        await movies.progress(film, 8800, 9000, completed: true);
        paused = [
          {
            'id': 77,
            'type': 'movie',
            'progress': 40,
            'paused_at': DateTime.now()
                .subtract(const Duration(hours: 2))
                .toUtc()
                .toIso8601String(),
            'movie': {
              'title': 'Interstellar',
              'ids': {'trakt': 102156},
            },
          },
        ];
        await movies.sync(force: true);
        expect(
          calls.where((r) => r.method == 'DELETE').map((r) => r.url.path),
          ['/sync/playback/77'],
        );
        expect(movies.entry(film)!.resumeAt(9000), 0);

        // A rewatch spot here is not a finish: Trakt's older pause stays.
        calls.clear();
        await movies.progress(film, 600, 9000);
        await movies.sync(force: true);
        expect(calls.where((r) => r.method == 'DELETE'), isEmpty);
      },
    );
  });

  test(
    'Trakt device sign-in waits for the code, then syncs the library',
    () async {
      var polls = 0;
      final client = MockClient((r) async {
        switch (r.url.path) {
          case '/oauth/device/code':
            return http.Response(
              jsonEncode({
                'device_code': 'd',
                'user_code': 'ABCD1234',
                'verification_url': 'https://trakt.tv/activate',
                'expires_in': 600,
                'interval': 5,
              }),
              200,
            );
          case '/oauth/device/token':
            return ++polls < 2
                ? http.Response('', 400)
                : http.Response(
                    jsonEncode({
                      'access_token': 'tok',
                      'refresh_token': 'ref',
                      'expires_in': 7776000,
                      'created_at':
                          DateTime.now().millisecondsSinceEpoch ~/ 1000,
                    }),
                    200,
                  );
          case '/users/settings':
            expect(r.headers['Authorization'], 'Bearer tok');
            return http.Response(
              jsonEncode({
                'user': {'username': 'xykril'},
              }),
              200,
            );
          case '/sync/watchlist/movies':
            return http.Response(
              jsonEncode([
                {
                  'movie': {
                    'title': 'Interstellar',
                    'year': 2014,
                    'ids': {'trakt': 102156, 'imdb': 'tt0816692'},
                  },
                },
              ]),
              200,
            );
          case '/sync/watched/shows':
            return http.Response(
              jsonEncode([
                {
                  'show': {
                    'title': 'Breaking Bad',
                    'ids': {'trakt': 1388},
                  },
                  'seasons': [
                    {
                      'number': 1,
                      'episodes': [
                        {'number': 1},
                        {'number': 2},
                      ],
                    },
                  ],
                },
              ]),
              200,
            );
          case '/sync/playback':
            return http.Response(
              jsonEncode([
                {
                  'type': 'episode',
                  'progress': 40.5,
                  'episode': {'season': 1, 'number': 3},
                  'show': {
                    'title': 'Breaking Bad',
                    'ids': {'trakt': 1388},
                  },
                },
              ]),
              200,
            );
        }
        return http.Response('[]', 200);
      });
      final tokens = MemoryTokens();
      final trakt = Trakt(client: client, storage: tokens);
      final code = await trakt.startSignIn();
      expect(code.userCode, 'ABCD1234');
      expect(
        await trakt.finishSignIn(
          code,
          cancelled: () => false,
          interval: Duration.zero,
        ),
        isTrue,
      );
      expect(trakt.username, 'xykril');
      expect(tokens.values[traktTokenKey], contains('tok'));
      final movies = MovieService(
        trakt: trakt,
        core: MovieCore(),
        store: await freshStore(),
      );
      await movies.sync();
      expect(movies.onWatchlist(film), isTrue);
      final e = movies.entry(series)!;
      expect(e.code, 'S1E3');
      expect(e.progress, closeTo(.405, .001));
      expect(e.watched, containsAll(['S1E1', 'S1E2']));
      // A revoked session signs out instead of failing every call.
      final revoked = Trakt(
        client: MockClient((r) async => http.Response('', 401)),
        storage: tokens,
      );
      await expectLater(revoked.library(), throwsA(isA<TraktFailure>()));
      expect(revoked.signedIn, isFalse);
    },
  );

  test('a scrobble names the episode and rounds the progress', () async {
    Json? body;
    final tokens = MemoryTokens()
      ..values[traktTokenKey] = jsonEncode({
        'access_token': 'tok',
        'expires_in': 0,
      });
    final trakt = Trakt(
      client: MockClient((r) async {
        body = jsonDecode(r.body) as Json;
        return http.Response('{}', 201);
      }),
      storage: tokens,
    );
    await trakt.scrobble('pause', series, 41.23456, season: 2, episode: 5);
    expect(body!['episode'], {'season': 2, 'number': 5});
    expect((body!['show'] as Map)['ids'], containsPair('trakt', 1388));
    expect(body!['progress'], 41.23);
  });

  group('Trakt sign-in survives restarts', () {
    Json expired() => {
      'access_token': 'old',
      'refresh_token': 'ref',
      'expires_in': 86400,
      'created_at': 0,
    };

    test('calls that start together share one refresh', () async {
      var refreshes = 0;
      final tokens = MemoryTokens()
        ..values[traktTokenKey] = jsonEncode(expired());
      final trakt = Trakt(
        client: MockClient((r) async {
          if (r.url.path == '/oauth/token') {
            refreshes++;
            // Trakt rotates refresh tokens: a second use of 'ref' fails.
            if (refreshes > 1) return http.Response('{}', 400);
            await Future<void>.delayed(const Duration(milliseconds: 10));
            return http.Response(
              jsonEncode({
                'access_token': 'new',
                'refresh_token': 'ref2',
                'expires_in': 86400,
                'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
              }),
              200,
            );
          }
          if (r.headers['Authorization'] != 'Bearer new') {
            return http.Response('', 401);
          }
          return http.Response('[]', 200);
        }),
        storage: tokens,
      );
      await Future.wait([trakt.library(), trakt.library(), trakt.library()]);
      expect(refreshes, 1);
      expect(trakt.signedIn, isTrue);
      final saved = jsonDecode(tokens.values[traktTokenKey]!) as Map;
      expect(saved['refresh_token'], 'ref2');
    });

    test('Trakt being down keeps the sign-in', () async {
      for (final down in [
        (_) async => http.Response('', 503),
        (_) async => throw http.ClientException('offline'),
      ]) {
        final tokens = MemoryTokens()
          ..values[traktTokenKey] = jsonEncode(expired());
        final trakt = Trakt(client: MockClient(down), storage: tokens);
        await expectLater(trakt.library(), throwsA(isA<TraktFailure>()));
        expect(trakt.signedIn, isTrue);
        expect(tokens.values[traktTokenKey], contains('ref'));
      }
    });

    test('a 401 refreshes once and retries before signing out', () async {
      final seen = <String>[];
      final tokens = MemoryTokens()
        ..values[traktTokenKey] = jsonEncode({
          ...expired(),
          'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        });
      final trakt = Trakt(
        client: MockClient((r) async {
          if (r.url.path == '/oauth/token') {
            return http.Response(
              jsonEncode({'access_token': 'new', 'refresh_token': 'ref2'}),
              200,
            );
          }
          seen.add(r.headers['Authorization'] ?? '');
          return r.headers['Authorization'] == 'Bearer new'
              ? http.Response('{}', 201)
              : http.Response('', 401);
        }),
        storage: tokens,
      );
      await trakt.scrobble('pause', series, 10, season: 1, episode: 1);
      expect(seen, ['Bearer old', 'Bearer new']);
      expect(trakt.signedIn, isTrue);
    });
  });

  test('the activation page link carries the code', () {
    final code = TraktDeviceCode.fromJson({
      'user_code': '8FGERUNC',
      'verification_url': 'https://auth.trakt.tv/activate',
    });
    expect(code.activationUrl, 'https://auth.trakt.tv/activate/8FGERUNC');
  });

  test(
    'downloads go into a folder per title and finish from the core status',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final core = MovieCore();
      final downloads = DownloadManager(
        core: core,
        preferences: prefs,
        client: MockClient((r) async => http.Response('', 404)),
        folder: () async => '/videos',
      );
      final item = await downloads.start(
        id: 'title:movie:1:',
        kind: 'movie',
        title: 'Kill Bill: Vol. 1',
        label: '2003',
        stream: ResolvedStream.fromJson({
          'url': 'https://cdn.example/a.mp4',
          'referrer': 'https://site.example/',
        }),
      );
      final start = core.calls.firstWhere(
        (c) => c['operation'] == 'download_start',
      );
      expect(start['path'], '/videos/Kill Bill Vol. 1/Kill Bill Vol. 1 - 2003');
      expect((start['headers'] as Map)['Referer'], 'https://site.example/');
      await downloads.refresh();
      expect(item.done, isTrue);
      expect(item.path, endsWith('.mp4'));
      final reopened = DownloadManager(
        core: core,
        preferences: prefs,
        client: MockClient((r) async => http.Response('', 404)),
      );
      expect(reopened.items.single.done, isTrue);
      downloads.dispose();
      reopened.dispose();
      expect(safeFileName('a/b:c?'), 'a b c');
      await expectLater(
        DownloadManager(
          core: core,
          preferences: prefs,
          client: MockClient((r) async => http.Response('', 404)),
        ).start(
          id: 't',
          kind: 'anime',
          title: 't',
          label: '',
          stream: ResolvedStream.fromJson({
            'url': 'http://127.0.0.1:1/x',
            'torrent': true,
          }),
        ),
        throwsA(isA<CoreFailure>()),
      );
    },
  );

  group('content setting', () {
    final seen = <Uri>[];
    Future<AppServices> launchWith(
      WidgetTester tester,
      String content, {
      bool trakt = false,
    }) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('otakase/status'),
        (_) async => null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('otakase/device'),
        (call) async => call.method == 'status'
            ? {'use24Hour': true, 'battery': 77, 'charging': false}
            : null,
      );
      final store = await freshStore({
        'settings.v1': jsonEncode({'Content': content}),
      });
      seen.clear();
      final client = MockClient((r) async {
        seen.add(r.url);
        if (r.url.host == 'api.trakt.tv' && r.url.path.startsWith('/search/')) {
          return http.Response(
            jsonEncode([
              {
                'type': 'movie',
                'movie': {
                  'title': 'Interstellar',
                  'year': 2014,
                  'ids': {'trakt': 102156},
                },
              },
            ]),
            200,
          );
        }
        if (r.url.host == 'api.trakt.tv' &&
            r.url.path.startsWith('/movies/trending')) {
          return http.Response(
            jsonEncode([
              {
                'movie': {
                  'title': 'Interstellar',
                  'year': 2014,
                  'ids': {'trakt': 102156},
                },
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });
      final tokens = MemoryTokens();
      if (trakt) {
        tokens.values[traktTokenKey] = jsonEncode({
          'access_token': 'tok',
          'expires_in': 0,
        });
      }
      final services = AppServices(
        catalog: Catalog(client: client),
        store: store,
        core: MovieCore(),
        auth: AuthService(client: client, storage: tokens),
      );
      await tester.pumpWidget(OtakaseApp(services: services, isTV: false));
      await tester.pumpAndSettle();
      return services;
    }

    testWidgets('both shares Home and Search instead of a Movies tab', (
      tester,
    ) async {
      final services = await launchWith(tester, 'both');
      expect(rootTabs, ['Home', 'Search', 'More']);
      expect(find.byKey(const ValueKey('nav-Movies')), findsNothing);
      // The guest home browses films and series too; no watchlist row
      // without Trakt.
      expect(find.byKey(const Key('discovery-featured')), findsOneWidget);
      expect(find.text('Trending', skipOffstage: false), findsOneWidget);
      expect(
        find.byKey(const Key('home-title-watchlist'), skipOffstage: false),
        findsNothing,
      );

      // A film being watched becomes the big resume card on Home.
      const film = MediaTitle(
        kind: 'movie',
        trakt: 102156,
        title: 'Interstellar',
        year: 2014,
      );
      await services.movies.progress(film, 600, 6000);
      await tester.pumpAndSettle();
      final card = find.byKey(const Key('resume-card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('Interstellar')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('MOVIE · 90 MIN LEFT')),
        findsOneWidget,
      );

      // A second one joins the Continue watching row.
      const series = MediaTitle(
        kind: 'show',
        trakt: 1388,
        title: 'Breaking Bad',
      );
      await services.movies.progress(series, 300, 2700, season: 1, episode: 2);
      await tester.pumpAndSettle();
      // The banner takes turns between them; a swipe moves it on.
      expect(find.byKey(const Key('home-banner-dots')), findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('Breaking Bad')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('S1E2 · 40 MIN LEFT')),
        findsOneWidget,
      );
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.fling(card, const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: card, matching: find.text('Interstellar')),
        findsOneWidget,
      );
      final row = find.byKey(
        const ValueKey('section-Continue watching'),
        skipOffstage: false,
      );
      expect(row, findsOneWidget);
      // What is on the banner is not in the row as well.
      for (final (text, found) in [
        ('Breaking Bad', findsOneWidget),
        ('S1E2 · 40 MIN LEFT', findsOneWidget),
        ('Interstellar', findsNothing),
      ]) {
        expect(
          find.descendant(
            of: row,
            matching: find.text(text, skipOffstage: false),
            skipOffstage: false,
          ),
          found,
        );
      }

      // Search finds films and series beside anime and opens their page.
      await tester.tap(find.byKey(const ValueKey('nav-Search')));
      await tester.pumpAndSettle();
      expect(find.text('Search titles'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('catalog-search')), 'inter');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final results = find.byType(SearchPage);
      expect(
        find.descendant(of: results, matching: find.text('Movie · 2014')),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: results, matching: find.text('Interstellar')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TitlePage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      shellContent = ContentMode.anime;
    });

    testWidgets('a film watchlist waits with the planned titles on Home', (
      tester,
    ) async {
      final services = await launchWith(tester, 'both', trakt: true);
      expect(
        find.text(
          'Nothing here yet. Titles you plan to watch show up here.',
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      services.movies.watchlist = [
        const MediaTitle(kind: 'show', trakt: 1390, title: 'Game of Thrones'),
      ];
      services.movies.notifyListeners();
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(
            const ValueKey('section-Your list'),
            skipOffstage: false,
          ),
          matching: find.text('Game of Thrones', skipOffstage: false),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      shellContent = ContentMode.anime;
    });

    testWidgets('movies only puts films on Home and Search', (tester) async {
      await launchWith(tester, 'movies');
      expect(rootTabs, ['Home', 'Search', 'More']);
      expect(find.text('Trending'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav-Search')));
      await tester.pumpAndSettle();
      expect(find.text('Search titles'), findsOneWidget);
      expect(find.byKey(const ValueKey('door-Animation')), findsOneWidget);
      // No airing schedule without anime.
      await tester.tap(find.byKey(const ValueKey('nav-More')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('more-Schedule'), skipOffstage: false),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('filters browse films and series without a title', (
      tester,
    ) async {
      await launchWith(tester, 'movies');
      await tester.tap(find.byKey(const ValueKey('nav-Search')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('search-filters')));
      await tester.pumpAndSettle();
      // Without anime there is no anime to choose.
      expect(find.byKey(const ValueKey('filter-kind-ANIME')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('category-Crime')));
      await tester.pumpAndSettle();
      final series = find.byKey(const ValueKey('filter-kind-SERIES'));
      await tester.ensureVisible(series);
      await tester.tap(series);
      await chooseFilter(tester, 'Age rating', 'Kids');
      await chooseFilter(tester, 'Length', 'Short');
      await chooseFilter(tester, 'Rating', '7+');
      seen.clear();
      await tester.tap(find.byKey(const Key('filters-apply')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('search-filters-count')),
          matching: find.text('5'),
        ),
        findsOneWidget,
      );
      final browse = seen.lastWhere((u) => u.host == 'api.trakt.tv');
      expect(browse.path, '/shows/watched/all');
      expect(browse.queryParameters['genres'], 'crime');
      expect(browse.queryParameters['certifications'], 'g,tv-y,tv-y7,tv-g');
      expect(browse.queryParameters['runtimes'], '1-29');
      expect(browse.queryParameters['ratings'], '70-100');
      expect(find.text('Nothing matches these filters.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('movies only has the same Home, without anime', (tester) async {
      final services = await launchWith(tester, 'movies');
      expect(find.byType(HomePage), findsOneWidget);
      expect(find.byKey(const Key('discovery-featured')), findsOneWidget);
      // Nothing on Home asks for a sign-in.
      expect(find.textContaining('Trakt', skipOffstage: false), findsNothing);
      expect(find.textContaining('nime'), findsNothing);
      expect(
        find.text('Popular this season', skipOffstage: false),
        findsNothing,
      );
      // An episode of an anime watched before stays off it.
      await services.store.progress(
        const Anime(id: 5, title: 'Cowboy Bebop'),
        3,
        300,
        1440,
      );
      const film = MediaTitle(
        kind: 'movie',
        trakt: 102156,
        title: 'Interstellar',
        year: 2014,
      );
      const planned = MediaTitle(kind: 'movie', trakt: 7, title: 'Arrival');
      await services.movies.setWatchlist(planned, true);
      await services.movies.progress(film, 600, 6000);
      await tester.pumpAndSettle();
      final card = find.byKey(const Key('resume-card'));
      expect(
        find.descendant(of: card, matching: find.text('Interstellar')),
        findsOneWidget,
      );
      expect(find.text('Cowboy Bebop', skipOffstage: false), findsNothing);
      expect(find.byType(ListShelf, skipOffstage: false), findsOneWidget);
      expect(find.text('Arrival', skipOffstage: false), findsOneWidget);
      List<String> lists() => [
        for (final l
            in tester
                .widget<ListShelf>(find.byType(ListShelf, skipOffstage: false))
                .lists)
          '${l.name}: ${l.titles.map((t) => t.anime.title).join(', ')}',
      ];
      expect(lists(), ['Planning: Arrival', 'Watching: Interstellar']);
      // Watched to the end, then started again.
      await services.movies.progress(film, 6000, 6000, completed: true);
      await tester.pumpAndSettle();
      expect(lists(), ['Planning: Arrival', 'Completed: Interstellar']);
      await services.movies.progress(film, 600, 6000);
      await tester.pumpAndSettle();
      expect(lists(), ['Planning: Arrival', 'Rewatching: Interstellar']);
      await tester.pumpWidget(const SizedBox());
      shellContent = ContentMode.anime;
    });

    testWidgets('anime only keeps the anime tabs', (tester) async {
      await launchWith(tester, 'anime');
      expect(rootTabs, ['Home', 'Search', 'More']);
      expect(
        find.byKey(const Key('home-title-watchlist'), skipOffstage: false),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('nav-Search')));
      await tester.pumpAndSettle();
      expect(find.text('Search anime'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav-More')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('more-Schedule')),
        200,
        scrollable: find
            .descendant(
              of: find.byType(MorePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpWidget(const SizedBox());
      shellContent = ContentMode.anime;
    });
  });
}

/// Opens the filter row [title] and picks [option] from its menu.
Future<void> chooseFilter(
  WidgetTester tester,
  String title,
  String option,
) async {
  final row = find.byKey(ValueKey('filter-$title'));
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}
