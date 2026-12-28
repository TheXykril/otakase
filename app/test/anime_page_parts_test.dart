import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/components.dart';

// Parts of the anime page: the synopsis opens with More, the watched stamp
// and icon-only buttons have spoken names.
void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(child: SizedBox(width: 300, child: child)),
    ),
  );

  testWidgets('long synopsis opens with More and closes with Less', (
    tester,
  ) async {
    await tester.pumpWidget(host(Synopsis('word ' * 200, lines: 2)));
    expect(find.text('More'), findsOneWidget);
    final short = tester.getSize(find.byKey(const Key('synopsis'))).height;
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Less'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('synopsis'))).height,
      greaterThan(short * 3),
    );
  });

  testWidgets('synopsis opens and closes with animations off', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(host(Synopsis('word ' * 200, lines: 2)));
    for (final name in ['More', 'Less', 'More']) {
      await tester.ensureVisible(find.text(name));
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a typed number arrives, and its window closes cleanly', (
    tester,
  ) async {
    int? typed;
    await tester.pumpWidget(
      host(
        AppStepper(
          label: 'Episode',
          value: 3,
          text: '3',
          max: 12,
          onChanged: (v) => typed = v,
        ),
      ),
    );
    await tester.tap(find.text('3'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stepper-input')), '9');
    await tester.tap(find.text('Set'));
    // A slow device still draws the window for a while.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);
    }
    expect(typed, 9);
  });

  testWidgets('short synopsis has no More', (tester) async {
    await tester.pumpWidget(host(const Synopsis('Short.')));
    expect(find.text('More'), findsNothing);
  });

  testWidgets('stamp and icon-only button are named', (tester) async {
    await tester.pumpWidget(
      host(
        Row(
          children: [
            const WatchedStamp(),
            AppButton(
              label: 'Download episode 3',
              icon: LucideIcons.download,
              iconOnly: true,
              onPressed: () {},
            ),
          ],
        ),
      ),
    );
    expect(find.bySemanticsLabel('Watched'), findsOneWidget);
    expect(find.bySemanticsLabel('Download episode 3'), findsOneWidget);
    expect(find.text('Download episode 3'), findsNothing);
  });
}
