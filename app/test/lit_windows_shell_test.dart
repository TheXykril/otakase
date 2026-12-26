import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/app_links.dart';
import 'package:otakase/data/lit_windows.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/lit_windows_page.dart';

import 'lit_windows_test.dart' show TestStreet, mio, person, ran;
import 'widget_test.dart' as fixture;

/// The whole app, with the street's server in the test's hands.
Future<(TestStreet, AppServices)> home(
  WidgetTester t, {
  bool tv = false,
}) async {
  await fixture.launch(t, tv: tv);
  final services = t.widget<AppShell>(find.byType(AppShell)).services;
  final street = TestStreet(services.litWindows)..connect();
  await services.litWindows.refresh();
  await t.pumpAndSettle();
  return (street, services);
}

Future<void> leave(WidgetTester t, AppServices services) async {
  await t.pumpWidget(const SizedBox());
  services.litWindows.dispose();
  await t.pump(const Duration(seconds: 20));
}

void main() {
  tearDown(AppLinks.instance.take);

  testWidgets('a friend’s link asks before it uses the code', (t) async {
    final (street, services) = await home(t);
    AppLinks.instance.add('otakase://friend/cat-1111');
    await t.pumpAndSettle();
    expect(find.byType(LitWindowsPage), findsOneWidget);
    expect(find.text('Ask Cat 1111 to be your friend?'), findsOneWidget);
    expect(street.asked.where((a) => a.$1 == '/windows/ask'), isEmpty);
    await leave(t, services);
  });

  testWidgets('a knock can be answered from any page', (t) async {
    final (street, services) = await home(t);
    street.hear({'t': 'knock', 'id': 'me', 'from': person(mio)});
    await t.pumpAndSettle();
    expect(find.text('Mio knocks on your window'), findsOneWidget);
    await t.tap(find.text('Wave back'));
    await t.pumpAndSettle();
    expect(street.live.told('wave').single['id'], 'mio');
    await leave(t, services);
  });

  testWidgets('who wants to be a friend waits in the pile', (t) async {
    final (street, services) = await home(t);
    Future<void> asks(Neighbour who) async {
      street.asks.add(who);
      street.hear({'t': 'windows', 'profile': '1', 'ask': person(who)});
      await t.pumpAndSettle();
    }

    final card = find.byKey(const Key('pile-asks'));
    await asks(mio);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      find.descendant(of: card, matching: find.text('Mio')),
      findsOneWidget,
    );
    await t.drag(card, const Offset(300, 0));
    await t.pumpAndSettle();
    expect(card, findsNothing);
    // Cleared for the ones that were there, not for the next.
    await asks(ran);
    expect(
      find.descendant(of: card, matching: find.text('2 people')),
      findsOneWidget,
    );
    await t.tap(card);
    await t.pumpAndSettle();
    expect(find.byType(LitWindowsPage), findsOneWidget);
    await leave(t, services);
  });

  testWidgets('a TV says it without a button a remote can’t reach', (t) async {
    final (street, services) = await home(t, tv: true);
    street.hear({'t': 'knock', 'id': 'me', 'from': person(mio)});
    await t.pumpAndSettle();
    expect(find.text('Mio knocks on your window'), findsOneWidget);
    expect(find.text('Wave back'), findsNothing);
    await leave(t, services);
  });
}
