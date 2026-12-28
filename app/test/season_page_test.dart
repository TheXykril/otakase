import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/in_season.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/page_groups.dart';
import 'package:otakase/ui/season_page.dart';
import 'package:otakase/ui/season_week.dart';
import 'package:otakase/ui/show_page.dart';
import 'package:otakase/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens, account;
import 'home_discovery_test.dart' show HomeCatalog, launchHome;
import 'in_season_test.dart' show fresh;
import 'site_fixture.dart' show art, fonts, setUpView;

const phone = Size(412, 915), tv = Size(1280, 720);
const winter = Season(2027, 0);

/// Five new anime. The fourth goes on from one that somebody may know.
final all = [
  fresh(1, 'Lantern Street', airs: DateTime(2027, 1, 6, 17, 45)),
  fresh(2, 'The Tea Thief', airs: DateTime(2027, 1, 4, 15), from: (2027, 1, 4)),
  fresh(3, 'Paper Moons', from: (2027, 1, 0)),
  fresh(4, 'Sword and Broom', airs: DateTime(2027, 1, 6, 15, 30), after: 40),
  fresh(5, 'Night Ferry', from: (2027, 1, 9)),
];

class _Catalog extends Catalog {
  bool down = false;
  @override
  Future<List<SeasonShow>> newAnime(Season season) async {
    if (down) throw const CatalogFailure('AniList is down.');
    return [for (final show in all) SeasonShow.fromJson(show)];
  }
}

/// Home with the same five, the first one two days away.
class _Home extends HomeCatalog {
  final asked = <Season>[];
  @override
  Future<List<SeasonShow>> newAnime(Season season) async {
    asked.add(season);
    final soon = DateTime.now().add(const Duration(days: 2));
    return [
      SeasonShow.fromJson(fresh(1, 'Lantern Street', airs: soon)),
      for (final show in all.skip(1)) SeasonShow.fromJson(show),
    ];
  }
}

Future<AppServices> someone({AuthService? auth}) async {
  SharedPreferences.setMockInitialValues({});
  return AppServices(
    catalog: _Catalog(),
    store: AppStore(await SharedPreferences.getInstance()),
    core: CoreClient(),
    auth: auth ?? AuthService(storage: MemoryTokens()),
  );
}

/// An AniList account that keeps what is saved to it.
AuthService signedIn(Map<int, String> list, {bool Function()? down}) {
  http.Response answer(Object data) =>
      http.Response(jsonEncode({'data': data}), 200);
  return AuthService(
    storage: MemoryTokens(),
    client: MockClient((request) async {
      if (down?.call() ?? false) return http.Response('', 500);
      final body = jsonDecode(request.body) as Map;
      final variables = body['variables'] as Map;
      if ((body['query'] as String).startsWith('mutation')) {
        list[variables['id'] as int] = variables['status'] as String;
        return answer({
          'SaveMediaListEntry': {'id': 1},
        });
      }
      if ((body['query'] as String).contains('MediaListCollection')) {
        return answer({
          'MediaListCollection': {
            'lists': [
              {
                'entries': [
                  for (final MapEntry(:key, :value) in list.entries)
                    {'status': value, 'progress': 0, 'media': fresh(key, '')},
                ],
              },
            ],
          },
        });
      }
      final status = list[variables['id']];
      return answer({
        'Media': {
          'mediaListEntry': status == null
              ? null
              : {'status': status, 'progress': 0},
        },
      });
    }),
  )..accounts['AniList'] = account('AniList');
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump(const Duration(milliseconds: 400));
  }
}

