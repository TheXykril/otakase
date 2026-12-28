import 'dart:ui' show Color;

import 'house.dart' show hexOf, readColor;
import 'models.dart' show Json;

/// Something that moves over the app or behind its rows: a shape that moves
/// in one way, or a kind of light, with a number for everything. The ruler
/// mixes them, so a new one needs no new version of the app.
class Effect {
  const Effect({
    this.name = '',
    this.shape = 'dot',
    this.light,
    this.motion = 'fall',
    this.colors = const [],
    this.text = '',
    this.path = '',
    this.n = 24,
    this.size = 8,
    this.speed = 1,
    this.wind = 0,
    this.sway = 1,
    this.spin = 1,
    this.alpha = 1,
    this.glow = 0,
    this.vary = .5,
    this.front = true,
    this.off = false,
  });

  /// Null for one of a kind that only a newer app draws.
  static Effect? read(Object? json) {
    if (json is! Map) return null;
    String of(String key) => switch (json[key]) {
      final String text => text,
      _ => '',
    };
    double part(String key, double usual, double least, double most) =>
        switch (json[key]) {
          final num n when n.isFinite => n.toDouble().clamp(least, most),
          _ => usual,
        };
    final light = of('light'), shape = of('shape'), motion = of('motion');
    if (light.isNotEmpty
        ? !lightNames.containsKey(light)
        : !motionNames.containsKey(motion) ||
              !shapeNames.containsKey(shape) && of('path').isEmpty) {
      return null;
    }
    return Effect(
      name: of('name'),
      shape: shape,
      light: light.isEmpty ? null : light,
      motion: motion.isEmpty ? 'fall' : motion,
      colors: [
        if (json['colors'] case final List colors)
          for (final color in colors.take(mostColors)) ?readColor(color),
      ],
      text: of('text'),
      path: of('path'),
      n: part('n', 24, 1, 300).round(),
      size: part('size', 8, 1, 70),
      speed: part('speed', 1, 0, 10),
      wind: part('wind', 0, -5, 5),
      sway: part('sway', 1, 0, 5),
      spin: part('spin', 1, 0, 6),
      alpha: part('alpha', 1, 0, 1),
      glow: part('glow', 0, 0, 1),
      vary: part('vary', .5, 0, 1),
      front: json['front'] != false,
      off: json['off'] == true,
    );
  }

  static const mostColors = 8;

  final String name;

  /// One of [shapeNames]. [path] stands in for it: a drawing of the ruler's
  /// own, as the d of an SVG path in a box from -1 to 1.
  final String shape, path;

  /// One of [lightNames], and then there is no shape and no [motion].
  final String? light;

  /// One of [motionNames].
  final String motion;
  final List<Color> colors;

  /// The letters that fall when the shape is text.
  final String text;

  /// How many a phone shows.
  final int n;
  final double size, speed, wind, sway, spin, alpha, glow;

  /// How much they differ in size.
  final double vary;

  /// Over the page, or else behind its rows.
  final bool front;
  final bool off;

  Effect copy({
    String? name,
    String? shape,
    String? light,
    String? motion,
    List<Color>? colors,
    String? text,
    int? n,
    double? size,
    double? speed,
    double? wind,
    double? sway,
    double? spin,
    double? alpha,
    double? glow,
    double? vary,
    bool? front,
    bool? off,
  }) => Effect(
    name: name ?? this.name,
    shape: shape ?? this.shape,
    // A picked shape takes the place of the ruler's own drawing.
    path: shape == null ? path : '',
    light: light ?? this.light,
    motion: motion ?? this.motion,
    colors: colors ?? this.colors,
    text: text ?? this.text,
    n: n ?? this.n,
    size: size ?? this.size,
    speed: speed ?? this.speed,
    wind: wind ?? this.wind,
    sway: sway ?? this.sway,
    spin: spin ?? this.spin,
    alpha: alpha ?? this.alpha,
    glow: glow ?? this.glow,
    vary: vary ?? this.vary,
    front: front ?? this.front,
    off: off ?? this.off,
  );

