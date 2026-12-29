import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/desktop/desktop_core.dart';
import 'package:otakase/ui/components.dart';

void main() {
  tearDown(() => debugDesktopOverride = null);

  Future<TextEditingController> open(
    WidgetTester tester, {
    bool tv = true,
    bool reader = false,
  }) async {
    debugDesktopOverride = false;
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(accessibleNavigation: reader),
          child: AppLayout(
            isTV: tv,
            child: Scaffold(
              body: Column(
                children: [
                  RemoteTextInput(
                    builder: (focus, resting) => TextField(
                      focusNode: focus,
                      readOnly: resting,
                      autofocus: true,
                      controller: text,
                    ),
                  ),
                  TextButton(onPressed: () {}, child: const Text('Below')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return text;
  }

  testWidgets('on a TV the keyboard waits for OK', (tester) async {
    final text = await open(tester);
    final field = tester.widget<TextField>(find.byType(TextField)).focusNode!;
    expect(field.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText('Frieren');
    await tester.pump();
    expect(text.text, 'Frieren');

    // Closed with Back, OK brings it up again.
    tester.testTextInput.hide();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(field.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(field.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('a click on the box opens the keyboard too', (tester) async {
    await open(tester);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('a phone and a screen reader get it right away', (tester) async {
    await open(tester, tv: false);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.pumpWidget(const SizedBox());
    await open(tester, reader: true);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  test('every text box a TV can reach waits for OK', () {
    // Pages for a phone or a computer only.
    const elsewhere = {
      'tv_install_view.dart': 1,
      'tv_install_page.dart': 1,
      'watch_party_page.dart': 1,
      'account_page.dart': 1,
    };
    for (final file in Directory('lib/ui').listSync().whereType<File>()) {
      final parts = file.readAsStringSync().split(RegExp(r'\bTextField\('));
      final open = [
        for (final part in parts.skip(1))
          if (!part
              .substring(0, part.length.clamp(0, 400))
              .contains('readOnly:'))
            part,
      ];
      final name = file.uri.pathSegments.last;
      expect(open, hasLength(elsewhere[name] ?? 0), reason: name);
    }
  });
}
