import 'dart:ui' show Color;

import 'app_log.dart';
import 'effects.dart';
import 'festival.dart' show readShow;
import 'house.dart';
import 'models.dart';
import 'search.dart' show SearchHit;
import 'search_filters.dart' show searchCategories;

// What Home is put together from, and everything about each part that the
// ruler can set. The app draws from it and the ruler's editor asks from it, so
// a setting is written down once.

/// Something about a block that can be set.
sealed class Setting {
  const Setting(this.key, this.label, {this.needs});
  final String key, label;

  /// Another setting that has to be on, or to be the second of the two, for
  /// this one to mean anything.
  final (String, Object)? needs;
}

/// Words in every language of the app.
class WordsSetting extends Setting {
  const WordsSetting(super.key, super.label, {super.needs, this.short = false});

  /// For a kanji or two, the same in every language.
  final bool short;
}

class NumberSetting extends Setting {
  const NumberSetting(
    super.key,
    super.label,
    this.least,
    this.most, {
    super.needs,
    this.step = 1,
  });
  final double least, most, step;
}

class SwitchSetting extends Setting {
  const SwitchSetting(super.key, super.label, {super.needs});
}

/// One of a few, by its id with its name.
class ChoiceSetting extends Setting {
  const ChoiceSetting(super.key, super.label, this.choices, {super.needs});
  final Map<String, String> choices;
}

/// Any of a few, in an order.
class SeveralSetting extends Setting {
  const SeveralSetting(super.key, super.label, this.choices, {super.needs});
  final Map<String, String> choices;
}

class ColorSetting extends Setting {
  const ColorSetting(super.key, super.label, {super.needs});
}

/// Shows and films.
class TitlesSetting extends Setting {
  const TitlesSetting(super.key, super.label, {super.needs});
}

/// A moment, in milliseconds. 0 for none.
class MomentSetting extends Setting {
  const MomentSetting(super.key, super.label, {super.needs});
}

/// One of the effects that come with the app, or one the ruler mixed.
class EffectSetting extends Setting {
  const EffectSetting(super.key, super.label, {super.needs});
}

enum BlockGroup {
  shows('Shows'),
  time('Time'),
  ruler('From you'),
  person('Their own'),
  decoration('Decoration');

  const BlockGroup(this.label);
  final String label;
}

class BlockKind {
  const BlockKind(
    this.label,
    this.kanji,
    this.group, {
    this.usual = const {},
    this.settings = const [],
    this.cards = false,
  });
  final String label, kanji;
  final BlockGroup group;

  /// What is set by itself.
  final Map<String, Object> usual;
  final List<Setting> settings;

  /// Whether it is a row of cards, which has all of [cardSettings] too.
  final bool cards;

  Object? usualOf(String key) =>
      usual[key] ?? (cards ? usualCards[key] : null) ?? usualFrame[key];

  Iterable<Setting> get all => [
    ...settings,
    if (cards) ...cardSettings,
    ...frameSettings,
  ];

  Setting? setting(String key) =>
      all.where((setting) => setting.key == key).firstOrNull;
}

const usualCards = {
  'card': 'cover',
  'size': 1.0,
  'gap': 12.0,
  'count': 20.0,
  'flow': 'row',
  'names': true,
  'lines': true,
  'score': false,
  'ranked': false,
};

const cardSettings = [
  ChoiceSetting('card', 'Card', {
    'cover': 'Cover',
    'wide': 'Wide',
    'spine': 'Spine',
    'round': 'Round',
    'name': 'Name only',
  }),
  ChoiceSetting('flow', 'Laid out', {
    'row': 'Row',
    'two': 'Two rows',
    'grid': 'Grid',
  }),
  NumberSetting('size', 'Card size', .5, 2, step: .05),
  NumberSetting('gap', 'Space between', 0, 40),
  NumberSetting('count', 'How many', 1, 50),
  SwitchSetting('names', 'Names under cards'),
  SwitchSetting('lines', 'Second line under cards', needs: ('names', true)),
  SwitchSetting('score', 'Score on cards'),
  SwitchSetting('ranked', 'Kanji numbers'),
];

