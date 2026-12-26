import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/lit_windows.dart';
import 'package:otakase/data/tv_remote.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/friend_code.dart';
import 'package:otakase/ui/lit_windows_page.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/window_art.dart';
import 'package:otakase/ui/your_window_page.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'lit_windows_test.dart'
    show TestStreet, dune, frieren, jonas, mio, person, ran;
import 'red_thread_page_test.dart' show button, settle, someone;
import 'search_test.dart' show codePoints;
import 'site_fixture.dart' show art, loadArt, readShows, setUpView, shows;

const phone = Size(412, 915), small = Size(360, 640), tv = Size(1280, 720);
const kai = Neighbour(id: 'kai', name: 'Kai', mark: '龍', color: 0xff3d8b76);

/// What the windows show, with a picture from the test's shelf.
Playing shown(Playing playing, [int i = 0]) => Playing(
  kind: playing.kind,
  id: playing.id,
  title: playing.title,
  episode: playing.episode,
  position: playing.position,
  duration: playing.duration,
  art: shows[i].banner.isNotEmpty ? shows[i].banner : shows[i].cover,
);

AppServices? here;

void testPage(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      await body(t);
      await t.pumpWidget(const SizedBox());
      here?.litWindows.dispose();
      here = null;
      await t.pump(const Duration(seconds: 20));
    });

/// The page of someone with [friends]; Mio and Jonas watch something.
Future<TestStreet> street(
  WidgetTester t, {
  List<Neighbour> friends = const [ran, mio, jonas],
  List<Neighbour> asks = const [],
  Size size = phone,
  bool isTV = false,
  bool desktop = false,
  bool signedIn = true,
  bool broken = false,
  double text = 1,
  String? code,
  Widget Function(AppServices services)? page,
}) async {
  setUpView(t, size, desktop: desktop);
  if (text != 1) {
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  final services = (await t.runAsync(
    () => someone(TVRemote(storage: MemoryTokens())),
  ))!;
  here = services;
  final s = TestStreet(services.litWindows)
    ..broken = broken
    ..friends.addAll(friends)
    ..asks.addAll(asks);
  s.lights['mio'] = (shown(frieren), s.now);
  s.lights['jonas'] = (shown(dune, 1), s.now);
  if (signedIn) s.connect();
  if (page != null && signedIn) await services.litWindows.refresh();
  await t.pumpWidget(
    art(
      AppLayout(
        isTV: isTV || desktop,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildOtakaseTheme(isTV: isTV || desktop),
          home: const Scaffold(body: Text('Home')),
        ),
      ),
    ),
  );
  Navigator.push(
    t.element(find.text('Home')),
    OtakaseRoute<void>(
      builder: (_) =>
          page?.call(services) ??
          LitWindowsPage(services: services, isTV: isTV || desktop, code: code),
    ),
  ).ignore();
  await settle(t);
  return s;
}

Finder window(String id) => find.byKey(ValueKey('window-$id'));

/// Scrolls the page until [what] can be tapped.
Future<void> reach(WidgetTester t, Finder what) async {
  await t.scrollUntilVisible(
    what,
    120,
    scrollable: find.byType(Scrollable).last,
  );
  await settle(t);
  await t.ensureVisible(what);
  await settle(t);
}

