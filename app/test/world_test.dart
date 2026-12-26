import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/account.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/notices.dart';
import 'package:otakase/data/world.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/ruler_message.dart';
import 'package:otakase/ui/ruler_page.dart';
import 'package:otakase/ui/ruler_parts.dart';
import 'package:otakase/ui/summon_side.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/throne_room.dart';
import 'package:otakase/ui/world_windows.dart';
import 'package:otakase/ui/year_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'site_fixture.dart';

const drawing = {
  'brush': 100,
  'strokes': [
    [100, 100, 300, 120, 500, 400],
    [700, 700],
  ],
};

String said(
  String? id, {
  String text = 'Hello',
  Object? drawing,
  Object? summon,
  Object? looks,
  Object? question,
  Object? gates,
  Object? sky,
}) => jsonEncode({
  't': 'world',
  'message': id == null
      ? null
      : {'id': id, 'text': text, 'drawing': drawing, 'until': 9},
  'summon': summon,
  'looks': looks ?? const [],
  'question': question,
  'gates': gates ?? const [],
  'sky': sky,
});

/// An account that answers for the server.
class FakeSession implements AccountSession {
  FakeSession({this.owner = true});
  @override
  final bool owner;
  final asked = <(String, String, Object?)>[];
  Json? standing, summoned, question, sky;
  final looks = <Json>[], gates = <Json>[];
  final wishes = <String>[];
  Object? failure;

  @override
  Future<Json> request(
    String method,
    String path, {
    Object? body,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    asked.add((method, path, body));
    if (failure case final failure?) throw failure;
    final now = method == 'POST'
        ? {'until': 9, ...body! as Json, 'id': 'm${asked.length}'}
        : null;
    if (path.contains('/looks/')) {
      final name = path.split('/').last;
      looks.removeWhere((look) => look['name'] == name);
      if (now != null) looks.add({...body! as Json, 'name': name});
    } else if (path.contains('/sky')) {
      if (!path.endsWith('/strike')) sky = now;
    } else if (path.endsWith('/wishes')) {
      return {'wishes': wishes};
    } else if (path.contains('/gates/')) {
      final gate = gates.firstWhere((gate) => path.endsWith('${gate['id']}'));
      method == 'POST' ? gate['ready'] = true : gates.remove(gate);
    } else if (path.endsWith('/open')) {
      final i = (body! as Json)['answer'] as int, asked = question!;
      final {'kanji': kanji, 'name': name} = (asked['answers'] as List)[i];
      question = {...asked, 'opened': i};
      gates.insert(0, {
        'id': asked['id'],
        'answer': i,
        'kanji': kanji,
        'name': name,
        'ready': false,
        'at': 1798189320000,
        'until': 9,
      });
    } else if (path.endsWith('/question')) {
      question = now == null
          ? null
          : {...now, 'votes': List.filled((now['answers'] as List).length, 0)};
    } else if (method != 'GET') {
      path.endsWith('/summon') ? summoned = now : standing = now;
    }
    return {
      'apps': 12,
      'message': standing,
      'summon': summoned,
      'looks': looks,
      'question': question,
      'gates': gates,
      'sky': sky,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Never gets through, so that nothing leaves the test.
Future<WebSocket> nowhere(Uri _) => Completer<WebSocket>().future;

/// The whole app with a world that says what [AppServices.world] hears.
Future<AppServices> open(WidgetTester tester, {bool tv = false}) async {
  setUpView(tester, tv ? const Size(1280, 720) : const Size(412, 915));
  noticesEnabled = true;
  addTearDown(() => noticesEnabled = false);
  final app = await services(shows.first);
  app.world = World(app.store.preferences, connect: nowhere);
  // Its storage is not there to answer.
  app.discord.initialized = true;
  await tester.pumpWidget(art(OtakaseApp(services: app, isTV: tv)));
  await tester.pumpAndSettle();
  return app;
}

/// Closes the app before the test counts its timers.
Future<void> shut(WidgetTester tester, AppServices app) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  app.outside.dispose();
  app.world.dispose();
  app.notices.dispose();
  await tester.pump(const Duration(minutes: 1));
}

final fromRuler = find.text('From the $rulerName');

Future<void> close(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.tap(find.byKey(const Key('ruler-close')));
  await tester.pumpAndSettle();
}

/// Presses [what] for [time].
Future<void> hold(WidgetTester tester, Finder what, Duration time) async {
  final finger = await tester.startGesture(tester.getCenter(what));
  await tester.pump();
  await tester.pump(time);
  await finger.up();
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// The ruler's room, on a device that takes down what is [said] if it can.
/// With [tv] it is laid out as the app does it on TVs and computers.
Future<FakeSession> room(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  double scale = 1,
  bool desktop = false,
  bool tv = false,
  bool still = true,
  double keyboard = 0,
  String? said,
  TitleFinder? find,
  LookTrier? onTry,
  AppLook? look,
  World? world,
  FakeSession? owner,
}) async {
  setUpView(tester, size, desktop: desktop);
  if (said != null) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('otakase/device'),
      (_) async => {'voiceAvailable': true},
    );
  }
  final session = owner ?? FakeSession();
  await tester.pumpWidget(
    art(
      MaterialApp(
        theme: buildOtakaseTheme(isTV: desktop || tv),
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
            disableAnimations: still,
            viewInsets: EdgeInsets.only(bottom: keyboard),
          ),
          child: tv
              ? AppLayout(isTV: true, child: TVViewport(child: child!))
              : child!,
        ),
        home: ThroneRoom(
          Throne(session),
          key: UniqueKey(),
          world: world,
          find: find ?? (_) async => const [],
          hear: () async => said,
          onTry: onTry ?? (_, _) {},
          look: look,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 3));
  return session;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);

