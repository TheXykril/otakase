import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/home_page.dart';
import 'package:otakase/ui/open_book.dart';
import 'package:otakase/ui/progress_thread.dart';
import 'package:otakase/ui/show_page.dart';

import 'auth_test.dart' show MemoryTokens, account, json;
import 'widget_test.dart' as fixture;

const story = Anime(
  id: 1,
  title: 'Story',
  episodes: 8,
  duration: 24,
  episodeArt: [
    {
      'episode': 3,
      'title': 'An actual episode title',
      'thumbnail': 'episode-3.jpg',
      'airdate': '1998-04-10',
    },
  ],
);

class DetailCatalog extends fixture.TestCatalog {
  @override
  Future<Anime> detail(Anime a, {required bool adult}) async => a;
}

Future<void> openShow(
  WidgetTester tester, {
  bool tv = false,
  bool resumed = false,
}) async {
  await fixture.launch(tester, tv: tv);
  await tester.pumpWidget(const SizedBox());
  final base = await fixture.services();
  final auth = AuthService(
    storage: MemoryTokens(),
    client: MockClient(
      (r) async => json({
        'data': {
          'Media': {
            'mediaListEntry': {
              'status': 'CURRENT',
              'progress': 3,
              'notes': '[otakase:4@90]',
            },
          },
        },
      }),
    ),
  );
  if (resumed) {
    auth.accounts['AniList'] = account('AniList');
    await base.store.progress(story, 2, 40, 1200);
  }
  final services = AppServices(
    catalog: DetailCatalog(),
    store: base.store,
    core: base.core,
    auth: auth,
  );
  await tester.pumpWidget(
    ImageSources(
      provider: (_) => const AssetImage('assets/otakase.png'),
      child: OtakaseApp(services: services, isTV: tv),
    ),
  );
  await tester.pumpAndSettle();
  Navigator.of(tester.element(find.byType(HomePage))).push(
    MaterialPageRoute<void>(
      builder: (_) => ShowPage(services: services, anime: story, isTV: tv),
    ),
  );
  await tester.pumpAndSettle();
  addTearDown(auth.dispose);
}

void main() {
  EpisodeStill still(WidgetTester tester, int ep) =>
      tester.widget(find.byKey(ValueKey('episode-$ep')));

  bool focused(WidgetTester tester, int ep) => Focus.of(
    tester.element(
      find
          .descendant(
            of: find.byKey(ValueKey('episode-$ep')),
            matching: find.byType(ClipRRect),
          )
          .first,
    ),
  ).hasFocus;

  for (final tv in [false, true]) {
    testWidgets(
      'the shelf opens at the real remote resume episode on ${tv ? 'TV' : 'phone'}',
      (tester) async {
        await openShow(tester, tv: tv, resumed: true);
        final fourth = find.byKey(const ValueKey('episode-4'));
        await tester.ensureVisible(find.byType(EpisodeShelf));
        await tester.pumpAndSettle();
        expect(fourth.hitTestable(), findsOneWidget);
        final left = find.descendant(
          of: fourth,
          matching: find.textContaining('min left'),
        );
        expect(tester.widget<Text>(left).style!.color, sealGold);
        expect(still(tester, 4).current, isTrue);
        expect(still(tester, 4).resumed, isTrue);
        expect(still(tester, 5).current, isFalse);
        expect(still(tester, 5).resumed, isFalse);
        unawaited(
          tester.state<EpisodeShelfState>(find.byType(EpisodeShelf)).show(1),
        );
        await tester.pumpAndSettle();
        final second = find.byKey(const ValueKey('episode-2'));
        for (final mark in ['Watched', '済']) {
          expect(
            find.descendant(of: second, matching: find.text(mark)),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('TV remote goes from Play to the episode to resume', (
    tester,
  ) async {
    await openShow(tester, tv: true, resumed: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused(tester, 4), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focused(tester, 5), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(focused(tester, 5), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('unstarted show marks no episode as current', (tester) async {
    await openShow(tester);
    await tester.ensureVisible(find.byType(EpisodeShelf));
    await tester.pumpAndSettle();
    expect(still(tester, 1).current, isFalse);
    expect(find.text('済'), findsNothing);
    unawaited(
      tester.state<EpisodeShelfState>(find.byType(EpisodeShelf)).show(2),
    );
    await tester.pumpAndSettle();
    final third = find.byKey(const ValueKey('episode-3'));
    expect(still(tester, 3).resumed, isFalse);
    expect(
      find.descendant(
        of: third,
        matching: find.text('An actual episode title'),
      ),
      findsOneWidget,
    );
    final image = tester.widget<CoverImage>(
      find.descendant(of: third, matching: find.byType(CoverImage)),
    );
    expect(image.url, 'episode-3.jpg');
    expect(
      find.byKey(const ValueKey('episode-cover-fallback-3')),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
  });

  for (final tv in [false, true]) {
    testWidgets(
      'hero uses the banner, or the cover made to fit, on ${tv ? 'TV' : 'phone'}',
      (tester) async {
        tester.view.physicalSize = tv
            ? const Size(1280, 720)
            : const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final height = tv ? 310.0 : 346.0;
        Future<void> art(Anime anime) async {
          await tester.pumpWidget(
            MaterialApp(
              home: ImageSources(
                provider: (_) => const AssetImage('assets/otakase.png'),
                child: Scaffold(
                  body: SizedBox(
                    height: height,
                    child: HeroArt(anime, height: height),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        await art(const Anime(id: 1, title: 'Story', cover: 'portrait.jpg'));
        final poster = find.byKey(const Key('hero-fallback-poster'));
        if (tv) {
          // Wide: a soft wash of the cover with the sharp cover framed in it.
          expect(
            find.byKey(const Key('hero-fallback-backdrop')),
            findsOneWidget,
          );
          expect(
            find.ancestor(of: poster, matching: find.byType(Opacity)),
            findsNothing,
          );
          expect(tester.getSize(poster).height, closeTo(height * .74, .01));
          expect(
            tester.getSize(poster).width / tester.getSize(poster).height,
            closeTo(2 / 3, .001),
          );
        } else {
          // A phone is about as wide as the cover: it fills the header.
          expect(find.byKey(const Key('hero-fallback-cover')), findsOneWidget);
          expect(find.byType(ImageFiltered), findsNothing);
          expect(poster, findsNothing);
        }
        await art(
          const Anime(
            id: 1,
            title: 'Story',
            cover: 'portrait.jpg',
            banner: 'landscape.jpg',
          ),
        );
        expect(find.byKey(const Key('hero-fallback-poster')), findsNothing);
        expect(
          tester.widget<CoverImage>(find.byType(CoverImage)).url,
          'landscape.jpg',
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'player timeline uses Shu for real played progress and keeps keyboard seek',
    (tester) async {
      double position = 30;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => KageSeekSlider(
                value: position,
                max: 100,
                onChangeStart: (_) {},
                onChanged: (v) => setState(() => position = v),
                onChangeEnd: (_) {},
              ),
            ),
          ),
        ),
      );
      final slider = find.byType(Slider);
      final theme = SliderTheme.of(tester.element(slider));
      expect(theme.activeTrackColor, shu);
      expect(theme.trackHeight, 5);
      expect(
        theme.thumbShape!.getPreferredSize(true, false),
        const Size.square(13),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(position, greaterThan(30));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
