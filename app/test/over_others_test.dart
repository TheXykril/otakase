import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/account.dart';
import 'package:otakase/data/app_updates.dart';
import 'package:otakase/data/over_others.dart';
import 'package:otakase/data/tv_door.dart';
import 'package:otakase/data/tv_remote.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/over_others_offer.dart';
import 'package:otakase/ui/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' as fixture;

/// Answers for Android: what it allows, and which pages were opened.
class FakeAndroid {
  FakeAndroid(this.tester) {
    messenger.setMockMethodCallHandler(updates, (call) async {
      if (call.method == 'overOthers') return {'opens': opens, 'draws': draws};
      pages.add(call.method);
      return hasPage;
    });
    messenger.setMockMethodCallHandler(device, (call) async {
      if (call.method != 'door') return null;
      return {'address': 'google-address', 'key': 'server-key'};
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(updates, null);
      messenger.setMockMethodCallHandler(device, null);
    });
  }
  final TestWidgetsFlutterBinding tester;
  static const updates = MethodChannel('otakase/updates');
  static const device = MethodChannel('otakase/device');
  TestDefaultBinaryMessenger get messenger => tester.defaultBinaryMessenger;
  String opens = 'ask', draws = 'ask';
  bool hasPage = true;
  final pages = <String>[];

  /// The viewer comes back from Android's settings.
  void back() {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.handleAppLifecycleStateChanged(state);
    }
  }
}

