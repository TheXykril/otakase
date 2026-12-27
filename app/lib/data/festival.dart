// The night market: for some nights every Home is a street, with the stalls
// the ruler opened. The street, each of its stalls and the fireworks are
// planned like the looks of the year (world.dart), by a name and their days.

import 'models.dart';
import 'search.dart' show SearchHit;
import 'store.dart';
import 'trakt.dart' show MediaTitle;
import '../words/words.dart';

/// What the street and the fireworks are called among those days.
const festivalName = 'festival', fireworksName = 'fireworks';

enum Stall {
  goldfish('Goldfish', 'Scoop a show'),
  fortune('Fortune', 'Draw your show'),
  masks('Masks', 'For your book'),
  shooting('Shooting', 'Hit it, watch it');

  const Stall(this._label, this._what);
  final String _label, _what;
  String get label => tr(_label);
  String get what => tr(_what);
}

/// Everything of the market, which no look of the year is called.
final marketNames = {
  festivalName,
  fireworksName,
  for (final stall in Stall.values) stall.name,
};

/// How long the fireworks last, and how long before them every app counts
/// down.
const fireworksLast = Duration(seconds: 42), countdown = Duration(seconds: 10);

/// The day a night began on. It lasts until six in the morning.
DateTime nightOf(DateTime now) =>
    DateTime(now.year, now.month, now.day - (now.hour < 6 ? 1 : 0));

/// When a street that opens [now] for that many [nights] is gone.
DateTime afterNights(DateTime now, int nights) {
  final night = nightOf(now);
  return DateTime(night.year, night.month, night.day + nights, 6);
}

/// How many nights are left of a street that stands until [until], with this
/// one.
int nightsLeft(DateTime now, int until) {
  final last = nightOf(
    DateTime.fromMillisecondsSinceEpoch(until)
        .subtract(const Duration(minutes: 1)),
  );
  // By the calendar: a night in which the clocks change is a night too.
  final hours = last.difference(nightOf(now)).inHours;
  return (hours / 24).round() + 1;
}

/// The year a fortune is for: in December the next one.
int fortuneYear(DateTime now) => now.month == 12 ? now.year + 1 : now.year;

/// What a slip of paper promises, from the best down. Bad luck is tied up at
/// the stall, and the next slip drawn.
enum Luck {
  great('大吉', 'Great luck'),
  good('中吉', 'Good luck'),
  small('小吉', 'A little luck'),
  bad('凶', 'Bad luck');

  const Luck(this.kanji, this._label);
  final String kanji, _label;
  String get label => tr(_label);
}

/// A mask to wear on a profile's book.
enum Mask {
  fox('Fox'),
  cat('Cat'),
  rabbit('Rabbit'),
  oni('Oni'),
  tengu('Tengu');

  const Mask(this._label);
  final String _label;
  String get label => tr(_label);

  /// Null for none, and for one that only a newer app has.
  static Mask? named(String name) => values.asNameMap()[name];
}

/// A slip that was drawn: what it promises and the show it names.
typedef Slip = ({Luck luck, SearchHit show});

/// What a profile did on the street. Every night it gets new tries, and it
/// keeps its slip until the street is gone. It stays on this device.
class Purse {
  Purse(this.store, {required this.street, required this.now});
  final AppStore store;

  /// When the street opened.
  final int street;
  final DateTime Function() now;

  static const _key = 'Market', _nightly = {'goldfish': 3, 'shooting': 5};

  Json get _kept {
    final kept = store.cache(_key);
    return kept is Map && kept['street'] == street
        ? kept.cast<String, dynamic>()
        : {'street': street};
  }

  String get _night => nightOf(now()).toIso8601String();
  Json _tonight(Json kept) => kept['night'] == _night
      ? (kept['used'] as Map).cast<String, dynamic>()
      : {};

  /// How many scoops or corks are left tonight.
  int left(Stall stall) =>
      _nightly[stall.name]! - number(_tonight(_kept)[stall.name]);

  Future<void> use(Stall stall) {
    final kept = _kept, used = _tonight(kept);
    return store.setCache(_key, {
      ...kept,
      'night': _night,
      'used': {...used, stall.name: number(used[stall.name]) + 1},
    });
  }

  /// Whether this person has been on the street tonight.
  bool get seen => _kept['seen'] == _night;
  Future<void> see() => store.setCache(_key, {..._kept, 'seen': _night});

  Slip? get slip {
    if (_kept['slip'] case {
      'luck': final String name,
      'show': final Map show,
    }) {
      final luck = Luck.values.asNameMap()[name], hit = readShow(show);
      if (luck != null && hit != null) return (luck: luck, show: hit);
    }
    return null;
  }

  Future<void> keep(Slip slip) => store.setCache(_key, {
    ..._kept,
    'slip': {'luck': slip.luck.name, 'show': showJson(slip.show)},
  });
}

/// A show with only what it takes to show and find it again.
Json showJson(SearchHit hit) => {
  if (hit.anime case final anime?)
    'anime': anime.toJson()
      ..remove('streamingEpisodes')
      ..remove('synonyms')
  else
    'title': hit.title!.toJson(),
};

/// Null for what holds none.
SearchHit? readShow(Map<dynamic, dynamic> json) => switch (json) {
  {'anime': final Map anime} => SearchHit.anime(
    Anime.fromJson(anime.cast<String, dynamic>()),
  ),
  {'title': final Map title} => SearchHit.title(
    MediaTitle.fromJson(title.cast<String, dynamic>()),
  ),
  _ => null,
};
