import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/profiles.dart';
import 'package:otakase/main.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/gold.dart';
import 'package:otakase/ui/paper_seal.dart';
import 'package:otakase/ui/profile_chooser.dart';
import 'package:otakase/ui/profiles_page.dart';

import 'accessibility_test.dart' as a11y;
import 'auth_test.dart' show MemoryTokens;
import 'goldens/screens_golden_test.dart' show Device, sizes;
import 'household.dart';
import 'site_fixture.dart';

Finder book(int id) => find.byKey(ValueKey('profile-$id'));

Future<ProfileManager> show(
  WidgetTester tester,
  Device device, {
  int people = 4,
  Size? size,
  bool ruler = false,
}) async {
  setUpView(tester, size ?? sizes[device]!, desktop: device == Device.desktop);
  final m = await household(
    isTV: device != Device.phone,
    people: people,
    ruler: ruler,
  );
  await tester.pumpWidget(art(ProfileHost(manager: m)));
  await tester.pumpAndSettle();
  return m;
}

Future<void> leave(WidgetTester tester, ProfileManager m) async {
  await tester.pumpWidget(const SizedBox());
  await m.close();
}

bool focused(WidgetTester tester, Finder control) {
  final node = FocusManager.instance.primaryFocus!.context!;
  var found = false;
  node.visitAncestorElements((e) {
    found = e == tester.element(control);
    return !found;
  });
  return found;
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
    ('smallest window', Device.desktop, const Size(960, 600), 1.0),
    ('smallest window at 1.5x text', Device.desktop, const Size(960, 600), 1.5),
    ('launcher', Device.desktop, const Size(480, 360), 1.0),
  ]) {
    testWidgets('one to eight books fit: $name', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (var people = 1; people <= maxProfiles; people++) {
        final m = await show(tester, device, people: people, size: size);
        expect(tester.takeException(), isNull, reason: '$people people');
        for (var i = 1; i <= people; i++) {
          final box = tester.getRect(book(i));
          expect(box.left, greaterThanOrEqualTo(0), reason: '$i of $people');
          expect(box.right, lessThanOrEqualTo(size.width));
        }
        await leave(tester, m);
      }
    });
  }

  testWidgets('a locked profile does not say what it watches', (tester) async {
    for (final device in Device.values) {
      final m = await show(tester, device);
      final semantics = tester.ensureSemantics();
      expect(find.text(shows[1].title), findsWidgets);
      expect(find.text(shows[2].title), findsNothing);
      expect(find.text('Locked'), findsOneWidget);
      expect(tester.getSemantics(book(3)).label, 'Dad, locked');
      expect(
        tester.getSemantics(book(1)).label,
        'Mika, last watched ${shows.first.title}, Ep 03 · 17 min left',
      );
      semantics.dispose();
      await leave(tester, m);
    }
  });

  testWidgets('only the owner has a golden book', (tester) async {
    Finder gold(int id) =>
        find.descendant(of: book(id), matching: find.byType(GoldCloth));
    for (final device in Device.values) {
      final owner = await show(tester, device, ruler: true);
      expect(gold(1), findsWidgets);
      for (final other in [2, 3, 4]) {
        expect(gold(other), findsNothing, reason: 'book $other');
      }
      await leave(tester, owner);
      final anyone = await show(tester, device);
      expect(find.byType(GoldCloth), findsNothing);
      await leave(tester, anyone);
    }
  });

  testWidgets('the owner picks between gold and a colour', (tester) async {
    Finder gold() =>
        find.descendant(of: book(1), matching: find.byType(GoldCloth));
    Future<void> pick(ProfileManager m, Finder colour) async {
      await tester.tap(find.text('Edit profiles'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('edit-profile-1')));
      await tester.pumpAndSettle();
      await tester.tap(colour);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppBackButton));
      await tester.pumpAndSettle();
    }

    final swatch = find.byKey(const Key('colour-gold'));
    final m = await show(tester, Device.phone, ruler: true);
    expect(gold(), findsWidgets);
    await pick(m, find.bySemanticsLabel('Profile colour 2'));
    expect(m.profile('1').color, profileColors[1]);
    expect(gold(), findsNothing);
    expect(Profile.fromJson(m.profile('1').toJson()).plain, isTrue);
    await pick(m, swatch);
    expect(gold(), findsWidgets);
    await leave(tester, m);

    final anyone = await show(tester, Device.phone);
    await tester.tap(find.text('Edit profiles'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-profile-1')));
    await tester.pumpAndSettle();
    expect(swatch, findsNothing);
    await leave(tester, anyone);
  });

  testWidgets('a golden book is locked like any other', (tester) async {
    for (final device in Device.values) {
      final m = await show(tester, device, people: 1, ruler: true);
      expect(
        find.descendant(of: book(1), matching: find.byType(PaperSeal)),
        findsWidgets,
      );
      await tester.tap(book(1));
      await tester.pumpAndSettle();
      expect(find.byType(GoldCloth), findsWidgets);
      expect(tester.takeException(), isNull);
      await leave(tester, m);
    }
  });

  testWidgets('a locked book is as wide as an open one on a phone', (
    tester,
  ) async {
    double wide() => tester.getSize(book(1)).width;
    final locked = await show(tester, Device.phone, people: 1);
    final width = wide();
    await leave(tester, locked);
    final open = await show(tester, Device.phone);
    expect(width, wide());
    await leave(tester, open);
  });

  testWidgets('the TV remote opens one cover at a time', (tester) async {
    final m = await show(tester, Device.tv);
    double wide(int id) => tester.getSize(book(id)).width;
    expect(focused(tester, book(1)), isTrue);
    expect(wide(1), greaterThan(wide(2) * 2));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focused(tester, book(2)), isTrue);
    expect(wide(2), greaterThan(wide(1) * 2));
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    }
    await tester.pumpAndSettle();
    expect(focused(tester, find.byKey(const Key('edit-profiles'))), isTrue);
    // The last cover stays open while the button has focus.
    expect(wide(1), greaterThan(wide(2) * 2));
    await leave(tester, m);
  });

  testWidgets('the button is in reach of the remote with eight people', (
    tester,
  ) async {
    final m = await show(tester, Device.tv, people: 8);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(focused(tester, find.byKey(const Key('edit-profiles'))), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused(tester, find.byKey(const Key('edit-profiles'))), isFalse);
    await leave(tester, m);
  });

  testWidgets('the mouse opens the book it is over', (tester) async {
    final m = await show(tester, Device.desktop);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(book(4)));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(book(4)).width,
      greaterThan(tester.getSize(book(1)).width * 2),
    );
    await leave(tester, m);
  });

  for (final device in Device.values) {
    testWidgets('the picked book waits in gold in the app: ${device.name}', (
      tester,
    ) async {
      final m = await show(tester, device);
      await m.switchTo('1');
      await tester.pumpAndSettle();
      unawaited(
        Navigator.of(tester.element(find.byType(AppShell))).push(
          OtakaseRoute<void>(
            builder: (_) => ProfilesChooser(manager: m, canGoBack: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      bool lit(int id) => tester
          .widget<GoldFrame>(
            find
                .descendant(of: book(id), matching: find.byType(GoldFrame))
                .first,
          )
          .lit;
      expect(lit(2), isFalse);
      final slow = Completer<void>();
      (m.tokens as MemoryTokens).ready = slow.future;
      await tester.tap(book(2));
      await tester.pumpAndSettle();
      expect(m.busy, isTrue);
      expect([lit(1), lit(2), lit(3)], [false, true, false]);
      // Nothing else on the page answers until it is there.
      await tester.tap(find.byKey(const Key('edit-profiles')));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text("Who's watching?"), findsOneWidget);
      expect(find.byType(PageSkeleton), findsNothing);
      slow.complete();
      await tester.pumpAndSettle();
      expect(m.activeId, '2');
      expect(find.byType(AppShell), findsOneWidget);
      expect(find.text("Who's watching?"), findsNothing);
      expect(tester.takeException(), isNull);
      await leave(tester, m);
    });
  }

  testWidgets('profiles are edited before anyone is chosen', (tester) async {
    final m = await show(tester, Device.phone);
    await tester.tap(find.text('Edit profiles'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilesPage), findsOneWidget);
    // The way back is the chooser itself.
    expect(find.text('Switch profile'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('edit-profile-1')));
    await tester.pumpAndSettle();
    expect(find.text('Kanji: Fox'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('mark-龍')));
    await tester.tap(find.byKey(const ValueKey('mark-龍')));
    await tester.pumpAndSettle();
    expect(find.text('Kanji: Dragon'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(m.profile('1').mark, '龍');
    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();
    expect(find.text("Who's watching?"), findsOneWidget);
    expect(find.text('龍'), findsWidgets);
    // A locked profile asks for its code first.
    await tester.tap(find.text('Edit profiles'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('manage-profile-3')));
    await tester.tap(find.byKey(const ValueKey('manage-profile-3')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('edit-profile-3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-profile-3')));
    await tester.pumpAndSettle();
    expect(find.text("Dad's code"), findsOneWidget);
    await leave(tester, m);
  });

  for (final device in Device.values) {
    testWidgets('${device.name} is accessible', (tester) async {
      if (device == Device.phone) {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final semantics = tester.ensureSemantics();
      final m = await show(tester, device);
      if (device == Device.phone) {
        await a11y.check(tester);
      } else {
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(find.bySemanticsLabel(a11y.kanjiOnly), findsNothing);
      }
      semantics.dispose();
      await leave(tester, m);
    });

    testWidgets('${device.name} text reads on a white cover', (tester) async {
      setUpView(tester, sizes[device]!, desktop: device == Device.desktop);
      final white = await a11y.whitePicture();
      final m = await household(isTV: device != Device.phone);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('site-render'),
          child: ImageSources(
            provider: (_) => DecodedImage(white),
            child: ProfileHost(manager: m),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await a11y.expectReadable(tester);
      await leave(tester, m);
    });
  }
}