  Json toJson() => {
    'name': name,
    if (light case final light?)
      'light': light
    else ...{
      'shape': shape,
      'motion': motion,
      'n': n,
      'wind': wind,
      'sway': sway,
      'spin': spin,
      'glow': glow,
      'vary': vary,
    },
    if (text.isNotEmpty) 'text': text,
    if (path.isNotEmpty) 'path': path,
    'colors': [for (final color in colors) hexOf(color)],
    'size': size,
    'speed': speed,
    'alpha': alpha,
    if (!front) 'front': false,
    if (off) 'off': true,
  };
}

/// What an effect can be made of, by the name in its data.
const shapeNames = {
  'petal': 'Petal',
  'blossom': 'Blossom',
  'maple': 'Maple leaf',
  'ginkgo': 'Ginkgo leaf',
  'leaf': 'Leaf',
  'feather': 'Feather',
  'flake': 'Snowflake',
  'dot': 'Dot',
  'soft': 'Soft light',
  'line': 'Line',
  'drop': 'Drop',
  'star': 'Star',
  'spark': 'Sparkle',
  'firefly': 'Firefly',
  'heart': 'Heart',
  'clover': 'Clover',
  'moon': 'Moon',
  'bubble': 'Bubble',
  'ring': 'Ring',
  'slip': 'Paper slip',
  'square': 'Confetti',
  'coin': 'Coin',
  'lantern': 'Lantern',
  'sky_lantern': 'Sky lantern',
  'chime': 'Wind chime',
  'crane': 'Paper crane',
  'bird': 'Bird',
  'butterfly': 'Butterfly',
  'koi': 'Fish',
  'jelly': 'Jellyfish',
  'flame': 'Flame',
  'bolt': 'Bolt',
  'grass': 'Grass',
  'flower': 'Flower',
  'spider_lily': 'Spider lily',
  'text': 'Your own letters',
};

/// How it can move.
const motionNames = {
  'fall': 'Falls',
  'rise': 'Rises',
  'drift': 'Drifts sideways',
  'float': 'Floats around',
  'twinkle': 'Comes and goes',
  'rain': 'Pours',
  'shoot': 'Shoots across',
  'swirl': 'Swirls',
  'swim': 'Swims past',
  'burst': 'Bursts',
  'fountain': 'Fountain',
  'hang': 'Hangs from top',
  'grow': 'Grows from bottom',
  'bounce': 'Bounces',
  'touch': 'Follows the finger',
};

/// Light and weather that fill the page.
const lightNames = {
  'aurora': 'Aurora',
  'fog': 'Fog',
  'rays': 'Light rays',
  'pulse': 'Breathing light',
  'waves': 'Waves',
  'grain': 'Film grain',
  'scan': 'Old TV lines',
  'edge': 'Dark edges',
  'fire': 'Fire along bottom',
  'ripples': 'Ripples',
  'spots': 'Soft spots',
  'storm': 'Lightning',
  'seigaiha': 'Wave pattern',
  'stars': 'Night sky',
};

