// The pages under More that share one place: their tabs stay where they are
// from page to page, keep the focus, and are there when nothing loads.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/main.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/page_groups.dart';
import 'package:otakase/ui/settings.dart' show notificationSettingsShown;
import 'package:otakase/words/words.dart';

import 'goldens/screens_golden_test.dart' show settle;
import 'household.dart';
import 'site_fixture.dart';

void main() {
  setUpAll(() async {
    readShows();
    await loadArt();
  });

  for (final (device, size, tv, desktop, language, text) in [
    ('a phone', const Size(412, 915), false, false, AppLanguage.english, 1.0),
    (
      'a small phone with large text',
      const Size(360, 740),
      false,
      false,
      AppLanguage.lithuanian,
      2.0,
    ),
    ('a TV', const Size(1280, 720), true, false, AppLanguage.english, 1.0),
    (
      'a computer',
      const Size(1280, 800),
      true,
      true,
      AppLanguage.lithuanian,
      1.0,
    ),
  ]) {
    testWidgets('tabs stay in place and keep the focus on $device', (t) async {
      speak(language);
      setUpView(t, size, desktop: desktop);
      t.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await services(
        shows.first,
        signedIn: true,
        profiles: (_) => household(isTV: tv),
      );
      await t.pumpWidget(art(OtakaseApp(services: app, isTV: tv)));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('nav-More')));
      await settle(t);
      final more = t.element(find.byKey(const PageStorageKey('more-scroll')));
      for (final (name, open, tabs)
          in <(String, Future<void> Function(), List<String>)>[
            ('Accounts', () => openAccounts(more, app, tv), ['帳', '人']),
            ('Schedule', () => openSchedule(more, app, tv), ['暦', '旬']),
            ('Together', () => openTogether(more, app, tv), ['宴', '灯', '縁']),
            (
              'News',
              () => openNotices(more, app, tv),
              [
                if (notificationSettingsShown) ...['報', '設'],
              ],
            ),
          ]) {
        open().ignore();
        await settle(t);
        if (tabs.isEmpty) expect(find.byType(PageTabRow), findsNothing);
        Offset? place;
        for (final kanji in tabs) {
          final tab = find.byKey(ValueKey('tab-$kanji'));
          if (tv && kanji == tabs.first) {
            // Up from the page, as OK on the chosen tab does nothing.
            t.widget<FocusBox>(tab).focusNode!.requestFocus();
          }
          await t.tap(tab);
          await settle(t);
          expect(t.takeException(), isNull, reason: '$name $kanji');
          expect(find.byType(PageTabRow), findsOneWidget);
          final now = t.getTopLeft(find.byType(PageTabRow));
          expect(
            now,
            offsetMoreOrLessEquals(place ?? now),
            reason: '$name $kanji',
          );
          place = now;
          if (tv) {
            final focus = FocusManager.instance.primaryFocus?.context;
            expect(
              find.descendant(
                of: tab,
                matching: find.byElementPredicate((e) => e == focus),
              ),
              findsOneWidget,
              reason: '$name $kanji',
            );
          }
        }
        Navigator.of(more, rootNavigator: true).popUntil((r) => r.isFirst);
        await settle(t);
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 10));
    });
  }
}
