import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/discord.dart';
import 'package:otakase/data/notices.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/desktop/desktop_core.dart';
import 'package:otakase/desktop/popups.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/notices_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'community_widget_test.dart' show communityApp;

class FakePopups extends SystemPopups {
  final shown = <String>[];
  bool works = true;
  @override
  Future<bool> show({
    required String title,
    String text = '',
    String page = '',
  }) async {
    if (works) shown.add(title);
    return works;
  }
}

const hour = 3600000;
final clock = DateTime.utc(2026, 12, 23, 12);

Map<String, dynamic> notice(String id, int hoursOld, {Map? action}) => {
  'id': id,
  'title': 'Title $id',
  'text': 'Text $id',
  'at': clock.millisecondsSinceEpoch - hoursOld * hour,
  'expires': clock.millisecondsSinceEpoch + 14 * 24 * hour,
  'action': ?action,
};

/// One device: what the server lists, and what stays between starts.
class Device {
  Device(this.preferences, this.folder);
  static Future<Device> make() async {
    SharedPreferences.setMockInitialValues({});
    final folder = await Directory.systemTemp.createTemp('notices');
    addTearDown(() => folder.delete(recursive: true));
    return Device(await SharedPreferences.getInstance(), folder);
  }

  final SharedPreferences preferences;
  final Directory folder;
  final popups = FakePopups();
  List<Map<String, dynamic>> listed = [];
  final asked = <Uri>[];
  int status = 200;
  static bool _no() => false;

