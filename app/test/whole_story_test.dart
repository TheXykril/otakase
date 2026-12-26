import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/whole_story.dart';

/// A made-up AniList of one series: what each part is, and how they relate.
const shows = <int, (String, String, int, int, String)>{
  1: ('Demon Hunter: Yaiba', 'TV', 26, 24, '2019-04-06'),
  2: (
    'Demon Hunter -Yaiba- The Movie: Night Train',
    'MOVIE',
    1,
    117,
    '2020-10',
  ),
  3: ('Demon Hunter: Yaiba Night Train Arc', 'TV', 7, 23, '2021-10-10'),
  4: ('Demon Hunter: Yaiba Lantern Arc', 'TV', 11, 24, '2021-12-05'),
  5: ('Demon Hunter: Yaiba Castle', 'MOVIE', 1, 0, ''),
  6: ('Yaiba no Hako: Saigo', 'TV', 0, 0, '2027'),
  10: ('Demon Hunter: Hot Springs', 'OVA', 1, 25, '2020-01-02'),
  11: ('Demon Hunter: Advert', 'SPECIAL', 1, 2, '2020-01-03'),
  12: ('Demon Hunter Song', 'MUSIC', 1, 30, '2020-01-04'),
  13: ('Demon High School', 'TV', 12, 24, '2022-01-04'),
  14: ('Demon Hunter After Dark', 'OVA', 1, 30, '2022-01-05'),
};
const links = [
  (1, 'SEQUEL', 2),
  (1, 'SEQUEL', 3),
  (2, 'SEQUEL', 4),
  (3, 'SEQUEL', 4),
  (4, 'SEQUEL', 5),
  (5, 'SEQUEL', 6),
  (2, 'ALTERNATIVE', 3),
  (1, 'SIDE_STORY', 10),
  (1, 'SIDE_STORY', 11),
  (1, 'SIDE_STORY', 12),
  (1, 'SPIN_OFF', 13),
  (4, 'SIDE_STORY', 14),
];
const _back = {
  'SEQUEL': 'PREQUEL',
  'ALTERNATIVE': 'ALTERNATIVE',
  'SIDE_STORY': 'PARENT',
  'SPIN_OFF': 'PARENT',
};

/// One show as AniList answers, with relations [deep] steps down.
Json media(int id, [int deep = 2]) {
  final (title, format, episodes, duration, date) = shows[id]!;
  final day = date.split('-').map((n) => int.tryParse(n) ?? 0).toList();
  return {
    'id': id,
    'type': 'ANIME',
    'title': {
      'english': id == 6 ? null : title,
      'romaji': id == 1 ? 'Yaiba no Hako' : title,
    },
    'isAdult': id == 14,
    'format': format,
    'status': day.first == 0 || day.first == 2027
        ? 'NOT_YET_RELEASED'
        : 'FINISHED',
    'episodes': episodes,
    'duration': duration,
    'startDate': {
      'year': day.first,
      'month': day.elementAtOrNull(1),
      'day': day.elementAtOrNull(2),
    },
    if (deep > 0)
      'relations': {
        'edges': [
          for (final (from, type, to) in links) ...[
            if (from == id) {'relationType': type, 'node': media(to, deep - 1)},
            if (to == id)
              {'relationType': _back[type], 'node': media(from, deep - 1)},
          ],
          {
            'relationType': 'ADAPTATION',
            'node': {'id': 900, 'type': 'MANGA'},
          },
        ],
      },
  };
}

/// Asks until the story is whole, and counts the requests.
(WholeStory?, int) walk(int start, {bool adult = false}) {
  final walk = StoryWalk(start);
  var asked = 0;
  while (walk.next.isNotEmpty) {
    asked++;
    walk.add([for (final id in walk.next) media(id)]);
  }
  return (walk.story(adult: adult), asked);
}

/// How far someone is, by part id; a part left out has not been begun.
StoryPlace at(Map<int, int> episodes) => StoryPlace(
  walk(1).$1!,
  (a) => (
    episodes: episodes[a.id] ?? 0,
    done: (episodes[a.id] ?? 0) >= a.episodes && a.episodes > 0,
  ),
);

