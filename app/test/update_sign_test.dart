import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/app_updates.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/tab_books.dart';
import 'package:otakase/ui/update_page.dart';

import 'app_updates_test.dart' show UpdateHost, asset;
import 'community_widget_test.dart' show communityApp;

void main() {
  for (final tv in [false, true]) {
    testWidgets('a new version shows at the top and opens, tv: $tv', (
      tester,
    ) async {
      final offer = AppUpdates(
        platform: UpdateHost(Directory.systemTemp),
        client: () => MockClient(
          (_) async => http.Response(
            jsonEncode({
              'tag_name': 'v26.7.0',
              'assets': [asset(androidApk)],
            }),
            200,
          ),
        ),
      );
      final s = await communityApp(tester, tv: tv, updates: offer);
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(services: s, isTV: tv),
        ),
      );
      await settle();
      final sign = find.byKey(Key(tv ? 'nav-update' : 'more-dot'));
      final banner = find.byKey(const Key('update-banner'));
      expect(sign, findsNothing);
      expect(banner, findsNothing);

      await tester.runAsync(offer.check);
      await settle();
      expect(sign, findsOneWidget);
      expect(banner, tv ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);

      if (tv) {
        // Right from the last tab goes to the bell, then to the update.
        Focus.of(
          tester.element(find.text('More').first),
          scopeOk: true,
        ).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      } else {
        // Clearing the card keeps the dot, and More opens the update.
        await tester.drag(banner, const Offset(500, 0));
        await settle();
        expect(banner, findsNothing);
        expect(sign, findsOneWidget);
        tester.state<TabBooksState>(find.byType(TabBooks)).open();
        await settle();
        bool dot(String key) => tester
            .widget<WaitingDot>(
              find.descendant(
                of: find.byKey(ValueKey(key)),
                matching: find.byType(WaitingDot),
              ),
            )
            .shown;
        expect(dot('tab-book-update'), isTrue);
        tester.state<TabBooksState>(find.byType(TabBooks)).close();
        await settle();
        await tester.tap(find.byKey(const Key('nav-More')));
        await settle();
        expect(dot('more-Update Otakase'), isTrue);
        await tester.tap(find.text('Update Otakase'));
      }
      await settle();
      expect(find.byType(UpdatePage), findsOneWidget);
      expect(find.text('Otakase 26.7.0'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
    });
  }
}
