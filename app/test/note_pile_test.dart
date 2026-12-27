import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/gold.dart';
import 'package:otakase/ui/note_pile.dart';

/// A pile of cards by name on a phone. Names in capitals can't be cleared.
class Desk extends StatefulWidget {
  const Desk(this.start, {super.key});
  final List<String> start;
  @override
  State<Desk> createState() => DeskState();
}

class DeskState extends State<Desk> {
  late List<String> names = [...widget.start];
  final pressed = <String>[], cleared = <String>[];
  void put(List<String> next) => setState(() => names = next);

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: NotePile([
      for (final name in names)
        PileNote(
          id: name,
          headline: '$name is new',
          onClear: name == name.toUpperCase()
              ? null
              : () {
                  cleared.add(name);
                  setState(() => names = [...names]..remove(name));
                },
          child: PileCard(
            band: const SizedBox(),
            title: name,
            caption: 'About $name',
            onPressed: () => pressed.add(name),
          ),
        ),
    ]),
  );
}

Future<DeskState> desk(
  WidgetTester tester,
  List<String> names, {
  bool still = false,
}) async {
  tester.view
    ..physicalSize = const Size(400, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final key = GlobalKey<DeskState>();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Material(child: Desk(names, key: key)),
        ),
      ),
    ),
  );
  return key.currentState!;
}

/// The names from the front card to the back; the deeper, the narrower.
List<String> order(WidgetTester tester) {
  final cards = find.byType(PileCard).evaluate().toList()
    ..sort((a, b) => b.size!.width.compareTo(a.size!.width));
  return [for (final c in cards) (c.widget as PileCard).title];
}

/// What a screen reader says about [name] while its card is up.
Finder said(String name) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == '$name is new',
);