/// Ready ones to start from, by what they are of.
final effectLibrary = {
  'Nature': [
    _ready(
      'Blossom petals',
      'ffc2d6 ff94b8 ffe3ec',
      const Effect(shape: 'petal', n: 34, size: 7, wind: 0.4),
    ),
    _ready(
      'Petal storm',
      'ffc2d6 ff94b8 ffe3ec',
      const Effect(shape: 'petal', n: 110, size: 7, speed: 2.4, wind: 2.6),
    ),
    _ready(
      'Whole blossoms',
      'ffc2d6 ff7fa8',
      const Effect(shape: 'blossom', n: 16, size: 12, speed: 0.7),
    ),
    _ready(
      'Petal whirl',
      'ffc2d6 ff94b8 ffe3ec',
      const Effect(shape: 'petal', motion: 'swirl', n: 60, size: 7),
    ),
    _ready(
      'Maple leaves',
      'e2512a f08b34 b8321e',
      const Effect(shape: 'maple', n: 22, size: 11, sway: 1.6),
    ),
    _ready(
      'Ginkgo leaves',
      'f6c945 ffe08a',
      const Effect(shape: 'ginkgo', n: 22, size: 10, sway: 1.6),
    ),
    _ready(
      'Green leaves',
      '7fbf5a b7dd7c',
      const Effect(shape: 'leaf', n: 20, size: 9, wind: 1),
    ),
    _ready(
      'Lucky clover',
      '58b368 9ad48a',
      const Effect(shape: 'clover', n: 16, size: 10, speed: 0.7),
    ),
    _ready(
      'Feathers',
      'f4efe4 cfc6b4',
      const Effect(shape: 'feather', n: 12, size: 15, speed: 0.5, sway: 2.4),
    ),
    _ready(
      'Dandelion seeds',
      'fff6df',
      const Effect(
        shape: 'spark',
        motion: 'rise',
        size: 6,
        speed: 0.5,
        wind: 0.7,
      ),
    ),
    _ready(
      'Grass',
      '3f7a3f 5da04f 2f5f36',
      const Effect(shape: 'grass', motion: 'grow', n: 90, size: 15),
    ),
    _ready(
      'Flower meadow',
      'ff94b8 5a8f4a ffd76a 4a7f42',
      const Effect(shape: 'flower', motion: 'grow', n: 26, size: 13),
    ),
    _ready(
      'Spider lilies',
      'e8342c c4241f',
      const Effect(shape: 'spider_lily', motion: 'grow', n: 14, size: 17),
    ),
  ],
  'Weather': [
    _ready(
      'Soft snow',
      'ffffff cfe4ff',
      const Effect(shape: 'dot', n: 60, size: 5, speed: 0.8),
    ),
    _ready(
      'Snowflakes',
      'ffffff cfe4ff',
      const Effect(shape: 'flake', n: 26, speed: 0.6),
    ),
    _ready(
      'Blizzard',
      'ffffff cfe4ff',
      const Effect(
        shape: 'dot',
        motion: 'rain',
        n: 160,
        size: 4,
        speed: 0.55,
        wind: 2.4,
      ),
    ),
    _ready(
      'Rain',
      'a9c8ee',
      const Effect(
        shape: 'line',
        motion: 'rain',
        n: 90,
        size: 9,
        wind: 0.4,
        spin: 0,
        alpha: 0.7,
      ),
    ),
    _ready(
      'Downpour',
      'a9c8ee dcecff',
      const Effect(
        shape: 'line',
        motion: 'rain',
        n: 200,
        size: 13,
        speed: 1.6,
        wind: 1.2,
      ),
    ),
    _ready('Lightning', 'ffffff b9c8ff', const Effect(light: 'storm')),
    _ready('Fog', 'aab4c4 7c8798', const Effect(light: 'fog', front: false)),
    _ready(
      'Wind',
      'ffffff',
      const Effect(
        shape: 'line',
        motion: 'drift',
        size: 12,
        speed: 9,
        spin: 0,
        alpha: 0.25,
      ),
    ),
    _ready(
      'Hail',
      'ffffff cfe4ff',
      const Effect(shape: 'dot', motion: 'bounce', n: 34, size: 5, speed: 2),
    ),
    _ready(
      'Sun rays',
      'ffe6a6 ffb86a',
      const Effect(light: 'rays', front: false),
    ),
  ],
  'Sky': [
    _ready(
      'Night sky',
      'ffffff ffe6a6 a9c8ff',
      const Effect(light: 'stars', front: false),
    ),
    _ready(
      'Shooting stars',
      'ffffff ffe6a6',
      const Effect(shape: 'soft', motion: 'shoot', n: 4, size: 6),
    ),
    _ready(
      'Star rain',
      'ffe08a ffffff',
      const Effect(shape: 'star', n: 30, size: 7, glow: 0.5),
    ),
    _ready(
      'Aurora',
      '4be3a4 3aa0ff b06bff',
      const Effect(light: 'aurora', front: false),
    ),
    _ready(
      'Moons',
      'ffe6a6',
      const Effect(
        shape: 'moon',
        motion: 'float',
        n: 7,
        size: 15,
        spin: 0.2,
        glow: 0.6,
      ),
    ),
    _ready(
      'Birds',
      '0b0a0a 3a3030',
      const Effect(
        shape: 'bird',
        motion: 'drift',
        n: 9,
        size: 9,
        speed: 1.4,
        spin: 0,
      ),
    ),
    _ready(
      'Clouds',
      'ffffff c9d4e6',
      const Effect(
        shape: 'soft',
        motion: 'drift',
        n: 10,
        size: 70,
        spin: 0,
        alpha: 0.35,
        front: false,
      ),
    ),
  ],
  'Light': [
    _ready(
      'Fireflies',
      'ffd54a ffe98a',
      const Effect(shape: 'firefly', motion: 'float', n: 26),
    ),
    _ready(
      'Sparkles',
      'ffffff ffe6a6',
      const Effect(shape: 'spark', motion: 'twinkle', n: 30, size: 9),
    ),
    _ready(
      'Magic dust',
      'c79bff 8fd0ff ffb3e6',
      const Effect(shape: 'soft', motion: 'rise', n: 50, size: 5, speed: 0.7),
    ),
    _ready(
      'Soft spots',
      'ff7a5a ffcf6a c05aff',
      const Effect(light: 'spots', front: false),
    ),
    _ready(
      'Breathing light',
      'd2492f',
      const Effect(light: 'pulse', front: false),
    ),
    _ready(
      'Neon rings',
      'ff4fd8 4fe0ff',
      const Effect(shape: 'ring', motion: 'float', n: 12, size: 16, glow: 0.8),
    ),
  ],
  'Fire and gold': [
    _ready(
      'Embers',
      'ff7a2a ffc04a',
      const Effect(shape: 'soft', motion: 'rise', n: 46, size: 5, sway: 1.6),
    ),
    _ready('Fire', 'ffd76a ff8a2a c4301a', const Effect(light: 'fire')),
    _ready(
      'Gold dust',
      'e2a83c ffe6a6 b87a20',
      const Effect(shape: 'dot', motion: 'float', n: 70, size: 3, glow: 0.4),
    ),
    _ready(
      'Gold rain',
      'e2a83c ffe6a6 b87a20',
      const Effect(shape: 'line', motion: 'rain', n: 60, size: 10, speed: 0.6),
    ),
    _ready(
      'Coins',
      'e2a83c 8a5a14',
      const Effect(shape: 'coin', n: 18, size: 11, speed: 1.8),
    ),
    _ready(
      'Ghost lights',
      '5ac8ff 7affd8',
      const Effect(shape: 'flame', motion: 'float', n: 9, size: 17),
    ),
    _ready(
      'Sparks',
      'ffd76a ff8a2a',
      const Effect(shape: 'soft', motion: 'fountain', n: 84, size: 4),
    ),
  ],
  'Festival': [
    _ready(
      'Fireworks',
      'ffcf6a ff5a6a 6ac8ff a0ff8a',
      const Effect(shape: 'soft', motion: 'burst', n: 112, size: 5),
    ),
    _ready(
      'Star fireworks',
      'ffcf6a ff94b8 8fd0ff',
      const Effect(shape: 'star', motion: 'burst', n: 84, size: 6),
    ),
    _ready(
      'Sky lanterns',
      'ff9a3a ffe6a6',
      const Effect(
        shape: 'sky_lantern',
        motion: 'rise',
        n: 15,
        size: 14,
        speed: 0.5,
        spin: 0,
      ),
    ),
    _ready(
      'Hanging lanterns',
      'e2412a 2a1410',
      const Effect(shape: 'lantern', motion: 'hang', n: 7, size: 17),
    ),
    _ready(
      'Confetti',
      'ff5a6a ffcf6a 6ac8ff a0e08a c08aff',
      const Effect(shape: 'square', n: 70, size: 6, speed: 1.6, spin: 3),
    ),
    _ready(
      'Wish slips',
      'ff7a8a 6ac8ff ffe08a a0e08a',
      const Effect(shape: 'slip', motion: 'hang', n: 12, size: 15, wind: 0.5),
    ),
    _ready(
      'Wind chimes',
      '8fd8e8 ff7a6a',
      const Effect(shape: 'chime', motion: 'hang', n: 6, size: 16),
    ),
    _ready(
      'Paper cranes',
      'ff7a6a ffffff ffcf6a',
      const Effect(shape: 'crane', motion: 'drift', n: 10, size: 14, spin: 0),
    ),
    _ready(
      'Crane strings',
      'ff7a6a ffcf6a 8fd0ff',
      const Effect(shape: 'crane', motion: 'hang', n: 12, size: 12),
    ),
  ],
  'Water': [
    _ready(
      'Bubbles',
      'bfe8ff ffffff',
      const Effect(shape: 'bubble', motion: 'rise', size: 11, speed: 0.8),
    ),
    _ready(
      'Koi',
      'ff6a3a ffffff ffb04a',
      const Effect(shape: 'koi', motion: 'swim', n: 9, size: 20),
    ),
    _ready(
      'Jellyfish',
      '8fa8ff d08aff 7ae0ff',
      const Effect(
        shape: 'jelly',
        motion: 'rise',
        n: 8,
        size: 17,
        speed: 0.4,
        spin: 0,
      ),
    ),
    _ready('Waves', '1f4f8a 2f74b8 123260', const Effect(light: 'waves')),
    _ready('Ripples', 'a9d8ff', const Effect(light: 'ripples')),
    _ready(
      'Drops',
      '8fd0ff',
      const Effect(shape: 'drop', n: 18, size: 7, speed: 3, spin: 0),
    ),
  ],
  'Living': [
    _ready(
      'Butterflies',
      '7ab8ff 1a1a2a c79bff',
      const Effect(shape: 'butterfly', motion: 'float', n: 9, size: 13),
    ),
    _ready(
      'Hearts',
      'ff5a7a ffb3c6',
      const Effect(shape: 'heart', motion: 'rise', n: 20, size: 9, spin: 0.2),
    ),
    _ready(
      'Little ghosts',
      'e8f0ff',
      const Effect(
        shape: 'text',
        motion: 'float',
        text: '霊魂',
        n: 8,
        size: 13,
        alpha: 0.5,
        glow: 0.5,
      ),
    ),
  ],
  'Letters': [
    _ready(
      'Kanji rain',
      '5cff8a b8ffca',
      const Effect(
        shape: 'text',
        motion: 'rain',
        text: '任夢星花夜空剣魔',
        n: 60,
        size: 7,
        speed: 0.4,
        spin: 0,
      ),
    ),
    _ready(
      'Kanji snow',
      'ffffff',
      const Effect(shape: 'text', text: '雪冬氷', size: 9, alpha: 0.8),
    ),
    _ready(
      'Hiragana bubbles',
      'ffcf6a ff94b8',
      const Effect(shape: 'text', motion: 'rise', text: 'あいうえおかきくけこ', size: 9),
    ),
  ],
  'Screen': [
    _ready('Film grain', 'ffffff', const Effect(light: 'grain', alpha: 0.6)),
    _ready('Old TV', 'ffffff', const Effect(light: 'scan', alpha: 0.7)),
    _ready('Dark edges', '000000', const Effect(light: 'edge')),
    _ready(
      'Wave pattern',
      'e2a83c',
      const Effect(light: 'seigaiha', alpha: 0.5, front: false),
    ),
  ],
  'Touch': [
    _ready(
      'Petals follow finger',
      'ffc2d6 ff94b8 ffe3ec',
      const Effect(shape: 'petal', motion: 'touch'),
    ),
    _ready(
      'Gold follows finger',
      'e2a83c ffe6a6 b87a20',
      const Effect(shape: 'soft', motion: 'touch', n: 40, size: 6),
    ),
    _ready(
      'Stars follow finger',
      'ffe08a 8fd0ff',
      const Effect(shape: 'star', motion: 'touch', size: 7),
    ),
  ],
};

Effect _ready(String name, String colors, Effect effect) => effect.copy(
  name: name,
  colors: [for (final color in colors.split(' ')) readColor('#$color')!],
);

/// The same by name.
final readyEffects = {
  for (final effects in effectLibrary.values)
    for (final effect in effects) effect.name: effect,
};
