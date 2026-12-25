import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/player/track_labels.dart';
import 'package:otakase/ui/player_notes.dart';
import 'package:otakase/ui/settings.dart';

import 'site_fixture.dart' show setUpView;
import 'widget_test.dart' as fixture;

void main() {
  Widget page(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('the note says why the opening was skipped and plays it', (
    tester,
  ) async {
    setUpView(tester, const Size(360, 640));
    var played = 0;
    await tester.pumpWidget(
      page(
        OpeningNote(
          known: (episode: 3, heard: true),
          isTV: false,
          onPlay: () => played++,
        ),
      ),
    );
    expect(
      find.text('Opening skipped, you heard it in episode 3'),
      findsOneWidget,
    );
    await tester.tap(find.text('Play it'));
    expect(played, 1);
    await tester.pumpWidget(
      page(
        OpeningNote(
          known: (episode: 3, heard: false),
          isTV: true,
          onPlay: () {},
        ),
      ),
    );
    expect(find.text('Opening skipped, like in episode 3'), findsOneWidget);
  });

  testWidgets('the held speed is named without needless decimals', (
    tester,
  ) async {
    await tester.pumpWidget(page(const HeldSpeed(2, isTV: true)));
    expect(find.text('2×'), findsOneWidget);
    await tester.pumpWidget(page(const HeldSpeed(3.25, isTV: true)));
    expect(find.text('3.25×'), findsOneWidget);
  });

  testWidgets('second subtitles stay over every line of the first', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<double> bottom(String first, {bool alone = false}) async {
      await tester.pumpWidget(
        page(
          SecondSubtitleLine(
            first: first,
            second: 'Second',
            picture: const Size(1920, 1080),
            size: 44,
            alone: alone,
          ),
        ),
      );
      return tester.getRect(find.byKey(const Key('second-subtitles'))).bottom;
    }

    // The picture is 720 high here, with 40 of black under it.
    final one = await bottom('One line');
    expect(one, lessThan(800 - 40 - 34 - 44));
    expect(await bottom('Two\nlines'), closeTo(one - 44, .1));
    expect(await bottom('Wide words ' * 14), lessThan(one - 43));
    expect(await bottom(''), one);
    expect(await bottom('', alone: true), closeTo(one + 44, .1));
  });

  testWidgets('second subtitles say nothing between lines', (tester) async {
    await tester.pumpWidget(
      page(
        const SecondSubtitleLine(
          first: 'First',
          second: ' ',
          picture: Size.zero,
          size: 44,
        ),
      ),
    );
    expect(find.byKey(const Key('second-subtitles')), findsNothing);
  });

  test('second subtitles are chosen by language, each once', () {
    expect(
      secondChoices([
        (language: 'eng', title: null),
        (language: null, title: 'English [CC]'),
        (language: 'pt-BR', title: 'Brazil'),
        (language: 'pol', title: null),
        (language: null, title: 'Subtitles'),
        (language: 'und', title: null),
      ]),
      {
        'off': 'Off',
        'english': 'English',
        'portuguese': 'Portuguese',
        'pol': 'Pol',
      },
    );
  });

  testWidgets('settings tell when openings are skipped', (tester) async {
    setUpView(tester, const Size(1280, 720));
    final services = await fixture.services();
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(services: services, isTV: true, section: 'Playback'),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.text('Skip openings');
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('After the first time'), findsOneWidget);
    for (final (name, skip, once) in [
      ('Always', true, false),
      ('Never', false, true),
      ('After the first time', true, true),
    ]) {
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
      expect(services.store.flag('SkipOp'), skip);
      expect(services.store.flag('OpeningOnce'), once);
      expect(find.text(name), findsOneWidget);
    }
  });
}
