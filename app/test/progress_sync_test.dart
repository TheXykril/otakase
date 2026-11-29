import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/account_sync.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/episode_completion.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/synced_resume.dart';
import 'package:otakase/data/tracking.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_test.dart' show FakeServer, signedInDevice;
import 'auth_test.dart' show MemoryTokens, account, json;
import 'profiles_test.dart' show manager;

Duration seconds(int value) => Duration(seconds: value);
const show = Anime(id: 42, malId: 24, title: 'Story', episodes: 12);

/// Plays from [from] to [to] in one-second steps.
void play(EpisodeViewing viewing, int from, int to) {
  for (var t = from; t <= to; t++) {
    viewing.sample(seconds(t), playing: true);
  }
}

void main() {
  final runtime = seconds(1440);

  group('watched episodes', () {
    test('an episode resumed from another device counts once finished', () {
      // Before: no checkpoint for this copy, so nothing after the resume
      // spot counted and the episode never finished.
      final without = EpisodeViewing()..start(runtime, null);
      play(without, 600, 1439);
      expect(without.ended(seconds(1439), runtime, []), isFalse);

      final resumed = EpisodeViewing()
        ..start(runtime, null, from: seconds(600));
      play(resumed, 600, 1439);
      expect(resumed.ended(seconds(1439), runtime, []), isTrue);
    });

    test('a saved checkpoint is never lowered by the resume spot', () {
      final viewing = EpisodeViewing()
        ..start(runtime, [1440000, 900000], from: seconds(300));
      expect(viewing.checkpoint, [1440000, 900000]);
    });

    test('leaving after the watched percentage counts', () {
      final viewing = EpisodeViewing()..start(runtime, null);
      play(viewing, 0, 1230);
      expect(
        viewing.leftWatched(seconds(1230), runtime, [], percent: 85),
        isTrue,
      );
      expect(
        viewing.leftWatched(seconds(1100), runtime, [], percent: 85),
        isFalse,
      );
      expect(
        viewing.leftWatched(seconds(1230), runtime, [], percent: 90),
        isFalse,
      );
    });

    test('a jump to the end does not count as watched', () {
      final viewing = EpisodeViewing()..start(runtime, null);
      play(viewing, 0, 600);
      viewing.seek(seconds(600), seconds(1300));
      play(viewing, 1300, 1310);
      expect(
        viewing.leftWatched(seconds(1310), runtime, [], percent: 85),
        isFalse,
      );
    });

    test('leaving in the ending counts even with a scene after it', () {
      const ed = SkipSpan('ed', 1200, 1290);
      final viewing = EpisodeViewing()..start(runtime, null);
      play(viewing, 0, 1205);
      // 1205 s is under 85%, but the ending has started.
      expect(
        viewing.leftWatched(seconds(1205), runtime, [ed], percent: 85),
        isTrue,
      );
      expect(
        viewing.leftWatched(seconds(1190), runtime, [ed], percent: 85),
        isFalse,
      );
    });
  });

  group('trackers', () {
    test('a tracker that fell behind catches up with the other', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final writes = <String, int>{};
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((r) async {
          if (r.url.host == 'graphql.anilist.co') {
            final body = jsonDecode(r.body) as Map;
            if ((body['query'] as String).startsWith('mutation')) {
              writes['AniList'] = (body['variables'] as Map)['progress'] as int;
              return json({
                'data': {
                  'SaveMediaListEntry': {'id': 1},
                },
              });
            }
            return json({
              'data': {
                'Media': {
                  'mediaListEntry': {'status': 'CURRENT', 'progress': 5},
                },
              },
            });
          }
          if (r.method == 'PATCH') {
            writes['MAL'] = int.parse(
              Uri.splitQueryString(r.body)['num_watched_episodes']!,
            );
            return json({});
          }
          return json({
            'my_list_status': {'status': 'watching', 'num_episodes_watched': 3},
          });
        }),
      );
      auth.accounts.addAll({
        'AniList': account('AniList'),
        'MAL': account('MAL'),
      });
      final store = AppStore(prefs);
      final tracking = TrackingService(auth, store: store)..remember(show);
      addTearDown(auth.dispose);
      addTearDown(tracking.dispose);
      await tracking.entry('AniList', show);
      await tracking.entry('MAL', show);

      await store.progress(show, 6, 1440, 1440, completed: true);
      await tracking.pusher().episodeDone(show.key, 6, 12);
      expect(writes, {'AniList': 6, 'MAL': 6});
    });

    test('a resume tag written offline is sent once back online', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var offline = true;
      String? notes;
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((r) async {
          if (offline) return http.Response('', 503);
          final body = jsonDecode(r.body) as Map;
          if ((body['query'] as String).startsWith('mutation')) {
            notes = (body['variables'] as Map)['notes'] as String?;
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
                  'progress': 3,
                  'notes': 'mine',
                },
              },
            },
          });
        }),
      );
      auth.accounts['AniList'] = account('AniList');
      final store = AppStore(prefs);
      final tracking = TrackingService(auth, store: store)..remember(show);
      addTearDown(auth.dispose);

      await store.progress(show, 4, 700, 1440);
      await expectLater(
        tracking.pushResume(show, const SyncedResume(4, 700)),
        throwsA(isA<LoginFailure>()),
      );
      tracking.dispose();
      expect(AppStore(prefs).value('PendingResumeTags'), isNotEmpty);

      offline = false;
      final restored = AppStore(prefs);
      final reloaded = TrackingService(auth, store: restored)..remember(show);
      addTearDown(reloaded.dispose);
      // Kept watching on this device meanwhile.
      await restored.progress(show, 4, 760, 1440);
      await reloaded.retryQueued();
      expect(notes, 'mine\n[otakase:4@760]');
      expect(restored.value('PendingResumeTags'), isEmpty);
    });

    test('a queued tag the device moved past is dropped', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var writes = 0;
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient((r) async {
          writes++;
          return http.Response('', 503);
        }),
      );
      auth.accounts['AniList'] = account('AniList');
      final store = AppStore(prefs);
      final tracking = TrackingService(auth, store: store)..remember(show);
      addTearDown(auth.dispose);
      addTearDown(tracking.dispose);
      await store.progress(show, 4, 700, 1440);
      await expectLater(
        tracking.pushResume(show, const SyncedResume(4, 700)),
        throwsA(isA<LoginFailure>()),
      );
      await store.progress(show, 4, 1440, 1440, completed: true);
      writes = 0;
      await tracking.retryQueued();
      expect(writes, 0);
      expect(store.value('PendingResumeTags'), isEmpty);
    });
  });

  group('Otakase account', () {
    Future<(AccountSync, AppStore)> device(
      FakeServer server, {
      required bool upload,
      Duration resumeEvery = Duration.zero,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final profiles = await manager(preferences: prefs);
      final accounts = await signedInDevice(server, MemoryTokens(), prefs);
      final sync = AccountSync(
        session: accounts.accounts.single,
        profiles: profiles,
        preferences: prefs,
        pushDelay: Duration.zero,
        resumeEvery: resumeEvery,
      );
      addTearDown(sync.dispose);
      await sync.start(upload: upload);
      return (sync, profiles.session!.store);
    }

    Map<String, dynamic> spot(FakeServer server) =>
        ((server.docs['1|resume']!['fields'] as Map)[show.key] as Map)
            .cast<String, dynamic>();

    test('a spot held back by the pace still goes up on its own', () async {
      final server = FakeServer();
      final (sync, store) = await device(
        server,
        upload: true,
        resumeEvery: const Duration(milliseconds: 300),
      );
      await store.progress(show, 3, 100, 1440);
      await sync.flush();
      expect(spot(server)['position'], 100);

      await store.progress(show, 3, 500, 1440);
      sync.changed(resume: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(spot(server)['position'], 100);
      // Nothing else changes: the held-back spot follows by itself.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(spot(server)['position'], 500);
    });

    test('an older unsent spot never beats a newer one', () async {
      final server = FakeServer();
      final (syncA, storeA) = await device(server, upload: true);
      final (syncB, storeB) = await device(server, upload: false);

      // B watched episode 2 earlier and has not sent it yet.
      await storeB.progress(show, 2, 1440, 1440, completed: true);
      await storeB.progress(show, 3, 100, 1440);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      // A watched further later and sent it.
      await storeA.progress(show, 3, 900, 1440);
      await syncA.flush();

      await syncB.flush();
      final b = storeB.entry(show)!;
      expect(b.episode, 3);
      expect(b.position, 900);
      expect(b.watched, [2]);
      expect(spot(server)['position'], 900);

      await syncA.sync();
      final a = storeA.entry(show)!;
      expect(a.position, 900);
      expect(a.watched, [2]);
    });
  });
}