void main() {
  readShows();
  setUpAll(loadArt);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testPage('lit windows come first, and the first one is chosen', (t) async {
    final s = await street(t);
    expect(find.text('Your curtain is closed'), findsOneWidget);
    final order = [
      for (final id in ['mio', 'jonas', 'ran', 'new']) t.getTopLeft(window(id)),
    ];
    for (var i = 1; i < order.length; i++) {
      final a = order[i - 1], b = order[i];
      expect(a.dy < b.dy || a.dy == b.dy && a.dx < b.dx, isTrue);
    }
    expect(find.text('Mio is watching Frieren'), findsOneWidget);
    expect(find.text('Episode 12, 7 minutes in'), findsOneWidget);
    // Nobody moves to another window while one looks.
    final before = t.getTopLeft(window('mio'));
    s.lit(mio, null);
    await settle(t);
    expect(t.getTopLeft(window('mio')), before);
    expect(find.text('It is dark at Mio’s'), findsOneWidget);
    expect(find.byKey(const Key('sit-down')), findsNothing);
  });

  testPage('sits down with the chosen friend', (t) async {
    final s = await street(t);
    final started = <(Playing, int)>[];
    s.windows.start = (playing, at) async => started.add((playing, at));
    await t.tap(window('jonas'));
    await settle(t);
    expect(find.text('Jonas is watching Dune: Part Two'), findsOneWidget);
    await t.tap(button('sit-down'));
    await settle(t);
    expect(started.single.$1.title, 'Dune: Part Two');
    expect(started.single.$2, closeTo(3600, 5));
    expect(s.windows.seat!.host, isA<Neighbour>());
    s.windows.getUp();
  });

  testPage('knocks once, then waits a little', (t) async {
    final s = await street(t);
    await t.tap(button('knock'));
    await settle(t);
    expect(s.live.told('knock').single['id'], 'mio');
    expect(find.text('You knocked'), findsOneWidget);
    await t.tap(button('knock'), warnIfMissed: false);
    expect(s.live.told('knock'), hasLength(1));
    await t.pump(const Duration(seconds: 16));
    expect(find.text('Knock'), findsOneWidget);
    s.live.up = false;
    await t.tap(button('knock'));
    await settle(t);
    expect(
      find.text('You are offline. Try again in a moment.'),
      findsOneWidget,
    );
  });

  testPage('an empty street leads to the own code', (t) async {
    await street(t, friends: []);
    expect(find.text('Your street is still empty'), findsOneWidget);
    await t.tap(button('add-friend'));
    await settle(t);
    expect(find.text('Your window'), findsOneWidget);
    expect(find.text('Fox 4827'), findsOneWidget);
  });

  testPage('each page says its name once, in kanji the font has', (t) async {
    await street(t);
    final font = codePoints(
      (await t.runAsync(
        () => rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
      ))!,
    );
    void check(String name) {
      expect(find.text(name), findsOneWidget);
      for (final mark in t.widgetList<KanjiMark>(find.byType(KanjiMark))) {
        expect(font, contains(mark.kanji.runes.single), reason: mark.kanji);
      }
    }

    check('Lit windows');
    await reach(t, button('own-window'));
    await t.tap(button('own-window'));
    await settle(t);
    check('Your window');
    await reach(t, find.byKey(const ValueKey('person-ran')));
    check('On your street');
  });

  testPage('without an account it says what it needs', (t) async {
    await street(t, signedIn: false);
    expect(find.textContaining('need an Otakase account'), findsOneWidget);
    expect(find.byKey(const Key('windows-sign-in')), findsOneWidget);
  });

  testPage('a street that does not load can be asked again', (t) async {
    final s = await street(t, broken: true);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    s.broken = false;
    await t.tap(find.text('Retry'));
    await settle(t);
    expect(window('mio'), findsOneWidget);
  });

  testPage('someone who asks is let in', (t) async {
    final s = await street(t, asks: [kai]);
    expect(find.text('Kai wants to be your friend'), findsOneWidget);
    await t.tap(button('ask-yes'));
    await settle(t);
    expect(s.friends, contains(kai));
    expect(window('kai'), findsOneWidget);
    expect(find.text('Kai wants to be your friend'), findsNothing);
  });

  testPage('a link asks before it uses the code in it', (t) async {
    final s = await street(t, friends: [], code: '猫1111');
    expect(find.text('Ask Cat 1111 to be your friend?'), findsOneWidget);
    expect(s.waiting, isEmpty);
    await t.tap(find.text('Ask'));
    await settle(t);
    expect(s.waiting, [mio]);
    expect(find.textContaining('once they say yes'), findsOneWidget);
  });

  group('your window', () {
    Widget page(AppServices services) =>
        YourWindowPage(services: services, isTV: false);

    testPage('opens and closes the curtain', (t) async {
      final s = await street(t, page: page);
      expect(t.widget<CurtainWindow>(find.byType(CurtainWindow)).open, isFalse);
      await t.tap(find.byKey(const Key('curtain-open')));
      await settle(t);
      expect(s.open, isTrue);
      expect(t.widget<CurtainWindow>(find.byType(CurtainWindow)).open, isTrue);
      await t.tap(find.byKey(const Key('curtain-closed')));
      await settle(t);
      expect(s.open, isFalse);
    });

    testPage('types a code: kanji first, then four digits', (t) async {
      final s = await street(t, friends: [], page: page);
      await reach(t, button('type-code'));
      await t.tap(button('type-code'));
      await settle(t);
      Future<void> type(String mark, String digits) async {
        await t.tap(find.byKey(ValueKey('mark-$mark')));
        await settle(t);
        for (final digit in digits.split('')) {
          await t.tap(find.byKey(ValueKey('digit-$digit')));
          await settle(t);
        }
      }

      await type('猫', '9999');
      expect(find.text('Nobody has this code.'), findsOneWidget);
      // The kanji stays: only the digits are typed again.
      for (final digit in '1111'.split('')) {
        await t.tap(find.byKey(ValueKey('digit-$digit')));
        await settle(t);
      }
      expect(find.byType(FriendCodeDialog), findsNothing);
      expect(s.waiting, [mio]);
      await reach(t, find.byKey(const ValueKey('person-mio')));
      expect(find.text('Has not answered yet'), findsOneWidget);
    });

    testPage('takes a friend off only after asking', (t) async {
      final s = await street(t, friends: [mio], page: page);
      final off = find.descendant(
        of: find.byKey(const ValueKey('person-mio')),
        matching: find.byType(FocusBox),
      );
      await reach(t, off);
      await t.tap(off);
      await settle(t);
      expect(find.text('Take Mio off your street?'), findsOneWidget);
      await t.tap(find.text('Keep'));
      await settle(t);
      expect(s.friends, [mio]);
      await t.tap(off);
      await settle(t);
      await t.tap(find.text('Take off'));
      await settle(t);
      expect(s.friends, isEmpty);
    });

    testPage('gets a new code', (t) async {
      await street(t, page: page);
      await reach(t, button('new-code'));
      await t.tap(button('new-code'));
      await settle(t);
      await t.tap(find.text('New code').last);
      await settle(t);
      expect(find.text('Fox 1903'), findsOneWidget);
    });

    testPage('a computer copies the link and shows it as a QR code', (t) async {
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await street(
        t,
        size: const Size(1280, 800),
        desktop: true,
        page: (services) => YourWindowPage(services: services, isTV: true),
      );
      expect(find.byType(QrImageView), findsOneWidget);
      await t.tap(button('share-code'));
      await settle(t);
      expect(copied, contains('https://otakase.com/open/?friend=fox-4827'));
    });
  });

  testPage('a remote reaches every window and button', (t) async {
    final s = await street(t, size: tv, isTV: true, asks: [kai]);
    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await settle(t);
    }

    bool has(Finder what) => t
        .widgetList<Focus>(
          find.descendant(of: what, matching: find.byType(Focus)),
        )
        .any((f) => f.focusNode?.hasPrimaryFocus ?? false);
    bool on(Finder what) {
      final focused = FocusManager.instance.primaryFocus!.context!;
      var found = has(what);
      focused.visitAncestorElements((e) {
        found = found || e == what.evaluate().first;
        return !found;
      });
      return found;
    }

    expect(on(window('mio')), isTrue);
    await press(LogicalKeyboardKey.arrowRight);
    expect(on(window('jonas')), isTrue);
    expect(find.text('Jonas is watching Dune: Part Two'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowDown);
    expect(
      on(find.byKey(const Key('sit-down'))) ||
          on(find.byKey(const Key('knock'))),
      isTrue,
    );
    expect(find.text('Jonas is watching Dune: Part Two'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.arrowUp);
    expect(on(find.byKey(const Key('own-window'))), isTrue);
    expect(find.text('Kai wants to be your friend'), findsOneWidget);
    await press(LogicalKeyboardKey.select);
    expect(find.byType(YourWindowPage), findsOneWidget);
    expect(s.asks, [kai]);
  });

  for (final (name, size, isTV, desktop, text) in [
    ('a phone', phone, false, false, 1.0),
    ('a small phone', small, false, false, 1.0),
    ('a small phone, large text', small, false, false, 2.0),
    ('a TV', tv, true, false, 1.0),
    ('a TV, large text', tv, true, false, 1.3),
    ('a computer', const Size(1280, 800), false, true, 1.0),
    ('a small window', const Size(960, 600), false, true, 1.0),
  ]) {
    testPage('every page fits $name', (t) async {
      final wide = isTV || desktop;
      final s = await street(
        t,
        size: size,
        isTV: isTV,
        desktop: desktop,
        text: text,
        asks: [kai],
      );
      expect(t.takeException(), isNull);
      await reach(t, button('own-window'));
      await t.tap(button('own-window'));
      await settle(t);
      expect(find.byType(YourWindowPage), findsOneWidget);
      expect(t.takeException(), isNull);
      await reach(t, button('type-code'));
      await t.tap(button('type-code'));
      await settle(t);
      expect(t.takeException(), isNull);
      await reach(t, find.byKey(const ValueKey('mark-桜')));
      await t.tap(find.byKey(const ValueKey('mark-桜')));
      await settle(t);
      expect(find.byKey(const ValueKey('digit-0')), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(wide, isTV || desktop);
      s.hear({'t': 'windows', 'profile': '1', 'friend': person(kai)});
      await settle(t);
    });
  }
}
