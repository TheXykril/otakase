// The book of a year as it is opened: from Home and More, page by page with a
// finger, a mouse or a remote, and its last page shared.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/your_year.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/gold_fire.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/your_year.dart';

import 'auth_test.dart' show MemoryTokens, account;
import 'search_test.dart' show codePoints;
import 'site_fixture.dart';
import 'year_fixture.dart';

const next = Key('year-next-page');

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pumpAndSettle();
}

void main() {
  readShows();
  setUpAll(() async {
    await loadArt();
    await MoltenGold.load();
  });
  setUp(() {
    final before = yearClock;
    yearClock = () => DateTime(2026, 12, 31, 20);
    addTearDown(() => yearClock = before);
  });

  Future<AppServices> open(
    WidgetTester tester, {
    Size size = const Size(412, 915),
    bool tv = false,
    bool desktop = false,
    double text = 1,
    bool watched = true,
    AuthService? auth,
  }) async {
    setUpView(tester, size, desktop: desktop);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final s = await services(shows.first, auth: auth);
    if (watched) await watchThrough2026(s);
    await tester.pumpWidget(
      art(
        AppLayout(
          isTV: tv || desktop,
          child: MaterialApp(
            theme: buildOtakaseTheme(isTV: tv || desktop),
            home: YourYearPage(services: s, isTV: tv || desktop),
          ),
        ),
      ),
    );
    await settle(tester);
    return s;
  }

  testWidgets('a phone turns the pages by button and by finger', (
    tester,
  ) async {
    final s = await open(tester);
    expect(find.text('Your year is written').hitTestable(), findsOneWidget);
    expect(s.store.integer(yearSeen), 0);
    await tester.tap(find.byKey(const Key('open-year')));
    await settle(tester);
    expect(s.store.integer(yearSeen), 2026);
    expect(find.text('episodes').hitTestable(), findsOneWidget);

    await tester.fling(find.text('episodes'), const Offset(-300, 0), 1200);
    await settle(tester);
    expect(
      find.text('What each month was about').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Longest night: 14 Mar'), findsOneWidget);

    await tester.fling(
      find.text('What each month was about'),
      const Offset(300, 0),
      1200,
    );
    await settle(tester);
    expect(find.text('episodes').hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('Page before'));
    await settle(tester);
    expect(find.byKey(const Key('open-year')), findsOneWidget);
  });

  testWidgets('the last page is saved and shared as a picture', (tester) async {
    await open(tester);
    final calls = <MethodCall>[];
    var saves = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('otakase/device'),
      (call) async {
        if (call.method == 'status') return {'use24Hour': true};
        calls.add(call);
        return call.method == 'savePicture' ? saves : null;
      },
    );
    await tester.tap(find.byKey(const Key('open-year')));
    await settle(tester);
    while (find.byKey(next).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(next));
      await settle(tester);
    }
    Future<void> press(String label) async {
      await tester.runAsync(() async {
        await tester.tap(find.text(label));
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await tester.pump();
    }

    await press('Share');
    await press('Save');
    expect([for (final c in calls) c.method], ['sharePicture', 'savePicture']);
    for (final call in calls) {
      expect(call.arguments['name'], 'otakase-2026.png');
      final png = call.arguments['png'] as Uint8List;
      // 460 x 756, three times as large.
      expect(
        [
          for (final at in [16, 20]) ByteData.sublistView(png).getUint32(at),
        ],
        [1380, 2268],
      );
    }
    expect(find.text('Saved in Pictures/Otakase'), findsOneWidget);
    saves = false;
    await press('Save');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('This Android can only share it'), findsOneWidget);
  });

  testWidgets('a TV is read with OK alone and hands the page to a phone', (
    tester,
  ) async {
    await open(tester, size: const Size(1280, 720), tv: true);
    var turns = 0;
    while (find.text('Close the book').evaluate().isEmpty && turns++ < 9) {
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await settle(tester);
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Get it on your phone'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.byKey(next), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, size, text, tv, desktop) in [
    ('narrow phone', const Size(360, 640), 1.0, false, false),
    ('phone at the largest text', const Size(360, 740), 2.0, false, false),
    ('phone on its side', const Size(780, 360), 1.0, false, false),
    ('TV', const Size(960, 540), 1.0, true, false),
    ('smallest window', const Size(960, 600), 1.5, false, true),
  ]) {
    testWidgets('every page fits: $name', (tester) async {
      await open(tester, size: size, text: text, tv: tv, desktop: desktop);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('open-year')));
      await settle(tester);
      expect(tester.takeException(), isNull);
      while (find.byKey(next).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(next));
        await settle(tester);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('without anything watched it says where the book comes from', (
    tester,
  ) async {
    final s = await open(tester, watched: false);
    expect(find.text('Nothing to write yet').hitTestable(), findsOneWidget);
    expect(find.text('Accounts'), findsOneWidget);
    // Home has nothing to lead to.
    expect(s.store.integer(yearSeen), 2026);
  });

  testWidgets('a tracker that does not answer can be asked again', (
    tester,
  ) async {
    final auth = AuthService(
      storage: MemoryTokens(),
      client: MockClient((_) async => http.Response('', 500)),
    );
    auth.accounts['AniList'] = account('AniList');
    final s = await open(tester, watched: false, auth: auth);
    expect(
      find.text('Your year could not be read').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('AniList did not answer.').hitTestable(), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(s.store.integer(yearSeen), 0);
  });

  testWidgets('Home leads to the book until it was opened', (tester) async {
    setUpView(tester, const Size(412, 915));
    final s = await services(shows.first);
    await watchThrough2026(s);
    await tester.pumpWidget(art(OtakaseApp(services: s, isTV: false)));
    await settle(tester);
    final strip = find.byKey(const Key('your-year'));
    await tester.scrollUntilVisible(
      strip,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await settle(tester);
    expect(find.text('Your 2026 is written'), findsOneWidget);
    await tester.tap(strip);
    await settle(tester);
    await tester.tap(find.byKey(const Key('open-year')));
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(strip, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('the kanji of the book are in the font that draws them', () async {
    final font = codePoints(
      await rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
    );
    for (final sign in '年夜休月火水木金土日任'.runes) {
      expect(font, contains(sign), reason: String.fromCharCode(sign));
    }
  });
}
