import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/search_filters.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/home_page.dart';

import 'auth_test.dart' show MemoryTokens, account;
import 'list_shelf_test.dart' show menuEntry, spine;
import 'widget_test.dart' as fixture;
import 'phone_screens_test.dart' as screen;

class PreferenceCatalog extends fixture.TestCatalog {
  @override
  Future<CatalogPage> search(
    String query, {
    required bool adult,
    int page = 1,
    SearchFilters filters = const SearchFilters(),
  }) async => CatalogPage([
    fixture.anime,
    if (adult) const Anime(id: 99, title: 'Restricted story', isAdult: true),
  ]);
}

void main() {
  testWidgets('a stored public username no longer shows a list', (
    tester,
  ) async {
    await fixture.launch(tester);
    final home = tester.widget<HomePage>(find.byType(HomePage));
    await home.services.store.set('AniListUsername', 'viewer');
    await tester.pumpAndSettle();
    expect(find.byType(AccountBlock), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'every list has a spine, and the picked one survives navigation',
    (tester) async {
      await fixture.launch(tester);
      await tester.pumpWidget(const SizedBox());
      final base = await fixture.services();
      final auth = AuthService(
        storage: MemoryTokens(),
        client: MockClient(
          (r) async => http.Response(
            jsonEncode({
              'data': {
                'MediaListCollection': {
                  'lists': [
                    {
                      'entries': [
                        for (final (i, (status, progress)) in const [
                          ('CURRENT', 3),
                          ('CURRENT', 12),
                          ('REPEATING', 12),
                          ('PLANNING', 0),
                          ('PAUSED', 5),
                          ('COMPLETED', 12),
                          ('DROPPED', 2),
                        ].indexed)
                          {
                            'status': status,
                            'progress': progress,
                            'media': Anime(
                              id: i + 1,
                              title: '$status story $progress',
                              episodes: 12,
                            ).toJson(),
                          },
                      ],
                    },
                  ],
                },
              },
            }),
            200,
          ),
        ),
      );
      auth.accounts['AniList'] = account('AniList');
      addTearDown(auth.dispose);
      await tester.pumpWidget(
        OtakaseApp(
          services: AppServices(
            catalog: base.catalog,
            store: base.store,
            core: base.core,
            auth: auth,
          ),
          isTV: false,
        ),
      );
      await tester.pumpAndSettle();
      final home = tester.widget<HomePage>(find.byType(HomePage));
      expect(find.byKey(const Key('resume-card')), findsOneWidget);
      Future<void> tapSpine(String name) async {
        await tester.ensureVisible(spine(name));
        await tester.pumpAndSettle();
        await tester.tap(spine(name));
        await tester.pumpAndSettle();
      }

      await tapSpine('Planning');
      for (final label in [
        'Planning',
        'Watching',
        'Rewatching',
        'Paused',
        'Completed',
        'Dropped',
      ]) {
        expect(menuEntry(label), findsOneWidget);
      }
      expect(find.byType(PopupMenuItem<int>), findsNWidgets(6));
      await tester.tap(menuEntry('Watching'));
      await tester.pumpAndSettle();
      // The one on the banner is on the list as well.
      for (final id in [1, 2]) {
        expect(find.byKey(ValueKey('AniList-CURRENT-al:$id')), findsOneWidget);
      }
      await tapSpine('Watching');
      await tester.tap(menuEntry('Rewatching'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('AniList-REPEATING-al:3')),
        findsOneWidget,
      );
      await tapSpine('Rewatching');
      await tester.tap(menuEntry('Dropped'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('AniList-DROPPED-al:7')),
        findsOneWidget,
      );
      expect(home.services.store.text('ListCategory.AniList'), 'DROPPED');
      await tester.tap(find.byKey(const Key('nav-More')));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.getRect(spine('Dropped')).left, closeTo(20, 1));
      await tapSpine('Dropped');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<int>), findsNothing);
      expect(spine('Dropped'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'AniList logout removes already-loaded 18+ search and Continue entries',
    (tester) async {
      await fixture.launch(tester);
      await tester.pumpWidget(const SizedBox());
      final base = await fixture.services();
      final auth = AuthService(storage: MemoryTokens());
      auth.accounts['AniList'] = Account(
        service: 'AniList',
        token: 'token',
        expires: DateTime.now().add(const Duration(days: 30)),
        username: 'viewer',
        userId: 7,
        displayAdultContent: true,
      );
      final services = AppServices(
        catalog: PreferenceCatalog(),
        store: base.store,
        core: base.core,
        auth: auth,
      );
      await services.store.progress(
        const Anime(id: 99, title: 'Restricted story', isAdult: true),
        1,
        20,
        100,
      );
      await tester.pumpWidget(OtakaseApp(services: services, isTV: false));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-Search')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('catalog-search')),
        'Restricted',
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Restricted story'), findsOneWidget);
      await auth.logout('AniList');
      await tester.pumpAndSettle();
      expect(find.text('Restricted story'), findsNothing);
      expect(services.store.continuing, isEmpty);
      expect(services.store.adultAllowed, isFalse);
      await tester.pumpWidget(const SizedBox());
      auth.dispose();
    },
  );
  testWidgets(
    'TV remote reaches Schedule through More and returns to its row',
    (tester) async {
      await fixture.launch(tester, tv: true);
      tester
          .widget<FocusBox>(find.byKey(const Key('nav-Home')))
          .focusNode!
          .requestFocus();
      await tester.pump();
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('more-Accounts')), findsOneWidget);
      bool scheduleFocused() {
        var found = false;
        FocusManager.instance.primaryFocus?.context?.visitAncestorElements((
          element,
        ) {
          found = element.widget.key == const Key('more-Schedule');
          return !found;
        });
        return found;
      }

      for (var i = 0; i < 24 && !scheduleFocused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(
        find.text('When episodes air. They can play a little later.'),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('more-Schedule')), findsOneWidget);
      expect(scheduleFocused(), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'large phone text reflows the device header and personal resume',
    (tester) async {
      await screen.fonts();
      await fixture.launch(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();
      final home = tester.widget<HomePage>(find.byType(HomePage));
      await home.services.store.progress(
        const Anime(
          id: 3,
          title: 'A long English title for a journey across the stars',
          nativeTitle: '星を数える物語',
        ),
        5,
        120,
        1440,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resume-card')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('nav-More')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
