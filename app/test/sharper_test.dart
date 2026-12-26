import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/account_sync.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/host.dart';
import 'package:otakase/player/sharper.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/settings.dart';
import 'package:otakase/ui/sharper_compare.dart';
import 'package:otakase/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'site_fixture.dart' show setUpView;

void main() {
  const hd = Size(1920, 1080);

  test('a small copy is drawn as large as the screen, in even numbers', () {
    Size? small(double w, double h, [Size screen = hd]) =>
        sharperSize(Size(w, h), screen, SharperMode.small);
    expect(small(1280, 720), hd);
    // A phone held upright still plays across its long side.
    expect(small(1280, 720, const Size(1080, 2400)), hd);
    expect(small(640, 360, const Size(3840, 2160)), hd);
    final film = small(853, 480)!;
    expect(film.width.remainder(2) + film.height.remainder(2), 0);
    expect(film.aspectRatio, closeTo(853 / 480, .01));
  });

  test('a copy with no room to grow is left alone unless asked', () {
    expect(sharperSize(hd, hd, SharperMode.small), isNull);
    expect(sharperSize(const Size(1620, 912), hd, SharperMode.small), isNull);
    expect(sharperSize(hd, hd, SharperMode.always), hd);
    expect(sharperSize(const Size(640, 360), hd, SharperMode.off), isNull);
    expect(sharperSize(Size.zero, hd, SharperMode.always), isNull);
  });

  test('a device that was too slow gets less, for that size and larger', () {
    SharperStrength? at(Map<String, Object?> limits, int pixels) =>
        sharperStrength(limits, pixels, from: SharperStrength.best);
    const p480 = 854 * 480, p720 = 1280 * 720;
    expect(at({}, p720), SharperStrength.best);
    expect(at({'best': p720}, p720), SharperStrength.strong);
    expect(at({'best': p720}, p480), SharperStrength.best);
    expect(at({'best': p480, 'strong': p720}, p720), SharperStrength.light);
    expect(at({'best': p480, 'strong': p480, 'light': p720}, p720), isNull);
    expect(
      sharperStrength({}, p720, from: SharperStrength.light),
      SharperStrength.light,
    );
  });

  test('too many late pictures are slow, a hidden window is not', () {
    SharperPace of(int late) =>
        sharperPace(late, const Duration(seconds: 4), 25);
    expect(of(3), SharperPace.fine);
    expect(of(20), SharperPace.slow);
    expect(of(60), SharperPace.stuck);
    expect(of(100), SharperPace.fine);
  });

  test('every strength has its files, with their licence', () {
    for (final part in {
      for (final strength in SharperStrength.values) ...strength.parts,
    }) {
      final text = File('assets/shaders/Anime4K_$part.glsl').readAsStringSync();
      expect(text, startsWith('// MIT License'), reason: part);
      expect(text, contains('//!HOOK MAIN'), reason: part);
      // Emulated Android 11 returned garbage for one, and faces lost their lines.
      expect(
        text,
        isNot(contains('[i0.')),
        reason: 'a computed index in $part',
      );
    }
  });

  test('what a device keeps up with stays on it', () {
    expect(
      deviceOnlySettings,
      containsAll(['SharperPicture', 'SharperLimits', 'SharperOffered']),
    );
  });

  test('anime and cartoons are drawn, films are not', () {
    MediaTitle of(List<String> genres) => MediaTitle(
      kind: 'movie',
      trakt: 1,
      title: 'Title',
      year: 2020,
      genres: genres,
    );
    expect(of(['anime']).isDrawn, isTrue);
    expect(of(['family', 'animation']).isDrawn, isTrue);
    expect(of(['family']).isDrawn, isFalse);
  });

  test('X11 is told from Wayland', () {
    final before = Host.debugEnvironment;
    addTearDown(() => Host.debugEnvironment = before);
    bool under(Map<String, String> env) {
      Host.debugEnvironment = env;
      return Host.x11;
    }

    expect(under({}), isFalse);
    expect(under({'DISPLAY': ':0'}), Platform.isLinux);
    expect(under({'DISPLAY': ':0', 'WAYLAND_DISPLAY': 'wayland-1'}), isFalse);
    expect(
      under({'WAYLAND_DISPLAY': 'wayland-1', 'GDK_BACKEND': 'x11'}),
      Platform.isLinux,
    );
  });

  test('turning it on again gives a slow device another try', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    expect(SharperMode.of(store), SharperMode.off);
    await store.set('SharperLimits', {'best': 5});
    await setSharper(store, SharperMode.small);
    expect(SharperMode.of(store), SharperMode.small);
    expect(store.value('SharperLimits'), isEmpty);
    expect(settingValue(store, 'SharperPicture'), 'Small copies');
  });

  group('comparing', () {
    late Uint8List still;
    setUpAll(() => still = File('assets/otakase.png').readAsBytesSync());

    Future<List<Object?>> open(
      WidgetTester tester, {
      required Size size,
      bool large = false,
      bool on = false,
      Uint8List? before,
      double text = 1,
    }) async {
      setUpView(tester, size);
      final said = <Object?>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildOtakaseTheme(isTV: large),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: AppLayout(isTV: large, child: child!),
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => said.add(
                await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SharperCompare(
                      picture: const ColoredBox(color: Color(0xff336699)),
                      shape: 16 / 9,
                      prepare: () async => before,
                      show: (sharper) async => said.add(sharper),
                      on: on,
                      isTV: large,
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      return said;
    }

    testWidgets('shows both halves and keeps the sharper one', (tester) async {
      final said = await open(
        tester,
        size: const Size(915, 412),
        before: still,
      );
      expect(find.byKey(const Key('sharper-before')), findsOneWidget);
      expect(find.text('Before'), findsOneWidget);
      expect(find.text('Sharper picture'), findsOneWidget);
      await tester.tap(find.text('Use it'));
      await tester.pumpAndSettle();
      expect(said, [true]);
    });

    testWidgets('can be left as it is, or turned off again', (tester) async {
      var said = await open(tester, size: const Size(915, 412), before: still);
      await tester.tap(find.text('Leave it'));
      await tester.pumpAndSettle();
      expect(said, [false]);
      await tester.pumpWidget(const SizedBox());
      said = await open(
        tester,
        size: const Size(915, 412),
        before: still,
        on: true,
      );
      expect(find.text('Keep it'), findsOneWidget);
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
      expect(said, [false]);
    });

    testWidgets('the line follows a finger and the arrow keys', (tester) async {
      await open(
        tester,
        size: const Size(1280, 800),
        large: true,
        before: still,
      );
      double line() => tester.getCenter(find.byType(Icon)).dx;
      expect(line(), 640);
      await tester.dragFrom(const Offset(640, 300), const Offset(-240, 0));
      await tester.pump();
      expect(line(), closeTo(400, 25));
      final at = line();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(line(), closeTo(at + 1280 * .02, .1));
    });

    testWidgets('without the picture as it was, holding shows it', (
      tester,
    ) async {
      final said = await open(tester, size: const Size(915, 412));
      expect(find.byKey(const Key('sharper-before')), findsNothing);
      expect(find.text('Hold the picture to see it as it was'), findsOneWidget);
      final finger = await tester.startGesture(const Offset(450, 150));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Before'), findsOneWidget);
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('Before'), findsNothing);
      expect(said, [false, true]);
    });

    for (final (name, size, text) in [
      ('a small phone held upright', const Size(360, 640), 1.0),
      ('a small phone on its side', const Size(640, 360), 1.0),
      ('large letters', const Size(360, 640), 2.0),
      ('large letters on its side', const Size(640, 360), 2.0),
    ]) {
      testWidgets('fits $name', (tester) async {
        await open(tester, size: size, before: still, text: text);
        final screen = Offset.zero & size;
        for (final label in ['Leave it', 'Use it', 'Before']) {
          final box = tester.getRect(find.text(label));
          expect(screen.expandToInclude(box), screen, reason: label);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('the note names the copy and opens the view', (tester) async {
    setUpView(tester, const Size(360, 640));
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SharperNote(quality: 480, isTV: false, onShow: () => opened++),
        ),
      ),
    );
    expect(
      find.text('This copy is 480p. Its lines can be sharper.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Show me'));
    expect(opened, 1);
  });
}
