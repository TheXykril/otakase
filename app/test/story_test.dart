import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/story.dart';
import 'package:otakase/ui/components.dart';

import 'search_test.dart' show codePoints;

Scene scene(int episode, {String still = 'still', String words = 'Words.'}) =>
    Scene(episode: episode, still: still, words: words);

DateTime ago(int days) =>
    DateTime.now().subtract(Duration(days: days, minutes: 1));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a story is told after three weeks, not before', () {
    final seen = [for (var ep = 1; ep <= 5; ep++) scene(ep)];
    expect(StorySoFar.of(seen, ago(20)), isNull);
    expect(StorySoFar.of(seen, ago(21))!.scenes, hasLength(5));
  });

  test('episodes without a picture or a line are left out', () {
    final story = StorySoFar.of([
      scene(1),
      scene(2, still: ''),
      scene(3, words: ''),
      scene(4),
      scene(5),
    ], ago(40));
    expect([for (final s in story!.scenes) s.episode], [1, 4, 5]);
    expect(
      StorySoFar.of([scene(1), scene(2), scene(3, still: '')], ago(40)),
      isNull,
      reason: 'two pictures tell nothing',
    );
  });

  test('the pictures start at the beginning and crowd towards the end', () {
    List<int> picked(int seen, int count) => [
      for (final s in StorySoFar.of([
        for (var ep = 1; ep <= seen; ep++) scene(ep),
      ], ago(40))!.pick(count))
        s.episode,
    ];
    expect(picked(3, 5), [1, 2, 3]);
    expect(picked(5, 5), [1, 2, 3, 4, 5]);
    expect(picked(8, 5), [1, 4, 6, 7, 8]);
    for (var seen = 5; seen <= 60; seen++) {
      for (final count in [4, 5]) {
        final eps = picked(seen, count);
        expect(eps.toSet(), hasLength(count), reason: '$seen seen');
        expect([...eps]..sort(), eps, reason: '$seen seen');
        expect(eps.last, seen);
        expect(eps.first, seen <= 24 ? 1 : seen - 23);
      }
    }
  });

  test('how long ago is said in weeks, months or years', () {
    String away(int days) =>
        StorySoFar.of([scene(1), scene(2), scene(3)], ago(days))!.away;
    expect(away(21), '3 weeks');
    expect(away(69), '9 weeks');
    expect(away(70), '2 months');
    expect(away(364), '11 months');
    expect(away(365), 'a year');
    expect(away(800), '2 years');
  });

  test('a summary becomes one short line', () {
    expect(
      storyLine('Frieren meets Mr. Stark. He is afraid of the dragon.'),
      'Frieren meets Mr. Stark. He is afraid of the dragon.',
    );
    expect(
      storyLine('The village is safe again after the long fight. More talk.'),
      'The village is safe again after the long fight.',
    );
    expect(storyLine('  Two\n lines.\n(Source: Crunchyroll)'), 'Two lines.');
    expect(storyLine(''), '');
  });

  test('questions and cliffhangers are left out', () {
    expect(
      storyLine('Will she make it? The party reaches the city.'),
      'The party reaches the city.',
    );
    expect(
      storyLine('The party reaches the city. But then...'),
      'The party reaches the city.',
    );
    expect(
      storyLine('They reach the tower, but who is waiting there?'),
      'They reach the tower.',
    );
  });

  test('a long sentence loses its lead, then its end', () {
    expect(
      storyLine(
        'While the others are asleep in the inn, Fern looks for the grimoire '
        'in the old library.',
        most: 78,
      ),
      'Fern looks for the grimoire in the old library.',
    );
    expect(
      storyLine(
        'Fern looks for the grimoire in the old library, where nobody has '
        'been for eighty years.',
        most: 60,
      ),
      'Fern looks for the grimoire in the old library.',
    );
    final cut = storyLine('word ' * 60, most: 78);
    expect(cut, endsWith('…'));
    expect(cut.length, lessThanOrEqualTo(79));
  });

  test('numbers in kanji go up to 99, and their font has them', () async {
    expect(
      [
        for (final n in [1, 10, 11, 20, 24, 99]) kanjiNumber(n),
      ],
      [
        '一', '十', '十一', '二十', '二十四', '九十九', //
      ],
    );
    expect(kanjiNumber(0), '');
    expect(kanjiNumber(100), '');
    final font = codePoints(
      await rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
    );
    expect(font, containsAll('前$kanjiNumerals'.runes));
  });
}