const usualFrame = <String, Object>{
  'title': '',
  'kanji': '',
  'back': 'none',
  'round': 12.0,
  'pad': 0.0,
  'above': 0.0,
  'below': 0.0,
  'see': 1.0,
  'turn': 0.0,
  'comes': 'still',
  'screens': ['phone', 'tv', 'computer'],
  'who': 'all',
  'from': 0,
  'until': 0,
};

/// What every block has, whatever it is.
const frameSettings = [
  ColorSetting('accent', 'Accent'),
  ColorSetting('words', 'Text'),
  ColorSetting('quiet', 'Quiet text'),
  ColorSetting('sheet', 'Card'),
  ColorSetting('gold', 'Gold'),
  ChoiceSetting('back', 'Behind it', {
    'none': 'Nothing',
    'card': 'Card',
    'glass': 'Glass',
    'fade': 'Colour fade',
    'edge': 'Gold edge',
  }),
  NumberSetting('round', 'Corners', 0, 40),
  NumberSetting('pad', 'Space inside', 0, 40),
  NumberSetting('above', 'Space above', 0, 120),
  NumberSetting('below', 'Space below', 0, 120),
  NumberSetting('see', 'See-through', .1, 1, step: .05),
  NumberSetting('turn', 'Tilt', -8, 8, step: .5),
  ChoiceSetting('comes', 'Comes in', {
    'still': 'At once',
    'fade': 'Fades',
    'rise': 'Rises',
    'grow': 'Grows',
    'flip': 'Turns over',
  }),
  SeveralSetting('screens', 'Shown on', {
    'phone': 'Phone',
    'tv': 'TV',
    'computer': 'Computer',
  }),
  ChoiceSetting('who', 'Shown to', {
    'all': 'Everybody',
    'signed': 'Signed in',
    'guest': 'Without an account',
  }),
  MomentSetting('from', 'From'),
  MomentSetting('until', 'Until'),
];

const _title = WordsSetting('title', 'Name'),
    _kanji = WordsSetting('kanji', 'Kanji', short: true),
    _of = ChoiceSetting('of', 'Shows', {
      'all': 'Everything',
      'anime': 'Anime',
      'film': 'Films',
      'series': 'Series',
    });

const listNames = {
  'PLANNING': 'Planning',
  'CURRENT': 'Watching',
  'REPEATING': 'Rewatching',
  'PAUSED': 'Paused',
  'COMPLETED': 'Completed',
  'DROPPED': 'Dropped',
};

/// Where a button can lead.
const places = {
  'link': 'A link',
  'show': 'A title',
  'search': 'Search',
  'downloads': 'Downloads',
  'season': 'New season',
  'evening': 'Tonight’s menu',
  'year': 'Your year',
  'surprise': 'Surprise me',
};

