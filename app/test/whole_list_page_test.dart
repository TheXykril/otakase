import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/list_shelf.dart';
import 'package:otakase/ui/whole_list_page.dart';

import 'list_shelf_test.dart' show spine;
import 'tv_focus_test.dart' show key;
import 'tv_navigation_audit_test.dart' show focusedWithin;

ShelfTitle title(int id, String name, {double score = 0, int year = 0}) =>
    ShelfTitle(Anime(id: id, title: name, score: score, year: year));

final planning = ShelfList('PLANNING', [
  title(1, 'Mushishi', score: 86, year: 2005),
  title(2, 'baccano!', score: 82, year: 2007),
  title(3, 'Frieren', score: 91, year: 2023),
  for (var i = 10; i < 50; i++) title(i, 'Story $i'),
]);
final paused = ShelfList('PAUSED', [title(4, 'Monster')]);

Finder menuEntry(String name) => find.descendant(
  of: find.byType(PopupMenuItem<String>),
  matching: find.text(name),
);

Finder cover(int id) => find.byKey(ValueKey('whole-al:$id'));

void main() {
  Future<({List<Anime> opened, ValueNotifier<List<ShelfList>> lists})> pump(
    WidgetTester tester, {
    bool tv = false,
    double text = 1,
    Size? size,
  }) async {
    tester.view.physicalSize =
        size ?? (tv ? const Size(960, 540) : const Size(360, 740));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <Anime>[];
    final lists = ValueNotifier([planning, paused]);
    addTearDown(lists.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: AppLayout(isTV: tv, child: child!),
        ),
        home: WholeListPage(
          lists: lists,
          status: 'PLANNING',
          isTV: tv,
          onOpen: opened.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (opened: opened, lists: lists);
  }

  test('titles are found by any of their names and sorted', () {
    List<int> ids(String typed, String sort) => [
      for (final t in arranged(planning.titles.take(3).toList(), typed, sort))
        t.anime.id,
    ];
    expect(ids('', 'HOME'), [1, 2, 3]);
    expect(ids('', 'NAME'), [2, 3, 1]);
    expect(ids('', 'SCORE'), [3, 1, 2]);
    expect(ids('', 'NEWEST'), [3, 2, 1]);
    expect(ids(' FRIE ', 'HOME'), [3]);
    const other = Anime(id: 5, title: 'Frieren', titles: ['Sousou no Frieren']);
    expect(arranged([const ShelfTitle(other)], 'sousou', 'HOME'), hasLength(1));
  });

  testWidgets('a phone finds, opens and switches lists', (tester) async {
    final page = await pump(tester);
    await tester.tap(find.byTooltip('Find'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('list-search-field')), 'frie');
    await tester.pumpAndSettle();
    expect(find.byType(PosterCard), findsOneWidget);
    await tester.tap(cover(3));
    expect(page.opened.single.title, 'Frieren');
    await tester.enterText(find.byKey(const Key('list-search-field')), 'xyz');
    await tester.pumpAndSettle();
    expect(find.byType(EmptyState), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(spine('Planning'));
    await tester.pumpAndSettle();
    final entry = tester.getRect(menuEntry('Paused'));
    expect(entry.left, inInclusiveRange(20, 80));
    expect(entry.right, lessThan(360));
    expect(entry.top, greaterThan(tester.getRect(spine('Planning')).bottom));
    await tester.tap(menuEntry('Paused'));
    await tester.pumpAndSettle();
    expect(spine('Paused'), findsOneWidget);
    expect(cover(4), findsOneWidget);
    expect(cover(1), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the page follows when a title leaves the list', (tester) async {
    final page = await pump(tester);
    page.lists.value = [
      ShelfList('PLANNING', planning.titles.skip(1).toList()),
    ];
    await tester.pumpAndSettle();
    expect(cover(1), findsNothing);
    page.lists.value = [];
    await tester.pumpAndSettle();
    expect(find.byType(PosterCard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text fits on a small phone', (tester) async {
    await pump(tester, text: 1.6, size: const Size(320, 600));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back ends the search before it leaves the page', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Find'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('list-search-field')), 'frie');
    await tester.pumpAndSettle();
    expect(cover(1), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('list-search-field')), findsNothing);
    expect(cover(1), findsOneWidget);
  });

  testWidgets('a phone sorts by name', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('list-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A to Z'));
    await tester.pumpAndSettle();
    final first = tester.widget<PosterCard>(find.byType(PosterCard).first);
    expect(first.anime.title, 'baccano!');
  });

  testWidgets('the TV remote reaches the covers and all above them', (
    tester,
  ) async {
    final page = await pump(tester, tv: true);
    final finder = find.byKey(const Key('list-find'));
    expect(focusedWithin(cover(1)), isTrue);
    for (var i = 0; i < 12; i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
      final card = FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<PosterCard>()!;
      final at = tester.getRect(find.byWidget(card));
      expect(at.top, greaterThan(130), reason: card.anime.title);
      expect(at.bottom, lessThanOrEqualTo(564), reason: card.anime.title);
    }
    for (var i = 0; i < 20 && !focusedWithin(spine('Planning')); i++) {
      await key(tester, LogicalKeyboardKey.arrowUp);
    }
    expect(focusedWithin(spine('Planning')), isTrue);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedWithin(finder), isTrue);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedWithin(find.byKey(const Key('list-sort'))), isTrue);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.select);
    await tester.enterText(find.byKey(const Key('list-search-field')), 'frie');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedWithin(cover(3)), isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(focusedWithin(finder), isTrue);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.select);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(focusedWithin(spine('Paused')), isTrue);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(page.opened.single.title, 'Monster');
  });
}
