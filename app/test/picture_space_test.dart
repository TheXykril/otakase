import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/settings.dart';

void main() {
  testWidgets('shows how much room pictures take, and gives it back', (
    tester,
  ) async {
    var kept = 48 * 1024 * 1024, cleared = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PictureSpace(
            isTV: false,
            measure: () async => kept,
            clear: () async {
              cleared++;
              kept = 0;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('48'), findsOneWidget);
    await tester.tap(find.byKey(const Key('clear-pictures')));
    await tester.pumpAndSettle();
    expect(cleared, 1);
    expect(find.textContaining('48'), findsNothing);
  });

  testWidgets('a cache that cannot be read or cleared stays quiet', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PictureSpace(
            isTV: true,
            measure: () async => throw StateError('locked'),
            clear: () async => throw StateError('locked'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clear-pictures')));
    await tester.pumpAndSettle();
    expect(find.text('Clear saved pictures'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