extension on StoryPlace {
  StoryPart of(int id) => story.parts.singleWhere((p) => p.anime.id == id);
}

void main() {
  test('every part is found, from any part, in a few requests', () {
    for (final start in [1, 3, 5, 10]) {
      final (story, asked) = walk(start);
      expect(
        [for (final p in story!.parts) p.anime.id],
        [1, 10, 2, 3, 4, 6, 5],
        reason: 'from $start',
      );
      expect(asked, lessThan(5));
      expect(story.title, 'Demon Hunter: Yaiba');
    }
  });

  test('side stories have no number; adverts, songs and others stay out', () {
    final (story, _) = walk(1);
    expect(
      {for (final p in story!.parts) p.anime.id: p.number},
      {1: 1, 10: 0, 2: 2, 3: 3, 4: 4, 6: 5, 5: 6},
    );
    final (all, _) = walk(1, adult: true);
    expect(all!.parts.map((p) => p.anime.id), contains(14));
  });

  test('a show without other parts has no story', () {
    final walk = StoryWalk(13)
      ..add([
        {...media(13), 'relations': null},
      ]);
    expect(walk.next, isEmpty);
    expect(walk.story(adult: true), isNull);
  });

  test('names leave out what the first part is called', () {
    final (story, _) = walk(1);
    expect(
      {for (final p in story!.parts) p.anime.id: p.name},
      {
        1: 'Demon Hunter: Yaiba',
        10: 'Hot Springs',
        2: 'Night Train',
        3: 'Night Train Arc',
        4: 'Lantern Arc',
        5: 'Castle',
        6: 'Saigo',
      },
    );
    expect(partName('Jujutsu Kaisen 0', 'Jujutsu Kaisen'), 'Jujutsu Kaisen 0');
    expect(partName('Fate/Zero', 'Fate/stay night'), 'Fate/Zero');
    expect(partName('Naruto: Shippuden', 'Naruto'), 'Shippuden');
    expect(
      partName('Hidden Inventory – The Movie', 'Jujutsu Kaisen'),
      'Hidden Inventory – The Movie',
    );
  });

  test('of a film and its season only one is left to watch', () {
    final fresh = at({});
    expect(fresh.sameAs(fresh.of(3))?.anime.id, 2, reason: 'the later one');
    expect(fresh.sameAs(fresh.of(2)), isNull);
    final season = at({1: 26, 3: 2});
    expect(season.sameAs(season.of(2))?.anime.id, 3);
    expect(season.sameAs(season.of(3)), isNull, reason: 'begun already');
    expect(season.next?.anime.id, 3);
    final both = at({1: 26, 2: 1, 3: 7});
    expect(both.sameAs(both.of(3)), isNull);
  });

  test('it goes on after the last part seen', () {
    expect(at({}).next?.anime.id, 1);
    expect(at({1: 5}).next?.anime.id, 1);
    expect(at({1: 5}).episode(at({}).story.parts.first), 6);
    expect(at({1: 26, 2: 1}).next?.anime.id, 4, reason: 'the arc repeats');
    expect(at({4: 3}).next?.anime.id, 4, reason: 'begun in the middle');
    expect(at({4: 11}).next?.anime.id, 1, reason: 'then what was left out');
    expect(
      at({1: 26, 2: 1, 4: 11}).next,
      isNull,
      reason: 'the rest is not out',
    );
    final place = at({1: 26, 2: 1});
    expect(place.after(place.of(2))?.anime.id, 4);
    expect(place.after(place.of(4)), isNull);
  });

  test('what is left counts neither repeats nor what is not out', () {
    expect(at({}).left, (
      minutes: 26 * 24 + 117 + 11 * 24,
      episodes: 37,
      films: 1,
    ));
    expect(at({1: 26, 2: 1, 4: 1}).left, (
      minutes: 240,
      episodes: 10,
      films: 0,
    ));
  });
}
