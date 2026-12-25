// How an evening is put together, and what it serves next.
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/evening.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/trakt.dart' show MediaTitle, TitleEpisode;

Anime show(int id, {int episodes = 24, String format = 'TV', int min = 24}) =>
    Anime(
      id: id,
      title: 'Show $id',
      episodes: episodes,
      format: format,
      duration: min,
    );

Dish film(int id, int minutes, {int at = 0}) => Dish.ofTitle(
  MediaTitle(kind: 'movie', trakt: id, title: 'Film $id', runtime: minutes),
  position: at * 60,
);

void main() {
  final now = DateTime(2026, 12, 30, 20, 41);
  final bed = DateTime(2026, 12, 30, 23, 45);

  List<String> served(Menu menu) => [
    for (final (course, dish) in menu.courses)
      '${course.name}: ${dish.name}, ${dish.label}',
  ];

  test('a film in the middle, what was left first, a show to finish', () {
    final menu = planMenu(
      [
        Dish.ofAnime(show(1), 3, position: 8 * 60),
        Dish.ofAnime(show(2), 6),
        film(3, 132),
      ],
      now: now,
      bed: bed,
    )!;
    expect(served(menu), [
      'first: Show 1, Episode 3, 16 min left',
      'main: Film 3, Film, 2 h 12 min',
      'last: Show 2, Episode 6, 24 min',
    ]);
    final times = menu.times(now);
    expect(times, hasLength(4));
    expect(times[1], DateTime(2026, 12, 30, 20, 57));
    expect(times.last, DateTime(2026, 12, 30, 23, 33));
  });

  test('without a film it is episodes, as many as fit', () {
    final menu = planMenu(
      [Dish.ofAnime(show(1), 3), Dish.ofAnime(show(2, episodes: 7), 6)],
      now: now,
      bed: bed,
    )!;
    expect(served(menu), [
      'first: Show 2, Episodes 6 and 7, 48 min',
      'main: Show 1, Episodes 3 to 7, 2 h',
    ]);
  });

  test('every menu is over by bedtime', () {
    final dishes = [
      Dish.ofAnime(show(1), 3, position: 600),
      Dish.ofAnime(show(2, episodes: 8), 6),
      Dish.ofAnime(show(3, min: 48), 1),
      Dish.ofAnime(show(4, episodes: 1, format: 'MOVIE', min: 95), 1),
      film(5, 132),
      film(6, 88, at: 40),
    ];
    for (var minutes = 5; minutes < 420; minutes += 7) {
      for (var seed = 0; seed < 12; seed++) {
        final until = now.add(Duration(minutes: minutes));
        final menu = planMenu(dishes, now: now, bed: until, seed: seed);
        if (menu == null) {
          expect(minutes, lessThan(16));
          continue;
        }
        expect(menu.times(now).last.isAfter(until), isFalse);
        final keys = [for (final (_, d) in menu.courses) d.key];
        expect(keys.toSet(), hasLength(keys.length));
        final kinds = [for (final (course, _) in menu.courses) course.index];
        expect(kinds, [...kinds]..sort());
        expect(kinds, contains(Course.main.index));
      }
    }
  });

  test('another seed gives another evening', () {
    final dishes = [
      for (var i = 1; i < 6; i++) Dish.ofAnime(show(i), i),
      film(10, 100),
      film(11, 120),
    ];
    final seen = {
      for (var seed = 0; seed < 20; seed++)
        planMenu(dishes, now: now, bed: bed, seed: seed)!.signature,
    };
    expect(seen.length, greaterThan(5));
  });

  test('a series counts its own episodes, over the end of a season', () {
    const title = MediaTitle(kind: 'show', trakt: 7, title: 'Series');
    const episodes = [
      TitleEpisode(season: 1, number: 7, runtime: 50),
      TitleEpisode(season: 1, number: 8, runtime: 52),
      TitleEpisode(season: 2, number: 1, runtime: 61),
    ];
    final dish = Dish.ofTitle(
      title,
      episode: episodes[1],
      episodes: episodes,
      position: 600,
      length: 3120,
    );
    expect(dish.servings, hasLength(2));
    expect(dish.label, 'S1E8 to S2E1, 1 h 43 min');
    expect(dish.take(1).label, 'S1E8, 42 min left');
    expect(dish.take(1).another!.label, 'S2E1, 1 h 1 min');
    expect(dish.take(2).another, isNull);
  });

  test('only what is out is served', () {
    const airing = Anime(
      id: 1,
      title: 'Airing',
      episodes: 12,
      nextEpisode: 5,
      nextAiringAt: 1,
      duration: 24,
    );
    expect(Dish.ofAnime(airing, 3).servings, hasLength(2));
  });

  group('serving', () {
    final menu = Menu([
      (Course.first, Dish.ofAnime(show(1), 3).take(2)),
      (Course.main, film(2, 100)),
      (Course.last, Dish.ofAnime(show(3), 6).take(1)),
    ], bed: bed);
    final evening = Evening(menu, began: now);

    test('goes through the courses and closes', () {
      var e = evening;
      expect(e.now.episode, 3);
      e = e.after(season: 0, episode: 3, at: now)!;
      expect((e.kind, e.now.episode), (Course.first, 4));
      e = e.after(season: 0, episode: 4, at: now)!;
      expect((e.kind, e.now.episode), (Course.main, 0));
      e = e.after(season: 0, episode: 0, at: now)!;
      expect((e.kind, e.now.episode), (Course.last, 6));
      expect(e.after(season: 0, episode: 6, at: now), isNull);
    });

    test('leaves out what would run past bedtime', () {
      final late = DateTime(2026, 12, 30, 23, 0);
      final e = evening.after(season: 0, episode: 4, at: late)!;
      expect(e.kind, Course.last);
      final later = DateTime(2026, 12, 30, 23, 30);
      expect(evening.after(season: 0, episode: 4, at: later), isNull);
    });

    test('an episode picked by hand leads to the next course', () {
      final e = evening.after(season: 0, episode: 20, at: now)!;
      expect(e.kind, Course.main);
    });

    test('one more goes on with the show served last', () {
      final e = evening.more(menu.courses.last.$2.another!);
      expect((e.kind, e.now.episode), (Course.extra, 7));
      expect(e.menu.courses, hasLength(4));
      expect(e.after(season: 0, episode: 7, at: now), isNull);
    });
  });

  test('bedtime is the next one', () {
    expect(bedtimeAt(23 * 60 + 45, now), bed);
    expect(bedtimeAt(30, now), DateTime(2026, 12, 31, 0, 30));
    expect(bedtimeAt(20 * 60 + 41, now), DateTime(2026, 12, 31, 20, 41));
  });

  test('running times', () {
    expect(runningTime(20), '1 min');
    expect(runningTime(16 * 60), '16 min');
    expect(runningTime(3600), '1 h');
    expect(runningTime(172 * 60), '2 h 52 min');
  });
}
