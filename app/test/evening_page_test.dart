import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/evening.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/evening_dishes.dart';
import 'package:otakase/ui/evening_page.dart';
import 'package:otakase/ui/kitchen_closed.dart';
import 'package:otakase/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'search_test.dart' show codePoints;
import 'site_fixture.dart' hide shows;
import 'site_fixture.dart' as site show shows;

Anime show(int id, String name, int episodes) => Anime.fromJson({
  'id': id,
  'title': {'english': name, 'romaji': name},
  'episodes': episodes,
  'duration': 24,
  'status': 'FINISHED',
});

const film = MediaTitle(
  kind: 'movie',
  trakt: 5,
  title: 'Parasite',
  runtime: 132,
  status: 'released',
);
final apothecary = show(195516, 'The Apothecary Diaries', 24);

/// A profile with two shows that go on and a saved film.
Future<AppServices> stocked() async {
  final s = await services(
    site.shows.first,
    auth: AuthService(storage: MemoryTokens()),
  );
  for (final e in [...s.store.history]) {
    await s.store.hideContinue(e.anime.key, e.episode, e.updated);
  }
  await s.store.set('Content', 'both');
  await s.store.markWatched(apothecary, 5, true);
  await s.store.progress(apothecary, 6, 0, 1440);
  await Future<void>.delayed(const Duration(milliseconds: 5));
  await s.store.progress(show(212888, 'Overgeared', 12), 3, 480, 1440);
  s.movies.watchlist = [film];
  return s;
}

const phone = Size(412, 915), tv = Size(1280, 720);

