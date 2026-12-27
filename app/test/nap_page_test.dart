// What somebody sees who fell asleep in front of the player: the question
// over the picture, the way back the day after, and the card on Home.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/nap.dart';
import 'package:otakase/main.dart';
import 'package:otakase/player/awake.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/nap_page.dart';
import 'package:otakase/ui/still_awake.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/words/dates.dart';

import 'search_test.dart' show codePoints;
import 'site_fixture.dart';

/// Awake in 5, then [count] in all, on [screen].
Nap night({
  int count = 4,
  bool ended = false,
  String screen = 'phone',
  Anime? anime,
}) {
  final stop = DateTime.now().subtract(const Duration(hours: 12));
  return Nap(
    anime: anime ?? shows.first,
    before: 4,
    screen: screen,
    ended: ended,
    spots: [
      for (var i = 0; i < count; i++)
        NapSpot(
          episode: 5 + i,
          position: i == 0
              ? 760
              : i < count - 1
              ? 0
              : ended
              ? 1440
              : 190,
          length: 1440,
          at: stop.millisecondsSinceEpoch,
          done: i < count - 1 || ended,
        ),
    ],
  );
}

void main() {
  readShows();
  setUpAll(loadArt);

  Widget app(Widget home, {bool tv = false}) => art(
    AppLayout(
      isTV: tv,
      child: MaterialApp(
        theme: buildOtakaseTheme(isTV: tv),
        home: home,
      ),
    ),
  );

  Future<AppServices> open(
    WidgetTester tester,
    Nap nap, {
    Size size = const Size(412, 915),
    double text = 1,
    bool tv = false,
  }) async {
    setUpView(tester, size);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final s = await services(shows.first);
    await Naps(s).save(nap);
    await tester.pumpWidget(app(const Scaffold(), tv: tv));
    openNap(tester.element(find.byType(Scaffold)), s, nap, tv);
    await tester.pumpAndSettle();
    return s;
  }

  String go(WidgetTester tester) =>
      tester.widget<AppButton>(find.byKey(const Key('nap-go'))).label;

  testWidgets('its kanji is in the font', (tester) async {
    final font = codePoints(
      await rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
    );
    expect(font, contains('眠'.runes.single));
  });

  test('the night is called what people call it', () {
    final now = DateTime(2026, 12, 25, 9);
    expect(nightName(DateTime(2026, 12, 25, 1), now), 'last night');
    expect(nightName(DateTime(2026, 12, 24, 23), now), 'last night');
    expect(
      nightName(DateTime(2026, 12, 25, 1), DateTime(2026, 12, 25, 4)),
      'tonight',
    );
    expect(nightName(DateTime(2026, 12, 23, 2), now), 'on Tuesday night');
  });

  testWidgets('any episode of the night can be picked', (tester) async {
    final s = await open(tester, night());
    expect(find.text('Episode 5, 12:40'), findsOneWidget);
    expect(find.text('Episode 6'), findsOneWidget);
    expect(find.text('Episode 8, 03:10'), findsOneWidget);
    expect(go(tester), 'Go back to episode 5');
    expect(
      find.text('Episodes 5 to 7 become unwatched again.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('nap-2')));
    await tester.pump();
    expect(go(tester), 'Go back to episode 7');
    expect(find.text('Episode 7 becomes unwatched again.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nap-3')));
    await tester.pump();
    expect(go(tester), 'Go on with episode 8');
    expect(find.textContaining('unwatched'), findsNothing);

    await tester.tap(find.byKey(const Key('nap-all')));
    await tester.pumpAndSettle();
    expect(find.byType(NapPage), findsNothing);
    expect(Naps(s).last, isNull);
  });

  testWidgets('the remote walks over the night', (tester) async {
    await open(
      tester,
      night(screen: 'tv'),
      size: const Size(1280, 720),
      tv: true,
    );
    bool on(String key) {
      final focus = FocusManager.instance.primaryFocus!.context!;
      var found = false;
      focus.visitAncestorElements((e) {
        found = found || e.widget.key == Key(key);
        return !found;
      });
      return found;
    }

    expect(on('nap-go'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(on('nap-0'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(on('nap-1'), isTrue);
    expect(go(tester), 'Go back to episode 6');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(on('nap-go'), isTrue);
    expect(go(tester), 'Go back to episode 6');
  });

  for (final (name, size, text, tv) in [
    ('phone', const Size(360, 640), 2.0, false),
    ('computer', const Size(960, 600), 1.5, true),
  ]) {
    testWidgets('$name fits where room is shortest', (tester) async {
      await open(tester, night(count: 7), size: size, text: text, tv: tv);
      expect(tester.takeException(), isNull);
      Navigator.pop(tester.element(find.byType(NapPage)));
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        app(
          Scaffold(
            body: SingleChildScrollView(
              child: NapCard(
                services: await services(shows.first),
                nap: night(),
                isTV: tv,
              ),
            ),
          ),
          tv: tv,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        app(
          StillAwake(faded: ValueNotifier(0), isTV: tv, onAwake: () {}),
          tv: tv,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Home has it until it is over', (tester) async {
    setUpView(tester, const Size(412, 915));
    final s = await services(shows.first);
    await Naps(s).save(night(ended: true));
    await tester.pumpWidget(art(OtakaseApp(services: s, isTV: false)));
    await tester.pumpAndSettle();
    expect(
      find.text('You were last awake in episode 5, at 12:40.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('nap-on')));
    await tester.pumpAndSettle();
    expect(find.byType(NapCard), findsNothing);

    // 18+ shows stay off Home.
    const adult = Anime(id: 9, title: 'Late show', isAdult: true);
    await Naps(s).save(night(anime: adult));
    await tester.pumpAndSettle();
    expect(find.byType(NapCard), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the question takes the keys from the player', (tester) async {
    setUpView(tester, const Size(1280, 720));
    var time = DateTime(2026, 12, 25, 22);
    nightClock = () => time;
    addTearDown(() => nightClock = DateTime.now);
    var episode = 5, pressed = 0;
    final n = NightWatch(
      here: () => NapSpot(
        episode: episode,
        length: 1440,
        at: time.millisecondsSinceEpoch,
      ),
      before: () => 4,
      watched: (s) => s.episode < episode,
      volume: (_) {},
      stop: ({required ended}) async {},
    )..playing(asks: true);
    addTearDown(n.dispose);
    await tester.pumpWidget(
      app(
        NightCover(
          night: n,
          isTV: true,
          child: AppButton(
            label: 'Pause',
            isTV: true,
            autofocus: true,
            onPressed: () => pressed++,
          ),
        ),
        tv: true,
      ),
    );
    await tester.pump();
    for (episode in [6, 7]) {
      time = time.add(const Duration(minutes: 40));
      n.playing(asks: true);
    }
    await tester.pump();
    await tester.pump();
    expect(find.text('Still awake?'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.text('Still awake?'), findsNothing);
    expect(pressed, 0);

    for (episode in [8, 9]) {
      time = time.add(const Duration(minutes: 40));
      n.playing(asks: true);
    }
    await tester.pump(const Duration(minutes: 2));
    await tester.pump();
    expect(find.text('Stopped at ${clockTime(time)}'), findsOneWidget);
  });
}
