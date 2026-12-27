import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/evening.dart';
import 'package:otakase/data/lan_page.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/profiles.dart';
import 'package:otakase/data/to_play.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/data/tv_remote.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  lookupTests();
  test(
    'QR and discovery accept only local literal IPv4 with valid code and port',
    () {
      const tv = TVDevice(
        id: 'tv-1',
        name: 'TV',
        host: '192.168.1.8',
        port: 12345,
      );
      final code = RemotePairCode(tv, '012345', DateTime.now());
      expect(RemotePairCode.fromUri(code.qr).device.host, tv.host);
      for (final q in [
        {'host': '8.8.8.8'},
        {'host': 'local.example'},
        {'port': '65536'},
        {'code': 'abc'},
      ]) {
        expect(
          () => RemotePairCode.fromUri(
            code.qr.replace(
              queryParameters: {...code.qr.queryParameters, ...q},
            ),
          ),
          throwsFormatException,
        );
      }
      final raw = jsonEncode({
        'otakase': 1,
        'kind': 'tv',
        'id': 'tv-1',
        'name': 'TV',
        'port': 12345,
      });
      expect(parseTVAdvertisement(raw, '192.168.1.8')!.id, 'tv-1');
      expect(parseTVAdvertisement(raw, '8.8.8.8'), null);
    },
  );
  test(
    'a TV that never answers explains the firewall, not the socket',
    () async {
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      final remote = TVRemote(
        storage: MemoryTokens(),
        transport: const LanTransport(allowLoopback: true),
      );
      await expectLater(
        remote.pair(
          TVDevice(id: 'tv-1', name: 'TV', host: '127.0.0.1', port: port),
          '012345',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('Could not reach 127.0.0.1'),
              contains('Allow phone remote'),
              isNot(contains('SocketException')),
            ),
          ),
        ),
      );
      await remote.close();
    },
  );
  test(
    'pairing stores hashed TV token and sends authenticated commands',
    () async {
      final tvTokens = MemoryTokens(), phoneTokens = MemoryTokens();
      final tv = TVRemote(
        storage: tvTokens,
        name: 'Living room',
        findAddress: () async => '127.0.0.1',
        transport: const LanTransport(allowLoopback: true),
      );
      final phone = TVRemote(
        storage: phoneTokens,
        transport: const LanTransport(allowLoopback: true),
      );
      addTearDown(tv.close);
      addTearDown(phone.close);
      await tv.startTV(discoveryPort: 0, serverPort: 0);
      final code = await tv.beginPair(),
          actions = <String>[],
          events = <String>[];
      tv.status = () => {
        'has_player': true,
        'title': 'A story',
        'episode': 2,
        'episodes': 12,
        'playing': true,
        'volume': 50,
      };
      tv.command = (action, args) async {
        actions.add('$action:${jsonEncode(args)}');
      };
      final sub = tv.events.listen(events.add);
      addTearDown(sub.cancel);
      await phone.pair(code.device, code.code, phoneName: 'My phone');
      final saved = jsonDecode(phoneTokens.values['lan.remote']!)[tv.id] as Map;
      expect(tvTokens.values['lan.tv'], isNot(contains(saved['token'])));
      expect(tv.code, null);
      expect(phone.paired.single.id, tv.id);
      expect((await phone.send(code.device))['title'], 'A story');
      expect(events, ['My phone connected']);
      for (final entry in {
        'play': <String, dynamic>{},
        'pause': <String, dynamic>{},
        'seek': {'seconds': 10},
        'next': <String, dynamic>{},
        'episode': {'episode': 4},
        'volume': {'volume': 60},
      }.entries) {
        await phone.send(code.device, action: entry.key, args: entry.value);
      }
      await Future<void>.delayed(Duration.zero);
      expect(actions.length, 6);
      await expectLater(
        phone.send(code.device, action: 'seek', args: {'seconds': 85}),
        throwsStateError,
      );
      await expectLater(
        phone.send(code.device, action: 'source'),
        throwsStateError,
      );
      await tv.forgetPhones();
      await expectLater(phone.send(code.device), throwsStateError);
      await phone.forget(tv.id);
      expect(phone.paired, isEmpty);
    },
  );
  test('codes expire and five wrong attempts wait 30 seconds', () async {
    var clock = DateTime(2027, 1, 1);
    final tv = TVRemote(
          storage: MemoryTokens(),
          findAddress: () async => '127.0.0.1',
          transport: const LanTransport(allowLoopback: true),
          now: () => clock,
        ),
        phone = TVRemote(
          storage: MemoryTokens(),
          transport: const LanTransport(allowLoopback: true),
        );
    addTearDown(tv.close);
    addTearDown(phone.close);
    await tv.startTV(discoveryPort: 0, serverPort: 0);
    final code = await tv.beginPair();
    final wrong = code.code == '000000' ? '111111' : '000000';
    for (var i = 0; i < 5; i++) {
      await expectLater(phone.pair(code.device, wrong), throwsStateError);
    }
    await expectLater(
      phone.pair(code.device, code.code),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('30 seconds'),
        ),
      ),
    );
    clock = clock.add(const Duration(seconds: 31));
    await phone.pair(code.device, code.code);
    final expired = await tv.beginPair();
    clock = clock.add(const Duration(minutes: 11));
    await expectLater(
      phone.pair(expired.device, expired.code),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('new pairing code'),
        ),
      ),
    );
  });
  test(
    'episode commands return before loading completes and stay ordered',
    () async {
      final tv = TVRemote(
            storage: MemoryTokens(),
            findAddress: () async => '127.0.0.1',
            transport: const LanTransport(allowLoopback: true),
          ),
          phone = TVRemote(
            storage: MemoryTokens(),
            transport: const LanTransport(allowLoopback: true),
          );
      addTearDown(tv.close);
      addTearDown(phone.close);
      await tv.startTV(discoveryPort: 0, serverPort: 0);
      final code = await tv.beginPair();
      await phone.pair(code.device, code.code);
      final opening = Completer<void>(), actions = <String>[];
      tv.status = () => {'has_player': true};
      tv.command = (action, args) async {
        actions.add(action);
        if (action == 'next') await opening.future;
      };
      await phone
          .send(code.device, action: 'next')
          .timeout(const Duration(seconds: 1));
      await phone
          .send(code.device, action: 'pause')
          .timeout(const Duration(seconds: 1));
      expect(actions, ['next']);
      opening.complete();
      await Future<void>.delayed(Duration.zero);
      expect(actions, ['next', 'pause']);
    },
  );
  test(
    'production transport rejects public addresses before connecting',
    () async {
      await expectLater(
        const LanTransport().post(
          const TVDevice(id: 'bad', name: 'Bad', host: '8.8.8.8', port: 80),
          '/pair',
          {},
        ),
        throwsStateError,
      );
      expect(const LanTransport().allowed('127.0.0.1'), false);
      expect(const LanTransport().allowed('172.16.0.1'), true);
      expect(const LanTransport().allowed('172.32.0.1'), false);
    },
  );
  test('remote pairings and TV identity stay inside their profile', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance(), base = MemoryTokens();
    final one = ProfileTokens(base, prefs, '1'),
        two = ProfileTokens(base, prefs, '2');
    await one.write(
      'lan.remote',
      jsonEncode({
        'tv-1': {
          'id': 'tv-1',
          'name': 'Saved TV',
          'host': '192.168.1.8',
          'port': 12345,
          'token': 'secret',
          'client': 'phone',
        },
      }),
    );
    await one.write(
      'lan.tv',
      jsonEncode({'id': 'profile-one-tv', 'clients': {}}),
    );
    final first = TVRemote(storage: one), second = TVRemote(storage: two);
    await first.initialize();
    await second.initialize();
    expect(first.paired.single.id, 'tv-1');
    expect(second.paired, isEmpty);
    expect(first.id, isNot(second.id));
    await first.close();
    await one.deactivate();
    await expectLater(second.send(first.paired.single), throwsStateError);
    await second.close();
    await two.deactivate();
  });
}

