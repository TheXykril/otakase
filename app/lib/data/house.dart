import 'dart:ui' show Color;

import '../words/words.dart';
import 'blocks.dart';
import 'effects.dart';
import 'models.dart';

// How the ruler arranged the app: what Home is made of, the order of More and
// the looks they mixed. The server passes it
// on as it is, and an app skips what it doesn't know, so most changes need no
// new version of anything.

/// What stays on the More page whatever the ruler hides: without them nobody
/// gets out of a bad arrangement or tells about it.
const fixedDestinations = {
  'Update Otakase',
  'Playback',
  'Report a problem',
  'About & updates',
};

/// A text of the ruler's, in the languages they wrote it in.
class Said {
  const Said(this.by);

  static Said read(Object? json) => switch (json) {
    final String text => Said({'en': text}),
    final Map said => Said({
      for (final MapEntry(:key, :value) in said.entries)
        if (key is String && value is String && value.trim().isNotEmpty)
          key: value,
    }),
    _ => none,
  };

  /// One that is sent as a plain [text] with its translations beside it.
  static Said sent(Object? text, Object? said) => Said({
    if (text is String && text.isNotEmpty) 'en': text,
    ...read(said).by,
  });

  /// A text in the language it is written in: that of the app.
  static Said own(String text) =>
      text.isEmpty ? none : Said({appLanguage.value.code: text});

  static const none = Said({});

  final Map<String, String> by;
  bool get empty => by.isEmpty;

  /// In the viewer's language, or else in English or whichever there is.
  String get now =>
      by[appLanguage.value.code] ?? by['en'] ?? by.values.firstOrNull ?? '';

  Said also(String language, String text) =>
      Said({...by, language: text}..removeWhere((_, text) => text.isEmpty));

  /// The languages of the app it is not in yet.
  Iterable<String> get missing => AppLanguage.values
      .map((language) => language.code)
      .where((code) => !by.containsKey(code));

  Json toJson() => by;

  /// The other way round from [sent], under the name [key].
  Json toSend(String key) => {
    key: by['en'] ?? now,
    if (by.length > 1 || !by.containsKey('en')) 'said': by,
  };
}

Color? readColor(Object? json) {
  if (json is! String || !_hex.hasMatch(json)) return null;
  final rgb = int.parse(json.substring(1), radix: 16);
  return Color.fromARGB(255, rgb >> 16, rgb >> 8 & 255, rgb & 255);
}

