import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/ui/components.dart';

import 'home_discovery_test.dart' show HomeCatalog, launchHome, reach;
import 'tv_focus_test.dart' show focusPoster, key, navigation;
import 'tv_navigation_audit_test.dart' show focusedWithin;
import 'widget_test.dart' as fixture;

void main() {
  for (final personal in [false, true]) {
    testWidgets(
      'TV ${personal ? 'resume' : 'discovery'} art covers header and hero',
      (tester) async {
        final services = await launchHome(
          tester,
          tv: true,
          catalog: HomeCatalog(),
        );
        if (personal) {
          await services.store.progress(fixture.anime, 5, 720, 1440);
          await tester.pumpAndSettle();
        }
        final region = find.byKey(const Key('tv-home-hero'));
        expect(region, findsOneWidget);
        final art = find.descendant(of: region, matching: find.byType(HeroArt));
        expect(art, findsOneWidget);
        final rect = tester.getRect(art);
        expect(rect.top, 0);
        expect(rect.left, 0);
        expect(rect.right, 1280);
        expect(
          rect.contains(tester.getCenter(find.byKey(const Key('nav-Home')))),
          isTrue,
        );
        expect(rect.bottom, closeTo(tester.getRect(region).bottom, .01));
        expect(
          focusedWithin(find.byKey(const Key('desktop-hero-play'))),
          isTrue,
        );
        navigation(tester, 'Home').requestFocus();
        await tester.pumpAndSettle();
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(navigation(tester, 'Search').hasPrimaryFocus, isTrue);
        await key(tester, LogicalKeyboardKey.arrowDown);
        final field = find.byKey(const Key('catalog-search'));
        expect(
          tester.getRect(field).top,
          greaterThan(
            tester.getRect(find.byKey(const Key('nav-Search'))).bottom,
          ),
        );
        expect(tester.testTextInput.isVisible, isFalse);
      },
    );
  }
  testWidgets('TV header stays reachable above scrolling art and large text', (
    tester,
  ) async {
    await launchHome(tester, tv: true, catalog: HomeCatalog());
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    final nav = find.byKey(const Key('nav-Home'));
    final before = tester.getRect(nav);
    await tester.drag(
      find.byKey(const PageStorageKey('home-scroll')),
      const Offset(0, -450),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(nav), before);
    await tester.tap(find.byKey(const Key('nav-Search')));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const Key('catalog-search'))).top,
      greaterThan(tester.getRect(find.byKey(const Key('nav-Search'))).bottom),
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('TV guest Home moves Up through the featured title to the top', (
    tester,
  ) async {
    final catalog = HomeCatalog()
      ..data = HomeData(
        trending: [
          for (var i = 1; i <= 8; i++)
            Anime(id: 100 + i, title: 'Trending $i', episodes: 12),
        ],
        season: [
          for (var i = 1; i <= 8; i++)
            Anime(id: 200 + i, title: 'Season $i', episodes: 12),
        ],
      );
    await launchHome(tester, tv: true, catalog: catalog);
    Finder poster(String title) =>
        find.ancestor(of: find.text(title), matching: find.byType(PosterCard));
    final open = find.byKey(const Key('desktop-hero-play'));
    // Scrollable replaces its position when its dependencies change.
    ScrollPosition page() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const PageStorageKey('home-scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    await reach(tester, poster('Season 2'));
    await focusPoster(tester, poster('Season 2'));
    expect(page().pixels, greaterThan(0));
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedWithin(poster('Trending 2')), isTrue);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedWithin(open), isTrue);
    expect(page().pixels, 0);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedWithin(find.text('Details')), isTrue);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(navigation(tester, 'Home').hasPrimaryFocus, isTrue);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedWithin(find.text('Details')), isTrue);
  });
  testWidgets('TV guest Home shows the whole last row with its titles', (
    tester,
  ) async {
    final catalog = HomeCatalog()
      ..data = HomeData(
        trending: [
          for (var i = 1; i <= 8; i++)
            Anime(id: 100 + i, title: 'Trending $i', episodes: 12),
        ],
        season: [
          for (var i = 1; i <= 8; i++)
            Anime(id: 200 + i, title: 'Season $i', episodes: 12),
        ],
      );
    await launchHome(tester, tv: true, catalog: catalog);
    final open = find.byKey(const Key('desktop-hero-play'));
    for (var i = 0; i < 8 && !focusedWithin(open); i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowDown);
    final card = find.ancestor(
      of: find.text('Season 1'),
      matching: find.byType(PosterCard),
    );
    expect(focusedWithin(card), isTrue);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(tester.getRect(card).bottom, lessThanOrEqualTo(screen.height));
  });
  testWidgets('TV resume hero and Continue watching move with the remote', (
    tester,
  ) async {
    final services = await launchHome(tester, tv: true, catalog: HomeCatalog());
    await services.store.progress(fixture.anime, 5, 720, 1440);
    await tester.pumpAndSettle();
    final play = find.byKey(const Key('desktop-hero-play'));
    final card = find.byKey(ValueKey('desktop-continue-${fixture.anime.key}'));
    expect(focusedWithin(play), isTrue);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedWithin(card), isTrue);
    expect(
      find.descendant(
        of: find.byKey(const Key('tv-home-hero')),
        matching: find.text(fixture.anime.title),
      ),
      findsOneWidget,
    );
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedWithin(play), isTrue);
  });
  testWidgets('phone keeps artwork within its card', (tester) async {
    await launchHome(tester, catalog: HomeCatalog());
    expect(find.byKey(const Key('tv-home-hero')), findsNothing);
    final hero = find.byKey(const Key('discovery-featured'));
    final art = find.descendant(of: hero, matching: find.byType(HeroArt));
    expect(tester.getRect(art).top, greaterThan(0));
    expect(tester.getRect(art).width, 372);
  });
}
