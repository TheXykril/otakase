import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/outside.dart';
import 'package:otakase/data/sky.dart';
import 'package:otakase/data/world.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'world_test.dart' show nowhere, said;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the hour of the sky', () {
    /// How many minutes from [time] the sky has [hour].
    void has(double hour, DateTime time, double lat, double lon) {
      double at(int minutes) => skyHour(
        time.add(Duration(minutes: minutes)),
        lat: lat,
        lon: lon,
      );
      expect(at(-4), lessThan(hour), reason: '$time');
      expect(at(4), greaterThan(hour), reason: '$time');
    }

    test('follows sunrise and sunset', () {
      // Vilnius on a winter day, Tokyo in June, Sydney in December.
      has(skyDawn, DateTime.utc(2026, 12, 26, 6, 41), 54.69, 25.28);
      has(skyDusk, DateTime.utc(2026, 12, 26, 13, 57), 54.69, 25.28);
      has(skyDawn, DateTime.utc(2026, 6, 20, 19, 25), 35.68, 139.69);
      has(skyDusk, DateTime.utc(2026, 6, 21, 10, 0), 35.68, 139.69);
      has(skyDawn, DateTime.utc(2026, 12, 25, 18, 43), -33.87, 151.21);
    });

    test('goes round once a day, without a jump', () {
      for (final (lat, month) in [(54.7, 12), (54.7, 6), (0.0, 3)]) {
        var before = skyHour(DateTime.utc(2026, month, 5), lat: lat, lon: 25);
        var gone = 0.0;
        for (var minute = 5; minute <= 24 * 60; minute += 5) {
          final now = skyHour(
            DateTime.utc(2026, month, 5, 0, minute),
            lat: lat,
            lon: 25,
          );
          final step = (now - before) % 24;
          expect(step, inInclusiveRange(0, .3));
          gone += step;
          before = now;
        }
        expect(gone, closeTo(24, .1));
      }
    });

    test('has no sun in the polar night and no dark in the polar day', () {
      for (var hour = 0; hour < 24; hour++) {
        final winter = skyHour(
          DateTime.utc(2026, 12, 25, hour),
          lat: 69.65,
          lon: 18.96,
        );
        expect(winter >= 21 || winter <= 3, isTrue, reason: '$winter');
        final summer = skyHour(
          DateTime.utc(2026, 6, 21, hour),
          lat: 69.65,
          lon: 18.96,
        );
        expect(summer, inInclusiveRange(skyDawn, skyDusk));
      }
    });
  });

  group('the sky outside', () {
    late SharedPreferences preferences;
    late List<Uri> asked;
    late Object? answer;
    var now = DateTime.utc(2026, 12, 26, 12);
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
      asked = [];
      now = DateTime.utc(2026, 12, 26, 12);
      answer = {
        'at': [54.5, 25.5],
        'place': 'Vilnius',
        'sky': {'kind': 'snow', 'much': .7, 'cloud': 1, 'wind': 12},
      };
    });
    (Outside, World) outside() {
      final world = World(preferences, connect: nowhere);
      final it = Outside(
        preferences,
        world,
        hosts: ['https://a', 'https://b'],
        clock: () => now,
        client: MockClient((request) async {
          asked.add(request.url);
          return answer == null || request.url.host == 'a'
              ? http.Response('no', 500)
              : http.Response.bytes(utf8.encode(jsonEncode(answer)), 200);
        }),
      );
      addTearDown(() {
        it.dispose();
        world.dispose();
      });
      return (it, world);
    }

    test('is the plain page until the weather is known', () async {
      final (it, _) = outside();
      expect(it.now, isNull);
      await it.refresh();
      expect(asked.map((url) => '$url'), [
        'https://a/v1/sky',
        'https://b/v1/sky',
      ]);
      expect(it.place, 'Vilnius');
      expect(it.now!.weather.kind, SkyKind.snow);
      expect(it.now!.hour, inInclusiveRange(skyNoon, skyDusk));
      expect(it.now!.ruled, isFalse);
      // Not again at once, and there for the next start.
      await it.refresh();
      expect(asked, hasLength(2));
      expect(outside().$1.now, it.now);
    });

    test('believes the weather for some hours, the sun always', () async {
      final (it, _) = outside();
      await it.refresh();
      now = now.add(const Duration(hours: 4));
      answer = null;
      await it.refresh();
      expect(it.now!.weather.kind, SkyKind.clear);
      expect(it.now!.hour, greaterThan(skyDusk));
    });

    test('can be the one of a town, or none', () async {
      final (it, _) = outside();
      await it.refresh();
      answer = {
        'at': [35.5, 139.5],
        'place': '',
        'sky': {'kind': 'rain', 'much': 1},
      };
      it.town = const Town('Tokyo', 'Japan', lat: 35.5, lon: 139.5);
      await pumpEventQueue();
      expect(asked.last.query, 'at=35.5,139.5');
      expect(it.place, 'Tokyo');
      expect(it.now!.weather.kind, SkyKind.rain);
      expect(outside().$1.town!.land, 'Japan');
      it.on = false;
      expect(it.now, isNull);
      expect(outside().$1.on, isFalse);
      asked.clear();
      await it.refresh(again: true);
      expect(asked, isEmpty);
    });

    test('finds towns', () async {
      final (it, _) = outside();
      answer = {
        'towns': [
          {
            'name': 'Kaunas',
            'land': 'Lithuania',
            'at': [55, 24],
          },
          {'name': 'Nowhere'},
        ],
      };
      final towns = await it.towns('Kau nas');
      expect(asked.last.query, 'name=Kau+nas');
      expect(towns.single.lat, 55);
      answer = null;
      await expectLater(it.towns('Kaunas'), throwsStateError);
    });

    test('gives way to the ruler, also when it is off', () async {
      final (it, world) = outside();
      final heard = <SkyNow?>[];
      it.addListener(() => heard.add(it.now));
      it.on = false;
      heard.clear();
      world.hear(said(null, sky: {'kind': 'thunder'}));
      expect(heard.single!.weather.kind, SkyKind.thunder);
      expect(heard.single!.ruled, isTrue);
      expect(outside().$1.now!.weather.kind, SkyKind.thunder, reason: 'kept');

      world.hear(said(null, sky: {'hour': 18.3}));
      expect(it.now!.hour, 18.3);
      expect(it.now!.ruled, isFalse, reason: 'the weather is still its own');
      world.hear(said(null, sky: {'kind': 'lava'}));
      expect(it.now, isNull, reason: 'one that only newer apps have');
      world.hear(said(null));
      expect(it.now, isNull);
    });

    test('is let go by itself once its time is over', () async {
      final world = World(preferences, connect: nowhere)..start();
      addTearDown(world.dispose);
      final until = DateTime.now().millisecondsSinceEpoch + 80;
      world.hear(said(null, sky: {'kind': 'rain', 'until': until}));
      expect(world.ruled!.kind, SkyKind.rain);
      final over = Completer<void>();
      world.addListener(() {
        if (world.ruled == null) over.complete();
      });
      await over.future.timeout(const Duration(seconds: 2));
    });

    test('hears lightning strike', () {
      final (_, world) = outside();
      final struck = <int>[];
      world.struck.addListener(() => struck.add(world.struck.value));
      world
        ..hear('{"t":"strike","at":1798189320000}')
        ..hear('{"t":"strike"}');
      expect(struck, [1798189320000]);
    });
  });
}
