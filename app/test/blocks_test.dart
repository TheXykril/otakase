import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/blocks.dart';
import 'package:otakase/data/house.dart';
import 'package:otakase/ui/tokens.dart';

void main() {
  test('a home nobody touched is the app’s own', () {
    expect([for (final block in House.plain.blocks) block.id], homeParts);
    expect(House.read(const {})!.toJson(), isEmpty);
    expect(House.read('no'), isNull);
  });

  test(
    'parts keep the ruler’s order, and new ones of the app find a place',
    () {
      final house = House.read(const {
        'home': [
          {'id': 'lists', 'kind': 'lists'},
          {'id': 'a', 'kind': 'note'},
          {'id': 'continue', 'kind': 'continue', 'off': true},
          {'id': 'a', 'kind': 'clock'},
          {'kind': 'clock'},
          7,
        ],
      })!;
      final ids = [for (final block in house.blocks) block.id];
      expect(ids.where(const ['lists', 'a', 'continue'].contains), [
        'lists',
        'a',
        'continue',
      ]);
      expect(ids.toSet(), {...homeParts, 'a'});
      expect(ids.length, ids.toSet().length);
      expect(house.block('a')!.kind, 'note');
      expect(ids.indexOf('next'), ids.indexOf('continue') + 1);
    },
  );

  test('a kind from a newer app is kept and not shown', () {
    const json = {
      'home': [
        {
          'id': 'x',
          'kind': 'hologram',
          'o': {'deep': 3},
        },
      ],
    };
    final house = House.read(json)!;
    expect(
      house.block('x')!.shown(0, screen: 'phone', signedIn: true),
      isFalse,
    );
    expect(house.toJson(), json);
  });

  test('what is odd in a block falls back to the usual', () {
    final block = Block.read(const {
      'id': 'b',
      'kind': 'shelf',
      'o': {
        'card': 'hexagon',
        'size': 90,
        'gap': 'wide',
        'count': double.nan,
        'names': 'yes',
        'accent': 'red',
        'screens': ['phone', 'fridge', 4],
        'title': 12,
      },
    })!;
    expect(block.choice('card'), 'cover');
    expect(block.number('size'), 2);
    expect(block.number('gap'), 12);
    expect(block.number('count'), 20);
    expect(block.on('names'), isFalse);
    expect(block.color('accent'), isNull);
    expect(block.several('screens'), ['phone']);
    expect(block.text('title'), '');
  });

  test('18+ titles stay off a shelf', () {
    Map<String, Object?> show(int id, bool adult) => {
      'anime': {
        'id': id,
        'title': {'english': 'Show $id'},
        'isAdult': adult,
      },
    };
    final block = Block(
      'shelf',
      id: 's',
      options: {
        'shows': [
          show(1, false),
          show(2, true),
          'x',
          {
            'anime': {'id': 3, 'title': 'odd'},
          },
        ],
      },
    );
    expect([for (final hit in block.shows('shows')) hit.anime!.id], [1]);
  });

  test('a block comes and goes by the clock, the screen and the account', () {
    Block of(Map<String, Object?> options) =>
        Block('note', id: 'n', options: options);
    bool on(Block block, {int at = 50, String at2 = 'tv', bool me = true}) =>
        block.shown(at, screen: at2, signedIn: me);
    expect(on(of({'from': 60})), isFalse);
    expect(on(of({'from': 40, 'until': 50})), isFalse);
    expect(on(of({'from': 40, 'until': 51})), isTrue);
    expect(
      on(
        of({
          'screens': ['phone'],
        }),
      ),
      isFalse,
    );
    expect(on(of({'who': 'guest'})), isFalse);
    expect(on(of({'who': 'guest'}), me: false), isTrue);
    expect(
      House(
        home: [
          of({'from': 60, 'until': 90}),
        ],
      ).turn(60),
      90,
    );
  });

  test('a setting put back to the usual is not kept', () {
    final block = Block('continue').put('size', 1.5).put('screens', ['tv']);
    expect(block.toJson()['o'], {
      'size': 1.5,
      'screens': ['tv'],
    });
    expect(
      block.put('size', 1.0).put('screens', [
        'phone',
        'tv',
        'computer',
      ]).toJson(),
      {'id': 'continue', 'kind': 'continue'},
    );
  });

  test('every usual value of every kind is one it can be set to', () {
    for (final MapEntry(:key, value: kind) in blockKinds.entries) {
      final keys = [for (final setting in kind.all) setting.key];
      expect(keys.toSet().length, keys.length, reason: '$key has one twice');
      final block = Block(key);
      for (final setting in kind.all) {
        final usual = kind.usualOf(setting.key);
        final reason = '$key.${setting.key}';
        switch (setting) {
          case NumberSetting(:final least, :final most):
            expect(usual, isA<double>(), reason: reason);
            expect(usual, inInclusiveRange(least, most), reason: reason);
          case ChoiceSetting(:final choices):
            expect(choices.keys, contains(usual), reason: reason);
          case SeveralSetting():
            expect(block.several(setting.key), usual, reason: reason);
          case SwitchSetting():
            expect(usual, isA<bool>(), reason: reason);
          case EffectSetting():
            expect(block.effect(setting.key), isNotNull, reason: reason);
          case _:
        }
      }
    }
  });

  test('a mixed look comes through as it was sent', () {
    const json = {
      'name': 'mine',
      'label': {'en': 'Mine', 'lt': 'Mano'},
      'kanji': '夢',
      'colors': {'accent': '#7cc6f5', 'page': '#05070d'},
      'sky': ['#000000', '#123456'],
      'back': 'fade',
      'dim': .5,
      'change': 'kanji',
      'seconds': 5.0,
    };
    final look = LookRecipe.read(json)!;
    expect(jsonDecode(jsonEncode(look.toJson())), json);
    expect(LookRecipe.read(const {'kanji': '夢'}), isNull);
    final odd = LookRecipe.read({
      'name': 'odd',
      'back': 'hole',
      'seconds': 900,
      'colors': {'accent': 'blue', 'smell': '#000000'},
      'sky': [for (var i = 0; i < 40; i++) '#000000'],
    })!;
    expect(odd.back, Backdrop.town);
    expect(odd.seconds, 10);
    expect(odd.colors, isEmpty);
    expect(odd.sky, hasLength(LookRecipe.mostSky));
  });

  test('words can be read whatever colours were mixed', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
    }

    const some = [
      '#000000', '#ffffff', '#808080', '#d2492f', '#ffe600', '#0000ff', //
    ];
    for (final page in some) {
      for (final words in some) {
        final mixed = Palette.mixed(
          page: readColor(page),
          card: readColor(page),
          words: readColor(words),
          quiet: readColor(words),
        );
        final reason = '$words on $page';
        expect(
          contrast(mixed.fgBright, mixed.bg),
          greaterThan(4.4),
          reason: reason,
        );
        expect(
          contrast(mixed.muted, mixed.bg),
          greaterThan(4.4),
          reason: reason,
        );
      }
    }
  });
}