final blockKinds = <String, BlockKind>{
  'strips': const BlockKind(
    'Small strips',
    '札',
    BlockGroup.shows,
    usual: {
      'show': ['bento', 'evening', 'season', 'year'],
    },
    settings: [
      SeveralSetting('show', 'Which ones', {
        'bento': 'Bento box',
        'evening': 'Tonight’s menu',
        'season': 'New season',
        'year': 'Your year',
      }),
    ],
  ),
  'continue': const BlockKind(
    'Continue watching',
    '続',
    BlockGroup.shows,
    cards: true,
    usual: {'card': 'wide', 'bar': true, 'left': true, 'days': 0.0},
    settings: [
      SwitchSetting('bar', 'Progress bar'),
      SwitchSetting('left', 'Episode and minutes left'),
      NumberSetting('days', 'Hide after days, 0 for never', 0, 365),
    ],
  ),
  'next': const BlockKind(
    'Next episodes',
    '次',
    BlockGroup.shows,
    usual: {'count': 20.0},
    settings: [NumberSetting('count', 'How many', 1, 20)],
  ),
  'lists': const BlockKind(
    'Your list',
    '録',
    BlockGroup.shows,
    cards: true,
    usual: {
      'show': [
        'PLANNING',
        'CURRENT',
        'REPEATING',
        'PAUSED',
        'COMPLETED',
        'DROPPED',
      ],
      'open': '',
      'look': 'spines',
      'sort': 'own',
      'counts': false,
      'count': 10.0,
      'bar': true,
    },
    settings: [
      SeveralSetting('show', 'Lists in it, in this order', listNames),
      ChoiceSetting('open', 'Opens at', {
        '': 'The last one they picked',
        ...listNames,
      }),
      ChoiceSetting('look', 'Lists look like', {
        'spines': 'Book spines',
        'tabs': 'Tabs',
        'each': 'A row each',
      }),
      ChoiceSetting('sort', 'Sorted by', {
        'own': 'As in the list',
        'name': 'Name',
        'score': 'Score',
        'new': 'Newest',
        'short': 'Fewest episodes left',
      }),
      SwitchSetting('counts', 'Number of titles'),
      SwitchSetting('bar', 'Progress bar'),
    ],
  ),
  'picked': const BlockKind(
    'Picked for you',
    '選',
    BlockGroup.shows,
    cards: true,
  ),
  'trending': const BlockKind(
    'Trending',
    '熱',
    BlockGroup.shows,
    cards: true,
    usual: {'ranked': true},
  ),
  'discover': const BlockKind(
    'Discover, without an account',
    '探',
    BlockGroup.shows,
  ),
  'shelf': const BlockKind(
    'Shelf you fill',
    '棚',
    BlockGroup.shows,
    cards: true,
    usual: {'kanji': '選'},
    settings: [_title, _kanji, TitlesSetting('shows', 'Titles')],
  ),
  'genre': BlockKind(
    'Category row',
    '闘',
    BlockGroup.shows,
    cards: true,
    usual: const {
      'genre': ['Action'],
      'of': 'all',
      'sort': 'POPULAR',
      'years': 0.0,
      'least': 0.0,
    },
    settings: [
      SeveralSetting('genre', 'Categories', {
        for (final category in searchCategories) category.name: category.name,
      }),
      _of,
      const ChoiceSetting('sort', 'Sorted by', {
        'POPULAR': 'Popular',
        'TRENDING': 'Trending',
        'SCORE': 'Best score',
        'NEWEST': 'Newest',
      }),
      const NumberSetting('years', 'Not older than years, 0 for any', 0, 60),
      const NumberSetting('least', 'Score at least', 0, 95, step: 5),
    ],
  ),
  'season': const BlockKind(
    'Season row',
    '季',
    BlockGroup.shows,
    cards: true,
    usual: {'which': 'now'},
    settings: [
      ChoiceSetting('which', 'Season', {
        'last': 'Last one',
        'now': 'This one',
        'next': 'Next one',
      }),
    ],
  ),
  'today': const BlockKind(
    'Airing today',
    '放',
    BlockGroup.shows,
    cards: true,
    usual: {'card': 'wide'},
  ),
  'countdown': const BlockKind(
    'Count down',
    '待',
    BlockGroup.time,
    usual: {'to': 0, 'look': 'line', 'done': '', 'gilt': false, 'big': 1.0},
    settings: [
      _title,
      _kanji,
      MomentSetting('to', 'Counts to'),
      ChoiceSetting('look', 'Look', {
        'line': 'One line',
        'boxes': 'Big boxes',
        'ring': 'Ring',
      }),
      WordsSetting('done', 'When it is there'),
      NumberSetting('big', 'Number size', .5, 2, step: .1),
      SwitchSetting('gilt', 'Poured in gold'),
    ],
  ),
  'clock': const BlockKind(
    'Clock',
    '時',
    BlockGroup.time,
    usual: {'look': 'numbers', 'big': 54.0, 'date': true},
    settings: [
      ChoiceSetting('look', 'Look', {
        'numbers': 'Numbers',
        'kanji': 'Kanji numbers',
        'hands': 'Hands',
      }),
      NumberSetting('big', 'Size', 24, 120),
      SwitchSetting('date', 'Date'),
    ],
  ),
  'note': const BlockKind(
    'Note',
    '告',
    BlockGroup.ruler,
    usual: {'say': '', 'look': 'board', 'gilt': false, 'big': 16.0},
    settings: [
      _title,
      _kanji,
      WordsSetting('say', 'Words'),
      ChoiceSetting('look', 'Look', {
        'board': 'Board',
        'paper': 'Paper',
        'words': 'Only words',
      }),
      NumberSetting('big', 'Text size', 13, 34),
      SwitchSetting('gilt', 'Poured in gold'),
    ],
  ),
  'picture': const BlockKind(
    'Picture',
    '絵',
    BlockGroup.ruler,
    usual: {'tall': 160.0, 'dark': .4, 'say': ''},
    settings: [
      TitlesSetting('shows', 'From a title'),
      WordsSetting('say', 'Words on it'),
      NumberSetting('tall', 'Height', 60, 480),
      NumberSetting('dark', 'Darker', 0, 1, step: .05),
    ],
  ),
  'button': const BlockKind(
    'Button',
    '押',
    BlockGroup.ruler,
    usual: {'say': '', 'look': 'filled', 'goes': 'surprise', 'link': ''},
    settings: [
      WordsSetting('say', 'Says'),
      _kanji,
      ChoiceSetting('look', 'Look', {
        'filled': 'Filled',
        'line': 'Outline',
        'gold': 'Gold',
      }),
      ChoiceSetting('goes', 'Opens', places),
      WordsSetting('link', 'Link', short: true, needs: ('goes', 'link')),
      TitlesSetting('shows', 'The title', needs: ('goes', 'show')),
    ],
  ),
  'buttons': const BlockKind(
    'Round buttons',
    '丸',
    BlockGroup.ruler,
    usual: {
      'to': ['downloads', 'season', 'evening', 'surprise'],
      'big': 54.0,
    },
    settings: [
      SeveralSetting('to', 'Buttons', {
        'search': 'Search',
        'downloads': 'Downloads',
        'season': 'New season',
        'evening': 'Tonight’s menu',
        'year': 'Your year',
        'surprise': 'Surprise me',
      }),
      NumberSetting('big', 'Size', 40, 96),
    ],
  ),
  'ticker': const BlockKind(
    'Running line',
    '流',
    BlockGroup.ruler,
    usual: {'say': '', 'secs': 14.0, 'big': 16.0},
    settings: [
      WordsSetting('say', 'Words'),
      NumberSetting('secs', 'Seconds for a round', 4, 60),
      NumberSetting('big', 'Text size', 12, 48),
    ],
  ),
  'hello': const BlockKind(
    'Greeting',
    '挨',
    BlockGroup.person,
    usual: {'say': '', 'more': '', 'big': 28.0},
    settings: [
      WordsSetting('say', 'Words, {name} is the person'),
      WordsSetting('more', 'Second line'),
      NumberSetting('big', 'Text size', 16, 64),
    ],
  ),
  'stats': const BlockKind(
    'Their numbers',
    '数',
    BlockGroup.person,
    usual: {
      'show': ['episodes', 'hours', 'titles'],
      'days': 0.0,
    },
    settings: [
      SeveralSetting('show', 'Numbers', {
        'episodes': 'Episodes',
        'hours': 'Hours',
        'titles': 'Titles',
        'nights': 'Nights',
        'streak': 'Nights in a row',
      }),
      NumberSetting('days', 'Of the last days, 0 for all', 0, 365),
    ],
  ),
  'goal': const BlockKind(
    'Goal',
    '的',
    BlockGroup.person,
    usual: {'goal': 10.0, 'days': 7.0, 'look': 'ring'},
    settings: [
      NumberSetting('goal', 'Episodes', 1, 100),
      NumberSetting('days', 'In days', 1, 60),
      ChoiceSetting('look', 'Look', {'ring': 'Ring', 'bar': 'Bar'}),
    ],
  ),
  'streak': const BlockKind(
    'Nights in a row',
    '連',
    BlockGroup.person,
    usual: {'days': 14.0},
    settings: [NumberSetting('days', 'Nights shown', 7, 28)],
  ),
  'kanji': const BlockKind(
    'Huge kanji',
    '字',
    BlockGroup.decoration,
    usual: {'kanji': '任', 'big': 170.0, 'look': 'gold', 'say': ''},
    settings: [
      _kanji,
      NumberSetting('big', 'Size', 40, 360),
      ChoiceSetting('look', 'Look', {
        'gold': 'Gold',
        'outline': 'Outline',
        'color': 'Colour',
        'faint': 'Faint',
      }),
      WordsSetting('say', 'Words under it'),
    ],
  ),
  'words': const BlockKind(
    'Words',
    '言',
    BlockGroup.decoration,
    usual: {'say': '', 'big': 24.0, 'font': 'heavy', 'sits': 'left'},
    settings: [
      WordsSetting('say', 'Words'),
      NumberSetting('big', 'Text size', 12, 80),
      ChoiceSetting('font', 'Letters', {
        'heavy': 'Heavy',
        'plain': 'Plain',
        'brush': 'Brush',
        'machine': 'Typewriter',
      }),
      ChoiceSetting('sits', 'Sits', {
        'left': 'Left',
        'middle': 'Middle',
        'right': 'Right',
      }),
    ],
  ),
  'line': const BlockKind(
    'Line',
    '線',
    BlockGroup.decoration,
    usual: {'look': 'brush', 'thick': 4.0, 'wide': 1.0},
    settings: [
      ChoiceSetting('look', 'Look', {
        'brush': 'Gold brush',
        'thin': 'Thin',
        'dots': 'Dots',
        'wave': 'Wave',
      }),
      NumberSetting('thick', 'Thickness', 1, 24),
      NumberSetting('wide', 'Width', .1, 1, step: .05),
    ],
  ),
  'space': const BlockKind(
    'Empty space',
    '間',
    BlockGroup.decoration,
    usual: {'tall': 40.0},
    settings: [NumberSetting('tall', 'Height', 4, 300)],
  ),
  'scene': const BlockKind(
    'Moving picture',
    '景',
    BlockGroup.decoration,
    usual: {'tall': 140.0, 'effect': 'Blossom petals'},
    settings: [
      NumberSetting('tall', 'Height', 40, 400),
      EffectSetting('effect', 'Effect'),
    ],
  ),
};

