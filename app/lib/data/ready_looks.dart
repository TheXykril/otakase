import 'effects.dart';
import 'house.dart';

LookRecipe _ready(
  String name,
  String kanji,
  Map<String, String> colors,
  String sky,
  List<String> effects, {
  Backdrop back = Backdrop.town,
  String? above,
  String? among,
}) => LookRecipe(
  name: name,
  kanji: kanji,
  colors: {
    for (final MapEntry(:key, :value) in colors.entries)
      key: readColor('#$value')!,
  },
  sky: [for (final color in sky.split(' ')) readColor('#$color')!],
  back: back,
  above: above,
  among: among,
  effects: [for (final effect in effects) readyEffects[effect]!],
);

/// Looks to start from that are not of a season.
final readyLooks = [
  _ready(
    'Neon city',
    '夜',
    {
      'accent': 'ff4f9a',
      'page': '0a0614',
      'card': '1b1030',
      'quiet': 'a99cc4',
      'gold': '5fe3ff',
    },
    '05030f 1b0a3a 4a1560 c2307e',
    ['Rain'],
  ),
  _ready(
    'Deep sea',
    '海',
    {
      'accent': '3fc6d8',
      'page': '03101a',
      'card': '0a2232',
      'quiet': '8fb0bf',
      'gold': 'f2d27a',
    },
    '020a14 062236 0b4157 1f7a86',
    ['Jellyfish', 'Bubbles'],
    back: Backdrop.fade,
  ),
  _ready(
    'Old forest',
    '森',
    {
      'accent': '7fbf5a',
      'page': '070d08',
      'card': '142016',
      'quiet': '9aad95',
      'gold': 'e4c66a',
    },
    '050a07 0d2014 1d3d24 5f7a3a',
    ['Fireflies', 'Green leaves'],
    among: 'spring',
  ),
  _ready(
    'Volcano',
    '炎',
    {
      'accent': 'ff6a2a',
      'page': '0d0503',
      'card': '22100a',
      'quiet': 'b89c90',
      'gold': 'ffc04a',
    },
    '0a0302 2a0b06 6a1c0a e0561a',
    ['Embers'],
  ),
  _ready(
    'Moonlit night',
    '月',
    {
      'accent': '9ab4ff',
      'page': '06080f',
      'card': '121828',
      'quiet': '9aa5bf',
      'gold': 'ffe6a6',
    },
    '04060d 0c1428 1c2b4d 4d628f',
    ['Shooting stars'],
    above: 'autumn',
  ),
  _ready(
    'Sweet shop',
    '飴',
    {
      'accent': 'ff8fc0',
      'page': '140a12',
      'card': '2a1626',
      'quiet': 'c2a5b8',
      'gold': 'ffd98a',
    },
    '1a0c18 3a1a34 6a3a62 ff9ec4',
    ['Hearts'],
  ),
  _ready(
    'Ink',
    '墨',
    {
      'accent': 'e8e2d6',
      'page': '050505',
      'card': '141414',
      'quiet': '9c9890',
      'gold': 'd8c9a0',
    },
    '050505 101010',
    [],
    back: Backdrop.kanji,
  ),
];
