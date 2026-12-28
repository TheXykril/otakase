// The pages behind More and the sheets over them: every page says its name
// once, every kanji is in the font that draws it, and nothing is cut or
// broken on a narrow phone.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/community_extras_page.dart';
import 'package:otakase/ui/community_page.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/downloads_page.dart';
import 'package:otakase/ui/episode_controls.dart';
import 'package:otakase/ui/genre_grid.dart';
import 'package:otakase/ui/more_page.dart';
import 'package:otakase/ui/notices_page.dart';
import 'package:otakase/ui/rate_prompt.dart';
import 'package:otakase/ui/settings.dart';
import 'package:otakase/ui/sky_town.dart';
import 'package:otakase/ui/status_editor.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/top_line.dart';
import 'package:otakase/ui/screens_page.dart';
import 'package:otakase/ui/tv_remote_page.dart';
import 'package:otakase/ui/watch_party_page.dart';

import 'search_test.dart' show codePoints;
import 'site_fixture.dart';
import 'small_screens_test.dart' show whole;

final pages = <String, Widget Function(AppServices, bool tv)>{
  'Accounts': (s, tv) => AccountsPage(services: s, isTV: tv),
  'Diagnostics': (s, tv) => DiagnosticsHub(services: s, isTV: tv),
  'Discord': (s, tv) => DiscordPage(services: s, isTV: tv),
  'Downloads': (s, tv) => DownloadsPage(services: s, isTV: tv),
  'Genres you like': (s, tv) => GenresPage(services: s, isTV: tv),
  'Notifications': (s, tv) => NoticesPage(services: s, isTV: tv),
  'Report a problem': (s, tv) => ReportPage(services: s, isTV: tv),
  'Watch parties': (s, tv) => WatchPartiesPage(services: s, isTV: tv),
  'Your town': (s, tv) => SkyTownPage(services: s, isTV: tv),
  for (final section in SettingsPage.sections.keys)
    section: (s, tv) => SettingsPage(services: s, isTV: tv, section: section),
};

void main() {
  readShows();
  setUpAll(loadArt);

  Future<AppServices> open(
    WidgetTester tester,
    Widget Function(AppServices) page, {
    bool tv = false,
    double width = 360,
  }) async {
    setUpView(tester, tv ? const Size(1280, 720) : Size(width, 740));
    final s = await services(shows.first);
    await tester.pumpWidget(
      art(
        AppLayout(
          isTV: tv,
          child: MaterialApp(
            theme: buildOtakaseTheme(isTV: tv),
            home: page(s),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    return s;
  }

  for (final MapEntry(key: name, value: page) in pages.entries) {
    for (final tv in [false, true]) {
      testWidgets('$name says its name once, tv: $tv', (tester) async {
        await open(tester, (s) => page(s, tv), tv: tv);
        final headings = tester.widgetList<PageHeading>(
          find.byType(PageHeading),
        );
        expect(headings.map((h) => h.title), [name]);
        expect(find.text(name), findsOneWidget);
        expect(tester.widget<PageBar>(find.byType(PageBar)).title, isNull);
        final font = codePoints(
          await rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
        );
        for (final mark in tester.widgetList<KanjiMark>(
          find.byType(KanjiMark),
        )) {
          expect(font, contains(mark.kanji.runes.single), reason: mark.kanji);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  for (final (tv, name) in [(false, 'Your screens'), (true, 'Phone remote')]) {
    testWidgets('$name says its name once', (tester) async {
      await open(
        tester,
        (s) => tv
            ? PhoneRemotePage(services: s)
            : ScreensPage(services: s, findTVs: () async => []),
        tv: tv,
      );
      expect(find.text(name), findsOneWidget);
      expect(find.byType(PageHeading), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a book on More has its own icon and the kanji of its page', (
    tester,
  ) async {
    final kanji = <String, String>{};
    for (final MapEntry(key: name, value: page) in pages.entries) {
      await open(tester, (s) => page(s, false));
      kanji[name] = tester.widget<PageHeading>(find.byType(PageHeading)).kanji;
      await tester.pumpWidget(const SizedBox());
    }
    await open(
      tester,
      (s) => MorePage(services: s, isTV: false, onOpen: (_) {}),
    );
    // The list builds what is on screen, so look all the way down.
    final books = <String, MoreDestination>{};
    for (var i = 0; i < 12; i++) {
      for (final book in tester.widgetList<MoreBook>(find.byType(MoreBook))) {
        books[book.to.title] = book.to;
      }
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pump();
    }
    expect(books.keys, containsAll(['Playback', 'Discord', 'Diagnostics']));
    expect(
      books.values.map((book) => book.icon).toSet(),
      hasLength(books.length),
    );
    for (final book in books.values) {
      if (kanji[book.title] case final page?) {
        expect(book.kanji, page, reason: book.title);
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a long value goes below its row on a phone', (tester) async {
    const long = 'Anime, movies & shows', short = '85%';
    Widget row(String value) =>
        AppRow(title: 'Content', subtitle: 'Words', value: value, onTap: () {});
    await open(
      tester,
      (_) => Scaffold(body: Column(children: [row(long), row(short)])),
    );
    expect(whole(tester, long), isTrue);
    expect(
      tester.getTopLeft(find.text(long)).dy,
      greaterThan(tester.getBottomLeft(find.text('Words').first).dy - 1),
    );
    expect(
      tester.getTopLeft(find.text(short)).dy,
      lessThan(tester.getBottomLeft(find.text('Words').last).dy),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('list status shows the score as one gold number', (tester) async {
    late BuildContext context;
    final s = await open(
      tester,
      (_) => Builder(
        builder: (c) {
          context = c;
          return const Scaffold();
        },
      ),
    );
    unawaited(editListStatus(context, s, shows.first, false));
    await tester.pumpAndSettle();
    ScoreNumber number() => tester.widget(find.byType(ScoreNumber));
    expect(number().score, 0);
    expect(find.text('No score'), findsOneWidget);
    for (var i = 0; i < 7; i++) {
      final more = find.byTooltip('Increase score');
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
    }
    expect(number().score, 7);
    expect(find.text('Score · ${scoreWords[6]}'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the keys of Go to episode are whole on a narrow phone', (
    tester,
  ) async {
    late BuildContext context;
    await open(
      tester,
      (_) => Builder(
        builder: (c) {
          context = c;
          return const Scaffold();
        },
      ),
    );
    unawaited(chooseEpisode(context, total: 1100, current: 24, isTV: false));
    await tester.pumpAndSettle();
    for (final text in ['5', 'Current · 24', 'Latest · 1100', 'Go']) {
      expect(whole(tester, text), isTrue, reason: text);
    }
    expect(find.byTooltip('Clear'), findsOneWidget);
    expect(find.byTooltip('Delete'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