/// The rows Home has by itself, in its own order. The banner stays on top.
const homeParts = [
  'strips',
  'continue',
  'next',
  'lists',
  'picked',
  'trending',
  'discover',
];

/// One part of Home as the ruler set it.
class Block {
  Block(this.kind, {String? id, this.off = false, this.options = const {}})
    : id = id ?? kind;

  /// One of a kind that only a newer app draws is kept, and not shown.
  static Block? read(Object? json) => switch (json) {
    {'id': final String id, 'kind': final String kind} => Block(
      kind,
      id: id,
      off: json['off'] == true,
      options: switch (json['o']) {
        final Map options => options.cast<String, Object?>(),
        _ => const {},
      },
    ),
    _ => null,
  };

  /// A row the app has by itself is called like its kind.
  final String id;
  final String kind;
  final bool off;

  /// Only what differs from [BlockKind.usual].
  final Map<String, Object?> options;

  BlockKind? get what => blockKinds[kind];
  bool get own => !homeParts.contains(id);

  Object? _usual(String key) => what?.usualOf(key);

  Said said(String key) => switch (options[key] ?? _usual(key)) {
    '' => Said.none,
    final set => Said.read(set),
  };
  String text(String key) => said(key).now;

  double number(String key) {
    final usual = _usual(key);
    final set = switch (options[key]) {
      final num n when n.isFinite => n.toDouble(),
      _ => usual is num ? usual.toDouble() : 0.0,
    };
    return switch (what?.setting(key)) {
      NumberSetting(:final least, :final most) => set.clamp(least, most),
      _ => set,
    };
  }

