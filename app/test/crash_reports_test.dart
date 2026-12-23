import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/crash_reports.dart';
import 'package:otakase/data/models.dart';

class CrashCore extends CoreClient {
  final requests = <Json>[];
  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    requests.add(input);
    return {
      'fatal': 'fatal error: concurrent map writes\ngoroutine 7',
      'fatal_at': '2026-11-29T20:00:00Z',
      'recovered': '2026-11-29T19:00:00Z  search: panic: index out of range\n',
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const device = MethodChannel('otakase/device');
  final calls = <String>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(device, (call) async {
          calls.add(call.method);
          if (call.method != 'crashReport') return null;
          return {
            'exits': [
              {
                'reason': 'out of memory',
                'at': DateTime.utc(2026, 11, 29, 21).millisecondsSinceEpoch,
                'description': 'lmk',
                'trace': null,
              },
              {
                'reason': 'native crash',
                'at': DateTime.utc(2026, 11, 29, 20).millisecondsSinceEpoch,
                'description': '',
                'trace': null,
              },
            ],
            'closes': [
              {
                'at': DateTime.utc(2026, 11, 29, 22).millisecondsSinceEpoch,
                'text': 'closed by the user',
              },
            ],
            'java': null,
            'javaAt': null,
          };
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(device, null);
  });

  test('crashes from the core and Android show newest first', () async {
    final reports = await CrashReports.load(CrashCore());
    expect(reports.entries.map((e) => e.reason), [
      'out of memory',
      'core error',
      'native crash',
    ]);
    expect(reports.text, contains('concurrent map writes'));
    expect(reports.text, contains('caught without closing'));
    expect(
      reports.text,
      contains('2026-11-29 22:00:00.000Z  closed by the user'),
    );
    expect(reports.text, contains('index out of range'));
  });

  test('clear forgets both reports', () async {
    final core = CrashCore();
    await CrashReports.clear(core);
    expect(core.requests.single, {'operation': 'crash_report', 'clear': true});
    expect(calls, ['clearCrashReport']);
  });

  test('nothing saved is empty', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(device, (call) async => null);
    final reports = await CrashReports.load(_EmptyCore());
    expect(reports.isEmpty, isTrue);
  });
}

class _EmptyCore extends CoreClient {
  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async => {};
}
