import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';

import 'widget_test.dart' as fixture;
import 'auth_test.dart' show MemoryTokens;

void main() {
  late int exits;

  setUp(() {
    exits = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') exits++;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> launch(WidgetTester tester, {required bool tv}) async {
    await fixture.launch(tester, tv: tv);
    await tester.pumpWidget(const SizedBox());
    final base = await fixture.services();
    final services = AppServices(
      catalog: base.catalog,
      store: base.store,
      core: base.core,
      auth: AuthService(client: base.catalog.client, storage: MemoryTokens()),
    );
    addTearDown(services.close);
    await tester.pumpWidget(OtakaseApp(services: services, isTV: tv));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  const note = 'Press Back again to exit';

  testWidgets('TV leaves on a second Back, without a question', (tester) async {
    await launch(tester, tv: true);
    await back(tester);
    expect(find.text(note), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(exits, 0);
    await back(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(exits, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV Back on Home only warns once two seconds went by', (
    tester,
  ) async {
    await launch(tester, tv: true);
    await back(tester);
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pumpAndSettle();
    expect(find.text(note), findsNothing);
    await back(tester);
    expect(find.text(note), findsOneWidget);
    expect(exits, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV Back keeps the place in Home while it warns', (tester) async {
    await launch(tester, tv: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final place = FocusManager.instance.primaryFocus;
    await back(tester);
    expect(find.text(note), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, place);
    await tester.pumpWidget(const SizedBox());
  });

  for (final tab in ['Search', 'More']) {
    testWidgets('TV Back goes from $tab to Home, then warns', (tester) async {
      await launch(tester, tv: true);
      tester
          .widget<FocusBox>(find.byKey(ValueKey('nav-$tab')))
          .focusNode!
          .requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await back(tester);
      expect(
        tester
            .widget<FocusBox>(find.byKey(const ValueKey('nav-Home')))
            .focusNode!
            .hasPrimaryFocus,
        isTrue,
      );
      expect(find.text(note), findsNothing);
      await back(tester);
      expect(find.text(note), findsOneWidget);
      expect(exits, 0);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('TV: many quick Backs leave once', (tester) async {
    await launch(tester, tv: true);
    for (var i = 0; i < 6; i++) {
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(exits, greaterThanOrEqualTo(1));
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('phone exits on a second Back, with its greeting', (
    tester,
  ) async {
    await launch(tester, tv: false);
    await back(tester);
    expect(find.text('Press Back again to exit'), findsOneWidget);
    expect(exits, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    expect(exits, 0);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(exits, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('phone Back once only warns', (tester) async {
    await launch(tester, tv: false);
    await back(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Press Back again to exit'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Press Back again to exit'), findsOneWidget);
    expect(exits, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
