// Accessibility of the main screens, built from the website fixture. On every
// device each tappable thing has a name for screen readers and the decorative
// kanji and seal are left out of what they say. Phones also lay out at 1.3x
// system text with touch targets of at least 48 x 48. Text over a picture
// must read when that picture is white, and Tab must walk a computer's pages
// in reading order.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/desktop/player_bar.dart';
import 'package:otakase/main.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/first_start.dart';
import 'package:otakase/ui/movies_pages.dart';
import 'package:otakase/ui/phone_player.dart';

import 'goldens/screens_golden_test.dart'
    show Device, reach, screens, settle, sizes;
import 'household.dart';
import 'site_fixture.dart';

// A kanji accent: one or two kanji standing alone on a line of a label.
final kanjiOnly = RegExp(r'(^|\n)[\u3040-\u30ff\u4e00-\u9fff]{1,2}(\n|$)');

Future<void> check(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  // Kanji accents are decorative.
  expect(find.bySemanticsLabel(kanjiOnly), findsNothing);
}

void phoneView(WidgetTester tester, {bool landscape = false}) {
  setUpView(tester, landscape ? const Size(915, 412) : const Size(412, 915));
  if (!landscape) {
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.resetPadding);
  }
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Every text on screen reads against the pixels right beside it: 4.5 to 1,
/// 3 to 1 for icons and large text. Flutter's own guideline takes the two
/// commonest colours of a box, which a shade fading over a picture defeats.
/// A star or a snowflake beside a word covers no more than [specks] of its
/// edge. Words that go under [bar] don't count.
Future<void> expectReadable(
  WidgetTester tester, {
  double specks = 0,
  Finder? bar,
}) async {
  final root = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('site-render')),
  );
  final (image, pixels) = (await tester.runAsync(() async {
    final image = await root.toImage();
    return (image, (await image.toByteData())!);
  }))!;
  final faint = <String>[];
  final under = bar == null ? Rect.zero : tester.getRect(bar).inflate(16);
  final onBar = {
    if (bar != null)
      ...find.descendant(of: bar, matching: find.byType(RichText)).evaluate(),
  };
  for (final e in find.byType(RichText).hitTestable().evaluate()) {
    final text = e.renderObject! as RenderParagraph;
    TextStyle? style;
    text.text.visitChildren((span) {
      style = (text.text.style ?? const TextStyle()).merge(span.style);
      return style?.color == null;
    });
    final color = style?.color;
    var box = MatrixUtils.transformRect(
      text.getTransformTo(root),
      Offset.zero & text.size,
    );
    // What scrolled out of its list lies under something else there.
    for (
      RenderObject? above = text.parent;
      above != null;
      above = above.parent
    ) {
      if (above is RenderViewportBase && above.hasSize) {
        box = box.intersect(
          MatrixUtils.transformRect(
            above.getTransformTo(root),
            Offset.zero & above.size,
          ),
        );
      }
      if (above == root) break;
    }
    if (color == null || text.size.isEmpty) continue;
    if (box.overlaps(under) && !onBar.contains(e)) continue;
    final large =
        style!.fontSize! >= 24 ||
        (style!.fontFamily ?? '').contains('Lucide') ||
        style!.fontSize! >= 18.66 && style!.fontWeight!.value >= 700;
    final own = color.computeLuminance() + .05;
    final beside = <double>[];
    for (final x in [box.left - 2, box.right + 2]) {
      for (var y = box.top; y < box.bottom; y++) {
        if (x < 0 || y < 0 || x >= image.width || y >= image.height) continue;
        final at = (y.toInt() * image.width + x.toInt()) * 4;
        final ground =
            Color.fromARGB(
              255,
              pixels.getUint8(at),
              pixels.getUint8(at + 1),
              pixels.getUint8(at + 2),
            ).computeLuminance() +
            .05;
        beside.add(math.max(own, ground) / math.min(own, ground));
      }
    }
    if (beside.isEmpty) continue;
    final worst = (beside..sort())[(beside.length * specks).floor()];
    if (worst < (large ? 3 : 4.5)) {
      faint.add('${text.text.toPlainText()}: ${worst.toStringAsFixed(2)}');
    }
  }
  image.dispose();
  expect(faint, isEmpty);
}

/// The hardest picture to read light text on.
Future<ui.Image> whitePicture() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(Colors.white, BlendMode.src);
  return recorder.endRecording().toImage(60, 40);
}