void main() {
  readShows();
  setUp(() => eveningClock = () => DateTime(2026, 12, 30, 20, 41));
  tearDown(() => eveningClock = () => DateTime(2026, 12, 30, 12));

  Future<AppServices> pump(
    WidgetTester t,
    Size size,
    Widget Function(AppServices, bool) page, {
    double text = 1,
    bool desktop = false,
    Future<void> Function(AppServices)? before,
  }) async {
    setUpView(t, size, desktop: desktop);
    if (text != 1) {
      t.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }
    final isTV = size.width > 900;
    final s = (await t.runAsync(stocked))!;
    if (before != null) await t.runAsync(() => before(s));
    await t.pumpWidget(
      art(
        AppLayout(
          isTV: isTV,
          child: MaterialApp(
            theme: buildOtakaseTheme(isTV: isTV),
            home: const Scaffold(body: Text('Home')),
          ),
        ),
      ),
    );
    Navigator.push(
      t.element(find.text('Home')),
      OtakaseRoute<void>(builder: (_) => page(s, isTV)),
    ).ignore();
    for (var i = 0; i < 4; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await t.pump(const Duration(milliseconds: 300));
    }
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 11));
    });
    return s;
  }

  Widget menuPage(AppServices s, bool isTV) =>
      EveningPage(services: s, isTV: isTV);

  Evening evening({int more = 12}) => Evening(
    Menu([
      (Course.first, Dish.ofAnime(show(1, 'A', 12), 3).take(1)),
      (Course.main, Dish.ofTitle(film)),
      (Course.last, Dish.ofAnime(show(2, 'B', more), 3).take(1)),
    ], bed: DateTime(2026, 12, 30, 23, 45)),
    began: DateTime(2026, 12, 30, 17, 49),
  );
  Widget closedPage(AppServices s, bool isTV) =>
      KitchenClosed(services: s, evening: evening(), isTV: isTV);

  Finder button(String key) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byType(FocusBox),
  );

  testWidgets('the evening of the lists, over by bedtime', (t) async {
    await pump(t, phone, menuPage);
    expect(find.text('23:45'), findsOneWidget);
    for (final name in ['Overgeared', 'Parasite', 'The Apothecary Diaries']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('先'), findsOneWidget);
    expect(find.text('主'), findsOneWidget);
    expect(find.text('締'), findsOneWidget);
    expect(find.textContaining('then the phone goes dark'), findsOneWidget);
  });

  testWidgets('an earlier bedtime makes a shorter evening, and stays', (
    t,
  ) async {
    final s = await pump(t, phone, menuPage);
    for (var i = 0; i < 9; i++) {
      await t.tap(find.byKey(const Key('bed-earlier')));
      await t.pump();
    }
    expect(find.text('21:30'), findsOneWidget);
    expect(find.text('Parasite'), findsNothing);
    expect(s.store.integer(bedtimeKey), 21 * 60 + 30);
  });

  testWidgets('no bedtime that is already over', (t) async {
    eveningClock = () => DateTime(2026, 12, 30, 20, 48);
    await pump(t, phone, menuPage);
    for (var i = 0; i < 20; i++) {
      await t.tap(find.byKey(const Key('bed-earlier')));
      await t.pump();
    }
    expect(find.text('21:00'), findsOneWidget);
    expect(find.textContaining('Nothing fits before 21:00'), findsOneWidget);
    await t.tap(find.byKey(const Key('serve')), warnIfMissed: false);
    await t.pump();
    expect(find.byType(EveningPage), findsOneWidget);
  });

  testWidgets('an afternoon has no bedtime to remember', (t) async {
    eveningClock = () => DateTime(2026, 12, 30, 13, 5);
    final s = await pump(t, phone, menuPage);
    expect(find.text('Until'), findsOneWidget);
    expect(find.text('16:15'), findsOneWidget);
    await t.tap(find.byKey(const Key('bed-later')));
    await t.pump();
    expect(find.text('16:30'), findsOneWidget);
    expect(s.store.integer(bedtimeKey), 23 * 60 + 45);
  });

  testWidgets('something else serves another evening', (t) async {
    await pump(t, phone, menuPage);
    String seen() => [
      for (var i = 0; i < 4; i++)
        for (final e
            in find
                .descendant(
                  of: find.byKey(Key('course-$i')),
                  matching: find.byType(Text),
                )
                .evaluate())
          (e.widget as Text).data,
    ].join('|');
    final first = seen();
    await t.tap(find.byKey(const Key('something-else')));
    await t.pump();
    expect(seen(), isNot(first));
  });

  testWidgets('a paired TV is offered first', (t) async {
    await pump(
      t,
      phone,
      menuPage,
      before: (s) async {
        final tv = {'id': 't', 'name': 'TV', 'host': '192.168.1.8', 'port': 1};
        await s.auth.storage.write('lan.remote', jsonEncode({'t': tv}));
        await s.tvRemote.initialize();
      },
    );
    expect(find.text('Serve it on the TV'), findsOneWidget);
    expect(find.text('Serve it here'), findsOneWidget);
    expect(find.textContaining('then the TV goes dark'), findsOneWidget);
  });

  testWidgets('the remote starts on Serve it and reaches everything', (
    t,
  ) async {
    await pump(t, tv, menuPage);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Serve it');
    String at() => [
      for (final key in [
        'serve',
        'something-else',
        'bed-earlier',
        'bed-later',
        'course-0',
        'course-1',
        'course-2',
      ])
        if (find.byKey(Key(key)).evaluate().any(_holds)) key,
    ].join();
    Future<void> press(LogicalKeyboardKey key, String to) async {
      await t.sendKeyEvent(key);
      await t.pump(const Duration(milliseconds: 300));
      expect(at(), to);
    }

    await press(LogicalKeyboardKey.arrowDown, 'something-else');
    await press(LogicalKeyboardKey.arrowUp, 'serve');
    await press(LogicalKeyboardKey.arrowUp, 'bed-earlier');
    await press(LogicalKeyboardKey.arrowRight, 'bed-later');
    await press(LogicalKeyboardKey.arrowRight, 'course-0');
    await press(LogicalKeyboardKey.arrowRight, 'course-1');
    await press(LogicalKeyboardKey.arrowRight, 'course-2');
  });

  for (final (name, size, text, desktop) in [
    ('a small phone with large text', const Size(360, 640), 1.5, false),
    ('a small phone with huge text', const Size(320, 640), 2.0, false),
    ('a TV', tv, 1.0, false),
    ('a small window', const Size(960, 600), 1.0, true),
  ]) {
    testWidgets('both pages fit $name', (t) async {
      await pump(t, size, menuPage, text: text, desktop: desktop);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await pump(t, size, closedPage, text: text, desktop: desktop);
      expect(t.takeException(), isNull);
      expect(find.text('Kitchen is closed'), findsOneWidget);
    });
  }

  group('the strip on Home', () {
    Future<AppServices> own(WidgetTester t) async {
      SharedPreferences.setMockInitialValues({});
      return (await t.runAsync(stocked))!;
    }

    testWidgets('comes in the evening, with something to serve', (t) async {
      final s = await own(t);
      expect(EveningStrip.shown(s), isTrue);
      for (final hour in [12, 16, 23, 2]) {
        eveningClock = () => DateTime(2026, 12, 30, hour);
        expect(EveningStrip.shown(s), isFalse, reason: '$hour');
      }
    });

    testWidgets('gives up after five evenings, and opening it starts over', (
      t,
    ) async {
      final s = await own(t);
      for (var day = 1; day <= 5; day++) {
        eveningClock = () => DateTime(2026, 12, day, 20);
        expect(EveningStrip.shown(s), isTrue, reason: '$day');
        EveningStrip.offered(s);
        EveningStrip.offered(s);
        expect(EveningStrip.shown(s), isTrue, reason: '$day');
      }
      eveningClock = () => DateTime(2026, 12, 6, 20);
      expect(EveningStrip.shown(s), isFalse);
      await pump(t, phone, (_, isTV) => menuPage(s, isTV));
      expect(EveningStrip.shown(s), isTrue);
    });
  });

  group('kitchen is closed', () {
    testWidgets('says what was served', (t) async {
      await pump(t, phone, closedPage);
      expect(find.text('Three courses, 2 h 52 min.'), findsOneWidget);
      expect(find.text('One more episode'), findsOneWidget);
    });

    testWidgets('good night turns the light off until a key', (t) async {
      final s = await pump(t, tv, closedPage);
      s.awake.always = true;
      addTearDown(() => s.awake.always = false);
      await t.sendKeyEvent(LogicalKeyboardKey.select);
      await t.pump();
      expect(find.byKey(const Key('kitchen-dark')), findsOneWidget);
      expect(s.awake.screen, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(find.byType(KitchenClosed), findsNothing);
      expect(s.awake.screen, isTrue);
    });

    testWidgets('goes dark by itself', (t) async {
      await pump(t, phone, closedPage);
      await t.pump(const Duration(minutes: 1));
      expect(find.byKey(const Key('kitchen-dark')), findsNothing);
      await t.pump(const Duration(minutes: 3));
      expect(find.byKey(const Key('kitchen-dark')), findsOneWidget);
      await t.tap(find.byKey(const Key('kitchen-dark')));
      await t.pumpAndSettle();
      expect(find.byType(KitchenClosed), findsNothing);
    });

    testWidgets('nothing more to serve leaves only good night', (t) async {
      await pump(
        t,
        phone,
        (s, isTV) => KitchenClosed(
          services: s,
          evening: Evening(
            Menu([(Course.main, Dish.ofTitle(film))], bed: DateTime(2026)),
            began: DateTime(2026, 12, 30, 18),
          ),
          isTV: isTV,
        ),
      );
      expect(find.text('One course, 2 h 41 min.'), findsOneWidget);
      expect(find.text('One more episode'), findsNothing);
      expect(button('good-night'), findsOneWidget);
    });
  });

  testWidgets('an evening from a phone is looked up on the TV', (t) async {
    SharedPreferences.setMockInitialValues({});
    final s = (await t.runAsync(stocked))!;
    final sent = evening().menu.toJson();
    final menu = (await t.runAsync(() => menuFromPhone(s, sent)))!;
    expect([for (final c in menu.courses) c.$1], Course.values.take(3));
    expect(menu.courses[1].$2.title!.trakt, 5);
    expect(menu.bed, DateTime(2026, 12, 30, 23, 45));
    await expectLater(
      () => menuFromPhone(s, {'courses': <dynamic>[], 'bed': 0}),
      throwsStateError,
    );
  });

  testWidgets('the kanji are in the font', (t) async {
    final have = codePoints(
      await rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
    );
    for (final mark in ['献', '閉', for (final c in Course.values) c.kanji]) {
      expect(have, contains(mark.runes.single), reason: mark);
    }
  });
}

bool _holds(Element e) {
  final focus = FocusManager.instance.primaryFocus?.context;
  var inside = false;
  focus?.visitAncestorElements((a) => !(inside = a == e));
  return inside;
}
