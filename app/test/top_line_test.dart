import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/device_status.dart';
import 'package:otakase/ui/top_line.dart';

void main() {
  Future<void> pump(WidgetTester tester, double width, Rect? camera) async {
    tester.view
      ..physicalSize = Size(width, 900)
      ..devicePixelRatio = 1
      ..viewPadding = FakeViewPadding(top: camera?.bottom ?? 0)
      ..displayFeatures = [
        if (camera != null)
          DisplayFeature(
            bounds: camera,
            type: DisplayFeatureType.cutout,
            state: DisplayFeatureState.unknown,
          ),
      ];
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(
                      appBar: PageBar(isTV: false, title: Text('Its name')),
                      body: Text('Page'),
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  for (final (name, width, camera) in const [
    ('in the middle', 412.0, Rect.fromLTRB(191, 0, 221, 38)),
    ('in the middle of a small phone', 360.0, Rect.fromLTRB(166, 0, 194, 34)),
    ('in the left corner', 412.0, Rect.fromLTRB(16, 0, 46, 38)),
    ('in the right corner', 412.0, Rect.fromLTRB(366, 0, 396, 38)),
    ('in a wide notch', 412.0, Rect.fromLTRB(100, 0, 312, 32)),
  ]) {
    testWidgets('a camera $name hides neither the logo nor the clock', (
      tester,
    ) async {
      await pump(tester, width, camera);
      final logo = tester.getRect(find.byType(Brand));
      final clock = tester.getRect(find.byType(DeviceStatus));
      for (final part in [logo, clock]) {
        expect(part.overlaps(camera), isFalse);
        expect(part.left, greaterThanOrEqualTo(18));
        expect(part.right, lessThanOrEqualTo(width - 18));
        expect(part.top, greaterThan(4));
      }
      expect(logo.overlaps(clock), isFalse);
      expect(logo.center.dy, closeTo(clock.center.dy, 1));
      if (camera.width < 60) {
        // Beside it, not under it.
        expect(logo.center.dy, lessThan(camera.bottom));
      }
      final title = tester.getRect(find.text('Its name'));
      expect(title.top, greaterThan(logo.bottom));
      expect(
        tester.getRect(find.text('Page')).top,
        inInclusiveRange(title.bottom, title.bottom + 12),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'the logo goes back, and leaves no gap over it without a camera',
    (tester) async {
      await pump(tester, 412, null);
      expect(tester.getRect(find.byType(Brand)).top, lessThan(14));
      expect(tester.getSize(find.byType(AppBackButton)).height, 48);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Page'), findsNothing);
    },
  );
}
