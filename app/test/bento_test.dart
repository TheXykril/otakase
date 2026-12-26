// What goes in a bento, and how it gets saved.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/bento.dart';
import 'package:otakase/data/bento_kitchen.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/downloads.dart';
import 'package:otakase/data/evening.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/trakt.dart' show MediaTitle;
import 'package:otakase/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;

Anime show(int id, {int episodes = 24}) => Anime(
  id: id,
  title: 'Show $id',
  episodes: episodes,
  duration: 24,
  cover: 'https://art.example/$id.jpg',
  episodeArt: [
    {'title': 'Episode 3 - x', 'thumbnail': 'https://art.example/$id-3.jpg'},
  ],
);
Dish film(int id, int minutes) => Dish.ofTitle(
  MediaTitle(kind: 'movie', trakt: id, title: 'Film $id', runtime: minutes),
);
Bite bite(int id, int episode) =>
    Bite(anime: show(id), episode: episode, length: 1440);
List<String> ids(Iterable<Bite> bites) => [for (final b in bites) b.id];

/// Finds every episode, except those of [missing] shows, and saves what it is
/// told to when [finish] says so.
class Kitchen extends CoreClient {
  Kitchen(this.folder);
  final String folder;
  final started = <String>[], missing = <String>{};
  final running = <int, String>{};
  int free = 100 << 30, asked = 0;
  bool finish = true;

  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    scope?.check();
    switch (input['operation']) {
      case 'providers':
        return {
          'providers': ['one'],
        };
      case 'match':
        asked++;
        return {
          'show': {'id': '1'},
        };
      case 'resolve':
        if (missing.contains('${input['episode']}')) {
          throw const CoreFailure('not_found', 'No copy');
        }
        return {
          'streams': [
            {'url': 'https://video.example/a.mp4'},
          ],
        };
      case 'download_space':
        return {'free': free};
      case 'download_start':
        final path = '$folder/${(input['path'] as String).split('/').last}';
        started.add(path.split('/').last);
        running[started.length] = path;
        return {'id': started.length};
      case 'download_status':
        return {
          'downloads': [
            for (final e in running.entries)
              {
                'id': e.key,
                'state': finish ? 'done' : 'running',
                'bytes': 10,
                'total': 20,
                'path': '${e.value}.mp4',
              },
          ],
        };
      case 'download_forget' || 'download_cancel':
        running.remove(input['id']);
    }
    return {};
  }
}