  group('the connection', () {
    late SharedPreferences preferences;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
    });

    test('hears a message, knows what was seen and forgets what was taken '
        'back', () async {
      final world = World(preferences, connect: nowhere);
      addTearDown(world.dispose);
      var changes = 0;
      world.addListener(() => changes++);
      world.hear(said('a', drawing: drawing));
      expect(world.unseen?.text, 'Hello');
      expect(world.unseen?.drawing?.toJson(), drawing);
      await world.saw(world.message!);
      expect(world.unseen, isNull);
      expect(world.message, isNotNull);

      final later = World(preferences, connect: nowhere)..hear(said('a'));
      addTearDown(later.dispose);
      expect(later.unseen, isNull);
      later.hear(said('b'));
      expect(later.unseen?.id, 'b');

      world.hear(said(null));
      expect(world.message, isNull);
      expect(changes, 2);
    });

    test('ignores what it cannot show', () {
      final world = World(preferences, connect: nowhere);
      addTearDown(world.dispose);
      for (final text in [
        'nonsense',
        '[]',
        '{"t":"other"}',
        said('a', text: ''),
        said(
          'a',
          text: '',
          drawing: {'brush': 0, 'strokes': drawing['strokes']},
        ),
        said('a', text: '', drawing: {'brush': 9, 'strokes': <Object>[]}),
        said(
          'a',
          text: '',
          drawing: {
            'brush': 9,
            'strokes': [
              ['x', 1],
            ],
          },
        ),
      ]) {
        world.hear(text);
        expect(world.message, isNull, reason: text);
      }
    });

