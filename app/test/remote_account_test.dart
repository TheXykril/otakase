import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/account.dart';
import 'package:otakase/data/account_live.dart';
import 'package:otakase/data/live_socket.dart';
import 'package:otakase/data/remote_relay.dart';
import 'package:otakase/data/tv_remote.dart';

import 'auth_test.dart' show MemoryTokens;

/// A stand-in for the account hub (worker/account/src/hub.js): presence
/// with remote ids, and `to` messages between devices.
class FakeHub {
  late final HttpServer server;
  final sockets = <String, WebSocket>{};

  /// Every connection made, also the ones replaced since.
  int connections = 0;
  bool answersPing = true;
  final info = <String, Map<String, Object>>{};

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final q = r.uri.queryParameters;
      final device = q['access']!;
      final ws = await WebSocketTransformer.upgrade(r);
      connections++;
      unawaited(sockets[device]?.close(4000, 'replaced'));
      sockets[device] = ws;
      info[device] = {
        'device': device,
        'name': device == 'tv' ? 'Living room' : 'Pixel',
        'tv': device == 'tv',
        'remote': q['remote'] ?? '',
        'host': q['host'] == '1',
      };
      ws.add(jsonEncode({'t': 'hello', 'online': info.values.toList()}));
      for (final e in sockets.entries) {
        if (e.key != device) {
          e.value.add(
            jsonEncode({'t': 'presence', 'online': info.values.toList()}),
          );
        }
      }
      ws.listen(
        (raw) {
          if (raw == 'ping') {
            if (answersPing) ws.add('pong');
            return;
          }
          final j = jsonDecode(raw as String) as Map;
          if (j['t'] != 'to') return;
          final to = sockets[j['to']];
          if (to == null) {
            ws.add(jsonEncode({'t': 'offline', 'to': j['to']}));
            return;
          }
          to.add(
            jsonEncode({
              't': 'msg',
              'from': device,
              'from_name': info[device]!['name'],
              'm': j['m'],
            }),
          );
        },
        onDone: () {
          if (sockets[device] != ws) return;
          sockets.remove(device);
          info.remove(device);
        },
      );
    });
  }

  Uri uri(String device, Map<String, String> query) => Uri(
    scheme: 'ws',
    host: '127.0.0.1',
    port: server.port,
    path: '/live',
    queryParameters: {...query, 'access': device},
  );

  Future<void> close() async {
    for (final s in sockets.values.toList()) {
      await s.close();
    }
    await server.close(force: true);
  }
}

/// Only what AccountLive reads from a session.
class FakeSession implements AccountSession {
  FakeSession(this.hub, this.device);
  final FakeHub hub;
  final String device;
  @override
  bool signedOut = false;
  @override
  Future<Uri> liveUri(Map<String, String> query) async =>
      hub.uri(device, query);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RealHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 300 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(ok(), isTrue);
  }

  test('a phone on the same account controls the TV from another network, '
      'then pairs and moves to the local network', () async {
    HttpOverrides.global = _RealHttp();
    addTearDown(() => HttpOverrides.global = null);
    final hub = FakeHub();
    await hub.start();
    addTearDown(hub.close);
    final tv = TVRemote(
      storage: MemoryTokens(),
      name: 'Living room',
      findAddress: () async => '127.0.0.1',
      transport: const LanTransport(allowLoopback: true),
    );
    final phone = TVRemote(
      storage: MemoryTokens(),
      transport: const LanTransport(allowLoopback: true),
    );
    addTearDown(tv.close);
    addTearDown(phone.close);
    await tv.startTV(discoveryPort: 0, serverPort: 0);
    final actions = <String>[];
    var playing = true;
    tv.status = () => {
      'has_player': true,
      'title': 'Far away',
      'playing': playing,
    };
    tv.command = (action, args) async {
      actions.add(action);
      if (action == 'pause') playing = false;
    };

    final tvLive = AccountLive(
      session: FakeSession(hub, 'tv'),
      remoteId: tv.id,
      hostsRemote: true,
    );
    final host = HubRemoteHost(
      tvLive,
      tv,
      statusEvery: const Duration(milliseconds: 50),
    );
    final phoneLive = AccountLive(session: FakeSession(hub, 'phone'));
    addTearDown(() async {
      await host.close();
      tvLive.dispose();
      phoneLive.dispose();
    });
    tvLive.start();
    phoneLive.start();
    await until(() => tvLive.connected && phoneLive.connected);

    final route = AwayRoutes([HubRoute(phoneLive)]);
    await until(() => phoneLive.hostFor(tv.id) != null);
    final listed = await route.tvs();
    expect(listed.single.id, tv.id);
    expect(listed.single.name, 'Living room');
    expect(phone.isPaired(tv.id), isFalse);

    final link = RemoteLink(
      phone,
      listed.single,
      findTVs: () async => [],
      relay: route,
      phoneName: 'Pixel',
      homeEvery: const Duration(milliseconds: 100),
    );
    addTearDown(link.close);
    link.start();
    await until(() => link.status['title'] == 'Far away');
    expect(link.away, isTrue);
    expect(link.via, 'your Otakase account');
    await link.send('pause');
    await until(() => link.status['playing'] == false);
    expect(actions, ['pause']);
    // The TV trusted the phone: it got a local pairing without Allow, and
    // the link moves to the local network.
    await until(() => phone.isPaired(tv.id));
    await until(() => link.state == LinkState.live);
    expect(link.tv.port, tv.port);
    await link.send('play');
    await until(() => actions.length == 2);
  });

  group('the live connection', () {
    late FakeHub hub;
    setUp(() async {
      HttpOverrides.global = _RealHttp();
      addTearDown(() => HttpOverrides.global = null);
      hub = FakeHub();
      await hub.start();
      addTearDown(hub.close);
    });

    test('restarted while it connects, stays one connection', () async {
      final gate = Completer<void>();
      final open = <WebSocket>[];
      final live = AccountLive(
        session: FakeSession(hub, 'phone'),
        connect: (url) async {
          await gate.future;
          final ws = await liveSocket(url);
          open.add(ws);
          return ws;
        },
      );
      addTearDown(live.dispose);
      live.start();
      live.restart();
      gate.complete();
      await until(() => open.length == 2 && live.connected);
      await until(() => open.where((ws) => ws.closeCode == null).length == 1);
    });

    test('that stops answering is made again', () async {
      final live = AccountLive(
        session: FakeSession(hub, 'phone'),
        pingEvery: const Duration(milliseconds: 40),
      );
      addTearDown(live.dispose);
      live.start();
      await until(() => live.connected);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(hub.connections, 1);
      hub.answersPing = false;
      await until(() => !live.connected);
      hub.answersPing = true;
      await until(() => hub.connections == 2 && live.connected);
    });
  });

  test(
    'a TV that is not online on the account is named in the reason',
    () async {
      HttpOverrides.global = _RealHttp();
      addTearDown(() => HttpOverrides.global = null);
      final hub = FakeHub();
      await hub.start();
      addTearDown(hub.close);
      final phoneLive = AccountLive(session: FakeSession(hub, 'phone'));
      addTearDown(phoneLive.dispose);
      final route = HubRoute(phoneLive);
      const tv = TVDevice(id: 'tv1', name: 'Bedroom', host: '', port: 0);
      expect(await route.why(tv), contains('not connected to your Otakase'));
      phoneLive.start();
      await until(() => phoneLive.connected);
      expect(
        await route.why(tv),
        contains('Bedroom is not online on your Otakase account'),
      );
    },
  );
}
