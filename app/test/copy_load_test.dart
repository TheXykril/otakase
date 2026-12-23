import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/core.dart';
import 'package:otakase/player/copy_load.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('copy load', () {
    late StreamController<Duration> durations;
    late StreamController<String> errors;
    setUp(() {
      durations = StreamController.broadcast(sync: true);
      errors = StreamController.broadcast(sync: true);
    });

    CopyLoad load([Duration limit = const Duration(seconds: 5)]) =>
        CopyLoad(durations.stream, errors.stream, limit: limit);

    test('a refused copy is known at once, not after the limit', () async {
      final copy = load();
      addTearDown(copy.close);
      errors.add('Failed to open https://host.test/video.m3u8.');
      await expectLater(copy.done, throwsA(isA<CopyRefused>()));
    });

    test('a refusal before anyone waits is kept', () async {
      final copy = load();
      addTearDown(copy.close);
      errors.add('Failed to recognize file format.');
      await pumpEventQueue();
      await expectLater(copy.done, throwsA(isA<CopyRefused>()));
    });

    test('other errors do not give a copy up', () async {
      final copy = load();
      addTearDown(copy.close);
      errors.add('tcp: Connection to host failed');
      errors.add('Failed to open /cache/subtitle.vtt.');
      durations.add(Duration.zero);
      durations.add(const Duration(minutes: 24));
      expect(await copy.done, isTrue);
    });

    test('a copy without a length goes on after the limit', () async {
      final copy = load(const Duration(milliseconds: 10));
      addTearDown(copy.close);
      expect(await copy.done, isFalse);
    });
  });

  group('a full core', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(
      () => messenger.setMockMethodCallHandler(CoreClient.channel, null),
    );

    test('is waited for instead of failing the request', () async {
      var starts = 0;
      messenger.setMockMethodCallHandler(CoreClient.channel, (call) async {
        if (call.method == 'start') {
          if (++starts < 3) throw PlatformException(code: 'busy');
          return 7;
        }
        if (call.method == 'result') return '{"data":{"ok":true}}';
        return null;
      });
      expect(await CoreClient().request({'operation': 'x'}), {'ok': true});
      expect(starts, 3);
    });

    test('is no longer waited for once the request is dropped', () async {
      messenger.setMockMethodCallHandler(CoreClient.channel, (call) async {
        if (call.method == 'start') throw PlatformException(code: 'busy');
        return null;
      });
      final scope = RequestScope();
      final request = CoreClient().request({'operation': 'x'}, scope: scope);
      scope.cancel();
      await expectLater(
        request,
        throwsA(isA<CoreFailure>().having((e) => e.code, 'code', 'cancelled')),
      );
    });
  });
}
