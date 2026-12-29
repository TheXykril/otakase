import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/continuation.dart';
import 'package:otakase/data/home_widgets.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/wall_kanji.dart';
import 'package:otakase/data/wall_pictures.dart';
import 'package:otakase/data/wall_plan.dart';
import 'package:otakase/ui/cover_wallpaper.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/wallpaper_art.dart' show spineWords;
import 'package:otakase/ui/wallpaper_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'search_test.dart' show codePoints;
import 'site_fixture.dart';

const channel = MethodChannel('otakase/device');

Future<ui.Image> plain(Color color) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  return recorder.endRecording().toImage(68, 100);
}

/// Every show has one colour for a poster, none when it is offline.
class PlainPictures extends WallPictures {
  bool offline = false;

  /// The keys of shows whose pictures don't come.
  Set<String> gone = const {};
  @override
  Future<WallImages> load(WallShow show, {bool wide = false}) async =>
      offline || gone.contains(show.key)
      ? const WallImages()
      : WallImages(poster: await plain(const Color(0xffd2492f)));
}

WatchEntry entry(Anime anime, {int episode = 3, int updated = 1}) => WatchEntry(
  anime: anime,
  episode: episode,
  position: 0,
  duration: 1400,
  updated: updated,
);

WidgetShow watching(Anime anime, {int episode = 3, int updated = 1}) {
  final e = entry(anime, episode: episode, updated: updated);
  return WidgetShow(e, detail: WidgetShow.line(e));
}