  Notices start({
    String version = '26.7.0',
    String profile = '',
    bool Function() behind = outOfSight,
    bool Function() live = _no,
    bool Function() owner = _no,
  }) {
    final client = MockClient((r) async {
      asked.add(r.url);
      return http.Response(
        jsonEncode({'now': clock.millisecondsSinceEpoch, 'notices': listed}),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final store = AppStore(preferences, namespace: profile);
    final n = Notices(
      client: client,
      preferences: preferences,
      store: store,
      discord: DiscordService(
        client: client,
        storage: MemoryTokens(),
        store: store,
      ),
      claim: folderClaims(() async => folder),
      popups: popups,
      version: version,
      behind: behind,
      live: live,
      owner: owner,
      now: () => clock,
    );
    addTearDown(n.dispose);
    return n;
  }
}

void main() {
  setUp(() => debugDesktopOverride = true);
  tearDown(() => debugDesktopOverride = null);

  test('each one pops up once, across restarts and profiles', () async {
    final d = await Device.make()
      ..listed = [notice('n1', 1)];
    final first = d.start();
    await first.refresh();
    expect(d.popups.shown, ['Title n1']);
    await first.refresh();
    await d.start().refresh();
    await d.start(profile: 'two.').refresh();
    expect(d.popups.shown, ['Title n1']);
    d.listed = [notice('n2', 0), notice('n1', 1)];
    await first.refresh();
    expect(d.popups.shown, ['Title n1', 'Title n2']);
  });

  test('two windows checking together show it once', () async {
    final d = await Device.make()
      ..listed = [notice('n1', 1)];
    await Future.wait([d.start().refresh(), d.start().refresh()]);
    expect(d.popups.shown, ['Title n1']);
  });

  test('a fresh install only pops up the last day', () async {
    final d = await Device.make()
      ..listed = [notice('n3', 2), notice('n2', 30), notice('n1', 200)];
    final n = d.start();
    await n.refresh();
    expect(d.popups.shown, ['Title n3']);
    // The older ones are in the inbox, already read.
    expect(n.items, hasLength(3));
    expect(n.unread, 1);
    await n.refresh();
    expect(d.popups.shown, hasLength(1));
  });

  test('an update pops up nothing old', () async {
    final d = await Device.make();
    await d.start().refresh();
    // Listed only for the new version.
    d.listed = [notice('n2', 3), notice('n1', 40)];
    final n = d.start(version: '26.8.0');
    await n.refresh();
    expect(d.popups.shown, ['Title n2']);
    await n.refresh();
    expect(d.popups.shown, ['Title n2']);
    expect(n.unread, 2);
  });

  test('a computer that was off for two days still tells', () async {
    final d = await Device.make();
    await d.start().refresh();
    d.listed = [notice('n2', 48), notice('n1', 100)];
    await d.start().refresh();
    expect(d.popups.shown, ['Title n2']);
  });

  test('switched off, nothing pops up then or later', () async {
    final d = await Device.make()
      ..listed = [notice('n1', 1)];
    final n = d.start();
    await n.store.set('NoticePopups', false);
    await n.refresh();
    await n.store.set('NoticePopups', true);
    await n.refresh();
    expect(d.popups.shown, isEmpty);
    expect(n.unread, 1);
  });

  test('a pile pops up only its newest three', () async {
    final d = await Device.make()
      ..listed = [for (var i = 6; i > 0; i--) notice('n$i', 7 - i)];
    await d.start().refresh();
    expect(d.popups.shown, ['Title n4', 'Title n5', 'Title n6']);
  });

  test('says it in the app when the system has no pop-ups', () async {
    final d = await Device.make()
      ..listed = [notice('n1', 1)];
    d.popups.works = false;
    final said = <String>[];
    final n = d.start()..fallback = said.add;
    await n.refresh();
    await n.refresh();
    expect(said, ['Title n1']);
  });

  test('without its folder it stays quiet', () async {
    final d = await Device.make()
      ..listed = [notice('n1', 1)];
    final file = File('${d.folder.path}/file')..writeAsStringSync('');
    final claim = folderClaims(() async => Directory(file.path));
    expect(await claim('n1'), isFalse);
    expect(await folderClaims(() async => d.folder)('../n1'), isFalse);
  });

  test('keeps the inbox while offline, drops what was deleted', () async {
    final d = await Device.make()
      ..listed = [notice('n2', 1), notice('n1', 2)];
    await d.start().refresh();
    d.status = 500;
    final offline = d.start();
    await offline.refresh();
    expect(offline.items, hasLength(2));
    d.status = 200;
    d.listed = [notice('n2', 1)];
    await offline.refresh();
    expect(offline.items.single.id, 'n2');
  });

  test('a new version is news once it runs', () async {
    final d = await Device.make();
    // Nothing was there before the first version.
    final first = d.start();
    expect(first.updated, isNull);
    await first.refresh();
    expect(d.start().updated, isNull);

    final second = d.start(version: '27.1.0');
    expect((second.updated, second.unread), (null, 0), reason: 'no notes yet');
    second
      ..learnChanges('')
      ..learnChanges('- **Sounds.** The app is no longer silent.');
    expect(second.updated, clock.toLocal());
    expect(second.unread, 1);
    await second.markAllRead();
    await second.refresh();
    final again = d.start(version: '27.1.0');
    expect((again.updated, again.unread), (clock.toLocal(), 0));
    // The next version is news again, a build made by hand never.
    final next = d.start(version: '27.1.1');
    expect((next.changes, next.unread), ('', 0));
    next.learnChanges('- **Fixed.** The next one.');
    expect(next.unread, 1);
    expect(d.start(version: '0.0.0').updated, isNull);
  });

  test('asks every hour, but not behind another app', () async {
    final device = await Device.make();
    fakeAsync((async) {
      var behind = false;
      device.start(behind: () => behind).start();
      async.elapse(const Duration(hours: 2));
      expect(device.asked, hasLength(3));
      behind = true;
      async.elapse(const Duration(hours: 5));
      expect(device.asked, hasLength(3));
      behind = false;
      async.elapse(const Duration(hours: 1));
      expect(device.asked, hasLength(4));
    });
  });

  test(
    'asks nothing while the connection tells, and again without it',
    () async {
      final device = await Device.make();
      fakeAsync((async) {
        var live = true;
        final n = device.start(live: () => live)..start();
        async.elapse(const Duration(hours: 3));
        n
          ..resumed()
          ..look();
        async.elapse(const Duration(minutes: 1));
        expect(device.asked, isEmpty);
        live = false;
        async.elapse(const Duration(hours: 1));
        expect(device.asked, hasLength(1));
        // Tests come only to those who ask.
        live = true;
        device.start(live: () => live, owner: () => true).start();
        async.flushMicrotasks();
        expect(device.asked, hasLength(2));
      });
    },
  );

  group('told over the connection', () {
    Map<String, dynamic> told(
      List<Map<String, dynamic>> notices, [
      List<Map<String, dynamic>> releases = const [],
    ]) => {
      't': 'notices',
      'now': clock.millisecondsSinceEpoch,
      'notices': notices,
      'releases': releases,
    };
    Map<String, dynamic> release(String version, {bool dev = false}) => {
      'version': version,
      'dev': dev,
      'notice': notice('v$version', 0, action: {'kind': 'update'}),
    };

    test('it takes what is for this system and version', () async {
      final d = await Device.make();
      final n = d.start();
      await n.hear(
        told([
          {...notice('all', 1), 'platforms': [], 'from': '', 'to': ''},
          {
            ...notice('here', 1),
            'platforms': [Platform.operatingSystem],
          },
          {
            ...notice('tv', 1),
            'platforms': ['tv'],
          },
          {...notice('new', 1), 'from': '26.8.0'},
          {...notice('old', 1), 'to': '26.6.9'},
          {...notice('range', 1), 'from': '26.7.0', 'to': '26.7.0'},
          {...notice('odd', 1), 'from': 'soon'},
        ]),
      );
      expect(n.items.map((n) => n.id), ['all', 'here', 'range']);
      expect(d.popups.shown, ['Title range', 'Title here', 'Title all']);
      expect(d.asked, isEmpty);
    });

    test('nothing pops up twice, also when it asks as well', () async {
      final d = await Device.make()
        ..listed = [notice('n1', 1)];
      final n = d.start();
      final frame = told([notice('n1', 1)]);
      await Future.wait([n.hear(frame), n.refresh(), n.hear(frame)]);
      expect(d.popups.shown, ['Title n1']);
      await n.hear(told([]));
      expect(n.items, isEmpty);
    });

    test('a version is news only when it is newer and wanted', () async {
      final d = await Device.make();
      final n = d.start();
      final frame = told([], [
        release('26.7.1'),
        release('26.8.0-dev.4', dev: true),
      ]);
      await n.hear(frame);
      expect(n.newVersion, '26.7.1');
      expect(n.items.single.id, 'v26.7.1');
      await n.store.set('DevBuilds', true);
      expect(n.newVersion, '26.8.0-dev.4');
      await n.store.set('CheckUpdates', false);
      await n.hear(frame);
      expect(n.newVersion, isNull);
      expect(n.items, isEmpty);
      final newer = d.start(version: '26.8.0');
      await newer.hear(frame);
      expect(newer.newVersion, isNull);
      final own = d.start(version: '0.0.0');
      await own.hear(frame);
      expect(own.newVersion, isNull);
    });

    test('a test stays, which others are not told of', () async {
      final d = await Device.make()
        ..listed = [
          {...notice('n1', 1), 'test': true},
        ];
      final n = d.start();
      await n.refresh();
      await n.hear(told([notice('n2', 0)]));
      expect(n.items.map((n) => n.id), ['n2', 'n1']);
    });
  });

  test('asks for new versions as the update settings say', () async {
    final d = await Device.make();
    final n = d.start();
    await n.refresh();
    expect(d.asked.last.path, '/v1/notices');
    expect(d.asked.last.queryParameters, {
      'os': Platform.operatingSystem,
      'v': '26.7.0',
      'updates': '1',
    });
    await n.store.set('DevBuilds', true);
    await n.store.set('CheckUpdates', false);
    await n.refresh();
    expect(d.asked.last.queryParameters.containsKey('updates'), isFalse);
    expect(d.asked.last.queryParameters['dev'], '1');
    await d.start(version: '0.0.0').refresh();
    expect(d.asked.last.queryParameters.containsKey('updates'), isFalse);
  });

  group('inbox', () {
    setUp(() => debugDesktopOverride = null);
    for (final tv in [false, true]) {
      testWidgets('opens from the bell and reads them, tv: $tv', (
        tester,
      ) async {
        final s = await communityApp(tester, tv: tv);
        final now = DateTime.now().millisecondsSinceEpoch;
        s.notices.load([
          {
            ...notice('n1', 1, action: {'kind': 'update', 'label': 'Update'}),
            'at': now,
            'expires': now + hour,
          },
          // Its last day has passed.
          {...notice('n0', 1), 'expires': now - 1},
        ]);
        await tester.pumpWidget(
          MaterialApp(
            home: AppShell(services: s, isTV: tv),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        final dot = find.byKey(Key(tv ? 'notice-dot' : 'more-dot'));
        expect(dot, findsOneWidget);
        if (tv) {
          await tester.tap(find.byKey(const Key('nav-notices')));
        } else {
          final hold = await tester.startGesture(
            tester.getCenter(find.text('MORE')),
          );
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('1 new'), findsOneWidget);
          final waits = tester.widget<WaitingDot>(
            find.byKey(const ValueKey('tab-book-dot-notices')),
          );
          expect(waits.shown, isTrue);
          await hold.moveTo(
            tester.getCenter(find.byKey(const ValueKey('tab-book-notices'))),
          );
          await tester.pump();
          await hold.up();
        }
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(NoticesPage), findsOneWidget);
        expect(find.text('Title n1'), findsOneWidget);
        expect(find.text('New'), findsOneWidget);
        expect(find.text('See what is new'), findsOneWidget);
        expect(find.text('Title n0'), findsNothing);
        expect(s.notices.unread, 0);
        expect(dot, findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 30));
      });
    }
  });
}