void main() {
  group('planning', () {
    test('a trip gets a film and two shows, and never too much', () {
      final box = packBento([
        Dish.ofAnime(show(1), 3, position: 600),
        film(5, 120),
        Dish.ofAnime(show(2, episodes: 7), 6),
        Dish.ofAnime(show(3), 1),
      ], seconds: 5 * 3600);
      expect(ids(box).first, 'movie:5 0 0');
      expect(box.where((b) => b.film), hasLength(1));
      // Show 2 is over after its second one.
      expect(ids(box).where((i) => i.startsWith('al:2')), [
        'al:2 0 6',
        'al:2 0 7',
      ]);
      expect(ids(box).where((i) => i.startsWith('al:1')).take(2), [
        'al:1 0 3',
        'al:1 0 4',
      ]);
    });

    test('every box fits its trip and keeps shows together, in order', () {
      final dishes = [
        for (var i = 1; i < 9; i++) Dish.ofAnime(show(i), i),
        film(20, 131),
        film(21, 95),
        film(22, 169),
      ];
      for (var hours = 1; hours <= 18; hours++) {
        for (var seed = 0; seed < 12; seed++) {
          final box = packBento(dishes, seconds: hours * 3600, seed: seed);
          final seconds = box.fold(0, (sum, b) => sum + b.seconds);
          expect(seconds, lessThanOrEqualTo(hours * 3600));
          expect(box.length, lessThanOrEqualTo(fullBox));
          expect(seconds, greaterThan(hours * 3600 * .5));
          expect(ids(box).toSet(), hasLength(box.length));
          for (var i = 1; i < box.length; i++) {
            if (box[i].show == box[i - 1].show) {
              expect(box[i].episode, box[i - 1].episode + 1);
            } else {
              expect(
                box.take(i).map((b) => b.show),
                isNot(contains(box[i].show)),
              );
            }
          }
        }
      }
    });

    test('nothing fits, nothing is packed', () {
      expect(packBento([film(1, 120)], seconds: 3600), isEmpty);
      expect(packBento([], seconds: 3600), isEmpty);
    });

    test('leaving an episode out takes those after it along', () {
      final box = [bite(1, 3), bite(1, 4), bite(1, 5), bite(2, 1)];
      expect(ids(leaveOut(box, box[1])), ['al:1 0 3', 'al:2 0 1']);
    });

    test('something else comes in its place, from another show', () {
      final box = [bite(1, 3), bite(1, 4), bite(2, 1)];
      final dishes = [for (var i = 1; i < 5; i++) Dish.ofAnime(show(i), 1)];
      final next = exchange(box, box[0], dishes, seconds: 3 * 1440)!;
      expect(next.map((b) => b.show), ['al:3', 'al:3', 'al:2']);
      expect(
        exchange(
          box,
          box[0],
          dishes,
          seconds: 3 * 1440,
          turnedDown: {'al:3', 'al:4'},
        ),
        isNull,
      );
    });

    test('free time offers what comes next in each show', () {
      final box = [bite(1, 1), bite(2, 1)];
      final dishes = [Dish.ofAnime(show(1), 1), film(9, 100)];
      expect(ids(extras(box, dishes, 1500)), ['al:1 0 2']);
      expect(ids(addTo(box, bite(1, 2))), ['al:1 0 1', 'al:1 0 2', 'al:2 0 1']);
      expect(ids(addTo(box, Bite.of(film(9, 100), film(9, 100).servings[0]))), [
        'movie:9 0 0',
        'al:1 0 1',
        'al:2 0 1',
      ]);
    });

    test('a night adds the next episode of each show', () {
      final dishes = [
        Dish.ofAnime(show(1), 3),
        film(9, 100),
        Dish.ofAnime(show(2), 1),
      ];
      expect(ids(topUp(dishes, have: {'al:1 0 3'}, room: 4)), [
        'al:1 0 4',
        'al:2 0 1',
      ]);
      expect(topUp(dishes, have: {}, room: -1), isEmpty);
    });

    test('earlier downloads tell how much it takes', () {
      final box = [bite(1, 1), bite(1, 2)];
      expect(bentoBytes(box, quality: 0), 2880 * 300000);
      expect(bentoBytes(box, quality: 720), 2880 * 170000);
      expect(
        bentoBytes(box, quality: 720, saved: [(1440 * 1000, 1440)]),
        2880 * 1000,
      );
    });
  });

  test('a box is written down and read again', () {
    final box = Bento(
      [
        Bite.of(film(5, 120), film(5, 120).servings.first),
        Bite.of(Dish.ofAnime(show(1), 3), Dish.ofAnime(show(1), 3).servings[0]),
        bite(1, 4),
      ],
      hours: 5,
      packed: DateTime(2026, 12, 30),
    );
    final read = Bento.fromJson(jsonDecode(jsonEncode(box.toJson())))!;
    expect(ids(read.bites), ids(box.bites));
    expect(read.hours, 5);
    expect(read.seconds, box.seconds);
    expect(read.packed, box.packed);
    expect(read.bites[1].picture, 'https://art.example/1-3.jpg');
    expect(read.bites[1].name, 'Show 1');
    expect(Bento.fromJson(null), isNull);
  });

  test('a box for another device names each show once', () {
    final sent = SentBento.fromJson(
      jsonDecode(
        jsonEncode(
          SentBento.of(
            [bite(1, 3), bite(1, 4), bite(2, 1)],
            from: 'Desk',
            at: DateTime(2026, 12, 30),
            hours: 2,
          ).toJson(),
        ),
      ),
    )!;
    expect(sent.from, 'Desk');
    expect(sent.seconds, 3 * 1440);
    expect(
      [for (final d in sent.dishes) (d['episode'], d['count'])],
      [(3, 2), (1, 1)],
    );
  });

  group('the kitchen', () {
    late Directory folder;
    late Kitchen core;
    late AppServices s;
    final kept = <String>[];

    AppServices open(SharedPreferences preferences) => AppServices(
      catalog: Catalog(
        client: MockClient((_) async => http.Response('{}', 404)),
      ),
      store: AppStore(preferences),
      core: core,
      auth: AuthService(storage: MemoryTokens()),
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      folder = await Directory.systemTemp.createTemp('otakase-bento');
      core = Kitchen(folder.path);
      kept.clear();
      BentoKitchen.keepPicture = (url) async => kept.add(url);
      s = open(await SharedPreferences.getInstance());
    });
    tearDown(() async {
      await s.close();
      await folder.delete(recursive: true);
    });

    Bento box(List<Bite> bites, {int hours = 2}) =>
        Bento(bites, hours: hours, packed: DateTime.now());

    test('saves two at a time until all is there', () async {
      core.finish = false;
      final bites = [bite(1, 1), bite(1, 2), bite(2, 1)];
      final done = s.bento.pack(box(bites));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(core.started, hasLength(2));
      expect(s.bento.packing, isTrue);
      expect(bites.map(s.bento.stateOf), [
        Packing.saving,
        Packing.saving,
        Packing.waiting,
      ]);
      core.finish = true;
      await done;
      expect(core.started, hasLength(3));
      expect(s.bento.packing, isFalse);
      expect(bites.map(s.bento.stateOf).toSet(), {Packing.ready});
      expect(s.downloads.items.every((d) => d.packed), isTrue);
      expect(kept, contains('https://art.example/2.jpg'));
      expect(s.bento.next!.id, 'al:1 0 1');
    });

    test('goes on after the app was closed', () async {
      core.finish = false;
      s.bento.pack(box([bite(1, 1), bite(1, 2)])).ignore();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final preferences = s.store.preferences;
      await s.close();
      s = open(preferences);
      expect(s.bento.bento!.bites, hasLength(2));
      expect(s.bento.stateOf(s.bento.left.first), Packing.failed);
      core.finish = true;
      await s.bento.resume();
      expect(s.bento.left.map(s.bento.stateOf).toSet(), {Packing.ready});
    });

    test('tries twice, then says why', () async {
      core.missing.add('2');
      final bites = [bite(1, 1), bite(1, 2)];
      await s.bento.pack(box(bites));
      expect(s.bento.stateOf(bites[0]), Packing.ready);
      expect(s.bento.stateOf(bites[1]), Packing.failed);
      expect(s.bento.problem(bites[1]), isNotEmpty);
      core.missing.clear();
      s.bento.retry(bites[1]);
      await s.bento.resume();
      expect(s.bento.stateOf(bites[1]), Packing.ready);
    });

    test('another box throws the old one out, but not what is in both '
        'or was saved by hand', () async {
      await s.bento.pack(box([bite(1, 1), bite(1, 2)]));
      s.downloads.items.add(
        DownloadItem(
          id: 'anime:al:7:1:sub',
          kind: 'anime',
          title: 'By hand',
          label: '',
          base: 'x',
          state: 'done',
        ),
      );
      await s.bento.pack(box([bite(1, 2), bite(7, 1)]));
      expect(
        {for (final d in s.downloads.items) d.id},
        {'anime:al:1:2:sub', 'anime:al:7:1:sub'},
      );
      expect(core.started, hasLength(2));
      await s.bento.clear();
      expect([for (final d in s.downloads.items) d.id], ['anime:al:7:1:sub']);
      expect(s.bento.bento, isNull);
    });

    test('what is seen is an empty compartment', () async {
      final bites = [bite(1, 1), bite(1, 2)];
      await s.bento.pack(box(bites));
      await s.store.markWatched(bites[0].anime!, 1, true);
      expect(s.bento.stateOf(bites[0]), Packing.eaten);
      expect(s.bento.next!.episode, 2);
      await s.store.progress(bites[1].anime!, 2, 440, 1440);
      expect(s.bento.secondsLeft, 1000);
    });

    test('something else takes the place of one that failed', () async {
      core.missing.add('2');
      final bites = [bite(1, 1), bite(1, 2), bite(2, 1)];
      await s.bento.pack(box(bites));
      await s.bento.swap(bites[1], [bite(3, 1)]);
      await s.bento.resume();
      expect(ids(s.bento.bento!.bites), ['al:1 0 1', 'al:3 0 1', 'al:2 0 1']);
      expect(s.bento.left.map(s.bento.stateOf).toSet(), {Packing.ready});
    });

    test('a night throws out what is seen and fills it up', () async {
      await s.bento.refill((have, room) async {
        expect(have, isEmpty);
        expect(room, BentoKitchen.nightly);
        return [bite(1, 1), bite(2, 1)];
      });
      expect(s.bento.bento!.trip, isFalse);
      expect(core.started, hasLength(2));
      await s.store.markWatched(show(1), 1, true);
      await s.bento.refill((have, room) async {
        expect(have, {'al:2 0 1'});
        return [bite(1, 2)];
      });
      expect(ids(s.bento.bento!.bites), ['al:2 0 1', 'al:1 0 2']);
      expect(
        {for (final d in s.downloads.items) d.id},
        {'anime:al:2:1:sub', 'anime:al:1:2:sub'},
      );
    });

    test('a night with nothing new leaves a trip alone', () async {
      await s.bento.pack(box([bite(1, 1)]));
      final before = s.bento.bento;
      await s.bento.refill((_, _) async => const []);
      expect(s.bento.bento, same(before));
    });

    test(
      'a night fills a trip up, which stays one until all is seen',
      () async {
        final bites = [bite(1, 1), bite(1, 2)];
        await s.bento.pack(box(bites, hours: 5));
        final packed = s.bento.bento!.packed;
        await s.store.markWatched(show(1), 1, true);
        await s.bento.refill((_, _) async => [bite(2, 1)]);
        expect(ids(s.bento.bento!.bites), ['al:1 0 2', 'al:2 0 1']);
        expect(s.bento.bento!.hours, 5);
        expect(s.bento.bento!.packed, packed);
        await s.store.markWatched(show(1), 2, true);
        await s.store.markWatched(show(2), 1, true);
        await s.bento.refill((_, _) async => [bite(3, 1)]);
        expect(s.bento.bento!.trip, isFalse);
      },
    );

    test('a night stops when the device is nearly full', () async {
      core.free = 1 << 30;
      await s.bento.refill((_, _) async => fail('looked for more'));
      expect(s.bento.bento, isNull);
    });
  });
}
