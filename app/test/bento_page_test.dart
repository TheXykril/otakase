import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/bento.dart';
import 'package:otakase/data/bento_kitchen.dart';
import 'package:otakase/data/downloads.dart';
import 'package:otakase/data/evening.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/bento_box.dart';
import 'package:otakase/ui/bento_page.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/downloads_page.dart' show DownloadsPage;
import 'package:otakase/ui/night_packing.dart';
import 'package:otakase/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'search_test.dart' show codePoints;
import 'site_fixture.dart' hide shows;
import 'site_fixture.dart' as site show shows;

/// A device with room on it, on Wi-Fi unless [mobile].
class Device extends CoreClient {
  int free = 38 << 30;
  bool mobile = false;
  @override
  Future<bool> metered() async => mobile;
  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async => switch (input['operation']) {
    'download_space' => {'free': free},
    'match' || 'resolve' => throw const CoreFailure('not_found', 'No copy'),
    _ => <String, dynamic>{},
  };
}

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
  title: 'Interstellar',
  runtime: 169,
  status: 'released',
);
final apothecary = show(195516, 'The Apothecary Diaries', 24),
    overgeared = show(212888, 'Overgeared', 12);
Bite episode(Anime a, int n) => Bite(anime: a, episode: n, length: 1440);
final box = [
  Bite.of(Dish.ofTitle(film), Dish.ofTitle(film).servings.first),
  episode(overgeared, 3),
  episode(overgeared, 4),
  episode(apothecary, 6),
];
DownloadItem file(Bite b, {String state = 'done'}) => DownloadItem(
  id: b.anime == null ? 'title:${b.show}:' : 'anime:${b.show}:${b.episode}:sub',
  kind: b.anime == null ? 'movie' : 'anime',
  title: b.name,
  label: '',
  base: '/x/${b.id}',
  state: state,
  bytes: 300 << 20,
  total: 400 << 20,
  path: '/x/${b.id}.mp4',
  meta: const {'packed': true},
);

