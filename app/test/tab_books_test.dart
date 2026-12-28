import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/desktop/desktop_core.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/hold_seam.dart';
import 'package:otakase/ui/screens_page.dart';
import 'package:otakase/ui/tab_books.dart';

import 'community_widget_test.dart' show communityApp;
import 'widget_test.dart' as fixture;

void main() {
  final books = find.byType(BookTile);
  final screens = find.byKey(const ValueKey('tab-book-tv'));

  testWidgets('holding More brings its books out of the tabs', (tester) async {
    await fixture.launch(tester, tv: false);
    expect(books, findsNothing);
    final hold = await tester.startGesture(tester.getCenter(find.text('MORE')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byKey(const Key('phone-bottom-bar')));
    final book = tester.getRect(screens);
    expect(book.bottom, lessThanOrEqualTo(bar.top));
    expect(book.right, closeTo(bar.right, 4));

    // Let go on the tab itself: they go back.
    await hold.up();
    await tester.pumpAndSettle();
    expect(books, findsNothing);

    // The same anywhere else, also after a finger was on a book.
    for (final end in [const Offset(40, 300), bar.centerLeft]) {
      final again = await tester.startGesture(
        tester.getCenter(find.text('MORE')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(books, findsNWidgets(2));
      await again.moveTo(tester.getCenter(screens));
      await tester.pump();
      await again.moveTo(end);
      await tester.pump();
      await again.up();
      await tester.pumpAndSettle();
      expect(books, findsNothing);
      expect(find.byType(ScreensPage), findsNothing);
    }

    // A finger that the system takes away leaves nothing behind.
    final taken = await tester.startGesture(
      tester.getCenter(find.text('MORE')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    await taken.cancel();
    await tester.pumpAndSettle();
    expect(books, findsNothing);

    // Opened without a finger they stay; a press beside them or Back closes
    // them, and nothing else.
    void open() => tester.state<TabBooksState>(find.byType(TabBooks)).open();
    open();
    await tester.pumpAndSettle();
    expect(books, findsNWidgets(2));
    await tester.tapAt(const Offset(40, 300));
    await tester.pumpAndSettle();
    expect(books, findsNothing);
    open();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(books, findsNothing);
    expect(find.textContaining('Press Back again'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one finger holds More, goes to a book and opens it', (
    tester,
  ) async {
    await fixture.launch(tester, tv: false);
    final hold = await tester.startGesture(tester.getCenter(find.text('MORE')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    await hold.moveTo(tester.getCenter(screens));
    await tester.pump();
    expect(tester.state<TabBooksState>(find.byType(TabBooks)).under, 'tv');
    await hold.up();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ScreensPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('what lights the dot on More has a dot itself', (tester) async {
    debugDesktopOverride = null;
    final s = await communityApp(tester, tv: false);
    await tester.pumpWidget(
      MaterialApp(home: AppShell(services: s, isTV: false)),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    bool dot(Finder of) => tester
        .widget<WaitingDot>(
          find.descendant(of: of, matching: find.byType(WaitingDot)),
        )
        .shown;
    Finder book(String id) => find.byKey(ValueKey('tab-book-$id'));
    final tab = find.byKey(const Key('more-dot'));
    void open() => tester.state<TabBooksState>(find.byType(TabBooks)).open();
    void close() => tester.state<TabBooksState>(find.byType(TabBooks)).close();

    expect(tab, findsNothing);
    open();
    await settle();
    expect(dot(book('notices')), isFalse);
    expect(book('windows'), findsNothing);
    close();

    s.litWindows
      ..asking = 1
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      ..notifyListeners();
    await settle();
    expect(tab, findsOneWidget);
    open();
    await settle();
    expect(dot(book('windows')), isTrue);
    expect(dot(book('notices')), isFalse);
    expect(dot(book('tv')), isFalse);
    close();
    await settle();

    await tester.tap(find.text('MORE'));
    await settle();
    final windows = find.byKey(const ValueKey('more-Lit windows'));
    await tester.scrollUntilVisible(
      windows,
      200,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('more-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(dot(windows), isTrue);
    expect(dot(find.byKey(const ValueKey('more-News'))), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('gold on More comes only while it is held', (tester) async {
    await fixture.launch(tester, tv: false);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    final seam = find.byType(HoldSeam);
    final more = find.text('MORE');
    expect(
      tester.getCenter(seam).dx,
      closeTo(tester.getCenter(more).dx, .5),
      reason: 'the gold lies in the middle over the word',
    );
    double gold() {
      var height = 0.0;
      // What does not match has drawn no gold.
      final pattern = paints
        ..something((method, arguments) {
          if (method != #drawPath) return false;
          height = (arguments.first as Path).getBounds().longestSide;
          return true;
        });
      (pattern as Matcher).matches(seam, {});
      return height;
    }

    expect(gold(), 0);
    final hold = await tester.startGesture(tester.getCenter(more));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(gold(), greaterThan(20));
    // Going away ends it, and nothing opens.
    await hold.moveBy(const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(gold(), 0);
    expect(books, findsNothing);
    await hold.up();

    final kept = await tester.startGesture(tester.getCenter(more));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(gold(), greaterThan(40), reason: 'closed while the books are out');
    await kept.up();
    await tester.pumpAndSettle();
    expect(gold(), 0);

    final tap = await tester.startGesture(tester.getCenter(more));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(gold(), 0, reason: 'it still can be a tap');
    }
    await tap.up();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(gold(), 0, reason: 'nothing comes after a tap');
    }
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
}
