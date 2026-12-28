import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/seal_controls.dart';
import 'package:otakase/ui/theme.dart';

// The app's own toggles, check marks and loading mark.
void main() {
  Widget page(Widget child, {bool still = false}) => MaterialApp(
    theme: buildOtakaseTheme(isTV: false),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Scaffold(body: child),
    ),
  );

  testWidgets('a switch row turns by touch and by remote, and says its state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var on = false;
    await tester.pumpWidget(
      page(
        StatefulBuilder(
          builder: (context, set) => PageSwitch(
            title: 'Sounds',
            value: on,
            isTV: false,
            autofocus: true,
            onChanged: (to) => set(() => on = to),
          ),
        ),
      ),
    );
    SealSwitch seal() => tester.widget(find.byType(SealSwitch));
    expect(seal().value, isFalse);
    await tester.tap(find.text('Sounds'));
    await tester.pumpAndSettle();
    expect(seal().value, isTrue);
    expect(
      tester.getSemantics(find.text('Sounds')),
      isSemantics(hasToggledState: true, isToggled: true),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(seal().value, isFalse);
    handle.dispose();
  });

  testWidgets('a switch that cannot be changed is drawn paler', (tester) async {
    await tester.pumpWidget(
      page(const SealSwitch(value: true, enabled: false)),
    );
    await tester.pumpAndSettle();
    final paler = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(SealSwitch),
        matching: find.byType(Opacity),
      ),
    );
    expect(paler.opacity, lessThan(1));
  });

  testWidgets('the loading ring stands still where nothing may move', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(page(const SealBusy(), still: true));
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    await tester.pumpWidget(page(const SealBusy()));
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    handle.dispose();
  });
}
