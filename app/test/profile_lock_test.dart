// A locked profile: entering, setting and forgetting its code.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/account.dart';
import 'package:otakase/data/account_center.dart';
import 'package:otakase/data/profiles.dart';
import 'package:otakase/main.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/forgot_code.dart';
import 'package:otakase/ui/gold_fire.dart';
import 'package:otakase/ui/paper_seal.dart';
import 'package:otakase/ui/profile_lock.dart';
import 'package:otakase/ui/screen_reader.dart';

import 'accessibility_test.dart' as a11y;
import 'account_test.dart' show FakeServer, device;
import 'auth_test.dart' show MemoryTokens;
import 'goldens/screens_golden_test.dart' show Device, sizes;
import 'household.dart';
import 'site_fixture.dart';

const keys = {
  'U': LogicalKeyboardKey.arrowUp,
  'D': LogicalKeyboardKey.arrowDown,
  'L': LogicalKeyboardKey.arrowLeft,
  'R': LogicalKeyboardKey.arrowRight,
};

Finder book(int id) => find.byKey(ValueKey('profile-$id'));

extension on WidgetTester {
  Future<void> arrows(String code) async {
    for (final arrow in code.split('')) {
      await sendKeyEvent(keys[arrow]!);
    }
    await pump();
  }

  /// How often the seal on the open book is torn.
  int get tears =>
      widgetList<PaperSeal>(find.byType(PaperSeal))
          .reduce((a, b) => a.width > b.width ? a : b)
          .tears;
}

Future<ProfileManager> show(
  WidgetTester tester,
  Device device, {
  Size? size,
  int people = 4,
  String account = '',
}) async {
  setUpView(tester, size ?? sizes[device]!, desktop: device == Device.desktop);
  final m = await household(
    isTV: device != Device.phone,
    people: people,
    account: account,
  );
  await tester.pumpWidget(art(ProfileHost(manager: m)));
  await tester.pumpAndSettle();
  return m;
}

/// The lock page of Dad, whose code is UDLRUD.
Future<ProfileManager> locked(
  WidgetTester tester,
  Device device, {
  String account = '',
}) async {
  final m = await show(tester, device, account: account);
  if (device == Device.tv) {
    await tester.arrows('RR');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
  } else {
    await tester.tap(book(3));
  }
  await tester.pumpAndSettle();
  expect(find.text('Dad is locked'), findsOneWidget);
  return m;
}

/// An account server for [m] that knows whose login it is.
Future<FakeServer> withAccounts(ProfileManager m) async {
  final server = FakeServer();
  m.accounts = AccountCenter(
    profiles: m,
    preferences: m.preferences,
    tokens: MemoryTokens(),
    device: device,
    observeLifecycle: false,
    manager: AccountManager(
      tokens: MemoryTokens(),
      device: device,
      client: server.client(),
    ),
  );
  await m.accounts!.initialize();
  return server;
}

Future<void> leave(WidgetTester tester, ProfileManager m) async {
  await tester.pumpWidget(const SizedBox());
  await m.close();
}

