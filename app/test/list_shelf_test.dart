import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/desktop/desktop_core.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/list_shelf.dart';
import 'package:otakase/ui/whole_list_page.dart';

import 'tv_focus_test.dart' show key;
import 'tv_navigation_audit_test.dart' show focusedWithin;

/// The spine of the list called [name] on the shelf.
Finder spine(String name) => find.byWidgetPredicate(
  (w) => w is FocusBox && (w.semanticLabel ?? '').startsWith('$name, '),
  description: 'the $name spine',
);

/// The list called [name] in the open menu.
Finder menuEntry(String name) => find.descendant(
  of: find.byType(PopupMenuItem<int>),
  matching: find.text(name),
);

ShelfList list(String status, int count) => ShelfList(status, [
  for (var i = 0; i < count; i++)
    ShelfTitle(Anime(id: status.hashCode + i, title: '$status story $i')),
]);

Finder cover(ShelfList l, int i) =>
    find.byKey(ValueKey('mine-${l.status}-${l.titles[i].anime.key}'));

void main() {
  Future<({List<String> picked, List<Anime> opened})> pump(
    WidgetTester tester,
    List<ShelfList> lists, {
    bool tv = false,
    String start = '',
  }) async {
    tester.view.physicalSize = tv
        ? const Size(1600, 900)
        : const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final picked = <String>[], opened = <Anime>[];
    await tester.pumpWidget(
      AppLayout(
        isTV: tv,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: ListView(
              children: [
                ListShelf(
                  id: 'mine',
                  lists: lists,
                  isTV: tv,
                  onOpen: opened.add,
                  onPicked: picked.add,
                  start: start,
                  autofocus: tv,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (picked: picked, opened: opened);
  }

  final planning = list('PLANNING', 14),
      paused = list('PAUSED', 2),
      completed = list('COMPLETED', 1);

  testWidgets('a spine opens a menu beside it that jumps to another list', (
    tester,
  ) async {
    final shelf = await pump(tester, [planning, paused, completed]);
    expect(cover(planning, 0).hitTestable(), findsOneWidget);
    await tester.tap(spine('Planning'));
    await tester.pumpAndSettle();
    final at = tester.getRect(spine('Planning'));
    final first = tester.getRect(find.byType(PopupMenuItem<int>).first);
    expect(first.left, greaterThan(at.right));
    expect(first.top, inInclusiveRange(at.top, at.top + 20));
    for (final l in [planning, paused, completed]) {
      expect(menuEntry(l.name), findsOneWidget);
    }
    await tester.tap(menuEntry('Completed'));
    await tester.pumpAndSettle();
    expect(shelf.picked, ['COMPLETED']);
    expect(tester.getRect(spine('Completed')).left, closeTo(20, 1));
    expect(spine('Planning').hitTestable(), findsNothing);
    await tester.tap(cover(completed, 0));
    expect(shelf.opened, [completed.titles.first.anime]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the spine of the list you are in stays at the left edge', (
    tester,
  ) async {
    await pump(tester, [planning, paused]);
    await tester.drag(find.byType(ListView).last, const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(cover(planning, 0).hitTestable(), findsNothing);
    expect(tester.getRect(spine('Planning')).left, closeTo(20, 1));
  });

  group('sliding the shelf', () {
    final row = find.byKey(const PageStorageKey('lists-mine'));

    testWidgets('a hard fling stops where the next list starts', (
      tester,
    ) async {
      await pump(tester, [planning, paused, completed]);
      await tester.drag(row, const Offset(-900, 0));
      await tester.pumpAndSettle();
      await tester.fling(row, const Offset(-200, 0), 8000);
      await tester.pumpAndSettle();
      expect(tester.getRect(spine('Paused')).left, closeTo(20, 1));
      await tester.fling(row, const Offset(-60, 0), 8000);
      await tester.pumpAndSettle();
      expect(tester.getRect(spine('Completed')).left, closeTo(20, 1));
      await tester.fling(row, const Offset(60, 0), 8000);
      await tester.pumpAndSettle();
      expect(tester.getRect(spine('Paused')).left, closeTo(20, 1));
    });

    testWidgets('a cover is never left half behind the spine', (tester) async {
      await pump(tester, [planning, paused]);
      final edge = tester.getRect(cover(planning, 0)).left;
      for (final by in [-50.0, -100.0, -230.0, 90.0]) {
        await tester.drag(row, Offset(by, 0));
        await tester.pumpAndSettle();
        final lefts = [
          for (final e in find.byType(PosterCard).evaluate())
            tester.getRect(find.byWidget(e.widget)).left,
        ];
        expect(lefts.any((x) => (x - edge).abs() < 1), isTrue, reason: '$by');
      }
    });

    testWidgets('a light flick goes one cover on', (tester) async {
      await pump(tester, [planning, paused]);
      final edge = tester.getRect(cover(planning, 0)).left;
      await tester.fling(row, const Offset(-50, 0), 500);
      await tester.pumpAndSettle();
      expect(tester.getRect(cover(planning, 1)).left, closeTo(edge, 1));
    });
  });

  testWidgets('a long list shows ten titles, and all of them on a page', (
    tester,
  ) async {
    await pump(tester, [planning, paused]);
    final all = find.byKey(const ValueKey('mine-PLANNING-all'));
    final row = find.descendant(
      of: find.byKey(const PageStorageKey('lists-mine')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(all, 200, scrollable: row);
    await tester.pumpAndSettle();
    expect(find.text('+4'), findsOneWidget);
    expect(cover(planning, 9), findsOneWidget);
    expect(cover(planning, 10), findsNothing);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(find.byType(WholeListPage), findsOneWidget);
    final page = tester.widget<WholeListPage>(find.byType(WholeListPage));
    expect(page.status, 'PLANNING');
    expect(page.lists.value, [planning, paused]);
  });

  testWidgets('the shelf opens at the list picked last time', (tester) async {
    await pump(tester, [planning, paused, completed], start: 'PAUSED');
    expect(tester.getRect(spine('Paused')).left, closeTo(20, 1));
    expect(cover(paused, 0).hitTestable(), findsOneWidget);
  });

  testWidgets('the TV remote walks the shelf and picks from the menu', (
    tester,
  ) async {
    final shelf = await pump(tester, [planning, paused, completed], tv: true);
    expect(focusedWithin(spine('Planning')), isTrue);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedWithin(cover(planning, 0)), isTrue);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedWithin(spine('Planning')), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(shelf.picked, ['PAUSED']);
    expect(focusedWithin(spine('Paused')), isTrue);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedWithin(cover(paused, 0)), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    expect(shelf.opened, [paused.titles.first.anime]);
  });

  testWidgets('on TV the list with the remote on it stands at the left edge', (
    tester,
  ) async {
    final watching = list('CURRENT', 9);
    await pump(tester, [list('PLANNING', 3), watching, completed], tv: true);
    double left(String name) => tester.getRect(spine(name)).left;
    for (var i = 0; i < 3; i++) {
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(left('Planning'), closeTo(48, 1));
    }
    expect(spine('Watching').hitTestable(), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedWithin(spine('Watching')), isTrue);
    for (var i = 0; i < 9; i++) {
      expect(left('Watching'), closeTo(48, 1));
      expect(spine('Planning').hitTestable(), findsNothing);
      await key(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(focusedWithin(cover(watching, 8)), isTrue);
    expect(left('Watching'), closeTo(48, 1));
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedWithin(cover(completed, 0)), isTrue);
    expect(left('Completed'), closeTo(48, 1));
    for (var i = 0; i < 12; i++) {
      await key(tester, LogicalKeyboardKey.arrowLeft);
    }
    expect(left('Planning'), closeTo(48, 1));
  });

  testWidgets('Tab never rests on a cover behind the spine', (tester) async {
    debugDesktopOverride = true;
    addTearDown(() => debugDesktopOverride = null);
    await pump(tester, [planning, paused], tv: true);
    Future<void> walk(int steps) async {
      for (var i = 0; i < steps; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final card = FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<PosterCard>();
        if (card == null) continue;
        final at = tester.getRect(find.byWidget(card));
        expect(
          at.left,
          greaterThan(tester.getRect(spine('Planning')).right),
          reason: card.anime.title,
        );
        expect(at.right, lessThanOrEqualTo(1600));
      }
    }

    await walk(10);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await walk(8);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  });

  testWidgets('a screen reader hears each spine as one button', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, [paused, completed]);
    expect(
      tester.getSemantics(spine('Paused')),
      isSemantics(
        label: 'Paused, 2 titles',
        hint: 'Choose a list',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(find.bySemanticsLabel('Completed, 1 title'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^[A-Z]$')), findsNothing);
    handle.dispose();
  });
}