  int moment(String key) => switch (options[key]) {
    final num n when n.isFinite => n.toInt(),
    _ => 0,
  };

  bool on(String key) => switch (options[key] ?? _usual(key)) {
    final bool on => on,
    _ => false,
  };

  String choice(String key) {
    final usual = '${_usual(key) ?? ''}';
    return switch ((options[key], what?.setting(key))) {
      (final String set, ChoiceSetting(:final choices))
          when choices.containsKey(set) =>
        set,
      _ => usual,
    };
  }

  /// The ones that are picked, in their order.
  List<String> several(String key) {
    final choices = switch (what?.setting(key)) {
      SeveralSetting(:final choices) => choices,
      _ => const <String, String>{},
    };
    return [
      for (final one in switch (options[key]) {
        final List set => set,
        _ => _usual(key) as List? ?? const [],
      })
        if (one is String && choices.containsKey(one)) one,
    ];
  }

  Effect? effect(String key) => switch (options[key] ?? _usual(key)) {
    final String name => readyEffects[name],
    final mixed => Effect.read(mixed),
  };

  Color? color(String key) => readColor(options[key]);

  /// Without 18+ titles, which stay off Home.
  late final Map<String, List<SearchHit>> _shows = {};
  List<SearchHit> shows(String key) => _shows[key] ??= [
    if (options[key] case final List shows)
      for (final show in shows)
        if (_show(show) case final hit? when hit.anime?.isAdult != true) hit,
  ];

