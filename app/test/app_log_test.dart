import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/app_log.dart';
import 'package:otakase/data/log_privacy.dart';

void main() {
  late Directory dir;
  late AppLog log;
  var at = DateTime.utc(2026, 12, 23, 9);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('app_log');
    at = DateTime.utc(2026, 12, 23, 9);
    AppLog.instance = log = AppLog(maxBytes: 2000, now: () => at);
  });
  tearDown(() {
    log.close();
    AppLog.instance = AppLog();
    dir.deleteSync(recursive: true);
  });

  test('lines are on disk at once, with those from before it opened', () {
    log.add('app', 'early');
    log.open(dir);
    log.add('player', 'playing at 3 s');
    // Read past the log itself, as after a crash.
    expect(
      File('${dir.path}/app.log').readAsStringSync(),
      '2026-12-23 09:00:00.000 app: early\n'
      '2026-12-23 09:00:00.000 player: playing at 3 s\n',
    );
  });

  test('a later run adds to the log of the one that crashed', () {
    log.open(dir);
    log.add('app', 'first run');
    final next = AppLog(now: () => at)..open(dir);
    addTearDown(next.close);
    next.add('app', 'second run');
    expect(next.read(), contains('first run'));
    expect(next.read(), endsWith('second run\n'));
  });

  test('old lines go, the newest stay', () {
    log.open(dir);
    for (var i = 0; i < 300; i++) {
      log.add('app', 'line $i of the log é');
    }
    final text = log.read();
    expect(text.length, lessThan(4200));
    expect(text, contains('line 299 '));
    expect(text, isNot(contains('line 5 ')));
  });

  test('the launcher keeps its own part', () {
    log.open(dir);
    log.add('app', 'window');
    final launcher = AppLog(now: () => at)..open(dir, name: 'launcher');
    addTearDown(launcher.close);
    launcher.add('app', 'small');
    expect(log.read(), allOf(contains('window'), contains('small')));
  });

  test('the same line over and over is counted, not repeated', () {
    log.open(dir);
    for (var i = 0; i < 9; i++) {
      log.add('http', 'failed');
    }
    expect('failed'.allMatches(log.read()), hasLength(1));
    at = at.add(const Duration(minutes: 2));
    log.add('http', 'failed');
    expect(log.read(), endsWith('failed (and 8 more like it)\n'));
  });

  test('a caught error is named; a cancelled one is not logged', () {
    logCaught('trakt', const CoreFailure('cancelled', 'Request cancelled.'));
    logCaught('trakt', StateError('no answer'));
    logCaught('store', const FormatException('bad', '{"token":"abc"}', 2));
    final text = log.read();
    expect(text, isNot(contains('cancelled')));
    expect(text, contains('trakt: caught StateError: Bad state: no answer'));
    expect(text, contains('FormatException: bad at 2'));
    expect(text, isNot(contains('abc')));
  });

  test(
    'refused and failed requests are logged without what signs them',
    () async {
      final client = LoggedClient(
        'http',
        MockClient((r) async {
          if (r.url.path == '/down') throw const SocketException('no route');
          return http.Response('', r.url.path == '/ok' ? 200 : 429);
        }),
      );
      await client.get(Uri.parse('https://api.example.to/ok'));
      await client.get(Uri.parse('https://api.example.to/list?key=hush'));
      await expectLater(
        client.get(Uri.parse('https://api.example.to/down')),
        throwsA(anything),
      );
      final text = log.read();
      expect(text, isNot(contains('/ok')));
      expect(text, contains('GET https://api.example.to/list?* answered 429'));
      expect(text, contains('GET https://api.example.to/down failed'));
      expect(text, contains('no route'));
      expect(text, isNot(contains('hush')));
    },
  );

  test('private data never gets in', () {
    for (final (raw, clean) in [
      (
        'open https://cdn.example.to/hls/a8f3c2b19d77/master.m3u8?token=x1',
        'open https://cdn.example.to/hls/*/master.m3u8?*',
      ),
      (
        'https://sam:pw@example.to/watch/12, next',
        'https://example.to/watch/12, next',
      ),
      (
        'Authorization: Bearer abc.def-123456',
        'Authorization: [removed] [removed]',
      ),
      ('{"access_token":"s3cret","n":1}', '{"access_token":[removed],"n":1}'),
      ('eyJhbGciOiJI.eyJzdWIiOiIx.c2ln here', '[token] here'),
      ('mail sam@example.com', 'mail [email]'),
      ('/home/sam/.config and /Users/sam/x', '~/.config and ~/x'),
      (r'C:\Users\Sam\AppData', r'~\AppData'),
      (
        'from 192.168.1.20:8080 and 127.0.0.1:99',
        'from [ip]:8080 and 127.0.0.1:99',
      ),
      ('at fe80::1c2b:3d4e and 12:34:56', 'at [ip] and 12:34:56'),
      ('id aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY', 'id [id]'),
    ]) {
      expect(scrubLog(raw), clean);
      expect(scrubLog(clean), clean, reason: 'cleaning twice changes nothing');
    }
  });

  test('what finds a bug stays', () {
    for (final text in [
      '#00 pc 1a2b  libmpv.so (mpv_render+40) (BuildId: 0123456789abcdef0123456789abcdef01234567)',
      '#01 pc 20  libhwui.so (_ZN7android10uirenderer12renderthread12RenderThread10threadLoopEv+12)',
      'at com.xyverion.otakase.MainActivity.onCreate(MainActivity.kt:120)',
      'std::__1::basic_string',
      'core: resolve provider=megavid mode=sub episode=3 took 812 ms',
    ]) {
      expect(scrubLog(text), text);
    }
  });

  test('own names go, ordinary words stay', () {
    expect(
      hideNames('Sammy on Sammy’s Pixel likes Sammyland, ok Bo', [
        'sammy',
        'Sammy’s Pixel',
        'Bo',
      ]),
      '[name] on [name] likes Sammyland, ok Bo',
    );
  });
}