void main() {
  readShows();
  setUpAll(loadArt);

  for (final (name, device, size, text) in [
    ('phone', Device.phone, const Size(412, 915), 1.0),
    (
      'narrow phone at the largest text',
      Device.phone,
      const Size(360, 740),
      2.0,
    ),
    ('phone on its side', Device.phone, const Size(915, 412), 1.0),
    ('TV', Device.tv, const Size(1280, 720), 1.0),
    ('computer', Device.desktop, const Size(1920, 1080), 1.0),
    ('smallest window at 1.5x text', Device.desktop, const Size(960, 600), 1.5),
    ('launcher', Device.desktop, const Size(480, 360), 1.0),
  ]) {
    testWidgets('every step fits: $name', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final people in [3, 8]) {
        final m = await show(tester, device, size: size, people: people);
        for (final page in <Widget>[
          ProfileLockPage(manager: m, id: '3', opening: true),
          ProfileLockPage(manager: m, id: '3', fresh: true),
          ForgotCodePage(manager: m, id: '3'),
        ]) {
          final context = tester.element(book(1));
          final done = pushOverAll<Object?>(context, page);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          Navigator.of(context, rootNavigator: true).pop();
          await tester.pumpAndSettle();
          await done;
        }
        await leave(tester, m);
      }
    });
  }

  testWidgets('every arrow tears the seal and the right code opens it', (
    tester,
  ) async {
    final m = await locked(tester, Device.tv);
    await tester.arrows('UDL');
    expect(tester.tears, 3);
    expect(find.bySemanticsLabel('3 arrows in'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(tester.tears, 2);
    // Back starts over first and leaves on the second press.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.tears, 0);
    // This device has not seen the code: it waits for a pause.
    await tester.arrows('UDLRUR');
    expect(tester.tears, 6);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Wrong code. Try again.'), findsOneWidget);
    expect(tester.tears, 0);
    await tester.arrows('UDLRUD');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(m.session, isNotNull);
    expect(m.activeId, '3');
    // From now on it knows when the last arrow is in.
    expect(m.codeLength(m.profile('3')), 6);
    await leave(tester, m);
  });

  for (final device in Device.values) {
    testWidgets('the open book stays until the profile shows: ${device.name}', (
      tester,
    ) async {
      final m = await show(tester, device);
      await m.unlock('3', 'UDLRUD');
      final storage = m.tokens as MemoryTokens, slow = Completer<void>();
      storage.ready = slow.future;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      await tester.pumpAndSettle();
      await tester.tap(book(3));
      await tester.pumpAndSettle();
      await tester.arrows('UDLRUD');
      Future<void> pass(Duration time) async {
        for (var i = 0; i < 20; i++) {
          await tester.pump(time ~/ 20);
          expect(find.byType(ProfileLockPage), findsOneWidget);
          expect(find.text("Who's watching?"), findsNothing);
        }
      }

      await pass(KageMotion.sealOpen - const Duration(milliseconds: 100));
      expect(m.busy, isFalse);
      // What Dad watched last shows on the open book, and nothing else.
      expect(find.text(shows[2].title), findsOneWidget);
      expect(find.text('Dad is locked').hitTestable(), findsNothing);
      await pass(const Duration(seconds: 3));
      expect(m.busy, isTrue);
      // Back does not break in now.
      await tester.binding.handlePopRoute();
      await pass(KageMotion.base);
      slow.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), findsOneWidget);
      expect(find.byType(ProfileLockPage), findsNothing);
      expect(m.activeId, '3');
      await leave(tester, m);
    });
  }

  testWidgets('Back while the seal melts leaves the profile closed', (
    tester,
  ) async {
    final m = await show(tester, Device.phone);
    await m.unlock('3', 'UDLRUD');
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pumpAndSettle();
    await tester.tap(book(3));
    await tester.pumpAndSettle();
    await tester.arrows('UDLRUD');
    await tester.pump();
    await tester.pump(KageMotion.sealOpen - const Duration(milliseconds: 80));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text("Who's watching?"), findsOneWidget);
    expect(m.session, isNull);
    await leave(tester, m);
  });

  testWidgets('a profile that cannot load says so on the shelf', (
    tester,
  ) async {
    final m = await locked(tester, Device.tv);
    (m.tokens as MemoryTokens).ready = Future.error(StateError('Disk is full'))
      ..ignore();
    await tester.arrows('UDLRUD');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileLockPage), findsNothing);
    expect(find.text("Who's watching?"), findsOneWidget);
    expect(find.textContaining('Disk is full'), findsOneWidget);
    await leave(tester, m);
  });

  testWidgets('a trusted device opens the profile without its code', (
    tester,
  ) async {
    final m = await locked(tester, Device.desktop);
    expect(find.text("Don't ask on this computer"), findsOneWidget);
    await tester.tap(find.byKey(const Key('trust-device')));
    await tester.pump();
    // The arrows still go to the code after a click.
    await tester.arrows('UDLRUD');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(m.activeId, '3');
    expect(m.session, isNotNull);
    expect(m.asks(m.profile('3')), isFalse);
    expect(m.profile('3').locked, isTrue);
    await leave(tester, m);
  });

  testWidgets('swipes and arrow buttons both count on a phone', (tester) async {
    final m = await locked(tester, Device.phone);
    final seal = find.byType(PaperSeal).last;
    await tester.fling(seal, const Offset(0, -120), 800);
    await tester.fling(seal, const Offset(0, 120), 800);
    await tester.fling(seal, const Offset(-120, 0), 800);
    await tester.fling(seal, const Offset(120, 0), 800);
    await tester.pump();
    expect(tester.tears, 4);
    await tester.tap(find.byKey(const ValueKey('code-U')));
    await tester.tap(find.byKey(const ValueKey('code-D')));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(m.activeId, '3');
    expect(m.session, isNotNull);
    await leave(tester, m);
  });

  testWidgets('five wrong codes wait and then go on', (tester) async {
    final m = await locked(tester, Device.phone);
    for (var i = 0; i < 5; i++) {
      await tester.arrows('UUUU');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
    }
    expect(find.textContaining('Too many wrong codes. Wait'), findsOneWidget);
    await tester.arrows('UD');
    expect(tester.tears, 0);
    await leave(tester, m);
  });

  testWidgets('gold mends the seal, and the right code melts it', (
    tester,
  ) async {
    Future<void> seal(
      int tears, {
      int refused = 0,
      bool checking = false,
      bool broken = false,
    }) => tester.pumpWidget(
      Center(
        child: PaperSeal(
          width: 100,
          height: 100 * PaperSeal.shape,
          tears: tears,
          refused: refused,
          checking: checking,
          broken: broken,
        ),
      ),
    );
    Future<void> play(Duration length) async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(length ~/ 20);
        expect(tester.takeException(), isNull);
      }
    }

    await tester.runAsync(MoltenGold.load);
    for (final still in [false, true]) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: still);
      for (var tears = 1; tears <= PaperSeal.most; tears++) {
        await seal(tears);
        // It glows for as long as the check takes.
        await seal(tears, checking: true);
        await play(KageMotion.sealGlow * 4);
        expect(tester.hasRunningAnimations, !still);
        await seal(0, refused: 1);
        expect(tester.hasRunningAnimations, !still);
        await play(KageMotion.sealMend);
        // The next arrow does not wait for the gold to set.
        await seal(1, refused: 1);
        await tester.pumpAndSettle(KageMotion.sealTear);
        await seal(tears, refused: 1);
        await tester.pumpAndSettle();
        await seal(tears, refused: 1, broken: true);
        expect(tester.hasRunningAnimations, !still);
        await play(KageMotion.sealBurn);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('a service that only looks at the screen changes nothing', (
    tester,
  ) async {
    late MockStreamHandlerEventSink reader;
    const channel = EventChannel('otakase/screen_reader');
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      channel,
      MockStreamHandler.inline(
        onListen: (_, sink) => (reader = sink).success(true),
      ),
    );
    ReadersOnly.debugAndroid = true;
    addTearDown(() => ReadersOnly.debugAndroid = false);
    final m = await show(tester, Device.tv);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    reader.success(false);
    await tester.pumpAndSettle();
    await tester.arrows('RR');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('code-U')), findsNothing);
    expect(find.text('Mika'), findsWidgets);
    reader.success(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('code-U')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await m.close();
  });

  testWidgets('a screen reader gets buttons and all the time it needs', (
    tester,
  ) async {
    final m = await show(tester, Device.tv);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          accessibleNavigation: true,
          disableAnimations: true,
        );
    await tester.pumpAndSettle();
    await tester.tap(book(3));
    await tester.pumpAndSettle();
    for (final arrow in 'UDLRUD'.split('')) {
      await tester.tap(find.byKey(ValueKey('code-$arrow')));
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 5));
    expect(tester.tears, 6);
    await tester.ensureVisible(find.byKey(const Key('code-continue')));
    await tester.tap(find.byKey(const Key('code-continue')));
    await tester.pumpAndSettle();
    expect(m.activeId, '3');
    expect(m.session, isNotNull);
    await leave(tester, m);
  });

  testWidgets('a new code is entered twice', (tester) async {
    final m = await show(tester, Device.tv);
    final code = requestNewCode(tester.element(book(1)), m, '1');
    await tester.pumpAndSettle();
    expect(find.text('New code for Mika'), findsOneWidget);
    Future<void> enter(String code) async {
      await tester.arrows(code);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    }

    // Too short to go on.
    await enter('UDL');
    expect(tester.tears, 3);
    await enter('R');
    expect(find.text('Same arrows again'), findsOneWidget);
    await enter('UDLL');
    expect(find.text('Those were different. Start again.'), findsOneWidget);
    await enter('UDLR');
    await enter('UDLR');
    expect(await code, 'UDLR');
    await leave(tester, m);
  });

  testWidgets('the page goes when its profile does', (tester) async {
    final m = await locked(tester, Device.phone);
    await m.deleteForgotten('3');
    await tester.pumpAndSettle();
    expect(find.byType(ProfileLockPage), findsNothing);
    expect(find.text("Who's watching?"), findsOneWidget);
    expect(tester.takeException(), isNull);
    await leave(tester, m);
  });

  testWidgets('signing in again on a phone sets a new code', (tester) async {
    final m = await locked(tester, Device.phone, account: 'acc-1');
    final server = await withAccounts(m);
    await tester.tap(find.byKey(const Key('forgot-code')));
    await tester.pumpAndSettle();
    Future<void> signIn() async {
      await tester.tap(find.byKey(const Key('forgot-sign-in')));
      await tester.pumpAndSettle();
      expect(find.text('Copy link'), findsOneWidget);
      // No profile is open here to hear the browser's answer.
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'otakase/device',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('login', 'otakase://account?code=abc'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    server.proves = 'acc-2';
    await signIn();
    expect(
      find.textContaining('That login opens another Otakase account.'),
      findsOneWidget,
    );
    server.proves = 'acc-1';
    await signIn();
    expect(find.text('New code for Dad'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.arrows('LLRR');
      await tester.tap(find.byKey(const Key('code-continue')));
      await tester.pumpAndSettle();
    }
    expect(m.activeId, '3');
    expect(m.session, isNotNull);
    expect(await m.unlock('3', 'LLRR'), isNotNull);
    expect(m.accounts!.manager.accounts, isEmpty);
    expect(server.devicesMade, 0);
    await leave(tester, m);
  });

  testWidgets('a TV resets a code with a phone', (tester) async {
    final m = await locked(tester, Device.tv, account: 'acc-1');
    final server = await withAccounts(m);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text("Forgot Dad's code?"), findsOneWidget);
    expect(find.text('123 456'), findsOneWidget);
    server.paired = 'acc-1';
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('New code for Dad'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.arrows('LLRR');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    }
    expect(m.activeId, '3');
    expect(m.session, isNotNull);
    await leave(tester, m);
  });

  testWidgets('a profile in no account can only be deleted', (tester) async {
    final m = await locked(tester, Device.phone);
    await tester.tap(find.byKey(const Key('forgot-code')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-forgotten')));
    await tester.pumpAndSettle();
    expect(find.text('Delete Dad?'), findsOneWidget);
    await tester.tap(find.text('Delete profile').last);
    await tester.pumpAndSettle();
    expect(m.profiles.map((p) => p.name), isNot(contains('Dad')));
    expect(find.text("Who's watching?"), findsOneWidget);
    await leave(tester, m);
  });

  for (final device in Device.values) {
    testWidgets('${device.name} is accessible', (tester) async {
      if (device == Device.phone) {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final semantics = tester.ensureSemantics();
      final m = await locked(tester, device);
      Future<void> check() async {
        if (device == Device.phone) {
          await a11y.check(tester);
        } else {
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          expect(find.bySemanticsLabel(a11y.kanjiOnly), findsNothing);
        }
        await a11y.expectReadable(tester);
      }

      await check();
      final forgot = pushOverAll<void>(
        tester.element(find.byType(ProfileLockPage)),
        ForgotCodePage(manager: m, id: '3'),
      );
      await tester.pumpAndSettle();
      await check();
      semantics.dispose();
      await leave(tester, m);
      forgot.ignore();
    });
  }
}