Future<AppServices> open(
  WidgetTester t, {
  Size size = phone,
  bool desktop = false,
  double text = 1,
  AppServices? services,
  AuthService? auth,
}) async {
  setUpView(t, size, desktop: desktop);
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final isTV = size.width > 900;
  final s = services ?? (await t.runAsync(() => someone(auth: auth)))!;
  await t.pumpWidget(
    art(
      AppLayout(
        isTV: isTV,
        child: MaterialApp(
          theme: buildOtakaseTheme(isTV: isTV),
          home: Builder(
            builder: (context) => Center(
              child: TextButton(
                autofocus: true,
                onPressed: () =>
                    openSchedule(context, s, isTV && !desktop, season: true),
                child: const Text('Home'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Home'));
  await settle(t);
  return s;
}

final keep = find.byKey(const Key('season-keep'));
final skip = find.byKey(const Key('season-skip'));
final back = find.byKey(const Key('season-back'));
final week = find.byKey(const Key('season-week'));

Future<void> press(WidgetTester t, Finder button) async {
  await t.ensureVisible(button);
  await t.pump();
  await t.tap(button);
  await settle(t);
}

/// From the week back to where it began.
Future<void> leave(WidgetTester t) async {
  for (var i = 0; i < 2; i++) {
    await t.binding.handlePopRoute();
    await settle(t);
  }
  expect(find.text('Home'), findsOneWidget);
}

String planned(AppServices s) =>
    [for (final a in s.store.localList('PLANNING')) a.id].join(' ');

void main() {
  setUpAll(fonts);
  setUp(() => seasonClock = () => DateTime(2026, 12, 26, 20, 41));

  testWidgets('one card after the other is kept or skipped', (t) async {
    final s = await open(t);
    expect(find.text('Winter 2027'), findsOneWidget);
    expect(find.text('0 of 5, 0 kept'), findsOneWidget);
    expect(find.text('Lantern Street'), findsOneWidget);
    expect(find.text('Action, slice of life, 12 episodes'), findsOneWidget);
    expect(find.text('From Wednesday 6 January, 17:45'), findsOneWidget);
    expect(week, findsNothing);
    await press(t, keep);
    expect(find.text('1 of 5, 1 kept'), findsOneWidget);
    expect(find.text('The Tea Thief'), findsOneWidget);
    await press(t, skip);
    expect(find.text('2 of 5, 1 kept'), findsOneWidget);
    expect(find.text('Paper Moons'), findsOneWidget);
    expect(find.text('From January'), findsOneWidget);
    expect(planned(s), '1');
  });

  testWidgets('the last answer can be taken back before it counts', (t) async {
    final s = await open(t);
    expect(back, findsNothing);
    await press(t, keep);
    expect(planned(s), isEmpty);
    await press(t, back);
    expect(find.text('0 of 5, 0 kept'), findsOneWidget);
    expect(find.text('Lantern Street'), findsOneWidget);
    expect(back, findsNothing);
    await press(t, keep);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Home'), findsOneWidget);
    expect(planned(s), '1');
    final picks = SeasonPicks.read(s.store, winter);
    expect(picks.kept, {1});
    expect(picks.unsent, isEmpty);
    expect((picks.count, picks.left), (5, 4));
  });

  testWidgets('a card is thrown right to keep it and left to skip it', (
    t,
  ) async {
    await open(t);
    final card = find.byKey(const Key('season-card'));
    await t.drag(card, const Offset(60, 0));
    await settle(t);
    expect(find.text('0 of 5, 0 kept'), findsOneWidget);
    await t.drag(card, const Offset(220, 0));
    await settle(t);
    expect(find.text('1 of 5, 1 kept'), findsOneWidget);
    await t.drag(card, const Offset(-220, 0));
    await settle(t);
    expect(find.text('2 of 5, 1 kept'), findsOneWidget);
    expect(find.text('Paper Moons'), findsOneWidget);
  });

  testWidgets('what goes on from a finished show comes first and says so', (
    t,
  ) async {
    final s = (await t.runAsync(someone))!;
    await t.runAsync(
      () => s.store.setLocalStatus(
        Anime.fromJson({
          'id': 40,
          'title': {'english': 'Sword and Broom'},
        }),
        'COMPLETED',
      ),
    );
    await open(t, services: s);
    expect(
      find.text('You finished Sword and Broom, first season'),
      findsOneWidget,
    );
    await press(t, skip);
    expect(find.text('Lantern Street'), findsOneWidget);
  });

  testWidgets('the end leads to the week and to what was skipped', (t) async {
    await open(t);
    for (final answer in [keep, keep, skip, keep, keep]) {
      await press(t, answer);
    }
    expect(find.text('That was all of Winter 2027'), findsOneWidget);
    await press(t, find.byKey(const Key('season-week-button')));
    expect(find.text('Your winter week'), findsOneWidget);
    expect(find.text('4 kept from 5'), findsOneWidget);
    double y(String text) => t.getTopLeft(find.text(text)).dy;
    expect(y('The Tea Thief'), lessThan(y('Sword and Broom')));
    expect(y('Sword and Broom'), lessThan(y('Lantern Street')));
    expect(y('Lantern Street'), lessThan(y('Night Ferry')));
    expect(find.text('17:45'), findsOneWidget);
    expect(find.text('From 9 January'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t);
    await press(t, find.byKey(const Key('season-again')));
    expect(find.text('4 of 5, 4 kept'), findsOneWidget);
    expect(find.text('Paper Moons'), findsOneWidget);
  });

  testWidgets('the week turns on the notes for first episodes', (t) async {
    final s = await open(t, size: const Size(1280, 800), desktop: true);
    await press(t, keep);
    await press(t, week);
    final alerts = find.byKey(const Key('season-alerts'));
    expect(alerts, findsOneWidget);
    await press(t, alerts);
    expect(s.store.flag('EpisodeAlerts'), isTrue);
    expect(alerts, findsNothing);
    expect(
      find.text('Otakase tells you when each one starts, while it is open.'),
      findsOneWidget,
    );
    await leave(t);
  });

  testWidgets('a card and a show of the week open its page', (t) async {
    await open(t);
    await press(t, find.byKey(const Key('season-card')));
    expect(find.byType(ShowPage), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t);
    await press(t, keep);
    await press(t, week);
    await press(t, find.byKey(const Key('season-week-1')));
    expect(find.byType(ShowPage), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  group('with AniList', () {
    testWidgets('only what is on no list has a card, and keeping plans it', (
      t,
    ) async {
      final list = {2: 'CURRENT', 3: 'PLANNING', 5: 'DROPPED'};
      await open(t, auth: signedIn(list));
      expect(find.text('3 of 5, 2 kept'), findsOneWidget);
      await press(t, keep);
      await press(t, keep);
      expect(find.text('That was all of Winter 2027'), findsOneWidget);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(list, {
        1: 'PLANNING',
        2: 'CURRENT',
        3: 'PLANNING',
        4: 'PLANNING',
        5: 'DROPPED',
      });
    });

    testWidgets('what could not be sent is sent the next time', (t) async {
      final list = <int, String>{};
      var down = false;
      final auth = signedIn(list, down: () => down);
      final s = await open(t, auth: auth);
      down = true;
      await press(t, keep);
      await press(t, skip);
      expect(
        find.text('Lantern Street is kept here. Your list gets it next time.'),
        findsOneWidget,
      );
      expect(SeasonPicks.read(s.store, winter).unsent, {1});
      await t.binding.handlePopRoute();
      await settle(t);
      down = false;
      await t.pumpWidget(const SizedBox());
      await open(t, services: s);
      expect(list, {1: 'PLANNING'});
      expect(SeasonPicks.read(s.store, winter).unsent, isEmpty);
    });

    testWidgets('a list that cannot be read is not written over', (t) async {
      final list = {1: 'CURRENT'};
      var down = true;
      await open(t, auth: signedIn(list, down: () => down));
      expect(find.text('Lantern Street'), findsOneWidget);
      down = false;
      await press(t, keep);
      await press(t, keep);
      await press(t, skip);
      expect(list, {1: 'CURRENT', 2: 'PLANNING'});
    });
  });

  testWidgets('a season that does not load can be asked for again', (t) async {
    final s = (await t.runAsync(someone))!;
    (s.catalog as _Catalog).down = true;
    await open(t, services: s);
    expect(keep, findsNothing);
    (s.catalog as _Catalog).down = false;
    await press(t, find.text('Retry'));
    expect(find.text('Lantern Street'), findsOneWidget);
  });

  testWidgets('a remote goes through the cards and down to the week', (
    t,
  ) async {
    await open(t, size: tv);
    Future<void> key(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await settle(t);
    }

    bool on(Finder part) => find
        .ancestor(
          of: find.byElementPredicate(
            (e) => e == FocusManager.instance.primaryFocus?.context,
          ),
          matching: part,
        )
        .evaluate()
        .isNotEmpty;
    expect(on(keep), isTrue);
    await key(LogicalKeyboardKey.select);
    expect(find.text('1 of 5 new anime seen, 1 kept'), findsOneWidget);
    expect(find.text('From Monday 4 January, 15:00'), findsOneWidget);
    expect(on(keep), isTrue);
    await key(LogicalKeyboardKey.arrowUp);
    expect(on(find.byKey(const ValueKey('tab-旬'))), isTrue);
    await key(LogicalKeyboardKey.arrowDown);
    expect(on(keep), isTrue);
    await key(LogicalKeyboardKey.arrowLeft);
    expect(on(skip), isTrue);
    await key(LogicalKeyboardKey.arrowLeft);
    expect(on(find.byKey(const Key('season-card'))), isTrue);
    await key(LogicalKeyboardKey.arrowDown);
    expect(on(week), isTrue);
    await key(LogicalKeyboardKey.select);
    expect(find.byType(SeasonWeekPage), findsOneWidget);
    expect(on(find.byKey(const Key('season-week-1'))), isTrue);
  });

  for (final (name, size, text, desktop) in [
    ('a phone', phone, 1.0, false),
    ('a small phone with large text', const Size(360, 640), 1.5, false),
    ('a small phone with huge text', const Size(320, 640), 2.0, false),
    ('a phone on its side', const Size(880, 400), 1.0, false),
    ('a TV', tv, 1.0, false),
    ('a computer', const Size(1600, 900), 1.0, true),
    ('a small window', const Size(960, 600), 1.0, true),
  ]) {
    testWidgets('cards, end and week fit $name', (t) async {
      await open(t, size: size, text: text, desktop: desktop);
      expect(t.takeException(), isNull);
      expect(keep.hitTestable(), findsOneWidget);
      await press(t, keep);
      await press(t, week);
      expect(find.byType(SeasonWeekPage), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.binding.handlePopRoute();
      await settle(t);
      for (var i = 0; i < 4; i++) {
        await press(t, keep);
      }
      expect(find.text('That was all of Winter 2027'), findsOneWidget);
      expect(t.takeException(), isNull);
      await press(t, find.byKey(const Key('season-week-button')));
      expect(t.takeException(), isNull);
      await leave(t);
    });
  }

  group('the strip on Home', () {
    Future<AppServices> own(WidgetTester t) async {
      final s = (await t.runAsync(someone))!;
      await t.runAsync(
        () => s.store.markWatched(Anime.fromJson(all.first), 1, true),
      );
      return s;
    }

    testWidgets('comes around the start of a season', (t) async {
      final s = await own(t);
      bool on(int year, int month, int day) {
        seasonClock = () => DateTime(year, month, day, 12);
        return SeasonStrip.shown(s);
      }

      expect(on(2026, 12, 10), isFalse);
      expect(on(2026, 12, 11), isTrue);
      expect(on(2027, 1, 28), isTrue);
      expect(on(2027, 1, 30), isFalse);
      await s.store.set('Content', 'movies');
      expect(on(2027, 1, 5), isFalse);
    });

    testWidgets('goes once every card has an answer', (t) async {
      final s = await own(t);
      expect(SeasonStrip.shown(s), isTrue);
      await SeasonPicks(count: 85, left: 1).save(s.store, winter);
      expect(SeasonStrip.shown(s), isTrue);
      await SeasonPicks(count: 85).save(s.store, winter);
      expect(SeasonStrip.shown(s), isFalse);
    });

    testWidgets('gives up after five days, until the next season', (t) async {
      final s = await own(t);
      for (var day = 20; day < 25; day++) {
        seasonClock = () => DateTime(2026, 12, day);
        expect(SeasonStrip.shown(s), isTrue, reason: '$day');
        SeasonStrip.offered(s);
        await t.pump();
      }
      expect(SeasonStrip.shown(s), isTrue);
      seasonClock = () => DateTime(2026, 12, 25);
      expect(SeasonStrip.shown(s), isFalse);
      seasonClock = () => DateTime(2027, 3, 20);
      expect(SeasonStrip.shown(s), isTrue);
    });

    testWidgets('leads to the stack, and first episodes join Home', (t) async {
      final catalog = _Home();
      final s = await launchHome(t, catalog: catalog);
      final next = find.byKey(const ValueKey('next-al:1'));
      expect(find.byType(SeasonStrip), findsNothing);
      await s.store.markWatched(Anime.fromJson(fresh(99, 'Old Song')), 1, true);
      await t.pumpAndSettle();
      expect(find.byType(SeasonStrip), findsOneWidget);
      expect(catalog.asked, isEmpty);
      expect(next, findsNothing);

      await t.ensureVisible(find.byType(SeasonStrip));
      await t.pumpAndSettle();
      await t.tap(find.byType(SeasonStrip));
      await t.pumpAndSettle();
      await t.tap(keep);
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(catalog.asked, everyElement(winter));
      expect(next, findsOneWidget);
      expect(
        find.descendant(of: next, matching: find.text('Lantern Street')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: next, matching: find.text('Episode 1')),
        findsOneWidget,
      );
      expect(find.text('4 new anime left to look at'), findsOneWidget);
    });
  });
}