    testWidgets('tries the other address and listens only while the app is '
        'on screen', (tester) async {
      final asked = <String>[];
      final world = World(
        preferences,
        hosts: const ['https://one.test', 'https://two.test'],
        connect: (uri) async {
          asked.add('$uri');
          throw const SocketException('blocked');
        },
      )..start();
      await tester.pump(const Duration(seconds: 4));
      expect(asked, ['wss://one.test/world', 'wss://two.test/world']);

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(hours: 1));
      expect(asked, hasLength(2));
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(asked, hasLength(3));
      world.dispose();
    });
  });

  group('in every app', () {
    testWidgets('a message comes over the page once', (tester) async {
      final app = await open(tester);
      app.world.hear(said('a', drawing: drawing));
      await tester.pump();
      await tester.pump();
      expect(fromRuler, findsOneWidget);
      expect(find.byType(GoldWriting), findsOneWidget);

      // A press that was meant for the page does nothing yet.
      await tester.tap(find.byKey(const Key('ruler-close')));
      await tester.pump();
      expect(fromRuler, findsOneWidget);
      await close(tester);
      expect(fromRuler, findsNothing);

      app.world.hear(said('a', drawing: drawing));
      await tester.pumpAndSettle();
      expect(fromRuler, findsNothing);
      app.world.hear(said('b', text: 'And again'));
      await tester.pump();
      expect(fromRuler, findsOneWidget);
      await close(tester);
      await shut(tester, app);
    });

    testWidgets('a TV closes it with OK or Back', (tester) async {
      final app = await open(tester, tv: true);
      for (final (id, key) in [
        ('a', LogicalKeyboardKey.select),
        ('b', LogicalKeyboardKey.escape),
      ]) {
        app.world.hear(said(id));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(fromRuler, findsOneWidget);
        if (id == 'b') {
          await tester.binding.handlePopRoute();
        } else {
          await tester.sendKeyEvent(key);
        }
        await tester.pumpAndSettle();
        expect(fromRuler, findsNothing);
      }
      await shut(tester, app);
    });

    testWidgets('it waits for its ruler to leave the room', (tester) async {
      final app = await open(tester);
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(
              MaterialPageRoute<void>(
                builder: (_) => ThroneRoom(
                  Throne(FakeSession()),
                  find: (_) async => const [],
                  hear: () async => null,
                  onTry: (_, _) {},
                ),
              ),
            ),
      );
      await tester.pumpAndSettle();
      app.world.hear(said('a'));
      await tester.pump(const Duration(seconds: 5));
      expect(fromRuler, findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(fromRuler, findsOneWidget);
      await close(tester);
      await shut(tester, app);
    });

    testWidgets('it waits for the player', (tester) async {
      final app = await open(tester);
      app.playerStatus = () => {};
      app.world.hear(said('a'));
      await tester.pump(const Duration(minutes: 5));
      expect(fromRuler, findsNothing);
      app.playerStatus = null;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(fromRuler, findsOneWidget);
      await close(tester);
      await shut(tester, app);
    });

    testWidgets('it goes when it is taken back, and a new one follows', (
      tester,
    ) async {
      final app = await open(tester);
      app.world.hear(said('a', text: 'First'));
      await tester.pump();
      expect(fromRuler, findsOneWidget);
      app.world.hear(said('b', text: 'Second'));
      await tester.pumpAndSettle();
      expect(fromRuler, findsOneWidget);
      expect(app.world.unseen?.text, 'Second');
      app.world.hear(said(null));
      await tester.pumpAndSettle();
      expect(fromRuler, findsNothing);
      await shut(tester, app);
    });

    testWidgets('it fits every screen, with large text too', (tester) async {
      final long = List.filled(18, 'everybody').join(' ');
      for (final (size, scale) in [
        (const Size(320, 480), 1.0),
        (const Size(360, 640), 2.0),
        (const Size(740, 360), 1.3),
        (const Size(1280, 720), 1.0),
      ]) {
        setUpView(tester, size);
        for (final message in [
          RulerMessage(id: 'a', text: long),
          RulerMessage(id: 'b', text: long, drawing: Drawing.read(drawing)),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true,
                ),
                child: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showRulerMessage(context, message),
                    child: const Text('Show'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Show'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$size ${message.id}');
          expect(
            tester.getSize(find.byType(GoldWriting)).height,
            greaterThan(40),
            reason: '$size ${message.id}',
          );
          await close(tester);
        }
      }
    });
  });

  group("the owner's side", () {
    final board = find.byKey(const Key('ruler-text'));
    final command = find.byKey(const Key('throne-command'));

    Future<FakeSession> page(WidgetTester tester) async {
      final session = await room(tester);
      await tester.tap(find.byKey(const Key('power-message')));
      await tester.pumpAndSettle();
      return session;
    }

    Future<void> obey(WidgetTester tester, String line) async {
      await tester.enterText(command, line);
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
    }

    const send = Key('ruler-send');

    testWidgets('typed words go out once the button is held, and the room '
        'says how far they got', (tester) async {
      final session = await page(tester);
      expect(find.text('12 apps are open now'), findsOneWidget);
      await hold(tester, find.byKey(send), const Duration(seconds: 2));
      expect(session.asked, hasLength(1), reason: 'nothing to send');

      await tester.enterText(board, 'Hello all');
      await tester.pump();
      await tester.tap(find.byKey(send));
      await tester.pump(const Duration(seconds: 2));
      expect(session.asked, hasLength(1), reason: 'a tap is not enough');

      await tester.tap(find.text('3 days'));
      await tester.pump();
      await hold(tester, find.byKey(send), const Duration(seconds: 2));
      final (method, path, body) = session.asked.last;
      expect((method, path), ('POST', '/owner/world'));
      expect(body, {'text': 'Hello all', 'hours': 72});
      await tester.pumpAndSettle();
      expect(find.byType(RulerPage), findsNothing);
      expect(find.text('apps have your message'), findsOneWidget);

      await tester.tap(find.byKey(const Key('power-message')));
      await tester.pumpAndSettle();
      expect(find.text('0 of 200 letters'), findsOneWidget);
      expect(find.text('12 open apps have your message'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ruler-take-back')));
      await tester.pump();
      await tester.pump();
      expect(session.asked.last.$1, 'DELETE');
      expect(find.byKey(const Key('ruler-take-back')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a failure keeps what was written', (tester) async {
      final session = await page(tester);
      await tester.enterText(board, 'Hello all');
      session.failure = const AccountFailure('Only the owner can do this.');
      await tester.pump();
      await hold(tester, find.byKey(send), const Duration(seconds: 2));
      expect(find.text('Only the owner can do this.'), findsOneWidget);
      expect(find.text('Hello all'), findsOneWidget);
      session.failure = null;
      await hold(tester, find.byKey(send), const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Only the owner can do this.'), findsNothing);
      expect(find.text('apps have your message'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a drawing is drawn, undone, previewed and sent', (
      tester,
    ) async {
      final session = await room(tester);
      await obey(tester, 'draw');
      final board = tester.getRect(find.byKey(const Key('ruler-board')));
      Future<void> stroke(Offset from, Offset to) async {
        final finger = await tester.startGesture(board.topLeft + from);
        for (var i = 1; i <= 10; i++) {
          await finger.moveTo(board.topLeft + Offset.lerp(from, to, i / 10)!);
        }
        await finger.up();
        await tester.pump();
      }

      await stroke(const Offset(40, 40), const Offset(200, 40));
      // Off the board it stops at the edge.
      await stroke(const Offset(40, 100), const Offset(-90, 100));
      await stroke(const Offset(40, 200), const Offset(90, 200));
      await tester.tap(find.byKey(const Key('ruler-undo')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('ruler-words')), 'My hand');
      await tester.pump();

      await tester.tap(find.byKey(const Key('ruler-preview')));
      await tester.pumpAndSettle();
      expect(fromRuler, findsOneWidget);
      expect(session.asked, hasLength(1), reason: 'only this app shows it');
      await close(tester);

      await hold(tester, find.byKey(send), const Duration(seconds: 2));
      await tester.pumpAndSettle();
      final body = session.asked.last.$3! as Json;
      expect(body['text'], 'My hand');
      final sent = body['drawing'] as Json;
      final strokes = sent['strokes'] as List<List<int>>;
      expect(strokes, hasLength(2));
      expect(strokes.first.first, closeTo(40 * 1000 / board.width, 1));
      expect(strokes.last[strokes.last.length - 2], inInclusiveRange(0, 6));
      expect(sent['brush'], inInclusiveRange(5, 400));

      await tester.tap(find.byKey(const Key('power-message')));
      await tester.pumpAndSettle();
      expect(find.text('Draw here'), findsOneWidget);
      await tester.tap(find.text('Type'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a command opens its power with the words in it', (
      tester,
    ) async {
      final session = await room(tester);
      await obey(tester, 'destroy everything');
      expect(find.textContaining('No such power'), findsOneWidget);
      expect(find.text('destroy everything'), findsOneWidget);
      await obey(tester, '  Say Merry Christmas ');
      expect(find.text('Merry Christmas'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('No such power'), findsNothing);
      expect(find.text('apps are open'), findsOneWidget);
      await obey(tester, 'say ${'a' * 300}');
      expect(find.text('200 of 200 letters'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await obey(tester, 'SUMMON inter');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('summon-search')))
            .controller!
            .text,
        'inter',
      );
      expect(session.asked, hasLength(1), reason: 'nothing goes out unheld');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a command can be said where the device listens', (
      tester,
    ) async {
      await room(tester, said: 'Say hi');
      await tester.tap(find.byKey(const Key('throne-listen')));
      await tester.pumpAndSettle();
      expect(find.byType(RulerPage), findsOneWidget);
      expect(find.text('hi'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the seal comes down on the island and the count climbs', (
      tester,
    ) async {
      await room(tester, still: false);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      expect(find.text('12'), findsOneWidget);
      await tester.tap(find.byKey(const Key('power-message')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(board, 'Hello all');
      await tester.pump();
      final felt = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final finger = await tester.startGesture(
        tester.getCenter(find.byKey(send)),
      );
      await tester.pump();
      while (felt.isEmpty) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await finger.up();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(RulerPage), findsNothing);
      expect(felt, hasLength(1), reason: 'the seal is still falling');
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(felt, hasLength(2), reason: 'the seal hit once');
      expect(find.text('12'), findsNothing, reason: 'the wave is on its way');
      expect(find.text('apps have your message'), findsOneWidget);
      final wall = find.descendant(
        of: find.byType(WorldWindows),
        matching: find.byType(CustomPaint),
      );
      expect(wall, paints..drawImageRect());
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('12'), findsWidgets);
      expect(wall, paintsNothing, reason: 'the windows are gone again');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    test('the number says what the apps have now', () {
      AppLook.clock = () => DateTime(2026, 12, 25);
      addTearDown(() => AppLook.clock = DateTime.now);
      LookDays from(DateTime day) => LookDays(
        'spring',
        from: day.millisecondsSinceEpoch,
        until: DateTime(2027, 6).millisecondsSinceEpoch,
      );
      final now = Decree(dressed: from(DateTime(2026, 12, 20)));
      final later = Decree(dressed: from(DateTime(2027, 3)));
      expect(now.onApps(12), 'apps have your theme');
      expect(later.onApps(12), 'apps wear it from 1 Mar');
      expect(later.onApps(1), 'app wears it from 1 Mar');
    });

    testWidgets('the room fits every screen, with large text too', (
      tester,
    ) async {
      for (final (size, scale, keyboard) in [
        (const Size(320, 480), 1.0, 0.0),
        (const Size(360, 640), 2.0, 280.0),
        (const Size(740, 360), 1.3, 0.0),
        (const Size(915, 412), 1.0, 220.0),
        (const Size(1000, 640), 1.0, 0.0),
        (const Size(1600, 900), 1.6, 0.0),
      ]) {
        final session = await room(
          tester,
          size: size,
          scale: scale,
          keyboard: keyboard,
        );
        await tester.ensureVisible(command);
        await tester.enterText(command, 'nonsense');
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        for (final power in Power.values) {
          await tester.ensureVisible(find.byKey(Key('power-${power.name}')));
        }
        await tester.pump();
        expect(session.asked, hasLength(1));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('only the owner gets in by holding the logo', (tester) async {
      setUpView(tester, const Size(412, 915));
      SharedPreferences.setMockInitialValues({});
      final world = World(
        await SharedPreferences.getInstance(),
        connect: nowhere,
      );
      addTearDown(world.dispose);
      for (final (session, still, opens) in [
        (null, true, false),
        (FakeSession(owner: false), true, false),
        (FakeSession(), true, true),
        (FakeSession(), false, true),
      ]) {
        if (!still) {
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        }
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: Scaffold(
              body: Align(
                child: RulerDoor(
                  session: () => session,
                  world: world,
                  find: (_) async => const [],
                  hear: () async => null,
                  onTry: (_, _) {},
                  child: const Brand(),
                ),
              ),
            ),
          ),
        );
        await hold(
          tester,
          find.byType(Brand),
          const Duration(milliseconds: 500),
        );
        expect(find.byType(ThroneRoom), findsNothing);
        await hold(tester, find.byType(Brand), const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 1));
        expect(
          find.byType(ThroneRoom),
          opens ? findsOneWidget : findsNothing,
          reason: '${session?.owner}',
        );
        expect(tester.takeException(), isNull);
        if (opens) {
          await tester.pageBack();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(ThroneRoom), findsNothing);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
