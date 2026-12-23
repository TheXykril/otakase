import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/app_log.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/crash_reports.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/problem_report.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/community_extras_page.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/settings.dart' show DiagnosticsHub;
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens, json;

class LogCore extends CoreClient {
  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async => switch (input['operation']) {
    'core_log' => {'log': 'source: megavid resolve failed: EOF\n'},
    'crash_report' => {'recovered': 'search: panic: index out of range'},
    _ => <String, dynamic>{},
  };
}

class CrashedCore extends LogCore {
  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async => input['operation'] == 'crash_report'
      ? {'fatal': 'fatal error: concurrent map writes'}
      : super.request(input);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('otakase/device');
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });
  tearDown(() => AppLog.instance = AppLog());

  test('goes to the second host when the first cannot be reached', () async {
    final asked = <Uri>[];
    final n = await sendReport(
      MockClient((r) async {
        asked.add(r.url);
        if (r.url.host == 'one.test') throw const SocketException('blocked');
        return http.Response('{"number":12}', 200);
      }),
      ProblemReport(title: 'It broke', text: ''),
      hosts: ['https://one.test', 'https://two.test/account'],
    );
    expect(n, 12);
    expect(asked.last.toString(), 'https://two.test/account/report');
  });

  test('a refusal says why and is not tried elsewhere', () async {
    var calls = 0;
    await expectLater(
      sendReport(
        MockClient((_) async {
          calls++;
          return http.Response('{"error":"You sent 5 reports today."}', 429);
        }),
        ProblemReport(title: 'It broke', text: ''),
      ),
      throwsA(
        isA<ReportFailure>().having(
          (e) => e.message,
          'message',
          'You sent 5 reports today.',
        ),
      ),
    );
    expect(calls, 1);
  });

  test('the newest lines are kept within the limit', () {
    final text = joinLogs(
      crashes: 'native crash',
      core: [for (var i = 0; i < 500; i++) 'core $i'].join('\n'),
      app: [for (var i = 0; i < 500; i++) 'app $i'].join('\n'),
      limit: 3000,
    );
    expect(text.length, lessThan(3200));
    expect(text, startsWith('===== Crashes =====\nnative crash'));
    expect(text, contains('core 499'));
    expect(text, endsWith('app 499'));
    expect(text, isNot(contains('app 1\n')));
    expect(joinLogs(crashes: '', core: '', app: ''), isEmpty);
  });

  group('asking about a crash', () {
    final now = DateTime(2026, 12, 23, 12);
    CrashReports crash(String text, {int hoursAgo = 1}) => CrashReports(
      entries: [
        CrashEntry(
          reason: 'native crash',
          at: now.subtract(Duration(hours: hoursAgo)),
          text: text,
        ),
      ],
    );
    test('one on screen is asked about once', () {
      final seen = crash('Closed while on screen (100)');
      expect(crashToAskAbout(seen, asked: null, now: now), isNotNull);
      expect(crashToAskAbout(seen, asked: now, now: now), isNull);
    });
    test('one in the background or long ago is not', () {
      expect(
        crashToAskAbout(
          crash('lmk\nClosed while in the background (400)'),
          asked: null,
          now: now,
        ),
        isNull,
      );
      expect(
        crashToAskAbout(crash('stack', hoursAgo: 100), asked: null, now: now),
        isNull,
      );
    });
  });

  testWidgets('sends the words and the log without showing the log', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.reset);
    final sent = <Json>[];
    var fail = true;
    final client = MockClient((r) async {
      if (!r.url.path.endsWith('/report')) return json({});
      sent.add((jsonDecode(r.body) as Map).cast<String, dynamic>());
      return fail
          ? json({'error': 'Try again later.'}, 502)
          : json({'number': 34});
    });
    final tokens = MemoryTokens();
    final services = AppServices(
      catalog: Catalog(client: client),
      store: AppStore(await SharedPreferences.getInstance()),
      core: LogCore(),
      auth: AuthService(storage: tokens, client: client),
    );
    addTearDown(services.close);
    services.trakt.username = 'SammyWatches';
    AppLog.instance.add('player', 'opened by SammyWatches');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: ReportPage(services: services, isTV: false),
      ),
    );
    await tester.tap(find.widgetWithText(AppButton, 'Send report'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty, reason: 'a report needs a title');
    await tester.enterText(find.byType(TextField).first, 'It stops');
    await tester.tap(find.widgetWithText(AppButton, 'Send report'));
    await tester.pumpAndSettle();
    expect(find.text('Try again later.'), findsOneWidget);
    fail = false;
    await tester.tap(find.widgetWithText(AppButton, 'Send report'));
    await tester.pumpAndSettle();
    expect(find.text('Sent as report 34. Thank you.'), findsOneWidget);
    expect(find.textContaining('megavid resolve'), findsNothing);
    expect(sent, hasLength(2));
    expect(sent[0]['id'], sent[1]['id'], reason: 'the same report again');
    final report = sent.last;
    expect(report['title'], 'It stops');
    expect(report['details'], contains('Otakase app'));
    expect(report['log'], contains('megavid resolve failed: EOF'));
    expect(report['log'], contains('index out of range'));
    expect(report['log'], contains('opened by [name]'));
    expect(jsonEncode(report), isNot(contains('SammyWatches')));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without the switch no log leaves the device', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.reset);
    Json? sent;
    final client = MockClient((r) async {
      if (!r.url.path.endsWith('/report')) return json({});
      sent = (jsonDecode(r.body) as Map).cast<String, dynamic>();
      return json({'number': 1});
    });
    final services = AppServices(
      catalog: Catalog(client: client),
      store: AppStore(await SharedPreferences.getInstance()),
      core: LogCore(),
      auth: AuthService(storage: MemoryTokens(), client: client),
    );
    addTearDown(services.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: ReportPage(services: services, isTV: false, initialTitle: 'Hm'),
      ),
    );
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppButton, 'Send report'));
    await tester.pumpAndSettle();
    expect(sent!['log'], '');
    expect(sent!['details'], '');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a crash in Diagnostics is reported, not copied', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.reset);
    Json? sent;
    final client = MockClient((r) async {
      if (!r.url.path.endsWith('/report')) return json({});
      sent = (jsonDecode(r.body) as Map).cast<String, dynamic>();
      return json({'number': 7});
    });
    final services = AppServices(
      catalog: Catalog(client: client),
      store: AppStore(await SharedPreferences.getInstance()),
      core: CrashedCore(),
      auth: AuthService(storage: MemoryTokens(), client: client),
    );
    addTearDown(services.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: DiagnosticsHub(services: services, isTV: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Copy report'), findsNothing);
    await tester.ensureVisible(find.text('Report it'));
    await tester.tap(find.text('Report it'));
    await tester.pumpAndSettle();
    expect(find.text('The app closed: core error'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppButton, 'Send report'));
    await tester.pumpAndSettle();
    expect(sent!['crash'], true);
    expect(sent!['log'], contains('concurrent map writes'));
    await tester.pumpWidget(const SizedBox());
  });
}