const phone = Size(412, 915), desk = Size(1280, 800);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);
  late Device device;
  setUp(() {
    device = Device();
    BentoKitchen.online = () async => true;
    BentoKitchen.keepPicture = (_) async {};
  });

  /// Two shows that go on and a saved film.
  Future<AppServices> stocked() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppServices(
      catalog: SiteCatalog(site.shows.first),
      store: AppStore(await SharedPreferences.getInstance()),
      core: device,
      auth: AuthService(storage: MemoryTokens()),
    );
    await s.store.set('Content', 'both');
    await s.store.markWatched(apothecary, 5, true);
    await s.store.progress(apothecary, 6, 0, 1440);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await s.store.progress(overgeared, 3, 480, 1440);
    s.movies.watchlist = [film];
    return s;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<AppServices> pump(
    WidgetTester t, {
    Size size = phone,
    double text = 1,
    bool desktop = false,
    Future<void> Function(AppServices)? before,
    Widget Function(AppServices, bool)? page,
  }) async {
    setUpView(t, size, desktop: desktop);
    if (text != 1) {
      t.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }
    final wide = size.width > 900;
    final s = (await t.runAsync(stocked))!;
    if (before != null) await t.runAsync(() => before(s));
    await t.pumpWidget(
      art(
        AppLayout(
          isTV: wide,
          child: MaterialApp(
            theme: buildOtakaseTheme(isTV: wide),
            home: const Scaffold(body: Text('Home')),
          ),
        ),
      ),
    );
    Navigator.push(
      t.element(find.text('Home')),
      OtakaseRoute<void>(
        builder: (_) =>
            page?.call(s, wide) ?? BentoPage(services: s, isTV: wide),
      ),
    ).ignore();
    await settle(t);
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 11));
    });
    return s;
  }

  /// A box for a trip with everything in it saved.
  Future<void> packed(AppServices s) async {
    s.downloads.items.addAll(box.map(file));
    await s.bento.pack(Bento(box, hours: 5, packed: DateTime.now()));
  }

  bool enabled(WidgetTester t, String key) =>
      t.widget<AppButton>(find.byKey(Key(key))).onPressed != null;
  Future<void> tap(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(Key(key)));
    await t.tap(find.byKey(Key(key)));
    await settle(t);
  }

  testWidgets('a trip is filled from the lists, a longer one with more', (
    t,
  ) async {
    await pump(t);
    expect(find.text('4 h'), findsOneWidget);
    expect(find.text('Interstellar'), findsOneWidget);
    expect(find.text('Overgeared'), findsWidgets);
    expect(find.textContaining('of 38\u00a0GB free'), findsOneWidget);
    final few = find.byType(BiteTile).evaluate().length;
    await tap(t, 'trip-longer');
    await tap(t, 'trip-longer');
    expect(find.text('6 h'), findsOneWidget);
    expect(find.byType(BiteTile).evaluate().length, greaterThan(few));
  });

  testWidgets('packing shows what could not be saved, and says so', (t) async {
    final s = await pump(t);
    await tap(t, 'pack');
    await settle(t);
    expect(find.text('Your bento'), findsOneWidget);
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(s.bento.bento!.hours, 4);
    await t.tap(find.byType(BiteTile).first);
    await settle(t);
    expect(find.text('Try again'), findsOneWidget);
    await t.tap(find.text('Leave it out'));
    await settle(t);
    expect(find.text('Interstellar'), findsNothing);
  });

  testWidgets('too little room says so and packs nothing', (t) async {
    device.free = 1 << 30;
    await pump(t);
    expect(find.textContaining('A shorter trip needs less'), findsOneWidget);
    expect(enabled(t, 'pack'), isFalse);
  });

  testWidgets('mobile data is asked about first', (t) async {
    device.mobile = true;
    final s = await pump(t);
    await tap(t, 'pack');
    expect(find.text('Pack on mobile data?'), findsOneWidget);
    await t.tap(find.text('Not now'));
    await settle(t);
    expect(s.bento.bento, isNull);
    expect(enabled(t, 'pack'), isTrue);
  });

  testWidgets('a compartment can be exchanged or left out', (t) async {
    await pump(t);
    await t.tap(find.text('Interstellar'));
    await settle(t);
    await t.tap(find.text('Leave it out'));
    await settle(t);
    expect(find.text('Interstellar'), findsNothing);
    expect(find.byKey(const Key('free-time')), findsOneWidget);
    await tap(t, 'free-time');
    await t.tap(find.textContaining('Interstellar'));
    await settle(t);
    expect(find.text('Interstellar'), findsOneWidget);
  });

  testWidgets('something else packs another box', (t) async {
    await pump(t);
    List<String> seen() => [
      for (final tile in t.widgetList<BiteTile>(find.byType(BiteTile)))
        tile.bite.id,
    ];
    await tap(t, 'trip-longer');
    final first = seen();
    await tap(t, 'something-else');
    expect(seen(), isNot(first));
  });

  testWidgets('without internet the box is what there is', (t) async {
    BentoKitchen.online = () async => false;
    final s = await pump(
      t,
      before: (s) async {
        await packed(s);
        await s.store.markWatched(overgeared, 3, true);
      },
    );
    expect(find.textContaining('No internet.'), findsOneWidget);
    expect(find.byKey(const Key('keep-watching')), findsOneWidget);
    expect(find.byKey(const Key('pack-another')), findsNothing);
    expect(s.bento.stateOf(box[1]), Packing.eaten);
    expect(find.text('Empty boxes are what you finished.'), findsNothing);
    expect(
      find.textContaining('Empty boxes are what you finished.'),
      findsOneWidget,
    );
  });

  testWidgets('throwing it out asks first', (t) async {
    final s = await pump(t, before: packed);
    await tap(t, 'throw-out');
    await t.tap(find.text('Keep it'));
    await settle(t);
    expect(s.downloads.items, hasLength(4));
    await tap(t, 'throw-out');
    await t.tap(find.widgetWithText(TextButton, 'Throw it out'));
    for (var i = 0; i < 3; i++) {
      await settle(t);
    }
    expect(s.downloads.items, isEmpty);
    expect(find.byType(BentoPage), findsNothing);
  });

  testWidgets('another box in place of one with things unseen asks first', (
    t,
  ) async {
    await pump(
      t,
      before: packed,
      page: (s, wide) => BentoPage(services: s, isTV: wide, plan: true),
    );
    await tap(t, 'trip-shorter');
    await tap(t, 'pack');
    expect(find.text('Pack this one instead?'), findsOneWidget);
  });

  testWidgets('the night switch stays on this device', (t) async {
    final s = await pump(t);
    await tap(t, 'night-packing');
    expect(s.store.flag(nightPackingKey), isTrue);
  });

  for (final (name, size, desktop, text) in [
    ('a small phone', const Size(320, 640), false, 1.0),
    ('large text', const Size(360, 740), false, 2.0),
    ('a computer', desk, true, 1.0),
    ('a small window', const Size(960, 600), true, 1.0),
  ]) {
    testWidgets('fits $name', (t) async {
      await pump(t, size: size, desktop: desktop, text: text);
      expect(find.byType(BiteTile), findsWidgets);
      for (var i = 0; i < 14; i++) {
        await t.ensureVisible(find.byKey(const Key('trip-longer')));
        await t.tap(find.byKey(const Key('trip-longer')));
        await t.pump();
      }
      expect(find.text('18 h'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('a packed one fits $name', (t) async {
      await pump(t, size: size, desktop: desktop, text: text, before: packed);
      expect(find.byType(BiteTile), findsNWidgets(4));
      expect(t.takeException(), isNull);
    });
  }

  group('the strip', () {
    Widget strip(AppServices s, bool wide, {bool always = false}) => Scaffold(
      body: BentoStrip(services: s, isTV: wide, always: always),
    );
    final line = find.byKey(const Key('bento-strip'));

    testWidgets('is only there with a box to go on with', (t) async {
      final s = await pump(t, page: strip);
      expect(line, findsNothing);
      await t.runAsync(() => packed(s));
      await settle(t);
      expect(find.text('Your bento'), findsOneWidget);
      await t.runAsync(() async {
        await s.movies.markWatched(film, true);
        await s.store.markWatched(overgeared, 3, true);
        await s.store.markWatched(overgeared, 4, true);
        await s.store.markWatched(apothecary, 6, true);
      });
      await settle(t);
      expect(line, findsNothing);
    });

    testWidgets('shows what a night packed only without internet', (t) async {
      final s = await pump(
        t,
        page: strip,
        before: (s) async {
          s.downloads.items.addAll(box.map(file));
          await s.bento.pack(Bento(box, packed: DateTime.now()));
        },
      );
      expect(line, findsNothing);
      BentoKitchen.online = () async => false;
      await t.runAsync(s.bento.look);
      await settle(t);
      expect(find.textContaining('No internet.'), findsOneWidget);
    });

    testWidgets('brings what a computer sent, once', (t) async {
      final s = await pump(
        t,
        page: strip,
        before: (s) => s.store.set(
          SentBento.key,
          SentBento.of(
            box.skip(1).toList(),
            from: 'Desk',
            at: DateTime.now(),
            hours: 2,
          ).toJson(),
        ),
      );
      expect(find.text('Desk packed a bento'), findsOneWidget);
      await tap(t, 'bento-strip');
      expect(find.text('Pack a bento'), findsOneWidget);
      expect(find.text('2 h'), findsOneWidget);
      await tap(t, 'pack');
      expect(s.store.value(SentBento.key), isNull);
      expect(s.bento.bento!.hours, 2);
    });

    testWidgets('is always on Downloads', (t) async {
      await pump(
        t,
        page: (s, tv) => DownloadsPage(services: s, isTV: tv),
      );
      expect(find.text('Pack a bento'), findsOneWidget);
      await tap(t, 'bento-strip');
      expect(find.byType(BentoPage), findsOneWidget);
    });
  });

  testWidgets('an open computer packs once a day', (t) async {
    final s = await pump(t, size: desk, desktop: true);
    final shift = NightShift(s);
    Future<Object?> last() async {
      await t.pump(const Duration(minutes: 11));
      await settle(t);
      return s.store.preferences.get('${s.store.namespace}NightPacking.last');
    }

    expect(await last(), isNull);
    await s.store.set(nightPackingKey, true);
    expect(await last(), NightShift.night(DateTime.now()));
    expect(s.bento.bento!.trip, isFalse);
    expect(s.bento.bento!.bites.map((b) => b.show).toSet(), {
      overgeared.key,
      apothecary.key,
    });
    shift.close();
  });

  test('a night begins at two', () {
    expect(NightShift.night(DateTime(2026, 12, 30, 1, 59)), '2026-12-29');
    expect(NightShift.night(DateTime(2026, 12, 30, 2)), '2026-12-30');
    expect(NightShift.night(DateTime(2026, 12, 30, 23)), '2026-12-30');
  });

  test('the kanji of the bento is in the font', () async {
    expect(
      codePoints(await rootBundle.load('assets/fonts/NotoSerifJP.ttf')),
      containsAll('弁任'.runes),
    );
  });
}
