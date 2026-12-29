// The TV pauses while this phone rings, and the switch for silent calls says
// why before Android asks. PhoneCalls.kt hears the calls.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/to_play.dart';
import 'package:otakase/data/tv_remote.dart' show LinkState;
import 'package:otakase/player/cast_session.dart';
import 'package:otakase/player/lock_screen.dart';
import 'package:otakase/player/phone_calls.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/settings.dart';
import 'package:otakase/ui/silent_calls.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/words/words.dart';

import 'cast_fixture.dart';
import 'site_fixture.dart';
import 'tv_fixture.dart' show HomeRemote, HomeServices, homeServices, idle;
import 'tv_fixture.dart' as home;

const shots = String.fromEnvironment('CALL_SHOTS');

late HomeServices app;
late CastCore core;
late LockScreen screen;

/// What Android was asked to watch for, and what it answers.
final watched = <String>[];
String access = 'refused', answer = 'allowed';
bool settingsOpened = false;

home.HomeLink get link => app.remoteLink.value! as home.HomeLink;

Json plays(bool playing) => {
  ...home.playingOf(shows.first, 7),
  'playing': playing,
};

Future<void> open(WidgetTester tester, {bool on = true}) async {
  core = CastCore();
  app = await homeServices(
    HomeRemote({home.livingRoom: plays(true)}),
    shows.first,
    core: core,
  );
  await app.store.set('PauseOnCall', on);
  screen = LockScreen(app);
  app.controlTV(home.livingRoom);
  await tester.pump();
}

Future<void> end(WidgetTester tester) async {
  screen.dispose();
  await app.casting.value?.close();
  await app.remoteLink.value?.close();
  await tester.pump(const Duration(seconds: 6));
}

Future<void> call(WidgetTester tester, bool going) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    PhoneCalls.channel.name,
    PhoneCalls.channel.codec.encodeMethodCall(MethodCall('call', going)),
    (_) {},
  );
  await tester.pump();
}

