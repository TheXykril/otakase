import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/hold_seam.dart';
import 'package:otakase/ui/screens_page.dart';
import 'package:otakase/ui/tab_books.dart';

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

    // Let go over the tab: they stay, and a press beside them closes them.
    await hold.up();
    await tester.pumpAndSettle();
    expect(books, findsNWidgets(2));
    await tester.tapAt(const Offset(40, 300));
    await tester.pumpAndSettle();
    expect(books, findsNothing);

    // Back closes them too, and nothing else.
    await tester.longPress(find.text('MORE'));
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

  testWidgets('gold on More runs with the finger and back', (tester) async {
    await fixture.launch(tester, tv: false);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    addTearDown(
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await tester.pump();
    final seam = find.byType(HoldSeam);
    final more = find.text('MORE');
    expect(
      tester.getCenter(seam).dx,
      closeTo(tester.getCenter(more).dx, .5),
      reason: 'the gold lies in the middle over the word',
    );
    double gold() {
      var width = 0.0;
      expect(
        seam,
        paints..something((method, arguments) {
          if (method != #drawPath) return false;
          width = (arguments.first as Path).getBounds().height;
          return true;
        }),
      );
      return width;
    }

    expect(gold(), 0, reason: 'a short straight line');
    final hold = await tester.startGesture(tester.getCenter(more));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(gold(), greaterThan(20));
    // Going away ends it, and nothing opens.
    await hold.moveBy(const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(gold(), 0);
    expect(books, findsNothing);
    await hold.up();

    await tester.longPress(more);
    await tester.pumpAndSettle();
    expect(gold(), greaterThan(40), reason: 'closed while the books are out');
    await tester.tapAt(const Offset(40, 300));
    await tester.pumpAndSettle();
    expect(gold(), 0);
    await tester.pumpWidget(const SizedBox());
  });
}
