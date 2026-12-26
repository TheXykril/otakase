import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/account.dart';
import 'package:otakase/data/account_live.dart';
import 'package:otakase/data/lit_windows.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/profiles.dart';

import 'auth_test.dart' show MemoryTokens;

const mio = Neighbour(id: 'mio', name: 'Mio', mark: '猫', color: 0xff3f6ea8);
const jonas = Neighbour(id: 'jonas', name: 'Jonas', mark: '熊');
const ran = Neighbour(id: 'ran', name: 'Ran', mark: '鶴');

Json person(Neighbour who) => {
  'id': who.id,
  'name': who.name,
  'mark': who.mark,
  'color': who.color,
};

/// The live connection, with the account's server played by the test.
class HandLive extends AccountLive {
  HandLive()
    : super(
        session: AccountSession(
          AccountManager(
            tokens: MemoryTokens(),
            device: const DeviceInfo(
              name: 'Test',
              os: 'test',
              isTV: false,
              version: '1',
            ),
          ),
          {'id': 'account'},
        ),
      );
  final frames = StreamController<Json>.broadcast(sync: true);
  final sent = <Json>[];
  bool up = true;
  @override
  bool get connected => up;
  @override
  Stream<Json> get windows => frames.stream;
  @override
  bool tell(Json message) {
    if (up) sent.add(message);
    return up;
  }

  List<Json> told(String t) => sent.where((m) => m['t'] == t).toList();
}

/// A street with its server, its player and its clock in the test's hands.
class TestStreet {
  TestStreet([LitWindows? shown]) {
    windows =
        shown ??
        LitWindows(
          playing: () => here,
          command: (action, args) async {
            commands.add((action, args));
            if (action == 'episode' && !lone) {
              here = episode(args['episode'] as int);
            }
            if (action == 'seek_to') {
              here = here?.at((args['position'] as num).toDouble());
            }
            if (action case 'play' || 'pause') {
              here = here?.at(here!.position, playing: action == 'play');
            }
          },
          now: () => now,
          tickEvery: const Duration(days: 1),
        );
    windows.notes.listen(notes.add);
  }
  late final LitWindows windows;
  final live = HandLive();
  final commands = <(String, Json)>[];
  final notes = <WindowNote>[];
  final asked = <(String, Json)>[];
  final friends = <Neighbour>[], asks = <Neighbour>[], waiting = <Neighbour>[];
  final lights = <String, (Playing, DateTime)>{};
  Playing? here;
  DateTime now = DateTime.utc(2026, 12, 26, 20);
  bool open = false, broken = false;

  /// Whether the player here knows only the episode it plays.
  bool lone = false;
  String code = '狐4827';
  Profile profile = const Profile(id: '1', name: 'Xyk', mark: '狐');

  void connect() => windows.connect(
    WindowsLink(
      profile: profile,
      live: live,
      request: (path, body) async {
        if (broken) throw StateError('The account server cannot be reached.');
        asked.add((path, body));
        switch (path) {
          case '/windows' when body['open'] != null:
            open = body['open'] == true;
          case '/windows/ask':
            if (body['code'] != '猫1111') {
              throw StateError('Nobody has this code.');
            }
            waiting.add(mio);
          case '/windows/answer':
            final who = asks.firstWhere((a) => a.id == body['id']);
            asks.remove(who);
            if (body['yes'] == true) friends.add(who);
          case '/windows/part':
            friends.removeWhere((f) => f.id == body['id']);
            waiting.removeWhere((f) => f.id == body['id']);
          case '/windows/code':
            code = '狐1903';
        }
        return answer();
      },
    ),
  );

  Json answer() => {
    'me': {
      'id': 'me',
      'name': profile.name,
      'mark': profile.mark,
      'color': profile.color,
      'code': code,
      'open': open,
    },
    'friends': [
      for (final friend in friends)
        {
          ...person(friend),
          'playing': lights[friend.id]?.$1.toJson(),
          'at': lights[friend.id]?.$2.millisecondsSinceEpoch ?? 0,
        },
    ],
    'asks': asks.map(person).toList(),
    'waiting': waiting.map(person).toList(),
    'now': now.millisecondsSinceEpoch,
  };

  void hear(Json frame) => live.frames.add(frame);

  /// [who] turns on what they watch, or their light off.
  void lit(Neighbour who, Playing? playing) =>
      hear({'t': 'window', 'id': who.id, 'playing': playing?.toJson()});
}

const frieren = Playing(
  kind: 'anime',
  id: 154587,
  title: 'Frieren',
  episode: 12,
  position: 420,
  duration: 1440,
);
const dune = Playing(
  kind: 'movie',
  id: 77,
  title: 'Dune: Part Two',
  year: 2024,
  position: 3600,
  duration: 9960,
);

Playing episode(int number, {double position = 0, bool playing = true}) =>
    Playing(
      kind: 'anime',
      id: frieren.id,
      title: frieren.title,
      episode: number,
      position: position,
      duration: 1440,
      playing: playing,
    );