void main() {
  readShows();
  final main = shows.first;
  late ui.Image white;
  setUpAll(() async {
    await loadArt();
    white = await whitePicture();
  });

  for (final screen in screens) {
    testWidgets('phone $screen is accessible at 1.3x text', (tester) async {
      phoneView(tester);
      final semantics = tester.ensureSemantics();
      final app = await services(main, signedIn: screen == 'lists');
      await tester.pumpWidget(art(OtakaseApp(services: app, isTV: false)));
      await settle(tester);
      await reach(tester, app, main, Device.phone, screen);
      await settle(tester);
      await check(tester);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final device in [Device.tv, Device.desktop]) {
    for (final screen in screens) {
      testWidgets('${device.name} $screen names every control', (tester) async {
        setUpView(tester, sizes[device]!, desktop: device == Device.desktop);
        final semantics = tester.ensureSemantics();
        final app = await services(main, signedIn: screen == 'lists');
        await tester.pumpWidget(art(OtakaseApp(services: app, isTV: true)));
        await settle(tester);
        await reach(tester, app, main, device, screen);
        await settle(tester);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(find.bySemanticsLabel(kanjiOnly), findsNothing);
        semantics.dispose();
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  for (final (step, adding) in [
    for (final step in SetupStep.values) (step, false),
    (SetupStep.signIn, true),
  ]) {
    final page = '${step.name}${adding ? ', one more profile' : ''}';
    testWidgets('phone first start is accessible at 1.3x text: $page', (
      tester,
    ) async {
      phoneView(tester);
      final semantics = tester.ensureSemantics();
      final m = await showSetup(tester, step, isTV: false, adding: adding);
      await check(tester);
      // The kanji on a new book is a faint picture.
      if (!adding) await expectReadable(tester);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      await m.close();
    });
    for (final device in [Device.tv, Device.desktop]) {
      testWidgets('${device.name} first start names every control: $page', (
        tester,
      ) async {
        setUpView(tester, sizes[device]!, desktop: device == Device.desktop);
        final semantics = tester.ensureSemantics();
        final m = await showSetup(tester, step, isTV: true, adding: adding);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(find.bySemanticsLabel(kanjiOnly), findsNothing);
        await expectReadable(tester);
        semantics.dispose();
        await tester.pumpWidget(const SizedBox());
        await m.close();
      });
    }
  }

  for (final device in Device.values) {
    testWidgets('${device.name} tour reads well and names every control', (
      tester,
    ) async {
      setUpView(tester, sizes[device]!, desktop: device == Device.desktop);
      final semantics = tester.ensureSemantics();
      final app = await services(main);
      await app.store.set('Tour', true);
      await tester.pumpWidget(
        art(OtakaseApp(services: app, isTV: device != Device.phone)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      for (var note = 1; note <= 4; note++) {
        await settle(tester);
        expect(find.text('$note of 4'), findsOneWidget);
        await check(tester);
        await expectReadable(tester);
        if (note == 4) break;
        device == Device.tv
            ? await tester.sendKeyEvent(LogicalKeyboardKey.select)
            : await tester.tap(find.byKey(const Key('note-next')));
      }
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  }

  /// The player's controls as each device draws them, over [picture].
  Widget controls(Device device, Color picture) {
    const position = Duration(minutes: 1, seconds: 12);
    const duration = Duration(minutes: 24);
    void nothing([Object? _]) {}
    final bar = device == Device.desktop
        ? DesktopPlayerBar(
            title: main.title,
            subtitle: 'Ep $resumeAt · SUB',
            centerLabel: 'Episode $resumeAt',
            position: position,
            duration: duration,
            buffered: const Duration(minutes: 4),
            playing: true,
            buffering: false,
            silent: false,
            fullscreen: false,
            trackLabel: 'SUB',
            stripes: const [SkipSpan('op', 40, 130)],
            onBack: nothing,
            onPlayPause: nothing,
            onSeekBy: nothing,
            onSeekStart: nothing,
            onSeekChanged: nothing,
            onSeekEnd: nothing,
            onNext: nothing,
            onMute: nothing,
            onTracks: nothing,
            onQuality: nothing,
            onFullscreen: nothing,
          )
        : PhonePlayerControls(
            isTV: device == Device.tv,
            title: main.title,
            subtitle: 'Episode $resumeAt · sub',
            position: position,
            duration: duration,
            spans: const [SkipSpan('op', 40, 130)],
            playing: true,
            buffering: false,
            onBack: nothing,
            onPlayPause: nothing,
            onSeekBy: nothing,
            onSeekStart: nothing,
            onSeekChanged: nothing,
            onSeekEnd: nothing,
            topActions: const [],
            actions: const [],
          );
    // A phone draws the player at its own size, without the TV canvas.
    return art(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: picture,
          body: device == Device.phone ? bar : TVViewport(child: bar),
        ),
      ),
    );
  }

  for (final device in Device.values) {
    testWidgets('${device.name} player text reads on a white picture', (
      tester,
    ) async {
      setUpView(
        tester,
        device == Device.phone ? const Size(915, 412) : sizes[device]!,
        desktop: device == Device.desktop,
      );
      await tester.pumpWidget(controls(device, Colors.white));
      await settle(tester);
      await expectReadable(tester);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final device in Device.values) {
    testWidgets('${device.name} film page text reads on white art', (
      tester,
    ) async {
      setUpView(tester, sizes[device]!, desktop: device == Device.desktop);
      final app = await services(main);
      const film = MediaTitle(
        kind: 'movie',
        trakt: 1,
        title: 'A film with a name that takes two lines of the page',
        year: 2001,
        runtime: 125,
        overview: 'A girl wanders into a world of spirits.',
        fanart: 'https://fixture.invalid/art.jpg',
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('site-render'),
          child: ImageSources(
            provider: (_) => DecodedImage(white),
            child: OtakaseApp(services: app, isTV: device != Device.phone),
          ),
        ),
      );
      await settle(tester);
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(
              OtakaseRoute<void>(
                builder: (_) => TitlePage(
                  services: app,
                  title: film,
                  isTV: device != Device.phone,
                ),
              ),
            ),
      );
      await settle(tester);
      expect(find.text(film.title).hitTestable(), findsWidgets);
      await expectReadable(tester);
      await tester.pumpWidget(const SizedBox());
    });
  }

  group('Tab on a computer', () {
    /// What has the focus: its first words.
    String focused() {
      final words = <String>[];
      void visit(Element e) {
        if (e.widget case Text(:final data?)) words.add(data);
        e.visitChildren(visit);
      }

      visit(FocusManager.instance.primaryFocus!.context! as Element);
      return words.firstOrNull ?? '';
    }

    Future<List<String>> walk(WidgetTester tester, int steps) async {
      final trail = <String>[];
      for (var i = 0; i < steps; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        trail.add(focused());
      }
      return trail;
    }

    testWidgets('stops once at each top tab and gets back to them', (
      tester,
    ) async {
      setUpView(tester, sizes[Device.desktop]!, desktop: true);
      final app = await services(main);
      await tester.pumpWidget(art(OtakaseApp(services: app, isTV: true)));
      await settle(tester);
      await reach(tester, app, main, Device.desktop, 'search');
      final trail = await walk(tester, 60);
      final home = trail.indexOf('Home');
      expect(home, isNonNegative, reason: '$trail');
      expect(trail.sublist(home, home + 3), ['Home', 'Search', 'More']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('goes down the More list, then through the settings', (
      tester,
    ) async {
      setUpView(tester, sizes[Device.desktop]!, desktop: true);
      final app = await services(main);
      await tester.pumpWidget(art(OtakaseApp(services: app, isTV: true)));
      await settle(tester);
      await reach(tester, app, main, Device.desktop, 'more');
      final trail = await walk(tester, 20);
      expect(
        trail.indexOf('Hide episode spoilers'),
        greaterThan(trail.indexOf('Report a problem')),
        reason: '$trail',
      );
      expect(trail, contains('Report a problem'));
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('phone player is accessible at 1.3x text', (tester) async {
    phoneView(tester, landscape: true);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(controls(Device.phone, Colors.black));
    await settle(tester);
    await check(tester);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a screen reader can press an icon button', (tester) async {
    final semantics = tester.ensureSemantics();
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: AppButton(
            label: 'Play on',
            icon: Icons.cast,
            iconOnly: true,
            onPressed: () => pressed++,
          ),
        ),
      ),
    );
    final button = find.bySemanticsLabel('Play on');
    expect(
      tester.getSemantics(button),
      isSemantics(label: 'Play on', isButton: true, hasTapAction: true),
    );
    tester.semantics.tap(find.semantics.byLabel('Play on'));
    expect(pressed, 1);
    semantics.dispose();
  });

  testWidgets('a finger on the edge of a control presses it', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: FocusBox(
            onPressed: () => pressed++,
            child: const SizedBox(width: 34, height: 34),
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(FocusBox));
    expect(box.size, const Size(48, 48));
    await tester.tapAt(box.topLeft + const Offset(2, 2));
    expect(pressed, 1);
  });

  testWidgets('a text field keeps its name once something is typed', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FieldName(
            'Search anime',
            controller: text,
            child: TextField(
              controller: text,
              decoration: const InputDecoration(hintText: 'Search anime'),
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'frieren');
    await tester.pumpAndSettle();
    final field = tester.getSemantics(find.byType(EditableText));
    expect(field.label, 'Search anime');
    expect(field.value, 'frieren');
    semantics.dispose();
  });
}
