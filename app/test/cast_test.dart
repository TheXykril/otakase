import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/cast/cast.dart';
import 'package:otakase/core.dart';

/// Answers the core channel the way the Go core does, and records requests.
class FakeCore {
  final requests = <Map<String, dynamic>>[];
  final pending = <int, String>{};
  int next = 0;

  Map<String, dynamic> answer(Map<String, dynamic> request) =>
      switch (request['operation']) {
        'cast_devices' => {
          'devices': [
            {'id': 'browser:browser', 'name': 'Browser', 'kind': 'BROWSER'},
            {
              'id': 'chromecast:abc',
              'name': 'Living Room TV',
              'kind': 'Chromecast',
              'address': '192.168.1.20:8009',
            },
          ],
        },
        'cast_status' => {
          'active': true,
          'device': 'Browser',
          'kind': 'BROWSER',
          'state': 'playing',
          'position': 61.5,
          'duration': 1420,
          'load': 2,
          'link': 'http://192.168.1.5:8012/abcde',
          'viewers': 0,
        },
        _ => {'ok': true},
      };

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('otakase/core'), (
          call,
        ) async {
          switch (call.method) {
            case 'start':
              final request = (jsonDecode(call.arguments as String) as Map)
                  .cast<String, dynamic>();
              requests.add(request);
              pending[++next] = jsonEncode({
                'version': 1,
                'data': answer(request),
              });
              return next;
            case 'result':
              return pending.remove(call.arguments as int);
          }
          return null;
        });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeCore core;
  setUp(() {
    core = FakeCore()..install();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('otakase/device'),
          (call) async => null,
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('otakase/core'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('otakase/device'), null);
  });

  test('start sends the stream with its headers and subtitles', () async {
    final client = CastClient(CoreClient());
    final devices = await client.devices();
    expect(devices.map((d) => d.name), ['Browser', 'Living Room TV']);
    expect(devices.first.isBrowser, isTrue);
    await client.start(
      device: devices.last,
      stream: ResolvedStream.fromJson({
        'url': 'https://cdn.example/master.m3u8',
        'headers': {'User-Agent': 'x'},
        'referrer': 'https://site.example/',
      }),
      title: 'Frieren · Episode 3',
      subtitle: 'https://cdn.example/en.vtt',
      audio: 'en',
      start: 90,
    );
    final cast = core.requests.last['cast'] as Map;
    expect(core.requests.last['operation'], 'cast_start');
    expect(cast['device'], 'chromecast:abc');
    expect(cast['hls'], isTrue);
    expect(cast['headers'], {
      'User-Agent': 'x',
      'Referer': 'https://site.example/',
    });
    expect(cast['subtitle'], 'https://cdn.example/en.vtt');
    expect(cast['audio'], 'en');
    expect(cast['start'], 90);
    final status = await client.status();
    expect(status.playing, isTrue);
    expect(status.position, 61.5);
    expect(status.label, 'Playing on Browser');
  });
}
