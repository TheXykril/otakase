import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/remote_relay.dart';
import 'package:otakase/data/tv_remote.dart';
import 'package:otakase/player/system_volume.dart';

import 'auth_test.dart' show MemoryTokens;
import 'widget_test.dart' as fixture;

/// A way away from home that lists [online] and never connects.
class FakeRoute implements AwayRoute {
  FakeRoute({this.available = true, this.online = const [], this.reason = ''});
  @override
  final bool available;
  final List<TVDevice> online;
  final String reason;
  int opened = 0;

  @override
  Future<List<TVDevice>> tvs() async => online;

  @override
  Future<RemoteChannel> open(TVDevice tv, String phone) async {
    opened++;
    throw StateError('refused');
  }

  @override
  Future<String> why(TVDevice tv) async => reason;
}

const living = TVDevice(
  id: 'tv1',
  name: 'Living room',
  host: '192.168.0.141',
  port: 8654,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('away routes', () {
    test('say to sign in when this phone has no way away from home', () async {
      final routes = AwayRoutes([FakeRoute(available: false)]);
      expect(routes.available, isFalse);
      expect(routes.setupHint, contains('same Otakase account'));
      await expectLater(
        routes.open(living, 'Pixel'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('sign in to the same Otakase account'),
          ),
        ),
      );
    });

    test('say the setting is off', () async {
      final routes = AwayRoutes([FakeRoute()], enabled: false);
      expect(routes.available, isFalse);
      expect(await routes.why(living), contains('off in Settings'));
      expect(await routes.tvs(), isEmpty);
    });

    test('only open a way that lists the TV, and pass on its reason', () async {
      final account = FakeRoute(
        reason:
            'Living room is not online on your '
            'Otakase account.',
      );
      final bot = FakeRoute(online: [living]);
      final routes = AwayRoutes([account, bot]);
      expect(routes.setupHint, isNull);
      expect((await routes.tvs()).single.id, 'tv1');
      await expectLater(
        routes.open(living, 'Pixel'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('not online on your Otakase account'),
          ),
        ),
      );
      expect(account.opened, 0);
      expect(bot.opened, 1);
    });
  });

  test('a phone that reaches neither says why the TV is unreachable', () async {
    final phone = TVRemote(storage: MemoryTokens());
    addTearDown(phone.close);
    await phone.initialize();
    final link = RemoteLink(
      phone,
      const TVDevice(id: 'tv1', name: 'Living room', host: '', port: 0),
      findTVs: () async => [],
      relay: AwayRoutes([
        FakeRoute(reason: 'Living room is not online on your account.'),
      ]),
    );
    addTearDown(link.close);
    link.start();
    for (var i = 0; i < 100 && link.state != LinkState.lost; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(link.state, LinkState.lost);
    expect(link.error, 'Living room is not online on your account.');
  });

  test('a TV announces itself for phones away from home only once its '
      'remote id is known', () async {
    final services = await fixture.services();
    expect(services.tvRemote.id, isEmpty);
    services.hostRemote(true);
    expect(services.hostsRemote.value, isFalse);
    final ids = <String>[];
    services.hostsRemote.addListener(() => ids.add(services.tvRemote.id));
    for (var i = 0; i < 100 && !services.hostsRemote.value; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(services.hostsRemote.value, isTrue);
    expect(ids.single, isNotEmpty);
    services.hostRemote(false);
    expect(services.hostsRemote.value, isFalse);
  });

  group('system volume', () {
    const channel = MethodChannel('otakase/device.test');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('reads and sets the TV level', () async {
      var level = 35;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setSystemVolume') {
          level = (call.arguments as Map)['level'] as int;
        }
        return level;
      });
      final volume = SystemVolume(channel: channel, enabled: true);
      expect(volume.current(), isNull);
      await volume.refresh();
      expect(volume.current(), 35);
      expect(await volume.set(60), isTrue);
      expect(level, 60);
      expect(volume.level, 60);
    });

    test('a fixed volume leaves the player volume in charge', () async {
      messenger.setMockMethodCallHandler(channel, (_) async => -1);
      final volume = SystemVolume(channel: channel, enabled: true);
      await volume.refresh();
      expect(volume.enabled, isFalse);
      expect(volume.current(), isNull);
      expect(await volume.set(50), isFalse);
    });

    test('off on systems without it', () async {
      final volume = SystemVolume(channel: channel, enabled: false);
      expect(volume.current(), isNull);
      expect(await volume.set(50), isFalse);
    });
  });
}