void main() {
  const middle = Offset(180, 760);

  testWidgets('swiping up goes on, down goes back, round and round', (
    tester,
  ) async {
    await desk(tester, ['TV', 'one', 'two', 'three']);
    expect(order(tester), ['TV', 'one', 'two']);
    Future<void> swipe(double by) async {
      await tester.dragFrom(middle, Offset(0, by));
      await tester.pumpAndSettle();
    }

    await swipe(-70);
    expect(order(tester), ['one', 'two', 'three']);
    await swipe(-70);
    await swipe(-70);
    await swipe(-70);
    expect(order(tester), ['TV', 'one', 'two']);
    await swipe(70);
    expect(order(tester), ['three', 'TV', 'one']);
    // Not far enough: it lies down again.
    await swipe(-25);
    expect(order(tester), ['three', 'TV', 'one']);
    // Short but thrown.
    await tester.flingFrom(middle, const Offset(0, -48), 900);
    await tester.pumpAndSettle();
    expect(order(tester), ['TV', 'one', 'two']);
  });

  testWidgets('a pile of two turns both ways', (tester) async {
    await desk(tester, ['one', 'two']);
    for (final by in [-70.0, 70.0]) {
      await tester.dragFrom(middle, Offset(0, by));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(order(tester), by < 0 ? ['two', 'one'] : ['one', 'two']);
    }
  });

  testWidgets('sideways clears a card, but not one that stays', (tester) async {
    final state = await desk(tester, ['TV', 'one', 'two']);
    await tester.dragFrom(middle, const Offset(200, 0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(state.cleared, isEmpty);
    await tester.pumpAndSettle();
    expect(order(tester), ['TV', 'one', 'two']);
    expect(
      tester.getCenter(find.widgetWithText(PileCard, 'TV')).dx,
      moreOrLessEquals(200),
    );

    await tester.dragFrom(middle, const Offset(0, -70));
    await tester.pumpAndSettle();
    // A small pull changes nothing.
    await tester.dragFrom(middle, const Offset(-60, 0));
    await tester.pumpAndSettle();
    expect(state.cleared, isEmpty);
    await tester.dragFrom(middle, const Offset(-200, 0));
    expect(state.cleared, ['one']);
    await tester.pumpAndSettle();
    expect(order(tester), ['two', 'TV']);
    await tester.flingFrom(middle, const Offset(60, 0), 900);
    await tester.pumpAndSettle();
    expect(state.cleared, ['one', 'two']);
    expect(order(tester), ['TV']);
    // Alone it has nowhere to go.
    await tester.dragFrom(middle, const Offset(0, -70));
    await tester.pumpAndSettle();
    expect(order(tester), ['TV']);
  });

  testWidgets('a new card comes up from behind for a moment', (tester) async {
    final state = await desk(tester, ['TV', 'one']);
    state.put(['TV', 'new', 'one']);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(said('new'), findsOneWidget);
    expect(find.text('新'), findsOneWidget);
    expect(order(tester), ['TV', 'new', 'one']);
    // All of its words are over the front one.
    expect(
      tester.getBottomLeft(find.text('About new')).dy,
      lessThan(tester.getTopLeft(find.byType(PileCard).last).dy),
    );
    // The front one still takes the finger.
    await tester.tapAt(middle);
    expect(state.pressed, ['TV']);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(said('new'), findsNothing);
    expect(find.text('新'), findsNothing);
    expect(order(tester), ['TV', 'new', 'one']);
  });

  testWidgets('its edge stays gold until it was in front', (tester) async {
    final state = await desk(tester, ['TV', 'one']);
    expect(find.byType(GoldBar), findsNothing);
    state.put(['TV', 'new', 'one']);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.byType(GoldBar), findsOneWidget);
    // Lifted a little and let go: nobody saw it yet.
    await tester.dragFrom(middle, const Offset(0, -25));
    await tester.pumpAndSettle();
    expect(find.byType(GoldBar), findsOneWidget);
    await tester.dragFrom(middle, const Offset(0, -70));
    await tester.pumpAndSettle();
    expect(order(tester).first, 'new');
    await tester.dragFrom(middle, const Offset(0, 70));
    await tester.pumpAndSettle();
    expect(order(tester).first, 'TV');
    expect(find.byType(GoldBar), findsNothing);
  });

  testWidgets('a press on the one that came up brings it forward', (
    tester,
  ) async {
    final state = await desk(tester, ['TV']);
    state.put(['TV', 'new']);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('new'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(order(tester), ['new', 'TV']);
  });

  testWidgets('what starts to play comes to the front', (tester) async {
    final state = await desk(tester, ['one', 'two']);
    await tester.dragFrom(middle, const Offset(0, -70));
    await tester.pumpAndSettle();
    state.put(['TV', 'one', 'two']);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(order(tester), ['TV', 'two', 'one']);
    expect(find.text('新'), findsNothing);
    // And when it stops, the pile is as it was.
    state.put(['one', 'two']);
    await tester.pumpAndSettle();
    expect(order(tester), ['two', 'one']);
  });

  testWidgets('it can come and go as a whole', (tester) async {
    final state = await desk(tester, []);
    expect(tester.getSize(find.byType(NotePile)), isNot(Size.infinite));
    state.put(['one']);
    await tester.pumpAndSettle();
    expect(order(tester), ['one']);
    // Cleared and back before it is gone.
    await tester.dragFrom(middle, const Offset(200, 0));
    await tester.pump(const Duration(milliseconds: 60));
    state.put(['one']);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(order(tester), ['one']);
  });

  testWidgets('without animations it changes at once', (tester) async {
    final state = await desk(tester, ['TV', 'one'], still: true);
    await tester.dragFrom(middle, const Offset(0, -70));
    await tester.pump();
    expect(order(tester), ['one', 'TV']);
    await tester.dragFrom(middle, const Offset(200, 0));
    await tester.pump();
    expect(order(tester), ['TV']);
    state.put(['TV', 'new']);
    await tester.pump();
    expect(said('new'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(said('new'), findsNothing);
  });

  testWidgets('a screen reader goes between them and clears them', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final state = await desk(tester, ['TV', 'one']);
    void act(String card, String label) => tester.semantics.customAction(
      find.semantics.byLabel(card),
      CustomSemanticsAction(label: label),
    );
    Matcher reads(int times) => isA<FinderBase<SemanticsNode>>().having(
      (f) => f.evaluate().length,
      'nodes',
      times,
    );

    expect(find.semantics.byLabel(RegExp('About one')), reads(0));
    act('Card 1 of 2', 'Next card');
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel(RegExp('About one')), reads(1));
    expect(find.semantics.byLabel(RegExp('About TV')), reads(0));
    act('Card 2 of 2', 'Clear');
    await tester.pumpAndSettle();
    expect(state.cleared, ['one']);
    expect(find.semantics.byLabel(RegExp('About TV')), reads(1));
    handle.dispose();
  });
}
