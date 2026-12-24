import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/home_page.dart';

import 'auth_test.dart' show MemoryTokens, account, json;
import 'list_shelf_test.dart' show menuEntry, spine;
import 'tv_focus_test.dart' show key;
import 'tv_navigation_audit_test.dart' show focusedWithin;
import 'widget_test.dart' as fixture;

String watchedCaption(int n) =>
    fixture.anime.episodes > 0 ? '$n/${fixture.anime.episodes}' : '$n watched';

http.Response listResponse(http.Request request) {
  if (request.url.host == 'graphql.anilist.co') {
    expect(jsonDecode(request.body)['query'], contains('idMal'));
    return json({
      'data': {
        'MediaListCollection': {
          'lists': [
            {
              'entries': [
                {
                  'status': 'CURRENT',
                  'progress': 3,
                  'media': fixture.anime.toJson(),
                },
              ],
            },
          ],
        },
      },
    });
  }
  return json({
    'data': [
      {
        'node': {'id': fixture.anime.malId, 'title': 'MAL title'},
        'list_status': {'status': 'on_hold', 'num_episodes_watched': 5},
      },
      {
        'node': {'id': 25, 'title': 'MAL-only story'},
        'list_status': {'status': 'plan_to_watch', 'num_episodes_watched': 0},
      },
    ],
  });
}

Future<AppServices> launchCombined(
  WidgetTester tester, {
  bool tv = false,
  bool Function()? malUnavailable,
}) async {
  await fixture.launch(tester, tv: tv);
  await tester.pumpWidget(const SizedBox());
  final base = await fixture.services();
  await base.store.set('SyncAniListMAL', false);
  final auth = AuthService(
    storage: MemoryTokens(),
    client: MockClient(
      (r) async =>
          r.url.host == 'api.myanimelist.net' && malUnavailable?.call() == true
          ? http.Response('', 503)
          : listResponse(r),
    ),
  );
  auth.accounts.addAll({'AniList': account('AniList'), 'MAL': account('MAL')});
  final services = AppServices(
    catalog: base.catalog,
    store: base.store,
    core: base.core,
    auth: auth,
  );
  await tester.pumpWidget(OtakaseApp(services: services, isTV: tv));
  await tester.pumpAndSettle();
  addTearDown(auth.dispose);
  return services;
}

void main() {
  for (final tv in [false, true]) {
    testWidgets(
      'combined Home has one list and shared categories on ${tv ? 'TV' : 'phone'}',
      (tester) async {
        final services = await launchCombined(tester, tv: tv);
        expect(find.byType(AccountBlock), findsOneWidget);
        expect(find.text('Your list'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('Combined-PLANNING-mal:25')),
          findsOneWidget,
        );
        final paused = find.byKey(
          ValueKey('Combined-PAUSED-${fixture.anime.key}'),
        );
        expect(paused, findsOneWidget);
        expect(
          find.descendant(of: paused, matching: find.text('MAL title')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: paused, matching: find.text(watchedCaption(5))),
          findsOneWidget,
        );
        if (tv) {
          for (var i = 0; i < 6 && !focusedWithin(spine('Planning')); i++) {
            await key(tester, LogicalKeyboardKey.arrowDown);
          }
          expect(focusedWithin(spine('Planning')), isTrue);
          await key(tester, LogicalKeyboardKey.select);
        } else {
          await tester.ensureVisible(spine('Planning'));
          await tester.pumpAndSettle();
          await tester.tap(spine('Planning'));
          await tester.pumpAndSettle();
        }
        // Lists with nothing on them stay out of the menu.
        expect(find.byType(PopupMenuItem<int>), findsNWidgets(2));
        expect(menuEntry('Planning'), findsOneWidget);
        expect(find.text('On hold'), findsNothing);
        if (tv) {
          await key(tester, LogicalKeyboardKey.arrowDown);
          await key(tester, LogicalKeyboardKey.select);
          expect(focusedWithin(spine('Paused')), isTrue);
        } else {
          await tester.tap(menuEntry('Paused'));
          await tester.pumpAndSettle();
        }
        expect(services.store.text('ListCategory.Combined'), 'PAUSED');
        await tester.tap(find.byKey(const Key('nav-More')));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        if (tv) {
          expect(
            tester
                .widget<FocusBox>(find.byKey(const Key('nav-More')))
                .focusNode!
                .hasPrimaryFocus,
            isTrue,
          );
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        expect(spine('Paused'), findsOneWidget);
        expect(find.byType(AccountBlock), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('TV remote retries MAL while Home keeps AniList available', (
    tester,
  ) async {
    var unavailable = true;
    await launchCombined(tester, tv: true, malUnavailable: () => unavailable);
    expect(find.byType(AccountBlock, skipOffstage: false), findsOneWidget);
    final retry = find.text('MAL not loaded, retry', skipOffstage: false);
    expect(retry, findsOneWidget);
    expect(
      find.byKey(ValueKey('desktop-continue-${fixture.anime.key}')),
      findsOneWidget,
    );
    unavailable = false;
    Focus.of(tester.element(retry)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(
      find.byKey(ValueKey('Combined-PAUSED-${fixture.anime.key}')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('Combined-PLANNING-mal:25')),
      findsOneWidget,
    );
    expect(find.text(watchedCaption(5)), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  for (final remaining in ['AniList', 'MAL']) {
    testWidgets('signing out the other account restores the $remaining list', (
      tester,
    ) async {
      final services = await launchCombined(tester);
      await services.auth.logout(remaining == 'AniList' ? 'MAL' : 'AniList');
      await tester.pumpAndSettle();
      expect(find.byType(AccountBlock), findsOneWidget);
      if (remaining == 'AniList') {
        final card = find.byKey(const Key('resume-card'));
        expect(
          find.descendant(of: card, matching: find.text(fixture.anime.title)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('EP 04 · 24 MIN')),
          findsOneWidget,
        );
        expect(spine('Paused'), findsNothing);
      } else {
        final paused = find.byKey(
          ValueKey('MAL-PAUSED-mal:${fixture.anime.malId}'),
        );
        expect(paused, findsOneWidget);
        expect(
          find.descendant(of: paused, matching: find.text('5 watched')),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
