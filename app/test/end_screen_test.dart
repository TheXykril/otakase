import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/watch_stats.dart';
import 'package:otakase/player/ending.dart';
import 'package:otakase/ui/end_screen.dart';
import 'package:otakase/ui/gold.dart';
import 'package:otakase/ui/rate_prompt.dart';
import 'package:shared_preferences/shared_preferences.dart';

Anime show(int id, {String status = 'FINISHED', int episodes = 12}) =>
    Anime(id: id, title: 'Show $id', status: status, episodes: episodes);

Widget host(Widget child, {Size size = const Size(1280, 720)}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: size),
    child: Scaffold(
      body: SizedBox.fromSize(size: size, child: child),
    ),
  ),
);

void main() {
  group('watch stats', () {
    test('an episode at 02:40 counts with the evening before', () {
      expect(nightOf(DateTime(2026, 11, 16, 2, 40)), '2026-11-15');
      expect(nightOf(DateTime(2026, 11, 15, 21)), '2026-11-15');
      expect(nightOf(DateTime(2026, 11, 16, 7)), '2026-11-16');
    });

    test('keeps episodes, time, nights, screens and skips', () async {
      SharedPreferences.setMockInitialValues({});
      final store = AppStore(await SharedPreferences.getInstance());
      final stats = WatchStats.of(store);
      await stats.finished(
        'al:1',
        seconds: 1440,
        screen: 'tv',
        at: DateTime(2026, 11, 15, 22),
      );
      await stats.finished(
        'al:1',
        seconds: 1440,
        screen: 'tv',
        at: DateTime(2026, 11, 16, 2, 40),
      );
      await stats.finished(
        'al:1',
        seconds: 1400,
        screen: 'phone',
        at: DateTime(2026, 11, 20, 18),
      );
      await stats.skipped('al:1', 90);
      final kept = stats.show('al:1')!;
      expect(kept.episodes, 3);
      expect(kept.seconds, 4280);
      expect(kept.skipped, 90);
      expect(kept.mainScreen, 'tv');
      final night = kept.longestNight!;
      expect(night.count, 2);
      expect(night.until, DateTime(2026, 11, 16, 2, 40));

      // Another start of the app reads them back.
      final again = ShowStats.fromJson(kept.toJson());
      expect(again.episodes, 3);
      expect(again.longestNight!.count, 2);
    });

    test('one episode a night has no longest night', () {
      final s = ShowStats(
        nights: {
          '2026-11-15': [1, 0],
          '2026-11-16': [1, 0],
        },
      );
      expect(s.longestNight, isNull);
    });
  });

  group('ending', () {
    test('a show still airing or not out is not finished', () {
      expect(animeFinished(show(1), 12), isTrue);
      expect(animeFinished(show(1, status: 'RELEASING'), 12), isFalse);
      expect(animeFinished(show(1, status: 'NOT_YET_RELEASED'), 0), isFalse);
      expect(animeFinished(show(1, status: ''), 12), isTrue);
      expect(animeFinished(show(1, status: '', episodes: 0), 12), isFalse);
    });

    test('watch time reads as hours and minutes', () {
      expect(watchTime(2880), '48m');
      expect(watchTime(33120), '9h 12m');
      expect(watchTime(3660), '1h 01m');
    });

    test('episodes from before stats were kept count at their length', () {
      final numbers = showStats(
        ShowStats(episodes: 2, seconds: 2880, first: 0, last: 86400 * 3),
        episodes: 12,
        episodeSeconds: 1440,
      );
      expect(numbers.hero!.value, watchTime(12 * 1440));
      expect(numbers.hero!.note, contains('12 episodes'));
      // Ten episodes were never counted, so how long it took is unknown.
      expect(numbers.stats.any((s) => s.label == 'Took you'), isFalse);
    });

    test('a show counted from the start says how long it took', () {
      final numbers = showStats(
        ShowStats(
          episodes: 12,
          seconds: 12 * 1440,
          first: 0,
          last: 86400 * 16 + 60,
          screens: {'tv': 9, 'phone': 3},
          skipped: 41 * 60,
        ),
        episodes: 12,
        episodeSeconds: 1440,
        average: 8.3,
        averageNote: 'AniList average',
      );
      final took = numbers.stats.firstWhere((s) => s.label == 'Took you');
      expect(took.value, '17 days');
      expect(took.note, 'Mostly on the TV');
      expect(numbers.stats.any((s) => s.value == '41 min'), isTrue);
      expect(numbers.stats.any((s) => s.value == '8.3'), isTrue);
    });
  });

  test('the sequel comes from the relations', () {
    Map<String, dynamic> media(int id) => {
      'id': id,
      'type': 'ANIME',
      'title': {'romaji': 'Show $id'},
    };
    final a = Anime.fromJson({
      'id': 1,
      'title': {'romaji': 'Show 1'},
      'relations': {
        'edges': [
          {'relationType': 'PREQUEL', 'node': media(2)},
          {'relationType': 'SEQUEL', 'node': media(3)},
        ],
      },
    });
    expect(a.sequel?.id, 3);
    expect(Anime.fromJson({'id': 4}).sequel, isNull);
  });

  group('end screen', () {
    final picks = [
      for (var i = 0; i < 3; i++)
        EndPick(
          card: show(10 + i),
          note: i == 0 ? 'Sequel' : 'Similar',
          open: () {},
        ),
    ];

    testWidgets('where to next starts on the sequel', (tester) async {
      var opened = 0;
      final info = EndingInfo(
        title: 'Show 1',
        picks: [
          EndPick(card: show(10), note: 'Sequel', open: () => opened++),
          ...picks.skip(1),
        ],
      );
      await tester.pumpWidget(
        host(
          EndPicksView(
            info: info,
            isTV: true,
            heading: 'Where to next?',
            onBack: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Where to next?'), findsOneWidget);
      expect(find.text('Sequel'), findsOneWidget);
      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(
        find
            .ancestor(
              of: find.byWidget(focused.widget),
              matching: find.byKey(const Key('end-pick-0')),
            )
            .evaluate(),
        isNotEmpty,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(seconds: 1));
      expect(opened, 1);
    });

    testWidgets('the quiet end goes back after six seconds', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        host(EndQuietView(title: 'Film', isTV: false, onDone: () => done++)),
      );
      expect(find.text('Back to the page in 6'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Back to the page in 3'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(done, 1);
    });

    testWidgets('stay keeps the quiet end', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        host(EndQuietView(title: 'Film', isTV: false, onDone: () => done++)),
      );
      await tester.tap(find.byKey(const Key('end-stay')));
      await tester.pump(const Duration(seconds: 10));
      expect(done, 0);
      expect(find.byKey(const Key('end-stay')), findsNothing);
    });

    testWidgets('− and + move the score, as Left and Right do', (tester) async {
      var score = 0;
      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (context, set) => EndStatsView(
              info: const EndingInfo(
                title: 'Show 1',
                hero: EndStat('You watched', '4h 48m', '12 episodes'),
                canScore: true,
              ),
              isTV: true,
              score: score,
              onStep: (by) => set(() => score = scoreAfter(score, by)),
              onNext: null,
              onBack: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('4h 48m'), findsOneWidget);
      expect(find.text('Not scored yet'), findsOneWidget);
      // Nothing to offer next: Back is the way on.
      expect(find.byKey(const Key('end-where-next')), findsNothing);

      await tester.tap(find.byKey(const Key('end-score-higher')));
      await tester.pump();
      expect(score, 7);
      expect(find.text('Good'), findsOneWidget);
      await tester.tap(find.byKey(const Key('end-score-lower')));
      await tester.pump();
      expect(score, 6);

      // From Back up to the score, and down again.
      bool on(Key key) => find
          .ancestor(
            of: find.byWidget(
              FocusManager.instance.primaryFocus!.context!.widget,
            ),
            matching: find.byKey(key),
          )
          .evaluate()
          .isNotEmpty;
      expect(on(const Key('end-back')), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(on(const Key('end-score')), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(score, 8);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(score, 7);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(on(const Key('end-back')), isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a remote gets from the credits to the score and back', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var score = 0, skipped = 0;
      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (context, set) => EndCreditsPanel(
              info: const EndingInfo(
                title: 'Show 1',
                hero: EndStat('You watched', '4h 48m', '12 episodes'),
                canScore: true,
              ),
              isTV: true,
              score: score,
              onStep: (by) => set(() => score = scoreAfter(score, by)),
              onSkip: () => skipped++,
              onFullScreen: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }

      await press(LogicalKeyboardKey.arrowRight);
      await press(LogicalKeyboardKey.arrowRight);
      await press(LogicalKeyboardKey.arrowRight);
      expect(score, 7);
      await press(LogicalKeyboardKey.arrowLeft);
      expect(score, 6);
      // Left lowers the score here, so Down is the way back.
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowLeft);
      expect(score, 6);
      await press(LogicalKeyboardKey.select);
      expect(skipped, 1);
      await tester.pumpWidget(const SizedBox());
    });

    test('the first press gives a 7, and the ends hold', () {
      expect(scoreAfter(0, 1), 7);
      expect(scoreAfter(0, -1), 7);
      expect(scoreAfter(10, 1), 10);
      expect(scoreAfter(1, -1), 1);
    });

    test('the time left reads short, and in full for screen readers', () {
      expect(timeLeft(const Duration(days: 3, hours: 4, minutes: 27)), (
        '3d 4h',
        '3 days 4 hours',
      ));
      expect(timeLeft(const Duration(hours: 1, minutes: 7)), (
        '1h 7m',
        '1 hour 7 minutes',
      ));
      expect(timeLeft(const Duration(minutes: 27, seconds: 9)), (
        '27m 9s',
        '27 minutes 9 seconds',
      ));
      expect(timeLeft(const Duration(seconds: 40)), (
        '0m 40s',
        '0 minutes 40 seconds',
      ));
    });

    testWidgets('with a phone remote the score waits on the phone', (
      tester,
    ) async {
      Widget view({String? note, bool shown = true}) => host(
        EndStatsView(
          info: const EndingInfo(
            title: 'Show 1',
            hero: EndStat('You watched', '4h 48m', '12 episodes'),
            canScore: true,
          ),
          isTV: true,
          score: 0,
          onStep: (_) {},
          scoreNote: note,
          scoreShown: shown,
          onNext: null,
          onBack: () {},
        ),
      );
      await tester.pumpWidget(view(note: 'Rate it on your phone'));
      expect(find.text('Rate it on your phone'), findsOneWidget);
      expect(find.byKey(const Key('end-score')), findsNothing);
      // Skipped on the phone: no score on the TV either.
      await tester.pumpWidget(view(shown: false));
      expect(find.text('Your score'), findsNothing);
      expect(find.byKey(const Key('end-score')), findsNothing);
    });

    testWidgets('a TV remote reaches the end screen over the playing picture', (
      tester,
    ) async {
      final surface = FocusNode(debugLabel: 'Picture');
      addTearDown(surface.dispose);
      var stats = false, backs = 0;
      late StateSetter set;
      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return Stack(
                children: [
                  Focus(
                    focusNode: surface,
                    autofocus: true,
                    child: const SizedBox(),
                  ),
                  if (stats)
                    EndFocus(
                      child: EndStatsView(
                        info: const EndingInfo(
                          title: 'Show 1',
                          hero: EndStat('You watched', '4h 48m', '12 episodes'),
                          canScore: true,
                        ),
                        isTV: true,
                        score: 0,
                        onStep: (_) {},
                        onNext: null,
                        onBack: () => backs++,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
      await tester.pump();
      expect(surface.hasPrimaryFocus, isTrue);
      set(() => stats = true);
      await tester.pump();
      await tester.pump();
      expect(surface.hasPrimaryFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(backs, 1);
    });

    testWidgets('caught up counts down to the next episode', (tester) async {
      final now = DateTime(2026, 11, 29, 18);
      await tester.pumpWidget(
        host(
          EndCaughtUpView(
            info: EndingInfo(
              title: 'Show 1',
              caughtUp: true,
              nextAt: now.add(const Duration(days: 3, hours: 4, minutes: 27)),
              nextEpisode: 10,
              aired: 9,
              total: 12,
              picks: picks,
            ),
            isTV: true,
            alertsOn: false,
            onAlerts: () {},
            onWait: () {},
            onBack: () {},
            now: () => now,
          ),
        ),
      );
      expect(
        find.text('All caught up, 9 of 12 episodes are out'),
        findsOneWidget,
      );
      expect(find.text('Episode 10 comes in'), findsOneWidget);
      expect(find.bySemanticsLabel('3 days 4 hours'), findsOneWidget);
      expect(find.byKey(const Key('end-alerts')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no date yet is said plainly', (tester) async {
      await tester.pumpWidget(
        host(
          EndCaughtUpView(
            info: const EndingInfo(title: 'Show 1', caughtUp: true),
            isTV: false,
            alertsOn: true,
            onAlerts: null,
            onWait: null,
            onBack: () {},
          ),
        ),
      );
      expect(find.text('The next episode has no date yet.'), findsOneWidget);
      expect(find.byKey(const Key('end-wait')), findsNothing);
    });

    testWidgets('the stamp and the credits panel fit a phone held sideways', (
      tester,
    ) async {
      const phone = Size(800, 360);
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const info = EndingInfo(
        title: 'A rather long show title that needs two lines',
        kicker: 'Series complete · 24 / 24',
        tracker: 'Marked completed on AniList',
        hero: EndStat('You watched', '9h 12m', '24 episodes'),
        stats: [
          EndStat('Longest night', '7 eps', 'Sat 15 Nov, until 02:40'),
          EndStat('Took you', '17 days', 'Mostly on the TV'),
        ],
        canScore: true,
      );
      await tester.pumpWidget(host(const EndStamp(info: info), size: phone));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(GoldStamp), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        host(
          EndCreditsPanel(
            info: info,
            isTV: false,
            score: 8,
            onStep: (_) {},
            onSkip: () {},
            onFullScreen: () {},
          ),
          size: phone,
        ),
      );
      expect(tester.takeException(), isNull);
      final picture = EndCreditsPanel.creditsPicture(phone);
      expect(picture.right, lessThan(phone.width / 2 + 20));
      expect(picture.bottom, lessThan(phone.height));
      expect(find.byKey(const Key('end-skip-credits')), findsOneWidget);
    });

    // A phone that steers a cast is held upright when the show ends.
    for (final (size, text) in [
      (const Size(412, 915), 1.0),
      (const Size(360, 640), 2.0),
    ]) {
      testWidgets('the end pages fit an upright phone, '
          '${size.width.round()} wide at ${text}x text', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final asked = <String>[];
        final info = EndingInfo(
          title: 'A rather long show title that needs two lines',
          kicker: 'Series complete · 24 / 24',
          tracker: 'Marked completed on AniList',
          hero: const EndStat('You watched', '9h 12m', '24 episodes'),
          stats: const [
            EndStat('Longest night', '7 eps', 'Sat 15 Nov, until 02:40'),
            EndStat('Took you', '17 days', 'Mostly on the TV'),
          ],
          canScore: true,
          whole: () => asked.add('whole'),
          picks: picks,
        );
        Future<void> page(Widget child) async {
          await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
          await tester.pump(const Duration(seconds: 1));
          expect(tester.takeException(), isNull);
        }

        Future<void> tap(Finder found) async {
          await tester.ensureVisible(found);
          await tester.pump();
          await tester.tap(found);
        }

        await page(
          EndStatsView(
            info: info,
            isTV: false,
            score: 8,
            onStep: (by) => asked.add('score $by'),
            onNext: () => asked.add('next'),
            onBack: () => asked.add('back'),
          ),
        );
        await tap(find.byKey(const Key('end-score-higher')));
        await tap(find.byKey(const Key('end-where-next')));
        await page(
          EndPicksView(
            info: info,
            isTV: false,
            heading: 'Where to next?',
            onBack: () => asked.add('back'),
          ),
        );
        await tap(find.byKey(const Key('end-whole')));
        await tap(find.byKey(const Key('end-back')));
        expect(find.byKey(const Key('end-pick-0')), findsOneWidget);
        expect(asked, ['score 1', 'next', 'whole', 'back']);
      });
    }
  });
}