void main() {
  group('the own window', () {
    late TestStreet s;
    setUp(() async {
      s = TestStreet()..connect();
      await s.windows.refresh();
    });
    tearDown(() => s.windows.dispose());

    test('starts closed and tells nothing about what plays', () {
      s.here = frieren;
      s.hear({'t': 'hello', 'windows': <Json>[]});
      expect(s.windows.open, isFalse);
      expect(s.live.told('window'), isEmpty);
    });

    test('shows what plays once its curtain is open', () async {
      s.here = frieren;
      await s.windows.setOpen(true);
      s.hear({
        't': 'hello',
        'windows': [
          {'profile': '1', 'id': 'me', 'open': true, 'asks': 2},
        ],
      });
      expect(s.windows.asking, 2);
      final told = s.live.told('window').single;
      expect(told['profile'], '1');
      expect(Playing.fromJson(told['playing'])!.same(frieren), isTrue);
    });

    test('keeps 18+ and private titles dark', () async {
      s.here = const Playing(
        kind: 'anime',
        id: 1,
        title: 'Never told',
        duration: 1440,
        secret: true,
      );
      await s.windows.setOpen(true);
      s.hear({
        't': 'hello',
        'windows': [
          {'profile': '1', 'id': 'me', 'open': true},
        ],
      });
      expect(s.live.told('window').single['playing'], isNull);
    });

    test('says again only what friends could not work out', () {
      final at = s.now;
      final told = Light(frieren, at);
      final later = at.add(const Duration(seconds: 30));
      expect(worthTelling(told, frieren.at(450), later), isFalse);
      expect(worthTelling(told, frieren.at(451.9), later), isFalse);
      expect(worthTelling(told, frieren.at(500), later), isTrue);
      expect(
        worthTelling(told, frieren.at(450, playing: false), later),
        isTrue,
      );
      expect(worthTelling(told, episode(13, position: 450), later), isTrue);
      expect(worthTelling(told, null, later), isTrue);
      expect(worthTelling(null, null, later), isFalse);
    });

    test('another profile starts with its own street', () async {
      s.friends.add(mio);
      await s.windows.setOpen(true);
      s.profile = const Profile(id: '2', name: 'Kid', mark: '熊');
      s.connect();
      expect(s.windows.street, isNull);
      expect(s.windows.open, isFalse);
      expect(s.windows.available, isTrue);
      s.windows.connect(null);
      expect(s.windows.available, isFalse);
      await expectLater(s.windows.refresh(), throwsStateError);
    });
  });

  group('friends', () {
    late TestStreet s;
    setUp(() async {
      s = TestStreet()..connect();
      s.friends.addAll([mio, jonas]);
      await s.windows.refresh();
    });
    tearDown(() => s.windows.dispose());

    test('their lights go on and off while one looks', () {
      s.lit(mio, frieren);
      expect(s.windows.street!.lights['mio']!.playing.title, 'Frieren');
      s.lit(mio, null);
      expect(s.windows.street!.lights, isEmpty);
      s.lit(ran, frieren);
      expect(s.windows.street!.lights, isEmpty, reason: 'not a friend');
    });

    test('a light goes on by itself between two words of it', () {
      final light = Light(frieren, s.now);
      expect(light.positionAt(s.now.add(const Duration(seconds: 60))), 480);
      expect(light.positionAt(s.now.add(const Duration(hours: 9))), 1440);
      final paused = Light(frieren.at(420, playing: false), s.now);
      expect(paused.positionAt(s.now.add(const Duration(hours: 1))), 420);
    });

    test('knocks, asks and new friends are told', () async {
      s.hear({
        't': 'hello',
        'windows': [
          {'profile': '1', 'id': 'me', 'open': true},
        ],
      });
      s
        ..hear({'t': 'knock', 'id': 'me', 'from': person(mio)})
        ..hear({'t': 'knock', 'id': 'someone else', 'from': person(mio)})
        ..hear({'t': 'windows', 'profile': '1', 'ask': person(ran)})
        ..hear({'t': 'windows', 'profile': '9', 'ask': person(ran)});
      await pumpEventQueue();
      expect(s.notes.map((n) => n.text), [
        'Mio knocks on your window',
        'Ran wants to be your friend',
      ]);
      expect(s.windows.knock(mio), isTrue);
      expect(s.live.told('knock').single['id'], 'mio');
      s.live.up = false;
      expect(s.windows.knock(mio), isFalse);
    });

    test('guests come once and leave once', () async {
      s.hear({
        't': 'hello',
        'windows': [
          {'profile': '1', 'id': 'me', 'open': true},
        ],
      });
      for (final here in [true, true, false, false]) {
        s.hear({'t': 'guest', 'id': 'me', 'guest': person(mio), 'here': here});
        expect(s.windows.company, here ? hasLength(1) : isEmpty);
      }
      await pumpEventQueue();
      expect(s.notes.map((n) => n.news), [WindowNews.sat, WindowNews.left]);
    });
  });

  group('sitting with a friend', () {
    late TestStreet s;
    late List<(Playing, int)> started;
    Future<void> pass(int seconds, {bool plays = true}) async {
      s.now = s.now.add(Duration(seconds: seconds));
      final here = s.here;
      if (plays && here != null && here.playing) {
        s.here = here.at(here.position + seconds);
      }
      await s.windows.seat?.follow();
    }

    setUp(() async {
      s = TestStreet()..connect();
      s.friends.add(mio);
      s.lights['mio'] = (frieren, s.now.subtract(const Duration(minutes: 1)));
      started = [];
      s.windows.start = (theirs, position) async {
        started.add((theirs, position));
        s.here = theirs.at(position.toDouble());
      };
      await s.windows.refresh();
      await s.windows.sitDown(mio);
    });
    tearDown(() => s.windows.dispose());

    test('opens what they watch at their second', () {
      expect(started.single.$1.same(frieren), isTrue);
      expect(started.single.$2, 480);
      expect(s.live.told('sit').single['id'], 'mio');
      expect(s.windows.company, [mio]);
    });

    test('nobody sits down in the dark', () async {
      s.windows.getUp();
      s.lit(mio, null);
      await s.windows.sitDown(mio);
      expect(s.windows.seat, isNull);
    });

    test('leaves small steps alone and catches up after big ones', () async {
      await pass(5);
      expect(s.commands.where((c) => c.$1 == 'seek_to'), isEmpty);
      s.lit(mio, frieren.at(900));
      await pass(0);
      expect(s.commands.last.$1, 'seek_to');
      expect(s.commands.last.$2['position'], closeTo(900.3, .01));
    });

    test('pauses and goes on with them', () async {
      await pass(5);
      s.lit(mio, frieren.at(485, playing: false));
      await pass(0);
      expect(s.here!.playing, isFalse);
      s.lit(mio, frieren.at(485));
      await pass(1);
      expect(s.here!.playing, isTrue);
    });

    test('an own pause stays until it is taken back', () async {
      await pass(5);
      s.here = s.here!.at(485, playing: false);
      s.commands.clear();
      await pass(60);
      expect(s.commands, isEmpty);
      s.here = s.here!.at(485, playing: true);
      await pass(1);
      expect(s.commands.single.$1, 'seek_to');
    });

    test('takes their speed and gives it back', () async {
      await pass(5);
      s.lit(
        mio,
        const Playing(
          kind: 'anime',
          id: 154587,
          title: 'Frieren',
          episode: 12,
          position: 486,
          duration: 1440,
          speed: 1.5,
        ),
      );
      await pass(0);
      expect(s.commands.last, isA<(String, Json)>());
      expect(s.commands.last.$2['speed'], 1.5);
      s.windows.getUp();
      expect(s.commands.last.$2['speed'], 1.0);
    });

    test('goes on to the next episode and to something else', () async {
      await pass(5);
      s.lit(mio, episode(13));
      await pass(0);
      expect(s.commands.last.$1, 'episode');
      expect(s.commands.last.$2['episode'], 13);
      expect(started, hasLength(1));
      await pass(5);
      s.lit(mio, dune);
      await pass(0);
      expect(started, hasLength(2));
      expect(started.last.$1.title, 'Dune: Part Two');
    });

    test('opens the next episode where the player knows only one', () async {
      await pass(5);
      s.lone = true;
      s.lit(mio, episode(13));
      await pass(0);
      expect(started, hasLength(2));
      expect(started.last.$1.episode, 13);
    });

    test('ends when the person here turns to something else', () async {
      await pass(5);
      s.here = dune;
      await pass(5);
      expect(s.windows.seat!.over, isTrue);
      expect(s.windows.seat!.why, isEmpty);
    });

    test('ends when the player here closes', () async {
      await pass(5);
      s.here = null;
      await pass(5);
      expect(s.windows.seat!.over, isTrue);
    });

    test('waits in the dark for the next one, then goes on alone', () async {
      await pass(5);
      s.lit(mio, null);
      await pass(30);
      expect(s.windows.seat!.over, isFalse);
      await pass(30);
      expect(s.windows.seat!.over, isTrue);
      expect(s.windows.seat!.why, contains('Mio stopped watching'));
    });

    test('says why when their title does not open here', () async {
      s.windows.getUp();
      s.here = null;
      s.windows.start = (_, _) =>
          throw StateError('This profile hides 18+ titles.');
      await s.windows.sitDown(mio);
      await pumpEventQueue();
      expect(s.windows.seat, isNull);
      expect(s.notes.single.text, 'This profile hides 18+ titles.');
    });

    test('a friendship that ends takes the seat with it', () async {
      await s.windows.part(mio);
      expect(s.windows.seat, isNull);
      expect(s.live.told('sit').last['id'], isNull);
    });
  });
}