void main() {
  final now = DateTime(2026, 12, 29, 12);
  int at(int day, int hour) =>
      DateTime(2026, 12, day, hour).millisecondsSinceEpoch ~/ 1000;

  readShows();

  group('kanji', () {
    test('is the first of the title that can stand by itself', () {
      expect(WallShow.kanjiOf('薬屋のひとりごと'), '薬');
      expect(WallShow.kanjiOf('葬送のフリーレン'), '送');
      expect(WallShow.kanjiOf('劇場版 呪術廻戦 0'), '呪');
      expect(WallShow.kanjiOf('ONE PIECE'), '任');
      expect(WallShow.kanjiOf(''), '任');
    });

    test('and is in the font that draws it', () {
      final font = codePoints(
        ByteData.sublistView(
          File('assets/fonts/NotoSerifJP-Titles.ttf').readAsBytesSync(),
        ),
      );
      expect(wallKanji.runes.where((r) => !font.contains(r)), isEmpty);
      expect(wallKanji, contains('任'));
    });
  });

  group('plan', () {
    WallShow show(String key, {int airingAt = 0}) => WallShow(
      key: key,
      title: key,
      episode: 'Episode 7',
      out: 'Episode 7 is out',
      airingAt: airingAt,
    );

    test('keeps the last one watched and turns when its episode is out', () {
      final turns = planWallpaper(
        [show('b', airingAt: at(31, 18)), show('a')],
        daily: false,
        now: now,
      );
      expect(turns, hasLength(2));
      expect(turns.first.shows.first.key, 'b');
      expect(turns.first.words(), ('Episode 7', 'Thursday 18:00'));
      expect(turns.last.at, DateTime(2026, 12, 31, 18));
      expect(turns.last.words(), ('Episode 7 is out', ''));
    });

    test('names the date of an episode that is far', () {
      final turns = planWallpaper(
        [
          show(
            'a',
            airingAt: DateTime(2027, 1, 9, 9, 5).millisecondsSinceEpoch ~/ 1000,
          ),
        ],
        daily: false,
        now: now,
      );
      expect(turns.single.words(), ('Episode 7', '9 Jan 09:05'));
    });

    test('has another show every day, whichever was watched last', () {
      final one = planWallpaper(
        [show('c'), show('a'), show('b')],
        daily: true,
        now: now,
      );
      final other = planWallpaper(
        [show('a'), show('b'), show('c')],
        daily: true,
        now: now,
      );
      List<String> leads(List<WallTurn> t) => [
        for (final turn in t) turn.shows.first.key,
      ];
      expect(one, hasLength(7));
      expect(leads(one), leads(other));
      expect(leads(one).take(3).toSet(), {'a', 'b', 'c'});
      expect(one[1].at, DateTime(2026, 12, 30, 4));
    });

    test('before four in the morning it is still the day before', () {
      final late = planWallpaper(
        [show('a'), show('b')],
        daily: true,
        now: DateTime(2026, 12, 30, 1),
      );
      final early = planWallpaper(
        [show('a'), show('b')],
        daily: true,
        now: now,
      );
      expect(late.first.shows.first.key, early.first.shows.first.key);
      expect(late[1].at, DateTime(2026, 12, 30, 4));
    });
  });

  test('a book has only whole words on its spine', () {
    expect(
      spineWords('A Returner’s Magic Should Be Special', 14),
      'A RETURNER’S',
    );
    expect(spineWords('Frieren: Beyond Journey’s End', 9), 'FRIEREN');
    expect(spineWords('Kaguyahime', 6), 'KAGUYA');
  });

  group('on the phone', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    late SharedPreferences preferences;
    late CoverWallpaper wallpaper;
    late PlainPictures art;
    final kept = <String>{}, calls = <String>[];
    final plans = <Map<Object?, Object?>>[];
    var lockTaken = false, homeTaken = false;

    const adult = Anime(id: 1, title: 'Late night', isAdult: true),
        secret = Anime(id: 2, title: 'Secret'),
        first = Anime(
          id: 3,
          title: 'Overgeared',
          nativeTitle: '帰還',
          cover: 'https://b/3.jpg',
        ),
        second = Anime(id: 4, title: 'Blue Box', cover: 'https://b/4.jpg');

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
      art = PlainPictures();
      wallpaper = CoverWallpaper.test()
        ..art = art
        ..wait = Duration.zero;
      CoverWallpaper.debugPhone = true;
      kept.clear();
      calls.clear();
      plans.clear();
      lockTaken = homeTaken = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            switch (call.method) {
              case 'wallpaperState':
                return {
                  'allowed': true,
                  'width': 206,
                  'height': 458,
                  'files': kept.toList(),
                  'lockTaken': lockTaken,
                  'homeTaken': homeTaken,
                };
              case 'wallpaperPicture':
                final a = call.arguments as Map;
                expect(a['pixels'], hasLength(206 * 458 * 4));
                kept.add(a['name'] as String);
              case 'wallpaperPlan':
                plans.add(call.arguments as Map<Object?, Object?>);
                return true;
            }
            return null;
          });
    });
    tearDown(() {
      CoverWallpaper.debugPhone = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    void offer({
      String profile = '1',
      List<WidgetShow>? shows,
      bool ready = true,
    }) => wallpaper.offer(
      preferences: preferences,
      profile: profile,
      ready: ready,
      watching:
          shows ??
          [
            watching(adult, updated: 9),
            watching(secret, updated: 8),
            watching(second, updated: 2),
          ],
      next: [UpcomingEpisode(first, 4, at(31, 18), updated: 5)],
      finished: () => const [adult, second, Anime(id: 5, title: 'Done')],
      private: () => {secret.key},
    );
    Future<bool> set({
      WallLook lock = WallLook.gold,
      WallLook home = WallLook.kanji,
      bool daily = false,
    }) => wallpaper.set(preferences, '1', lock: lock, home: home, daily: daily);
    Future<void> quiet() =>
        Future<void>.delayed(const Duration(milliseconds: 300));

    test('nothing for adults and nothing private is on it', () {
      offer();
      expect(wallpaper.shows.shows.map((s) => s.title), [
        'Overgeared',
        'Blue Box',
      ]);
      expect(wallpaper.shows.done.map((s) => s.title), ['Done']);
    });

    test('nothing happens before it is set', () async {
      offer();
      await quiet();
      expect(calls, isEmpty);
    });

    test('each screen has its own look, painted once', () async {
      offer();
      expect(await set(), isTrue);
      expect(plans.single['now'], isTrue);
      final turns = plans.single['turns'] as List;
      expect((turns.first as Map)['at'], 0);
      expect((turns.first as Map)['lock'], isNot((turns.first as Map)['home']));
      final painted = kept.length;
      // The same shows ask Android nothing.
      calls.clear();
      offer();
      await quiet();
      expect(calls, isEmpty);
      // Another episode is another lock screen; the home screen has no words.
      offer(shows: [watching(second, episode: 4, updated: 20)]);
      await quiet();
      expect(plans.last['now'], isFalse);
      expect(kept.length, greaterThan(painted));
    });

    test('a screen left alone is in no plan', () async {
      offer();
      await set(home: WallLook.none);
      for (final turn in plans.single['turns'] as List) {
        expect(turn, isNot(contains('home')));
      }
    });

    test('another profile changes nothing', () async {
      offer();
      await set();
      calls.clear();
      offer(profile: '2');
      await quiet();
      expect(calls, isEmpty);
    });

    test('a wallpaper picked by hand stays', () async {
      offer();
      await set();
      homeTaken = true;
      offer(shows: [watching(second, episode: 4, updated: 20)]);
      await quiet();
      for (final turn in plans.last['turns'] as List) {
        expect(turn, isNot(contains('home')));
      }
      expect(wallpaper.picked(preferences, '1').home, WallLook.none);
      lockTaken = true;
      offer(shows: [watching(second, episode: 5, updated: 21)]);
      await quiet();
      expect(calls.last, 'wallpaperStop');
      expect(wallpaper.isOn(preferences, '1'), isFalse);
    });

    test('without pictures everything stays as it was', () async {
      art.offline = true;
      offer();
      expect(await set(), isFalse);
      expect(plans, isEmpty);
      expect(wallpaper.isOn(preferences, '1'), isFalse);
      art.offline = false;
      expect(await set(lock: WallLook.shelf), isTrue);
      art.offline = true;
      expect(await set(lock: WallLook.poster), isFalse);
      expect(wallpaper.picked(preferences, '1').lock, WallLook.shelf);
    });

    test('it waits for the lists', () async {
      offer();
      await set();
      calls.clear();
      offer(shows: const [], ready: false);
      await quiet();
      expect(calls, isEmpty);
    });

    test('a day whose picture is missing is left out', () async {
      offer();
      await set(home: WallLook.none, lock: WallLook.poster, daily: true);
      final whole = (plans.last['turns'] as List).length;
      art.gone = {second.key};
      kept.clear();
      await set(home: WallLook.none, lock: WallLook.poster, daily: true);
      final some = (plans.last['turns'] as List).length;
      expect(some, inInclusiveRange(1, whole - 1));
      // It is asked for again without anything new to show.
      calls.clear();
      offer();
      await quiet();
      expect(calls, contains('wallpaperPlan'));
    });
  });

  testWidgets('the page sets what is picked', (t) async {
    SharedPreferences.setMockInitialValues({});
    CoverWallpaper.debugPhone = true;
    // It answers the app's channel by itself, so it comes first.
    setUpView(t, const Size(412, 1400));
    final s = await services(shows.first);
    final plans = <Map<Object?, Object?>>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'wallpaperPlan') {
        plans.add(call.arguments as Map<Object?, Object?>);
        return true;
      }
      return call.method == 'wallpaperState'
          ? {'allowed': true, 'width': 103, 'height': 229, 'files': <String>[]}
          : null;
    });
    addTearDown(() {
      CoverWallpaper.debugPhone = null;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });
    await t.pumpWidget(
      MaterialApp(
        theme: buildOtakaseTheme(isTV: false),
        home: WallpaperPage(services: s, isTV: false),
      ),
    );
    await t.pump();
    bool on() => CoverWallpaper.instance.isOn(s.store.preferences, s.profileId);
    expect(on(), isFalse);
    await t.tap(find.byKey(const ValueKey('lock-shelf')));
    await t.pump();
    await t.tap(find.byKey(const Key('wallpaper-set')));
    for (var i = 0; i < 40 && plans.isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    await t.pump();
    expect(on(), isTrue);
    expect(plans.single['now'], isTrue);
    final picked = CoverWallpaper.instance.picked(
      s.store.preferences,
      s.profileId,
    );
    expect((picked.lock, picked.home), (WallLook.shelf, WallLook.kanji));
    await t.pump(const Duration(seconds: 1));
    await t.ensureVisible(find.byKey(const Key('wallpaper-stop')));
    await t.tap(find.byKey(const Key('wallpaper-stop')));
    await t.pump();
    await t.pump();
    expect(on(), isFalse);
    await t.pump(const Duration(seconds: 10));
  });
}
