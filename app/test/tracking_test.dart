import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/synced_resume.dart';
import 'package:otakase/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:otakase/data/tracking.dart';

import 'auth_test.dart' show MemoryTokens, account, json;

const anime = Anime(id: 42, malId: 24, title: 'Story', episodes: 12);
void main() {
  test('a long list is read and kept like a short one', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    final auth = AuthService(
      storage: MemoryTokens(),
      client: MockClient(
        (_) async => json({
          'data': {
            'MediaListCollection': {
              'lists': [
                {
                  'entries': [
                    for (var i = 1; i <= 300; i++)
                      {
                        'status': 'CURRENT',
                        'progress': i,
                        'media': {
                          'id': i,
                          'title': {'romaji': 'Show $i'},
                          'description': 'Words about it. ' * 20,
                        },
                      },
                  ],
                },
              ],
            },
          },
        }),
      ),
    );
    auth.accounts['AniList'] = account('AniList');
    final tracking = TrackingService(auth, store: store);
    final page = await tracking.list('AniList', adult: false);
    expect(page.entries, hasLength(300));
    expect(page.entries.last.anime.title, 'Show 300');
    final kept = tracking.cachedList('AniList', adult: false)!;
    expect(kept.entries, hasLength(300));
    expect(kept.entries.last.progress, 300);
    expect(
      kept.entries.last.anime.description,
      page.entries.last.anime.description,
    );
    tracking.dispose();
    auth.dispose();
  });

  test(
    'a progress-only update is sent once to each signed-in tracker',
    () async {
      final writes = <http.Request>[];
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((r) async {
          writes.add(r);
          return r.url.host == 'graphql.anilist.co'
              ? json({
                  'data': {
                    'SaveMediaListEntry': {'id': 1},
                  },
                })
              : json({});
        }),
      );
      auth.accounts.addAll({
        'AniList': account('AniList'),
        'MAL': account('MAL'),
      });
      final tracking = TrackingService(auth);
      await tracking.update(anime, progress: 6);
      expect(writes, hasLength(2));
      final ani = writes.singleWhere((r) => r.url.host == 'graphql.anilist.co');
      expect(ani.method, 'POST');
      expect(jsonDecode(ani.body)['variables'], {'id': 42, 'progress': 6});
      final mal = writes.singleWhere(
        (r) => r.url.host == 'api.myanimelist.net',
      );
      expect(mal.method, 'PATCH');
      expect(mal.url.path, '/v2/anime/24/my_list_status');
      expect(Uri.splitQueryString(mal.body), {'num_watched_episodes': '6'});
      expect(tracking.lastError, isNull);
      auth.dispose();
    },
  );
  test(
    'both trackers receive progress, status and score using native fields',
    () async {
      final writes = <String, Object>{};
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((r) async {
          if (r.url.host == 'graphql.anilist.co') {
            final body = jsonDecode(r.body) as Map;
            writes['AniList'] = body['variables'];
            return json({
              'data': {
                'SaveMediaListEntry': {'id': 1},
              },
            });
          }
          writes['MAL'] = Uri.splitQueryString(r.body);
          return json({});
        }),
      );
      auth.accounts.addAll({
        'AniList': account('AniList'),
        'MAL': account('MAL'),
      });
      await TrackingService(auth)
          .update(anime, status: 'PAUSED', progress: 5, score: 80);
      expect((writes['AniList'] as Map)['score'], 80);
      expect((writes['AniList'] as Map)['progress'], 5);
      expect((writes['AniList'] as Map).containsKey('notes'), isFalse);
      expect(writes['MAL'], {
        'status': 'on_hold',
        'is_rewatching': 'false',
        'num_watched_episodes': '5',
        'score': '8',
      });
      auth.dispose();
    },
  );
  test(
    'resume reads both notes and comments and chooses the later episode',
    () async {
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient(
          (r) async => r.url.host == 'graphql.anilist.co'
              ? json({
                  'data': {
                    'Media': {
                      'mediaListEntry': {
                        'status': 'CURRENT',
                        'progress': 4,
                        'notes': 'my note\n[otakase:5@900]',
                      },
                    },
                  },
                })
              : json({
                  'my_list_status': {
                    'status': 'watching',
                    'num_episodes_watched': 5,
                    'comments': '[otakase:6@30]',
                  },
                }),
        ),
      );
      auth.accounts.addAll({
        'AniList': account('AniList'),
        'MAL': account('MAL'),
      });
      expect(
        await TrackingService(auth).resume(anime),
        const SyncedResume(6, 30),
      );
      auth.dispose();
    },
  );
  test(
    'resume writes preserve unrelated notes, missing list entry is untouched',
    () async {
      String? saved;
      var malWrites = 0;
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((r) async {
          if (r.url.host == 'graphql.anilist.co') {
            final body = jsonDecode(r.body) as Map;
            if ((body['query'] as String).startsWith('mutation')) {
              saved = body['variables']['notes'] as String;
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
                    'status': 'CURRENT',
                    'progress': 4,
                    'notes': 'line one\n[otakase:5@400]\nline two',
                  },
                },
              },
            });
          }
          if (r.method == 'PATCH') malWrites++;
          return json({});
        }),
      );
      auth.accounts.addAll({
        'AniList': account('AniList'),
        'MAL': account('MAL'),
      });
      await TrackingService(auth).pushResume(anime, const SyncedResume(5, 754));
      expect(saved, 'line one\n[otakase:5@754]\nline two');
      expect(malWrites, 0);
      auth.dispose();
    },
  );
  test(
    'completion advances resume without lowering a later tracker progress',
    () async {
      Map? written;
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((r) async {
          final body = jsonDecode(r.body) as Map;
          if ((body['query'] as String).startsWith('mutation')) {
            written = body['variables'] as Map;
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
                  'status': 'CURRENT',
                  'progress': 8,
                  'notes': 'keep\n[otakase:9@300]',
                },
              },
            },
          });
        }),
      );
      auth.accounts['AniList'] = account('AniList');
      await TrackingService(auth).finish(anime, 5, 12);
      expect(written!['progress'], 8);
      expect(written!['notes'], 'keep\n[otakase:9@300]');
      await TrackingService(auth).finish(anime, 12, 12);
      expect(written!['status'], 'COMPLETED');
      expect(written!['notes'], contains('[otakase:12@done]'));
      auth.dispose();
    },
  );
  test('finishing an episode fills the gap before it', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final writes = <int>[];
    final auth = AuthService(
      storage: MemoryTokens(),
      client: MockClient((r) async {
        final body = jsonDecode(r.body) as Map;
        if ((body['query'] as String).startsWith('mutation')) {
          writes.add((body['variables'] as Map)['progress'] as int);
          return json({
            'data': {
              'SaveMediaListEntry': {'id': 1},
            },
          });
        }
        return json({
          'data': {
            'Media': {
              'mediaListEntry': {'status': 'CURRENT', 'progress': 3},
            },
          },
        });
      }),
    );
    auth.accounts['AniList'] = account('AniList');
    final store = AppStore(prefs);
    final tracking = TrackingService(auth, store: store)..remember(anime);
    addTearDown(auth.dispose);
    addTearDown(tracking.dispose);
    final pusher = tracking.pusher();

    await store.progress(anime, 4, 600, 1440);
    await store.progress(anime, 5, 1440, 1440, completed: true);
    await pusher.episodeDone(anime.key, 5, 12);
    expect(writes, [5]);
    expect(store.entry(anime)!.watched, [1, 2, 3, 4, 5]);
  });

  /// A tracker whose list says [progress], last changed at [updatedAt], for
  /// a device that watched [anime] up to episode 6. Returns what is written.
  Future<List<int>> catchUp({
    required int progress,
    required DateTime updatedAt,
    String status = 'CURRENT',
  }) async {
    SharedPreferences.setMockInitialValues({});
    final writes = <int>[];
    final entry = {
      'status': status,
      'progress': progress,
      'updatedAt': updatedAt.millisecondsSinceEpoch ~/ 1000,
    };
    final auth = AuthService(
      storage: MemoryTokens(),
      client: MockClient((r) async {
        final body = jsonDecode(r.body) as Map;
        final query = body['query'] as String;
        if (query.startsWith('mutation')) {
          writes.add((body['variables'] as Map)['progress'] as int);
          return json({
            'data': {
              'SaveMediaListEntry': {'id': 1},
            },
          });
        }
        return json({
          'data': query.contains('MediaListCollection')
              ? {
                  'MediaListCollection': {
                    'lists': [
                      {
                        'entries': [
                          {
                            ...entry,
                            'media': {'id': anime.id, 'episodes': 12},
                          },
                        ],
                      },
                    ],
                  },
                }
              : {
                  'Media': {'mediaListEntry': entry},
                },
        });
      }),
    );
    auth.accounts['AniList'] = account('AniList');
    final store = AppStore(await SharedPreferences.getInstance());
    final tracking = TrackingService(auth, store: store);
    addTearDown(auth.dispose);
    addTearDown(tracking.dispose);
    await store.progress(anime, 6, 1440, 1440, completed: true);
    await store.progress(anime, 7, 300, 1440);
    await tracking.list('AniList', adult: false);
    await pumpEventQueue();
    return writes;
  }

  test('a tracker behind this device catches up when its list loads', () async {
    final before = DateTime.now().subtract(const Duration(days: 1));
    final after = DateTime.now().add(const Duration(minutes: 5));
    expect(await catchUp(progress: 2, updatedAt: before), [6]);
    expect(await catchUp(progress: 6, updatedAt: before), isEmpty);
    // Lowered on the tracker since, or watched again: left as it is.
    expect(await catchUp(progress: 2, updatedAt: after), isEmpty);
    expect(
      await catchUp(progress: 2, updatedAt: before, status: 'REPEATING'),
      isEmpty,
    );
  });

  test(
    'a failed tracker completion stays queued after rebuilding the store',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var offline = true;
      final writes = <int>[];
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((r) async {
          if (offline) return http.Response('', 503);
          final body = jsonDecode(r.body) as Map;
          if ((body['query'] as String).startsWith('mutation')) {
            writes.add((body['variables'] as Map)['progress'] as int);
            return json({
              'data': {
                'SaveMediaListEntry': {'id': 1},
              },
            });
          }
          return json({
            'data': {
              'Media': {'mediaListEntry': null},
            },
          });
        }),
      );
      auth.accounts['AniList'] = account('AniList');
      final store = AppStore(prefs);
      final tracking = TrackingService(auth, store: store)..remember(anime);
      addTearDown(auth.dispose);

      await store.progress(anime, 1, 1440, 1440, completed: true);
      await tracking.pusher().episodeDone(anime.key, 1, 12);
      tracking.dispose();
      final restored = AppStore(prefs);
      expect(restored.value('PendingEpisodeCompletions'), isNotEmpty);
      expect(restored.entry(anime)!.watched, [1]);

      offline = false;
      final reloaded = TrackingService(auth, store: restored)..remember(anime);
      expect(reloaded.progressStatus('AniList'), contains('waiting to sync'));
      addTearDown(reloaded.dispose);
      await restored.progress(anime, 2, 1440, 1440, completed: true);
      await reloaded.pusher().episodeDone(anime.key, 2, 12);
      expect(writes, [2]);
      expect(restored.value('PendingEpisodeCompletions'), isEmpty);
      expect(reloaded.progressStatus('AniList'), contains('Last update sent'));
    },
  );

  test('one failed tracker does not prevent writes to the other', () async {
    var malWrites = 0;
    final auth = AuthService(
      storage: MemoryTokens(),
      client: MockClient((r) async {
        if (r.url.host == 'graphql.anilist.co') return http.Response('', 503);
        malWrites++;
        return json({});
      }),
    );
    auth.accounts.addAll({
      'AniList': account('AniList'),
      'MAL': account('MAL'),
    });
    final tracking = TrackingService(auth);
    await expectLater(
      tracking.update(anime, progress: 4),
      throwsA(isA<LoginFailure>()),
    );
    expect(malWrites, 1);
    expect(tracking.lastError, contains('AniList'));
    expect(tracking.progressStatus('AniList'), contains('needs attention'));
    expect(tracking.progressStatus('MAL'), contains('Last update sent'));
    auth.dispose();
  });
  test(
    'private AniList list deduplicates groups and filters 18+ when off',
    () async {
      final entry = {
        'status': 'CURRENT',
        'progress': 3,
        'media': {
          'id': 42,
          'title': {'romaji': 'Story'},
        },
      };
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient(
          (r) async => json({
            'data': {
              'MediaListCollection': {
                'lists': [
                  {
                    'entries': [
                      entry,
                      {
                        'status': 'PLANNING',
                        'media': {
                          'id': 43,
                          'title': {'romaji': 'Hidden'},
                          'isAdult': true,
                        },
                      },
                    ],
                  },
                  {
                    'entries': [entry],
                  },
                ],
              },
            },
          }),
        ),
      );
      auth.accounts['AniList'] = account('AniList');
      final rows = await TrackingService(auth).list('AniList', adult: false);
      expect(rows.entries.length, 1);
      expect(rows.entries.single.progress, 3);
      auth.dispose();
    },
  );
  for (final failed in [
    <String>{},
    {'AniList'},
    {'MAL'},
    {'AniList', 'MAL'},
  ]) {
    test(
      'combined list handles unavailable trackers $failed and can retry',
      () async {
        var failures = failed;
        final auth = AuthService(
          storage: MemoryTokens(),
          client: MockClient((r) async {
            final service = r.url.host == 'graphql.anilist.co'
                ? 'AniList'
                : 'MAL';
            if (failures.contains(service)) return http.Response('', 503);
            if (service == 'AniList') {
              expect(jsonDecode(r.body)['query'], contains('idMal'));
              return json({
                'data': {
                  'MediaListCollection': {
                    'lists': [
                      {
                        'entries': [
                          {
                            'status': 'CURRENT',
                            'progress': 3,
                            'score': 90,
                            'media': anime.toJson(),
                          },
                        ],
                      },
                    ],
                  },
                },
              });
            }
            expect(r.url.queryParameters['fields'], contains('is_rewatching'));
            return json({
              'data': [
                {
                  'node': {'id': 24, 'title': 'Story'},
                  'list_status': {
                    'status': 'on_hold',
                    'num_episodes_watched': 5,
                    'score': 7,
                  },
                },
                {
                  'node': {'id': 25, 'title': 'MAL only'},
                  'list_status': {
                    'status': 'watching',
                    'num_episodes_watched': 2,
                    'is_rewatching': true,
                  },
                },
              ],
            });
          }),
        );
        auth.accounts.addAll({
          'AniList': account('AniList'),
          'MAL': account('MAL'),
        });
        final tracking = TrackingService(auth);
        final page = await tracking.combinedList(adult: false);
        expect(page.notLoaded, unorderedEquals(failed));
        if (failed.length == 2) {
          expect(page.entries, isEmpty);
        } else if (failed.contains('MAL')) {
          expect(page.entries.single.progress, 3);
          expect(page.entries.single.status, 'CURRENT');
        } else {
          expect(page.entries, hasLength(2));
          expect(
            page.entries.first.anime.key,
            failed.contains('AniList') ? 'mal:24' : 'al:42',
          );
          expect(page.entries.first.progress, 5);
          expect(page.entries.first.status, 'PAUSED');
          expect(page.entries.first.score, 70);
          expect(page.entries.last.status, 'REPEATING');
        }
        if (page.entries.isNotEmpty) {
          expect(
            tracking.progress(page.entries.first.anime),
            page.entries.first.progress,
          );
        }
        failures = {};
        final retried = await tracking.combinedList(adult: false);
        expect(retried.notLoaded, isEmpty);
        expect(retried.entries, hasLength(2));
        expect(retried.entries.first.anime.id, 42);
        expect(retried.entries.first.progress, 5);
        auth.dispose();
      },
    );
  }
}