void main() {
  readShows();
  setUpAll(loadArt);
  setUp(() {
    LockScreen.debugPhone = true;
    watched.clear();
    access = 'refused';
    answer = 'allowed';
    settingsOpened = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        const MethodChannel('otakase/device'),
        (_) async => null,
      )
      ..setMockMethodCallHandler(
        const MethodChannel('otakase/playing'),
        (_) async => true,
      )
      ..setMockMethodCallHandler(PhoneCalls.channel, (call) async {
        switch (call.method) {
          case 'watch':
            final args = call.arguments as Map;
            watched.add('${args['on']} ${args['silent']}');
          case 'access':
            return access;
          case 'ask':
            if (answer == 'allowed') access = answer;
            return answer;
          case 'settings':
            settingsOpened = true;
        }
        return null;
      });
  });
  tearDown(() => LockScreen.debugPhone = null);

  testWidgets('the TV pauses as the phone rings and plays on after', (
    tester,
  ) async {
    await open(tester);
    expect(watched, ['true false']);
    await call(tester, true);
    expect(link.sent, ['pause']);
    link.says(plays(false));
    await call(tester, false);
    expect(link.sent, ['pause'], reason: 'It may only have been answered.');
    await call(tester, true);
    await tester.pump(PhoneCalls.settles * 2);
    expect(link.sent, ['pause']);
    await call(tester, false);
    await tester.pump(PhoneCalls.settles);
    expect(link.sent, ['pause', 'play']);
    await end(tester);
  });

  testWidgets('a TV that was paused before stays paused', (tester) async {
    await open(tester);
    link.says(plays(false));
    await call(tester, true);
    await call(tester, false);
    await tester.pump(PhoneCalls.settles);
    expect(link.sent, isEmpty);
    await end(tester);
  });

  testWidgets('play pressed during the call leaves the TV to the viewer', (
    tester,
  ) async {
    await open(tester);
    await call(tester, true);
    // The TV still says that it plays until the pause gets there.
    link
      ..says(plays(true))
      ..says(plays(false))
      ..says(plays(true))
      ..says(plays(false));
    await call(tester, false);
    await tester.pump(PhoneCalls.settles);
    expect(link.sent, ['pause']);
    await end(tester);
  });

  testWidgets('a TV that stops during the call is not started again', (
    tester,
  ) async {
    await open(tester);
    await call(tester, true);
    link.says(plays(false));
    await call(tester, false);
    link.says(idle);
    await tester.pump(PhoneCalls.settles);
    expect(link.sent, ['pause']);
    expect(watched.last, 'false false');
    await end(tester);
  });

  testWidgets('a TV that refuses is left alone', (tester) async {
    await open(tester);
    link.refuses = true;
    await call(tester, true);
    link.refuses = false;
    await call(tester, false);
    await tester.pump(PhoneCalls.settles);
    expect(link.sent, isEmpty);
    await end(tester);
  });

  testWidgets('no calls are heard while it is off or the phone is elsewhere', (
    tester,
  ) async {
    await open(tester, on: false);
    expect(watched, isEmpty);
    await app.store.set('PauseOnCall', true);
    await tester.pump();
    expect(watched.last, 'true false');
    await app.store.set('PauseOnSilentCall', true);
    await tester.pump();
    expect(watched.last, 'true true');
    link
      ..state = LinkState.away
      ..says(plays(true));
    await tester.pump();
    expect(watched.last, 'false true');
    await call(tester, true);
    expect(link.sent, isEmpty);
    await end(tester);
  });

  testWidgets('a cast pauses and plays on too', (tester) async {
    await open(tester);
    await CastSession.start(app, kitchen, ToPlay(shows.first, 3, mode: 'sub'));
    core.plays(780);
    await tester.pump(const Duration(seconds: 2));
    final cast = app.casting.value!;
    expect(cast.playing, isTrue);
    await call(tester, true);
    await tester.pump(const Duration(seconds: 2));
    expect(cast.playing, isFalse);
    await call(tester, false);
    await tester.pump(PhoneCalls.settles * 2);
    expect(cast.playing, isTrue);
    expect(link.sent, isEmpty);
    await end(tester);
  });

  final row = find.byKey(const Key('silent-calls'));
  Future<void> settings(WidgetTester tester, {bool on = true}) async {
    setUpView(tester, const Size(412, 892));
    app = await homeServices(HomeRemote({}), shows.first);
    if (on) await app.store.set('PauseOnCall', true);
    await tester.pumpWidget(
      art(
        AppLayout(
          isTV: false,
          child: MaterialApp(
            theme: buildOtakaseTheme(isTV: false),
            home: SettingsPage(services: app, isTV: false, section: 'Playback'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(settingLabel('PauseOnCall')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
    await tester.pumpAndSettle();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (shots.isEmpty) return;
    await expectLater(
      find.byKey(const Key('site-render')),
      matchesGoldenFile('$shots/$name.png'),
    );
  }

  testWidgets('the silent switch says why, asks, and then is on', (
    tester,
  ) async {
    await settings(tester);
    bool on() => tester.widget<AppRow>(row).toggle!;
    expect(on(), isFalse);
    await shot(tester, '1-switches');
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(SilentCallsPage), findsOneWidget);
    expect(access, 'refused', reason: 'Android has not been asked yet.');
    await shot(tester, '2-why');
    await tester.tap(find.byKey(const Key('silent-calls-allow')));
    await tester.pumpAndSettle();
    expect(find.byType(SilentCallsPage), findsNothing);
    expect(on(), isTrue);
    expect(app.store.flag('PauseOnSilentCall'), isTrue);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(on(), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('refused, the first switch stays and Android is one tap away', (
    tester,
  ) async {
    await settings(tester);
    answer = 'blocked';
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('silent-calls-allow')));
    await tester.pumpAndSettle();
    expect(find.text(tr('Open Android settings')), findsOneWidget);
    await shot(tester, '3-refused');
    await tester.tap(find.byKey(const Key('silent-calls-allow')));
    await tester.pumpAndSettle();
    expect(settingsOpened, isTrue);
    await tester.tap(find.text(tr('Not now')));
    await tester.pumpAndSettle();
    expect(app.store.flag('PauseOnCall'), isTrue);
    expect(app.store.flag('PauseOnSilentCall'), isFalse);

    // Allowed in Android's settings: the page goes and the switch is on.
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('silent-calls-allow')));
    await tester.pumpAndSettle();
    access = 'allowed';
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(SilentCallsPage), findsNothing);
    expect(tester.widget<AppRow>(row).toggle, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the silent switch goes with the first, and with the phone', (
    tester,
  ) async {
    await settings(tester, on: false);
    expect(row, findsNothing);
    access = 'none';
    await app.store.set('PauseOnCall', true);
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final language in AppLanguage.values) {
    testWidgets('the page fits a small phone at large text, $language', (
      tester,
    ) async {
      appLanguage.value = language;
      addTearDown(() => appLanguage.value = AppLanguage.english);
      setUpView(tester, const Size(360, 640));
      answer = 'blocked';
      await tester.pumpWidget(
        art(
          AppLayout(
            isTV: false,
            child: MaterialApp(
              theme: buildOtakaseTheme(isTV: false),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.6)),
                child: child!,
              ),
              home: const SilentCallsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final allow = find.byKey(const Key('silent-calls-allow'));
      await tester.scrollUntilVisible(allow, 100);
      await tester.ensureVisible(allow);
      await tester.pumpAndSettle();
      await tester.tap(allow);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(tr('Not now')), 100);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