  /// One that is broken must not take Home down with it.
  static SearchHit? _show(Object? json) {
    try {
      return json is Map ? readShow(json) : null;
    } catch (caught) {
      logCaught('blocks', caught);
      return null;
    }
  }

  /// Whether it hangs there [now] on this kind of [screen]: phone, tv or
  /// computer.
  bool shown(int now, {required String screen, required bool signedIn}) {
    final from = moment('from'), until = moment('until');
    return !off &&
        what != null &&
        from <= now &&
        (until == 0 || now < until) &&
        several('screens').contains(screen) &&
        switch (choice('who')) {
          'signed' => signedIn,
          'guest' => !signedIn,
          _ => true,
        };
  }

  /// Whether any of [settings] is not as the app has it.
  bool sets(Iterable<Setting> settings) =>
      settings.any((setting) => options.containsKey(setting.key));

  Block copy({bool? off, Map<String, Object?>? options}) => Block(
    kind,
    id: id,
    off: off ?? this.off,
    options: options ?? this.options,
  );

  /// Whether it waits for the ruler to put something in it. Nobody else sees
  /// it until then.
  bool get blank => switch (kind) {
    'shelf' || 'picture' => shows('shows').isEmpty,
    'words' || 'ticker' => text('say').isEmpty,
    'note' => text('say').isEmpty && text('title').isEmpty,
    'countdown' => moment('to') == 0,
    _ => false,
  };

  /// With [key] set to [value], or as the app has it for null.
  Block put(String key, Object? value) => copy(
    options: value == null || _same(value, _usual(key))
        ? ({...options}..remove(key))
        : {...options, key: value},
  );

  static bool _same(Object a, Object? b) => a is List && b is List
      ? a.length == b.length &&
            [for (final (i, one) in a.indexed) one == b[i]]
                .every((same) => same)
      : a == b;

  Json toJson() => {
    'id': id,
    'kind': kind,
    if (off) 'off': true,
    if (options.isNotEmpty) 'o': options,
  };
}
