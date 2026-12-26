import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/skip_marker.dart';

import 'site_fixture.dart' show fonts;

void main() {
  setUpAll(fonts);

  testWidgets('marking starts at the moment with a typical length', (
    tester,
  ) async {
    double? sentStart, sentEnd;
    var now = 61.0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SkipMarkerCard(
            type: 'op',
            position: () => now,
            duration: 1420,
            seekTo: (_) async {},
            send: (start, end) async {
              sentStart = start;
              sentEnd = end;
              return null;
            },
            onClose: () {},
            isTV: false,
          ),
        ),
      ),
    );
    expect(find.text('1:01'), findsOneWidget);
    expect(find.text('2:31'), findsOneWidget);
    // End: one second earlier, then set to the moment.
    await tester.tap(find.text('−1s').last);
    await tester.pump();
    expect(find.text('2:30'), findsOneWidget);
    now = 150.5;
    await tester.tap(find.text('Now').last);
    await tester.pump();
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(sentStart, 61);
    expect(sentEnd, 150.5);
    expect(find.text('Sent to AniSkip. Thank you!'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('on an upright phone the buttons go under each time', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: SkipMarkerCard(
              type: 'op',
              position: () => 61,
              duration: 1420,
              seekTo: (_) async {},
              send: (_, _) async => null,
              onClose: () {},
              isTV: false,
            ),
          ),
        ),
      ),
    );
    final time = tester.getRect(find.text('1:01'));
    final row = [
      for (final label in ['−1s', '+1s', 'Now'])
        tester.getCenter(find.text(label).first).dy,
    ];
    expect(row.toSet(), hasLength(1));
    expect(row.first, greaterThan(time.bottom));
    expect(tester.getRect(find.text('Cancel')).bottom, lessThan(740));
    expect(tester.takeException(), isNull);
  });

  test('clock reads like a player', () {
    expect(clock(5), '0:05');
    expect(clock(3725), '1:02:05');
  });
}
