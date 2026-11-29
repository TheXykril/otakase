import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/main.dart';

import 'tv_focus_test.dart' show key, navigation;
import 'widget_test.dart' as fixture;

void main() {
  testWidgets('phone List tab asks for an account, then shows the local list', (
    tester,
  ) async {
    await fixture.launch(tester);
    final services = tester
        .widget<OtakaseApp>(find.byType(OtakaseApp))
        .services;
    await tester.tap(find.byKey(const ValueKey('nav-List')));
    await tester.pumpAndSettle();
    expect(find.text('Your list'), findsOneWidget);
    expect(find.byKey(const Key('list-accounts')), findsOneWidget);

    await services.store.setLocalStatus(fixture.anime, 'PLANNING');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('list-accounts')), findsNothing);
    expect(find.text('Plan to watch'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('list-local-${fixture.anime.key}')));
    await tester.pumpAndSettle();
    expect(find.text(fixture.anime.title), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Your list'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV header reaches List between Search and More', (tester) async {
    await fixture.launch(tester, tv: true);
    navigation(tester, 'Search').requestFocus();
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(navigation(tester, 'List').hasPrimaryFocus, isTrue);
    expect(find.text('Your list'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(navigation(tester, 'List').hasFocus, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