/// An account whose server writes down what it is asked.
class FakeAccount implements AccountSession {
  final asked = <(String, Object?)>[];
  Object? problem;
  Map<String, dynamic> answer = {};
  @override
  String get id => 'account';
  @override
  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Object? body,
    Duration timeout = Duration.zero,
  }) async {
    asked.add((path, body));
    if (problem case final problem?) throw problem;
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const living = TVDevice(id: 'tv1', name: 'Living room', host: '', port: 0);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAndroid android;
  setUp(() {
    android = FakeAndroid(binding);
    SharedPreferences.setMockInitialValues({});
  });

  for (final tv in [false, true]) {
    Future<OverOthers> offer(WidgetTester tester, {bool card = false}) async {
      final over = OverOthers();
      await tester.pumpWidget(
        AppLayout(
          isTV: tv,
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: OverOthersOffer(
                title: 'Open again by itself',
                text: 'Why.',
                isTV: tv,
                card: card,
                over: over,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return over;
    }

    final allow = find.byKey(const Key('allow-over-others'));
    final info = find.byKey(const Key('app-info'));
    group(tv ? 'on a TV' : 'on a phone', () {
      testWidgets('one press opens the switch, and the offer goes once it is '
          'on', (tester) async {
        await offer(tester);
        expect(find.textContaining('Why. Press Allow'), findsOneWidget);
        await tester.tap(allow);
        await tester.pump();
        expect(android.pages, ['allowOverOthers']);
        android.opens = android.draws = 'yes';
        android.back();
        await tester.pumpAndSettle();
        expect(allow, findsNothing);
        expect(find.text('Open again by itself'), findsNothing);
      });

      testWidgets('coming back with it off shows the way around Android\'s '
          'lock', (tester) async {
        await offer(tester);
        expect(info, findsNothing);
        await tester.tap(allow);
        await tester.pump();
        android.back();
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Allow restricted settings'),
          findsOneWidget,
        );
        await tester.tap(info);
        await tester.pump();
        expect(android.pages, ['allowOverOthers', 'appSettings']);
        android.back();
        await tester.pumpAndSettle();
        expect(allow, findsOneWidget);
      });

      testWidgets('nothing is offered where Android has no such page or never '
          'gives it', (tester) async {
        android.hasPage = false;
        final over = await offer(tester);
        await tester.tap(allow);
        await tester.pumpAndSettle();
        expect(allow, findsNothing);
        expect(over.away, isFalse);
        android.opens = android.draws = 'never';
        await tester.pumpWidget(const SizedBox());
        await offer(tester);
        expect(allow, findsNothing);
      });

      testWidgets('an old Android that opens the app anyway is asked for the '
          'card only', (tester) async {
        android.opens = 'yes';
        await offer(tester);
        expect(allow, findsNothing);
        await tester.pumpWidget(const SizedBox());
        await offer(tester, card: true);
        expect(allow, findsOneWidget);
      });
    });
  }

  group('the switch in Settings', () {
    final row = find.byKey(const Key('over-others'));
    bool? on(WidgetTester tester) => tester.widget<AppRow>(row).toggle;
    Future<void> settings(WidgetTester tester, {required bool tv}) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        AppLayout(
          isTV: tv,
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: OverOthersSwitch(isTV: tv, over: OverOthers()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final tv in [false, true]) {
      testWidgets('goes on and off in Android, tv: $tv', (tester) async {
        await settings(tester, tv: tv);
        expect(on(tester), isFalse);
        await tester.tap(row);
        android.back();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('app-info')), findsOneWidget);
        await tester.tap(row);
        android.opens = android.draws = 'yes';
        android.back();
        await tester.pumpAndSettle();
        expect(on(tester), isTrue);
        expect(find.byKey(const Key('app-info')), findsNothing);
        // Turned off on purpose, nobody needs the way around the lock.
        await tester.tap(row);
        android.opens = android.draws = 'ask';
        android.back();
        await tester.pumpAndSettle();
        expect(on(tester), isFalse);
        expect(find.byKey(const Key('app-info')), findsNothing);
        expect(android.pages, everyElement('allowOverOthers'));
      });
    }

    testWidgets('says why where it cannot be had', (tester) async {
      android.opens = android.draws = 'never';
      await settings(tester, tv: true);
      expect(on(tester), isNull);
      expect(find.textContaining('little memory'), findsOneWidget);
      android
        ..opens = 'yes'
        ..draws = 'ask';
      await settings(tester, tv: false);
      expect(on(tester), isNull);
      expect(find.textContaining('Not needed here'), findsOneWidget);
      await settings(tester, tv: true);
      expect(on(tester), isFalse);
      android.hasPage = false;
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(on(tester), isNull);
      expect(find.textContaining('no such switch'), findsOneWidget);
    });

    testWidgets('stands in About & updates', (tester) async {
      final services = await fixture.services();
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsPage(
            services: services,
            isTV: false,
            section: 'About & updates',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(row, findsOneWidget);
    });
  });

  testWidgets('the update waits until the viewer is back from the switch', (
    tester,
  ) async {
    final updates = _Ready();
    final over = OverOthers.instance;
    await over.allow();
    expect(over.away, isTrue);
    unawaited(updates.updateNow(here: () => true));
    await tester.pump();
    expect(updates.installs, 0);
    android.back();
    await tester.pump();
    expect(updates.installs, 1);
  });

  group('a TV', () {
    late FakeAccount account;
    late SharedPreferences preferences;
    var today = DateTime(2026, 12, 29);
    TVDoor door() => TVDoor(preferences, now: () => today, over: OverOthers());
    setUp(() async {
      account = FakeAccount();
      preferences = await SharedPreferences.getInstance();
      android.opens = 'yes';
    });

    test('leaves its address once a week, and again under a new id', () async {
      await door().keep(account, 'tv1');
      await door().keep(account, 'tv1');
      expect(account.asked, hasLength(1));
      expect(account.asked.single.$1, '/devices/door');
      expect(account.asked.single.$2, {
        'address': 'google-address',
        'key': 'server-key',
        'remote': 'tv1',
      });
      await door().keep(account, 'tv2');
      expect(account.asked, hasLength(2));
      today = today.add(const Duration(days: 8));
      await door().keep(account, 'tv2');
      expect(account.asked, hasLength(3));
    });

    test('tries again after the server refused', () async {
      account.problem = StateError('404');
      await door().keep(account, 'tv1');
      account.problem = null;
      await door().keep(account, 'tv1');
      expect(account.asked, hasLength(2));
    });

    test(
      'that may not open itself leaves none and takes back the old one',
      () async {
        android.opens = 'ask';
        await door().keep(account, 'tv1');
        expect(account.asked, isEmpty);
        android.opens = 'yes';
        await door().keep(account, 'tv1');
        android.opens = 'ask';
        await door().keep(account, 'tv1');
        await door().drop(account);
        expect(account.asked, hasLength(2));
        expect(account.asked.last.$2, {'off': true});
      },
    );
  });

  group('a phone', () {
    test('hears from the server whether it rang', () async {
      final account = FakeAccount()..answer = {'ring': 'rung'};
      expect(await ringTV(account, 'tv1'), isTrue);
      expect(account.asked.single.$2, {'remote': 'tv1'});
      account.answer = {'ring': 'none'};
      expect(await ringTV(account, 'tv1'), isFalse);
      account.problem = StateError('404');
      expect(await ringTV(account, 'tv1'), isFalse);
    });

    testWidgets('opens a closed TV and waits for it', (tester) async {
      final services = await fixture.services();
      final link = _Closed(services.tvRemote);
      services.remoteLink.value = link;
      var rung = 0, told = 0;
      services.ringTV = (tv) async {
        rung++;
        return true;
      };
      RemoteLink? reached;
      unawaited(
        services
            .reachTV(living, opening: () => told++)
            .then((l) => reached = l),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(rung, 0);
      await tester.pump(const Duration(seconds: 2));
      expect((rung, told), (1, 1));
      await tester.pump(const Duration(seconds: 60));
      expect(reached, isNull);
      link.comes();
      await tester.pump();
      expect(reached, same(link));
    });

    testWidgets('gives up as before when the TV cannot be opened', (
      tester,
    ) async {
      final services = await fixture.services();
      services.remoteLink.value = _Closed(services.tvRemote);
      services.ringTV = (tv) async => false;
      Object? problem;
      unawaited(
        services
            .reachTV(living, opening: () => fail('It is not opening.'))
            .then<void>((_) {}, onError: (Object e) => problem = e),
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 9));
      expect(problem, isA<StateError>());
    });
  });
}

/// A TV that does not answer until it [comes].
class _Closed extends RemoteLink {
  _Closed(TVRemote remote) : super(remote, living);
  void comes() {
    state = LinkState.live;
    notifyListeners();
  }
}

/// An update that only waits to be installed.
class _Ready extends AppUpdates {
  int installs = 0;
  @override
  bool get downloaded => true;
  @override
  Future<void> install() async => installs++;
}