String hexOf(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

final _hex = RegExp(r'^#[0-9a-fA-F]{6}$');

/// How an app turns from one look into the next.
enum Change { kanji, none }

/// What stands behind the page.
enum Backdrop { town, fade, plain, picture, kanji }

/// A look the ruler mixed: its colours, what stands behind the page and what
/// moves over it. The town takes its parts from the looks the app has: the
/// moon of one, the trees of another.
class LookRecipe {
  const LookRecipe({
    required this.name,
    this.label = Said.none,
    this.kanji = '',
    this.colors = const {},
    this.sky = const [],
    this.back = Backdrop.town,
    this.picture = '',
    this.dim = .5,
    this.above,
    this.among,
    this.before,
    this.lies,
    this.snow = 0,
    this.effects = const [],
    this.change = Change.kanji,
    this.words = Said.none,
    this.seconds = 4.2,
  });

  static LookRecipe? read(Object? json) {
    if (json is! Map) return null;
    String? of(String key) => switch (json[key]) {
      final String text when text.isNotEmpty => text,
      _ => null,
    };
    double part(String key, double usual, double least, double most) =>
        switch (json[key]) {
          final num n when n.isFinite => n.toDouble().clamp(least, most),
          _ => usual,
        };
    final name = of('name');
    if (name == null) return null;
    return LookRecipe(
      name: name,
      label: Said.read(json['label']),
      kanji: of('kanji') ?? '',
      colors: {
        if (json['colors'] case final Map colors)
          for (final part in colorParts.keys) part: ?readColor(colors[part]),
      },
      sky: [
        if (json['sky'] case final List sky)
          for (final color in sky.take(mostSky)) ?readColor(color),
      ],
      back: Backdrop.values.asNameMap()[of('back')] ?? Backdrop.town,
      picture: of('picture') ?? '',
      dim: part('dim', .5, 0, 1),
      above: of('above'),
      among: of('among'),
      before: of('before'),
      lies: of('lies'),
      snow: part('snow', 0, 0, 1),
      effects: [
        if (json['effects'] case final List effects)
          for (final effect in effects.take(mostEffects)) ?Effect.read(effect),
      ],
      change: Change.values.asNameMap()[of('change')] ?? Change.kanji,
      words: Said.read(json['words']),
      seconds: part('seconds', 4.2, 2, 10),
    );
  }

  /// The one that colours the app on days without a look.
  static const everyday = 'everyday';

  /// More than these a phone would feel.
  static const mostEffects = 8, mostSky = 6;

  /// The colours of a look, and what they are called.
  static const colorParts = {
    'accent': 'Accent',
    'page': 'Page',
    'card': 'Card',
    'text': 'Text',
    'quiet': 'Quiet text',
    'gold': 'Gold',
  };

  /// What the ruler's days call it: letters only.
  final String name;
  final Said label;
  final String kanji;

  /// By [colorParts]. The app's own for one that is not there.
  final Map<String, Color> colors;

  /// From the top down to the roofs, and the light along the roofs. Empty for
  /// that of [above].
  final List<Color> sky;
  final Backdrop back;

  /// The address of the picture behind the page, and how dark it gets.
  final String picture;
  final double dim;

  /// The looks that give what is in the town's sky, between its houses, in
  /// front of them and on the cards. Null for nothing.
  final String? above, among, before, lies;

  /// How deep the snow on the roofs is.
  final double snow;
  final List<Effect> effects;

  /// How the app changes into it, the words said then, and how long it takes.
  final Change change;
  final Said words;
  final double seconds;

  LookRecipe copy({
    String? name,
    Said? label,
    String? kanji,
    Map<String, Color>? colors,
    List<Color>? sky,
    Backdrop? back,
    String? picture,
    double? dim,
    String? Function()? above,
    String? Function()? among,
    String? Function()? before,
    String? Function()? lies,
    double? snow,
    List<Effect>? effects,
    Change? change,
    Said? words,
    double? seconds,
  }) => LookRecipe(
    name: name ?? this.name,
    label: label ?? this.label,
    kanji: kanji ?? this.kanji,
    colors: colors ?? this.colors,
    sky: sky ?? this.sky,
    back: back ?? this.back,
    picture: picture ?? this.picture,
    dim: dim ?? this.dim,
    above: above == null ? this.above : above(),
    among: among == null ? this.among : among(),
    before: before == null ? this.before : before(),
    lies: lies == null ? this.lies : lies(),
    snow: snow ?? this.snow,
    effects: effects ?? this.effects,
    change: change ?? this.change,
    words: words ?? this.words,
    seconds: seconds ?? this.seconds,
  );

  Json toJson() => {
    'name': name,
    if (!label.empty) 'label': label.toJson(),
    if (kanji.isNotEmpty) 'kanji': kanji,
    if (colors.isNotEmpty)
      'colors': {
        for (final MapEntry(:key, :value) in colors.entries) key: hexOf(value),
      },
    if (sky.isNotEmpty) 'sky': [for (final color in sky) hexOf(color)],
    'back': back.name,
    if (picture.isNotEmpty) 'picture': picture,
    'dim': dim,
    'above': ?above,
    'among': ?among,
    'before': ?before,
    'lies': ?lies,
    if (snow > 0) 'snow': snow,
    if (effects.isNotEmpty)
      'effects': [for (final effect in effects) effect.toJson()],
    'change': change.name,
    if (!words.empty) 'words': words.toJson(),
    'seconds': seconds,
  };
}

/// All of it. What the ruler did not touch is as the app has it by itself.
class House {
  const House({
    this.id = '',
    this.home = const [],
    this.menu = const [],
    this.hidden = const {},
    this.looks = const [],
  });

  static House? read(Object? json) {
    if (json is! Map) return null;
    List<String> names(Object? json) => [
      if (json is List) ...json.whereType<String>(),
    ];
    final ids = <String>{};
    return House(
      id: json['id'] is String ? json['id'] as String : '',
      home: [
        if (json['home'] case final List home)
          for (final part in home)
            if (Block.read(part) case final block? when ids.add(block.id))
              block,
      ],
      menu: names(json['menu']),
      hidden: names(json['hidden']).toSet(),
      looks: [
        if (json['looks'] case final List looks)
          for (final look in looks) ?LookRecipe.read(look),
      ],
    );
  }

  static const plain = House();

  final String id;

  /// The parts of Home the ruler set or put there, from the top down.
  final List<Block> home;

  /// The places on More in the ruler's order by their titles, and which of
  /// them are not shown.
  final List<String> menu;
  final Set<String> hidden;

  final List<LookRecipe> looks;

  LookRecipe? look(String? name) =>
      looks.where((look) => look.name == name).firstOrNull;

  Block? block(String id) => home.where((block) => block.id == id).firstOrNull;

  /// Everything on Home from the top down, with what is hidden. A row the
  /// ruler's order does not know, from a newer app, stays behind the one that
  /// is before it in the app's own order.
  List<Block> get blocks {
    final own = [for (final block in home) block.id];
    return [
      for (final id in ordered([
        ...homeParts,
        ...own.where((id) => !homeParts.contains(id)),
      ], own))
        block(id) ?? Block(id),
    ];
  }

  /// [all] in the order of [wish].
  static List<String> ordered(List<String> all, Iterable<String> wish) {
    final order = {...wish.where(all.contains)}.toList();
    for (final (i, name) in all.indexed) {
      if (order.contains(name)) continue;
      final before = all.take(i).toList().reversed.where(order.contains);
      order.insert(before.isEmpty ? 0 : order.indexOf(before.first) + 1, name);
    }
    return order;
  }

  /// The next time something on Home comes or goes, or null.
  int? turn(int now) {
    final turns = [
      for (final block in home)
        for (final key in const ['from', 'until', 'to']) block.moment(key),
    ].where((turn) => turn > now);
    return turns.isEmpty ? null : turns.reduce((a, b) => a < b ? a : b);
  }

  House copy({
    List<Block>? home,
    List<String>? menu,
    Set<String>? hidden,
    List<LookRecipe>? looks,
  }) => House(
    id: id,
    home: home ?? this.home,
    menu: menu ?? this.menu,
    hidden: hidden ?? this.hidden,
    looks: looks ?? this.looks,
  );

  /// With [recipe] in the place of the one of its name.
  House dressed(LookRecipe recipe) => copy(
    looks: [
      for (final look in looks)
        if (look.name != recipe.name) look,
      recipe,
    ],
  );

  Json toJson() => {
    if (home.isNotEmpty) 'home': [for (final block in home) block.toJson()],
    if (menu.isNotEmpty) 'menu': menu,
    if (hidden.isNotEmpty) 'hidden': [...hidden],
    if (looks.isNotEmpty) 'looks': [for (final look in looks) look.toJson()],
  };
}