void lookupTests() {
  test('home network addresses skip container bridges and mobile data', () {
    expect(lanInterfaceRank('wlan0'), lessThan(lanInterfaceRank('eth0')));
    expect(lanInterfaceRank('wlp3s0'), 0);
    expect(lanInterfaceRank('enp0s31f6'), 1);
    for (final name in [
      'docker0',
      'br-1a2b',
      'virbr0',
      'podman0',
      'tailscale0',
      'wg0',
      'rmnet_data0',
    ]) {
      expect(lanInterfaceRank(name), 9, reason: name);
    }
    expect(directedBroadcasts(['192.168.1.20', '8.8.8.8', '10.0.4.7']), [
      '192.168.1.255',
      '10.0.4.255',
    ]);
    final hosts = neighbourHosts(['192.168.1.20']);
    expect(hosts.length, 253);
    expect(hosts, isNot(contains('192.168.1.20')));
    expect(hosts, containsAll(['192.168.1.1', '192.168.1.254']));
    expect(parseTVAddress(' 192.168.1.20 '), ('192.168.1.20', tvDiscoveryPort));
    expect(parseTVAddress('192.168.1.20:9000'), ('192.168.1.20', 9000));
    expect(parseTVAddress('8.8.8.8'), null);
    expect(parseTVAddress('192.168.1'), null);
    expect(parseTVAddress('192.168.1.20:70000'), null);
  });
  test('phones pair from the code alone, without a discovered TV', () async {
    final tv = TVRemote(
          storage: MemoryTokens(),
          name: 'Laptop',
          findAddress: () async => '127.0.0.1',
          transport: const LanTransport(allowLoopback: true),
        ),
        other = TVRemote(
          storage: MemoryTokens(),
          name: 'Other TV',
          findAddress: () async => '127.0.0.1',
          transport: const LanTransport(allowLoopback: true),
        ),
        phone = TVRemote(
          storage: MemoryTokens(),
          transport: const LanTransport(allowLoopback: true),
        );
    addTearDown(tv.close);
    addTearDown(other.close);
    addTearDown(phone.close);
    await tv.startTV(discoveryPort: 0, serverPort: 0);
    await other.startTV(discoveryPort: 0, serverPort: 0);
    final code = await tv.beginPair();
    await other.beginPair();
    final hello = await helloTV(
      '127.0.0.1',
      port: tv.port,
      transport: const LanTransport(allowLoopback: true),
    );
    expect(hello?.id, tv.id);
    expect(hello?.name, 'Laptop');
    expect(hello?.port, tv.port);
    // Several TVs nearby: the one whose code matches is the one paired.
    final paired = await phone.pairByCode(
      code.code,
      findTVs: () async => [
        (await helloTV(
          '127.0.0.1',
          port: other.port,
          transport: const LanTransport(allowLoopback: true),
        ))!,
        hello!,
      ],
    );
    expect(paired.id, tv.id);
    expect(phone.paired.single.id, tv.id);
    await expectLater(
      phone.pairByCode('123456', findTVs: () async => []),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('address shown under the code'),
        ),
      ),
    );
    await expectLater(
      phone.pairByCode('123456', address: 'living room'),
      throwsStateError,
    );
  });

  Future<(TVRemote, TVRemote, TVDevice)> tvAndPhone() async {
    final tv = TVRemote(
          storage: MemoryTokens(),
          name: 'Living room',
          findAddress: () async => '127.0.0.1',
          transport: const LanTransport(allowLoopback: true),
        ),
        phone = TVRemote(
          storage: MemoryTokens(),
          transport: const LanTransport(allowLoopback: true),
        );
    addTearDown(tv.close);
    addTearDown(phone.close);
    await tv.startTV(discoveryPort: 0, serverPort: 0);
    final found = await helloTV(
      '127.0.0.1',
      port: tv.port,
      transport: const LanTransport(allowLoopback: true),
    );
    return (tv, phone, found!);
  }

  test('a phone asks and the TV allows it without typing a code', () async {
    final (tv, phone, device) = await tvAndPhone();
    expect(device.version, remoteVersion);
    String? shown;
    final asking = phone.requestControl(
      device,
      phoneName: 'Pixel',
      digits: (d) => shown = d,
      every: const Duration(milliseconds: 20),
    );
    while (tv.ask == null) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(tv.ask!.phone, 'Pixel');
    expect(tv.ask!.digits, matches(RegExp(r'^\d\d$')));
    // A second phone cannot cover the question already on screen.
    final other = TVRemote(
      storage: MemoryTokens(),
      transport: const LanTransport(allowLoopback: true),
    );
    addTearDown(other.close);
    await expectLater(other.requestControl(device), throwsStateError);
    await tv.allowAsk();
    await asking;
    expect(shown, isNotEmpty);
    expect(tv.ask, null);
    expect(phone.paired.single.id, tv.id);
    tv.status = () => {'has_player': false};
    expect((await phone.send(device))['name'], 'Living room');
  });

  test('Not now refuses, and three refusals make phones wait', () async {
    final (tv, phone, device) = await tvAndPhone();
    for (var i = 0; i < 3; i++) {
      final asking = phone.requestControl(
        device,
        every: const Duration(milliseconds: 20),
      );
      while (tv.ask == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      tv.denyAsk();
      await expectLater(
        asking,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'The TV said not now.',
          ),
        ),
      );
    }
    await expectLater(
      phone.requestControl(device),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Wait 30'),
        ),
      ),
    );
    expect(phone.paired, isEmpty);
  });

  test('the live connection pushes status and carries controls', () async {
    HttpOverrides.global = _RealHttp();
    addTearDown(() => HttpOverrides.global = null);
    final (tv, phone, device) = await tvAndPhone();
    final code = await tv.beginPair();
    await phone.pair(device, code.code);
    var playing = true;
    final actions = <String>[];
    tv.status = () => {
      'has_player': true,
      'title': 'A story',
      'playing': playing,
    };
    tv.command = (action, args) async {
      actions.add(action);
      if (action == 'pause') playing = false;
    };
    final link = RemoteLink(phone, device, findTVs: () async => []);
    addTearDown(link.close);
    link.start();
    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 200 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ok(), isTrue);
    }

    await until(() => link.status['title'] == 'A story');
    expect(link.state, LinkState.live);
    await link.send('pause');
    await until(() => link.status['playing'] == false);
    expect(actions, ['pause']);
    await expectLater(link.send('source'), throwsStateError);
    for (final (action, args) in [
      ('seek_to', {'position': 300}),
      ('subtitle', {'id': '2'}),
      ('audio', {'id': '1'}),
      ('quality', {'value': '720'}),
      ('previous', <String, dynamic>{}),
      ('party_skip', <String, dynamic>{}),
    ]) {
      await link.send(action, args: args);
    }
    for (final (action, args) in [
      ('seek_to', {'position': -5}),
      ('subtitle', {'id': 2}),
      ('quality', {'value': '../x'}),
    ]) {
      await expectLater(link.send(action, args: args), throwsStateError);
    }
    await until(() => actions.length == 7);
    expect(actions.skip(1), [
      'seek_to',
      'subtitle',
      'audio',
      'quality',
      'previous',
      'party_skip',
    ]);
    // Forgotten phones are cut off and told to pair again.
    await tv.forgetPhones();
    await until(() => link.state == LinkState.lost);
    expect(link.error, contains('Pair this phone'));
  });

  test(
    'the TV asks the connected phone for a score, skipped after the wait',
    () async {
      HttpOverrides.global = _RealHttp();
      addTearDown(() => HttpOverrides.global = null);
      final (tv, phone, device) = await tvAndPhone();
      final code = await tv.beginPair();
      await phone.pair(device, code.code);
      tv.status = () => {'has_player': true, 'title': 'A story'};
      expect(tv.phoneConnected, isFalse);
      final link = RemoteLink(phone, device, findTVs: () async => []);
      addTearDown(link.close);
      link.start();
      Future<void> until(bool Function() ok) async {
        for (var i = 0; i < 200 && !ok(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(ok(), isTrue);
      }

      await until(() => link.status['title'] == 'A story');
      expect(tv.phoneConnected, isTrue);
      expect(link.status['queue'], isEmpty);

      // Picked on the phone: the TV gets the score.
      final asked = tv.askScore('A story', 7);
      await until(() => link.status['rate'] is Map);
      final ask = link.status['rate'] as Map;
      expect(ask['name'], 'A story');
      expect(ask['score'], 7);
      expect(ask['seconds'], 10);
      await expectLater(
        link.send('rate', args: {'id': 'other', 'score': 9}),
        throwsStateError,
      );
      await expectLater(
        link.send('rate', args: {'id': ask['id'], 'score': 11}),
        throwsStateError,
      );
      await link.send('rate', args: {'id': ask['id'], 'score': 9});
      expect(await asked, 9);
      await until(() => link.status['rate'] == null);

      // Not now on the phone skips it.
      final skipped = tv.askScore('A story', 0);
      await until(() => link.status['rate'] is Map);
      await link.send(
        'rate',
        args: {'id': (link.status['rate'] as Map)['id'], 'score': 0},
      );
      expect(await skipped, isNull);

      // No answer within the wait skips it too.
      final ignored = tv.askScore(
        'A story',
        0,
        wait: const Duration(milliseconds: 50),
      );
      expect(await ignored, isNull);
      expect(tv.scoreAsked, isFalse);
    },
  );

  test('a phone queues on the TV and the queue plays in order', () async {
    final (tv, phone, device) = await tvAndPhone();
    final code = await tv.beginPair();
    await phone.pair(device, code.code);
    var playing = false;
    tv.status = () => {'has_player': playing};
    final started = <String>[];
    tv.start = (id, episode, position, mode) async {
      started.add('$id:$episode');
    };
    tv.startTitle = (title, season, episode, position) async {
      started.add('${title['title']}:$season:$episode');
    };
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 20));

    // Nothing playing: it starts right away instead of waiting.
    await phone.send(
      device,
      action: 'queue',
      args: {'anilist_id': 1, 'episode': 1, 'label': 'One · Episode 1'},
    );
    await settle();
    expect(started, ['1:1']);
    expect(tv.queued, isEmpty);

    playing = true;
    await phone.send(
      device,
      action: 'queue',
      args: {'anilist_id': 2, 'episode': 3, 'label': 'Two · Episode 3'},
    );
    final reply = await phone.send(
      device,
      action: 'queue',
      args: {
        'title': {'kind': 'movie', 'trakt': 9, 'title': 'Film'},
        'label': 'Film',
      },
    );
    expect(
      [for (final q in reply['queue'] as List) q['label']],
      ['Two · Episode 3', 'Film'],
    );
    for (final bad in [
      {'anilist_id': 0, 'episode': 1, 'label': 'Bad'},
      {'anilist_id': 2, 'episode': 1},
      {
        'title': {'kind': 'show', 'trakt': 9, 'title': 'Show'},
        'label': 'Show',
      },
    ]) {
      await expectLater(
        phone.send(device, action: 'queue', args: bad),
        throwsStateError,
      );
    }
    expect(tv.queued, ['Two · Episode 3', 'Film']);

    // Taken off on the phone.
    final first = (reply['queue'] as List).first as Map;
    await phone.send(device, action: 'unqueue', args: {'id': first['id']});
    expect(tv.queued, ['Film']);

    await phone.send(
      device,
      action: 'queue',
      args: {'anilist_id': 3, 'episode': 2, 'label': 'Three · Episode 2'},
    );
    expect(tv.playQueued(), isTrue);
    expect(tv.playQueued(), isTrue);
    expect(tv.playQueued(), isFalse);
    await settle();
    expect(started, ['1:1', 'Film:0:0', '3:2']);
  });

  test("a phone serves tonight's menu on the TV", () async {
    final (tv, phone, device) = await tvAndPhone();
    final code = await tv.beginPair();
    await phone.pair(device, code.code);
    const long = 'A very long name of a series, with a second half to it';
    final menu = Menu([
      for (final course in Course.values)
        (
          course,
          Dish.ofTitle(
            MediaTitle(
              kind: 'show',
              trakt: 9,
              title: long,
              overview: long * 40,
              poster:
                  'https://example.com/a-poster-with-a-rather-long-address.jpg',
            ),
            episode: const TitleEpisode(season: 2, number: 3),
          ),
        ),
    ], bed: DateTime(2026, 12, 30, 23, 45)).toJson();
    await expectLater(
      phone.send(device, action: 'menu', args: menu),
      throwsStateError,
    );

    final served = <Map<String, dynamic>>[];
    tv.startMenu = (sent) async => served.add(sent);
    await phone.send(device, action: 'menu', args: menu);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(served.single, jsonDecode(jsonEncode(menu)));

    final course = (menu['courses'] as List).first as Map;
    for (final bad in [
      {'courses': <dynamic>[], 'bed': 1},
      {
        'courses': [course],
      },
      {
        'courses': [
          {...course, 'count': 0},
        ],
        'bed': 1,
      },
      {
        'courses': [
          {'course': 'main', 'count': 1, 'anilist_id': 0, 'episode': 1},
        ],
        'bed': 1,
      },
    ]) {
      await expectLater(
        phone.send(device, action: 'menu', args: bad),
        throwsStateError,
      );
    }
    expect(served, hasLength(1));
  });

  test('a phone starts an episode on the TV with nothing playing', () async {
    final (tv, phone, device) = await tvAndPhone();
    final code = await tv.beginPair();
    await phone.pair(device, code.code);
    tv.status = () => {'has_player': false};
    await expectLater(
      phone.send(
        device,
        action: 'start',
        args: {'anilist_id': 1, 'episode': 2},
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Open Otakase'),
        ),
      ),
    );
    final started = <String>[];
    tv.start = (id, episode, position, mode) async {
      started.add('$id:$episode:$position:$mode');
    };
    await phone.send(
      device,
      action: 'start',
      args: {
        'anilist_id': 154587,
        'episode': 8,
        'position': 492,
        'mode': 'dub',
      },
    );
    await phone.send(
      device,
      action: 'start',
      args: {'anilist_id': 5, 'episode': 1},
    );
    for (final bad in [
      {'anilist_id': 0, 'episode': 1},
      {'anilist_id': 5, 'episode': 0},
      {'anilist_id': 5, 'episode': 1, 'position': -1},
      {'anilist_id': 5, 'episode': 1, 'mode': 'raw'},
      {'anilist_id': '5', 'episode': 1},
    ]) {
      await expectLater(
        phone.send(device, action: 'start', args: bad),
        throwsStateError,
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(started, ['154587:8:492:dub', '5:1:0:sub']);
  });

  test('a TV that plays nothing can be made louder, no more', () async {
    final (tv, phone, device) = await tvAndPhone();
    final code = await tv.beginPair();
    await phone.pair(device, code.code);
    final asked = <String>[];
    tv
      ..status = (() => {'has_player': false, 'volume': 30})
      ..command = (action, args) async =>
          asked.add('$action ${args['volume']}');
    await phone.send(device, action: 'volume', args: {'volume': 45});
    await expectLater(phone.send(device, action: 'pause'), throwsStateError);
    // One that cannot tell its volume cannot change it.
    tv.status = () => {'has_player': false};
    await expectLater(
      phone.send(device, action: 'volume', args: {'volume': 50}),
      throwsStateError,
    );
    expect(asked, ['volume 45']);
  });

  test('what a phone started is over once the TV plays it', () async {
    final (_, phone, device) = await tvAndPhone();
    final link = RemoteLink(phone, device, findTVs: () async => []);
    addTearDown(link.close);
    const show = Anime(id: 5, title: 'Show');
    Json plays(int id, int episode) => {
      'has_player': true,
      'anilist_id': id,
      'episode': episode,
    };
    link.expect('Show', ToPlay(show, 3, mode: 'sub'));
    link.told({'has_player': false});
    expect(link.starting, isNotNull);
    link.told(plays(9, 3));
    expect(link.starting, isNotNull, reason: 'the last one still plays');
    link.told(plays(5, 2));
    expect(link.starting, isNotNull, reason: 'the episode before it');
    link.told(plays(5, 3));
    expect(link.starting, isNull);
    // A TV too old to say what it plays.
    link.expect('Show', ToPlay(show, 4, mode: 'sub'));
    link.told({'has_player': true, 'title': 'Show'});
    expect(link.starting, isNull);
  });

  test('a phone starts a film or a series episode on the TV', () async {
    final (tv, phone, device) = await tvAndPhone();
    final code = await tv.beginPair();
    await phone.pair(device, code.code);
    tv.status = () => {'has_player': false};
    const film = {'kind': 'movie', 'trakt': 12, 'title': 'A film'};
    const show = {'kind': 'show', 'trakt': 34, 'title': 'A show'};
    // A TV without film support says so instead of failing quietly.
    await expectLater(
      phone.send(
        device,
        action: 'start',
        args: {'title': film, 'season': 0, 'episode': 0},
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Update'),
        ),
      ),
    );
    final started = <String>[];
    tv.startTitle = (title, season, episode, position) async {
      started.add(
        '${title['kind']}:${title['trakt']}:$season:$episode:$position',
      );
    };
    await phone.send(
      device,
      action: 'start',
      args: {'title': film, 'season': 0, 'episode': 0, 'position': 61},
    );
    await phone.send(
      device,
      action: 'start',
      args: {'title': show, 'season': 2, 'episode': 5},
    );
    for (final bad in [
      {
        'title': {...film, 'kind': 'game'},
        'season': 0,
        'episode': 0,
      },
      {
        'title': {...film, 'trakt': 0},
        'season': 0,
        'episode': 0,
      },
      {
        'title': {...film, 'trakt': '12'},
        'season': 0,
        'episode': 0,
      },
      {'title': film, 'season': 1, 'episode': 3},
      {'title': show, 'season': 1, 'episode': 0},
      {'title': show, 'season': -1, 'episode': 2},
      {'title': film, 'season': 0, 'episode': 0, 'position': -4},
    ]) {
      await expectLater(
        phone.send(device, action: 'start', args: bad),
        throwsStateError,
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(started, ['movie:12:0:0:61', 'show:34:2:5:0']);
  });

  test('phone and TV show their device names, not a profile', () async {
    HttpOverrides.global = _RealHttp();
    addTearDown(() => HttpOverrides.global = null);
    final tv = TVRemote(
          storage: MemoryTokens(),
          name: 'Profile name',
          lookupName: () async => '  BRAVIA 4K VH2  ',
          findAddress: () async => '127.0.0.1',
          transport: const LanTransport(allowLoopback: true),
        ),
        phone = TVRemote(
          storage: MemoryTokens(),
          transport: const LanTransport(allowLoopback: true),
        );
    addTearDown(tv.close);
    addTearDown(phone.close);
    await tv.startTV(discoveryPort: 0, serverPort: 0);
    expect(tv.name, 'BRAVIA 4K VH2');
    final device = (await helloTV(
      '127.0.0.1',
      port: tv.port,
      transport: const LanTransport(allowLoopback: true),
    ))!;
    expect(device.name, 'BRAVIA 4K VH2');
    // Paired before, under a profile's name.
    final code = await tv.beginPair();
    await phone.pair(device, code.code, phoneName: 'Mom');
    expect(tv.phoneNames, ['Mom']);
    tv.status = () => {'has_player': false};
    final link = RemoteLink(
      phone,
      device,
      findTVs: () async => [],
      phoneName: 'Pixel 9',
    );
    addTearDown(link.close);
    link.start();
    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 200 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ok(), isTrue);
    }

    await until(() => tv.phoneNames.single == 'Pixel 9');
    // The TV renamed in its settings shows up under the new name.
    tv.name = 'Office TV';
    await until(() => link.tv.name == 'Office TV');
    expect(phone.paired.single.name, 'Office TV');
  });

  test('host names read as people name the computer', () {
    expect(hostDeviceName('hyperion.local'), 'hyperion');
    expect(hostDeviceName(' Desk-PC '), 'Desk-PC');
  });

  test('the live connection finds the TV again at a new address', () async {
    HttpOverrides.global = _RealHttp();
    addTearDown(() => HttpOverrides.global = null);
    final (tv, phone, device) = await tvAndPhone();
    final code = await tv.beginPair();
    await phone.pair(device, code.code);
    tv.status = () => {'has_player': false, 'title': 'Moved'};
    // The saved address no longer answers, as after a router restart.
    final gone = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final stale = TVDevice(
      id: device.id,
      name: device.name,
      host: device.host,
      port: gone.port,
      version: 2,
    );
    await gone.close();
    final link = RemoteLink(phone, stale, findTVs: () async => [device]);
    addTearDown(link.close);
    link.start();
    for (var i = 0; i < 600 && link.status['title'] != 'Moved'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(link.status['title'], 'Moved');
    expect(link.tv.port, device.port);
    expect(phone.paired.single.port, device.port);
  });
}

/// The test binding answers every HttpClient with 400; the live remote
/// needs real loopback sockets.
class _RealHttp extends HttpOverrides {}
