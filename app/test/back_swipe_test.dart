import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/components.dart';

import 'widget_test.dart' as fixture;

/// What Android sends while a finger comes in from the edge.
Future<void> swipe(WidgetTester tester, String step, [double far = 0]) async {
  final event = {
    'touchOffset': [5.0, 300.0],
    'progress': far,
    'swipeEdge': 0,
  };
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    const StandardMethodCodec().encodeMethodCall(
      MethodCall(step, step.contains('Back') && far > 0 ? event : null),
    ),
    (_) {},
  );
  await tester.pump();
}

Future<void> hold(WidgetTester tester) async {
  await swipe(tester, 'startBackGesture', .01);
  await swipe(tester, 'updateBackGestureProgress', .6);
}

void main() {
  Future<void> open(
    WidgetTester tester, {
    bool tv = false,
    Widget? page,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => AppLayout(isTV: tv, child: child!),
        home: const Scaffold(body: Text('below')),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          OtakaseRoute<void>(
            builder: (_) => page ?? const Scaffold(body: TextField()),
          ),
        );
    await tester.pumpAndSettle();
  }

  testWidgets('a page shows the one below it while it is swiped away', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'kept');
    expect(find.text('below'), findsNothing);
    await hold(tester);
    expect(find.text('below'), findsOneWidget);
    expect(tester.getRect(find.byType(TextField)).width, lessThan(760));
    await swipe(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('below'), findsOneWidget);
  });

  testWidgets('a swipe that is let go leaves the page as it was', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'kept');
    await hold(tester);
    await swipe(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('kept'), findsOneWidget);
    expect(tester.getRect(find.byType(TextField)).width, 800);
    expect(find.text('below'), findsNothing);
    // The next one works like the first.
    await hold(tester);
    await swipe(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a page that asks before it closes stays under the finger', (
    tester,
  ) async {
    var asked = 0;
    await open(
      tester,
      page: PopScope(
        canPop: false,
        onPopInvokedWithResult: (_, _) => asked++,
        child: const Scaffold(body: Text('asks')),
      ),
    );
    await hold(tester);
    expect(find.text('below'), findsNothing);
    await swipe(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('asks'), findsOneWidget);
    expect(asked, 1);
  });

  testWidgets('a swipe on More goes back to Home', (tester) async {
    await fixture.launch(tester, tv: false);
    await tester.tap(find.text('MORE'));
    await tester.pumpAndSettle();
    final more = find.byKey(const PageStorageKey('more'));
    await hold(tester);
    await swipe(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('Accounts').hitTestable(), findsWidgets);
    await hold(tester);
    await swipe(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('Accounts').hitTestable(), findsNothing);
    expect(more.hitTestable(), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
