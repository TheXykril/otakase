import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/focus_glide.dart';

const up = LogicalKeyboardKey.arrowUp,
    down = LogicalKeyboardKey.arrowDown,
    left = LogicalKeyboardKey.arrowLeft,
    right = LogicalKeyboardKey.arrowRight;

/// Arrows on small pages built for them. Each control is named by its key.
void main() {
  late Map<String, FocusNode> nodes;
  setUp(() {
    nodes = {};
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
    for (final node in nodes.values) {
      node.dispose();
    }
  });

  Widget box(String name, {double width = 200, double height = 80}) => FocusBox(
    key: ValueKey(name),
    focusNode: nodes[name] ??= FocusNode(debugLabel: name),
    isTV: true,
    outsideFrame: true,
    onPressed: () {},
    child: SizedBox(width: width, height: height, child: Text(name)),
  );

  Widget at(double x, double y, Widget child) =>
      Positioned(left: x, top: y, child: child);

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    required String on,
    bool still = false,
  }) async {
    // The TV canvas is as big as this window, so places need no scaling.
    tester.view
      ..physicalSize = const Size(1600, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: AppLayout(isTV: true, child: TVViewport(child: child!)),
        ),
        home: Material(child: page),
      ),
    );
    nodes[on]!.requestFocus();
    await tester.pumpAndSettle();
  }

  String? here() => nodes.entries
      .where((e) => e.value.hasPrimaryFocus)
      .map((e) => e.key)
      .firstOrNull;

  Future<List<String?>> press(
    WidgetTester tester,
    List<LogicalKeyboardKey> keys,
  ) async {
    final way = <String?>[];
    for (final key in keys) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      way.add(here());
    }
    return way;
  }

  Widget grid(int rows, int columns) => Stack(
    children: [
      for (var r = 0; r < rows; r++)
        for (var c = 0; c < columns; c++)
          at(40 + c * 240, 40 + r * 120, box('$r$c')),
    ],
  );

  testWidgets('Left after Right and Down stays in the new row', (tester) async {
    await open(tester, grid(3, 3), on: '00');
    expect(await press(tester, [right, down, left]), ['01', '11', '10']);
    expect(await press(tester, [right, right, up, left]), [
      '11',
      '12',
      '02',
      '01',
    ]);
  });

  testWidgets('Left and Right stop at the ends of their row', (tester) async {
    await open(
      tester,
      Stack(
        children: [
          at(40, 40, box('back', width: 60)),
          at(600, 200, box('sign in')),
          at(840, 200, box('help')),
          at(1300, 420, box('see all')),
        ],
      ),
      on: 'sign in',
    );
    expect(await press(tester, [left, right, right]), [
      'sign in',
      'help',
      'help',
    ]);
  });

  testWidgets('the opposite arrow goes back the way focus came', (
    tester,
  ) async {
    await open(
      tester,
      Stack(
        children: [
          at(40, 40, box('play', width: 300)),
          at(360, 40, box('list', width: 300)),
          at(680, 40, box('about', width: 300)),
          at(40, 200, box('card', width: 940)),
        ],
      ),
      on: 'about',
    );
    expect(await press(tester, [down, up]), ['card', 'about']);
    expect(await press(tester, [left, down, up]), ['list', 'card', 'list']);
    // Also over several steps, and with a look to the side in between.
    expect(await press(tester, [right, left, down, up, right, down, up]), [
      'about',
      'list',
      'card',
      'list',
      'about',
      'card',
      'about',
    ]);
  });

  testWidgets('Up takes the card above, not a button far to the side', (
    tester,
  ) async {
    await open(
      tester,
      Stack(
        children: [
          at(40, 40, box('above', height: 200)),
          at(700, 300, box('see all', width: 110, height: 50)),
          at(40, 370, box('card', height: 200)),
          at(560, 370, box('last', height: 200)),
        ],
      ),
      on: 'card',
    );
    expect(await press(tester, [up]), ['above']);
    // From the card beside it the button is the next thing up.
    nodes['last']!.requestFocus();
    await tester.pumpAndSettle();
    expect(await press(tester, [up]), ['see all']);
  });

  testWidgets('a short last row is not passed over', (tester) async {
    await open(
      tester,
      Stack(
        children: [
          at(40, 40, box('a')),
          at(260, 40, box('b')),
          at(480, 40, box('c')),
          at(40, 140, box('d')),
          at(260, 140, box('e')),
          at(520, 330, box('far below')),
        ],
      ),
      on: 'c',
    );
    expect(await press(tester, [down, down]), ['e', 'far below']);
  });

  testWidgets('what a page has scrolled away is not above its top bar', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await open(
      tester,
      Column(
        children: [
          box('tab', width: 1500),
          Expanded(
            child: SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [
                  for (var i = 0; i < 20; i++) box('row $i', width: 1500),
                ],
              ),
            ),
          ),
        ],
      ),
      on: 'row 19',
    );
    expect(scroll.offset, greaterThan(400));
    nodes['tab']!.requestFocus();
    await tester.pumpAndSettle();
    expect(await press(tester, [up]), ['tab']);
    // Down goes to a row that shows, not to one behind the bar.
    await press(tester, [down]);
    final row = tester.getRect(find.byKey(ValueKey(here()!)));
    expect(row.top, greaterThanOrEqualTo(80));
    expect(row.bottom, lessThanOrEqualTo(900));
  });

  testWidgets('two columns: Up and Down stay in one, Left lands on its place', (
    tester,
  ) async {
    await open(
      tester,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RemoteColumn(
            landing: () => nodes['section 1'],
            child: Column(
              children: [for (var i = 0; i < 5; i++) box('section $i')],
            ),
          ),
          RemoteColumn(
            landing: () => nodes['setting 0'],
            child: Column(
              children: [
                for (var i = 0; i < 3; i++) box('setting $i', width: 900),
              ],
            ),
          ),
        ],
      ),
      on: 'setting 2',
    );
    expect(await press(tester, [down, left]), ['setting 2', 'section 1']);
    expect(await press(tester, [right]), ['setting 2']);
    nodes['section 4']!.requestFocus();
    await tester.pumpAndSettle();
    expect(await press(tester, [right]), ['setting 0']);
  });

  testWidgets(
    'Down from the buttons opens the place, Up returns to the button',
    (tester) async {
      await open(
        tester,
        Stack(
          children: [
            at(
              40,
              40,
              RemoteButtonRow(
                isTV: true,
                onDown: () async => nodes['episode 3'],
                child: Row(children: [box('play'), box('about')]),
              ),
            ),
            for (var i = 0; i < 5; i++)
              at(40 + i * 240, 200, box('episode $i')),
          ],
        ),
        on: 'about',
      );
      expect(await press(tester, [down, up]), ['episode 3', 'about']);
      // An episode the viewer went up from is where Down goes again.
      nodes['episode 0']!.requestFocus();
      await tester.pumpAndSettle();
      expect(await press(tester, [up, down]), ['play', 'episode 0']);
    },
  );

  Future<void> hold(
    WidgetTester tester,
    LogicalKeyboardKey key,
    PhysicalKeyboardKey physical, {
    required int repeats,
    required Duration every,
    void Function()? each,
  }) async {
    var now = const Duration(seconds: 5);
    void send(ui.KeyEventType type) => tester.platformDispatcher.onKeyData!(
      ui.KeyData(
        timeStamp: now,
        type: type,
        physical: physical.usbHidUsage,
        logical: key.keyId,
        character: null,
        // Goes to the app at once, without the older kind of key message.
        synthesized: true,
      ),
    );
    send(ui.KeyEventType.down);
    for (var i = 0; i < repeats; i++) {
      await tester.pump(every);
      each?.call();
      now += every;
      send(ui.KeyEventType.repeat);
    }
    await tester.pump(every);
    now += every;
    send(ui.KeyEventType.up);
    await tester.pumpAndSettle();
  }

  testWidgets('a held arrow keeps to a pace the eye can follow', (
    tester,
  ) async {
    await open(tester, grid(1, 6), on: '00');
    // Every 20 ms for 200 ms: the press, then one step in each 90 ms.
    await hold(
      tester,
      right,
      PhysicalKeyboardKey.arrowRight,
      repeats: 10,
      every: const Duration(milliseconds: 20),
    );
    expect(here(), '03');
  });

  Widget shelf(ScrollController scroll, int count) => SizedBox(
    height: 300,
    child: RemoteFocusRow(
      isTV: true,
      controller: scroll,
      itemCount: count,
      itemWidth: 200,
      spacing: 20,
      padding: 40,
      child: ListView.separated(
        controller: scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 40),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(width: 20),
        itemBuilder: (_, i) => RemoteFocusItem(
          index: i,
          child: Center(child: box('$i')),
        ),
      ),
    ),
  );

  testWidgets('a shelf runs in one sweep under a held arrow', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await open(tester, shelf(scroll, 40), on: '0');
    final offsets = <double>[];
    await hold(
      tester,
      right,
      PhysicalKeyboardKey.arrowRight,
      repeats: 90,
      every: const Duration(milliseconds: 16),
      each: () => offsets.add(scroll.offset),
    );
    final steps = [
      for (var i = 1; i < offsets.length; i++) offsets[i] - offsets[i - 1],
    ];
    expect(offsets.last, greaterThan(1000));
    // Never back, and never a whole card at once.
    expect(
      steps.every((step) => step >= 0 && step < 100),
      isTrue,
      reason: '$steps',
    );
    // Once under way it does not stop between cards.
    final moving = steps.skipWhile((step) => step < 5).toList();
    expect(moving.every((step) => step > 5), isTrue, reason: '$moving');
    // It ends on a card, with a part of the next one in sight.
    final card = tester.getRect(find.byKey(ValueKey(here()!)));
    expect(card.right, lessThan(1600 - 60));
    expect(card.left, greaterThan(0));
  });

  Widget rows(ScrollController scroll, {int count = 30}) => ListView(
    controller: scroll,
    children: [
      for (var i = 0; i < count; i++)
        Align(alignment: Alignment.topLeft, child: box('row $i', height: 200)),
    ],
  );

  testWidgets('a page follows the remote in one movement', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await open(tester, rows(scroll), on: 'row 0');
    await press(tester, [down, down, down]);
    expect(scroll.offset, 0);
    await tester.sendKeyEvent(down);
    final offsets = [scroll.offset];
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      offsets.add(scroll.offset);
    }
    expect(here(), 'row 4');
    final steps = [
      for (var i = 1; i < offsets.length; i++) offsets[i] - offsets[i - 1],
    ];
    expect(steps.every((step) => step >= 0), isTrue);
    // One rise and one fall: the page does not stop and start again.
    final top = steps.indexOf(steps.reduce((a, b) => a > b ? a : b));
    for (var i = 1; i < steps.length; i++) {
      expect(
        i <= top ? steps[i] >= steps[i - 1] : steps[i] <= steps[i - 1] + .5,
        isTrue,
        reason: 'step $i of $steps',
      );
    }
    // The next row looks in from below.
    final row = tester.getRect(find.byKey(const ValueKey('row 4')));
    expect(row.bottom, closeTo(900 - 90, 1));
    // Back at the first row the page is at its very top.
    await press(tester, [up, up, up, up]);
    expect(scroll.offset, 0);
  });

  testWidgets('with reduced motion page and frame are there at once', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await open(tester, rows(scroll), on: 'row 0', still: true);
    await press(tester, [down, down, down]);
    await tester.sendKeyEvent(down);
    await tester.pump();
    expect(framed(tester), ['row 4']);
    await tester.pump();
    final offset = scroll.offset;
    expect(offset, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(scroll.offset, offset);
  });

  testWidgets('the frame slides over and no control draws it meanwhile', (
    tester,
  ) async {
    await open(tester, grid(2, 3), on: '00');
    expect(framed(tester), ['00']);
    await tester.sendKeyEvent(right);
    await tester.pump();
    expect(here(), '01');
    expect(framed(tester), isEmpty);
    // The next press does not wait for it.
    await tester.pump(const Duration(milliseconds: 40));
    await tester.sendKeyEvent(down);
    await tester.pump();
    expect(here(), '11');
    expect(framed(tester), isEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    expect(framed(tester), ['11']);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the frame does not come over from another page', (tester) async {
    await open(tester, grid(1, 2), on: '01');
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          OtakaseRoute<void>(
            builder: (_) =>
                Material(child: Stack(children: [at(600, 600, box('next'))])),
          ),
        );
    await tester.pump();
    nodes['next']!.requestFocus();
    await tester.pump();
    expect(framed(tester), ['next']);
    await tester.pumpAndSettle();
  });

  testWidgets('pages come in from the side on a phone only', (tester) async {
    for (final tv in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(tv),
          builder: (_, child) => AppLayout(isTV: tv, child: child!),
          home: const SizedBox(),
        ),
      );
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(OtakaseRoute<void>(builder: (_) => const Text('page')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      final x = tester.getTopLeft(find.text('page')).dx;
      expect(x, tv ? 0 : greaterThan(5));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('page')).dx, 0);
    }
  });
}

/// The controls that draw their frame themselves.
List<String> framed(WidgetTester tester) => [
  for (final element in find.byType(FocusBox).evaluate())
    if (find
        .descendant(
          of: find.byWidget(element.widget),
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.foregroundPainter is FocusFramePainter,
          ),
        )
        .evaluate()
        .isNotEmpty)
      (element.widget.key! as ValueKey<String>).value,
];
