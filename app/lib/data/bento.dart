import 'dart:math';

import 'episode_metadata.dart' show episodeNumber;
import 'evening.dart';
import 'models.dart';
import 'trakt.dart' show MediaTitle, TitleEpisode;
import '../words/words.dart';

/// The most that goes in one box.
const fullBox = 30;

/// A long trip gets a film for about every five hours.
const _filmEvery = 5 * 3600;

/// One compartment of a box: a film or an episode. Times are in seconds.
class Bite {
  const Bite({
    this.anime,
    this.title,
    this.season = 0,
    this.episode = 0,
    required this.length,
    this.position = 0,
    this.picture = '',
  }) : assert(anime != null || title != null);
  final Anime? anime;
  final MediaTitle? title;

  /// Both 0 for a film from Trakt.
  final int season, episode;

  /// How long it is and where it was left when the box was packed.
  final int length, position;

  /// A still of the episode, or a wide picture of the film.
  final String picture;

  factory Bite.of(Dish dish, Serving serving) {
    final anime = dish.anime, title = dish.title;
    String picture;
    if (anime != null) {
      final still = anime.episodeArt
          .where((e) => episodeNumber(e) == serving.episode)
          .firstOrNull;
      picture = still?['thumbnail'] as String? ?? '';
      if (picture.isEmpty) picture = anime.banner;
    } else {
      picture =
          dish.episodes
              .where(
                (e) =>
                    e.season == serving.season && e.number == serving.episode,
              )
              .firstOrNull
              ?.thumbnail ??
          '';
      if (picture.isEmpty) picture = title!.fanart;
    }
    return Bite(
      anime: anime,
      title: title,
      season: serving.season,
      episode: serving.episode,
      length: serving.length,
      position: serving.position,
      picture: picture,
    );
  }

  /// With [anime] as its own page has it, which knows a still of the episode.
  Bite withAnime(Anime anime) => Bite.of(
    Dish(anime: anime, servings: const []),
    Serving(
      season: season,
      episode: episode,
      length: length,
      position: position,
    ),
  );

  String get show => anime?.key ?? title!.key;
  String get id => '$show $season $episode';
  String get name => anime?.title ?? title!.title;
  String get cover => anime?.cover ?? title!.poster;
  bool get film => episode == 0 || anime?.format == 'MOVIE';
  int get seconds => max(0, length - position);

  TitleEpisode? get titleEpisode => title == null || episode == 0
      ? null
      : TitleEpisode(season: season, number: episode, runtime: length ~/ 60);

  /// "Episode 3", or how long a film is.
  String get label => film
      ? runningTime(length)
      : season == 0
      ? tr('Episode {episode}', {'episode': episode})
      : 'S${season}E$episode';

  /// Whether the download called [id] is this film or episode, in any
  /// language.
  bool savedAs(String id) => anime == null
      ? id == 'title:$show:${titleEpisode?.code ?? ''}'
      : id.startsWith('anime:$show:$episode:');

  Json _toJson() => {
    'show': show,
    'season': season,
    'episode': episode,
    'length': length,
    'position': position,
    'picture': picture,
  };
}

/// A packed box.
class Bento {
  const Bento(this.bites, {this.hours = 0, required this.packed});
  final List<Bite> bites;

  /// The trip it is for; 0 for one that was only filled up at night.
  final int hours;
  final DateTime packed;
  int get seconds => bites.fold(0, (sum, b) => sum + b.seconds);
  bool get trip => hours > 0;

  static Bento? fromJson(Object? value) {
    if (value is! Map) return null;
    final shows = value['shows'] as Map;
    return Bento(
      hours: number(value['hours']),
      packed: DateTime.fromMillisecondsSinceEpoch(number(value['packed'])),
      [
        for (final b in (value['bites'] as List).cast<Map>())
          if (shows[b['show']] case final Map show)
            Bite(
              anime: show['anime'] is Map
                  ? Anime.fromJson((show['anime'] as Map).cast())
                  : null,
              title: show['title'] is Map
                  ? MediaTitle.fromJson((show['title'] as Map).cast())
                  : null,
              season: number(b['season']),
              episode: number(b['episode']),
              length: number(b['length']),
              position: number(b['position']),
              picture: b['picture'] as String? ?? '',
            ),
      ],
    );
  }

  /// Every show is written once, however many episodes of it there are.
  Json toJson() => {
    'hours': hours,
    'packed': packed.millisecondsSinceEpoch,
    'shows': {
      for (final b in bites)
        b.show: {
          if (b.anime case final a?) 'anime': a.toJson(),
          if (b.title case final t?) 'title': t.toJson(),
        },
    },
    'bites': [for (final b in bites) b._toJson()],
  };
}

/// A box somebody put together on another device of theirs.
class SentBento {
  const SentBento({
    required this.from,
    required this.at,
    required this.hours,
    required this.seconds,
    required this.dishes,
  });
  final String from;
  final DateTime at;
  final int hours, seconds;

  /// As [Dish.toJson] writes them.
  final List<Json> dishes;

  /// The profile's setting that carries it.
  static const key = 'BentoSent';

  factory SentBento.of(
    List<Bite> bites, {
    required String from,
    required DateTime at,
    required int hours,
  }) {
    final dishes = <Dish>[];
    for (final b in bites) {
      final serving = Serving(
        season: b.season,
        episode: b.episode,
        length: b.length,
        position: b.position,
      );
      final last = dishes.lastOrNull;
      if (last != null && last.key == b.show) {
        dishes.last = Dish(
          anime: b.anime,
          title: b.title,
          servings: [...last.servings, serving],
        );
      } else {
        dishes.add(Dish(anime: b.anime, title: b.title, servings: [serving]));
      }
    }
    return SentBento(
      from: from,
      at: at,
      hours: hours,
      seconds: bites.fold(0, (sum, b) => sum + b.seconds),
      dishes: [for (final d in dishes) d.toJson()],
    );
  }

  static SentBento? fromJson(Object? value) => value is Map
      ? SentBento(
          from: value['from'] as String? ?? '',
          at: DateTime.fromMillisecondsSinceEpoch(number(value['at'])),
          hours: number(value['hours']),
          seconds: number(value['seconds']),
          dishes: [
            for (final d in value['dishes'] as List? ?? const [])
              if (d is Map) d.cast<String, dynamic>(),
          ],
        )
      : null;

  Json toJson() => {
    'from': from,
    'at': at.millisecondsSinceEpoch,
    'hours': hours,
    'seconds': seconds,
    'dishes': dishes,
  };
}

/// [dishes] in the order to pack them. Each [seed] gives another one, and
/// those at the front stay likely to come early.
List<Dish> _order(List<Dish> dishes, int seed) {
  if (seed == 0) return dishes;
  final random = Random(seed), left = [...dishes];
  final out = <Dish>[];
  while (left.isNotEmpty) {
    var at = 0;
    while (at < left.length - 1 && random.nextDouble() > .3) {
      at++;
    }
    out.add(left.removeAt(at));
  }
  return out;
}

/// Fills a box for a trip of [seconds] from [dishes], the ones to offer first
/// at the front. A show stops before an episode that is in [without], since
/// what comes after makes no sense then.
List<Bite> packBento(
  List<Dish> dishes, {
  required int seconds,
  int seed = 0,
  Set<String> without = const {},
}) {
  final order = _order(dishes, seed);
  final films = <Bite>[], shows = <Dish, List<Bite>>{};
  var room = seconds, count = 0;

  /// What [dish] has to offer after [taken] of it, when that fits.
  Bite? next(Dish dish, int taken) {
    if (count >= fullBox || taken >= dish.servings.length) return null;
    final bite = Bite.of(dish, dish.servings[taken]);
    return bite.seconds > room || without.contains(bite.id) ? null : bite;
  }

  void put(List<Bite> into, Bite bite) {
    into.add(bite);
    room -= bite.seconds;
    count++;
  }

  void addFilms(int wanted) {
    for (final dish in order.where((d) => d.film)) {
      if (wanted <= 0) return;
      if (films.any((f) => f.show == dish.key)) continue;
      if (next(dish, 0) case final film?) {
        put(films, film);
        wanted--;
      }
    }
  }

  /// Opens the next show that fits.
  bool addShow() {
    for (final dish in order) {
      if (dish.film || shows.containsKey(dish)) continue;
      if (next(dish, 0) == null) continue;
      shows[dish] = [];
      return true;
    }
    return false;
  }

  addFilms((seconds / _filmEvery).round());
  final few = 2 + seconds ~/ (4 * 3600);
  while (true) {
    if (shows.length < few) addShow();
    var grown = false;
    for (final MapEntry(key: dish, value: packed) in shows.entries) {
      if (next(dish, packed.length) case final bite?) {
        put(packed, bite);
        grown = true;
      }
    }
    if (!grown && !addShow()) break;
  }
  addFilms(fullBox);
  return [...films, for (final packed in shows.values) ...packed];
}

/// [box] without [bite], and without what follows it in its show, which makes
/// no sense then.
List<Bite> leaveOut(List<Bite> box, Bite bite) {
  final at = box.indexWhere((b) => b.id == bite.id);
  return [
    for (final (i, b) in box.indexed)
      if (i < at || b.show != bite.show) b,
  ];
}

/// [box] with other shows or films in place of [bite], as far as they fit in
/// what it leaves of [seconds]; null when nothing does. [turnedDown] holds
/// what was not wanted before.
List<Bite>? exchange(
  List<Bite> box,
  Bite bite,
  List<Dish> dishes, {
  required int seconds,
  Set<String> turnedDown = const {},
}) {
  final rest = leaveOut(box, bite);
  final shows = {bite.show, ...turnedDown, for (final b in rest) b.show};
  final others = packBento(
    [
      for (final d in dishes)
        if (!shows.contains(d.key)) d,
    ],
    seconds: seconds - rest.fold(0, (sum, b) => sum + b.seconds),
  ).take(fullBox - rest.length);
  if (others.isEmpty) return null;
  final at = box.indexWhere((b) => b.id == bite.id);
  return [...rest.take(at), ...others, ...rest.skip(at)];
}

/// What else would fit in [seconds] beside [box], the next one of each show.
List<Bite> extras(List<Bite> box, List<Dish> dishes, int seconds) {
  if (box.length >= fullBox) return const [];
  final have = {for (final b in box) b.id};
  return [
    for (final dish in dishes)
      ?dish.servings
          .map((s) => Bite.of(dish, s))
          .where((b) => !have.contains(b.id))
          .firstOrNull,
  ].where((b) => b.seconds <= seconds).toList();
}

/// [box] with [bite] behind the last one of its show, or at the end.
List<Bite> addTo(List<Bite> box, Bite bite) {
  final last = box.lastIndexWhere((b) => b.show == bite.show);
  return last < 0
      ? bite.film
            ? [bite, ...box]
            : [...box, bite]
      : [...box.take(last + 1), bite, ...box.skip(last + 1)];
}

/// The next episode of each of [dishes] that is not in [have], until there are
/// [room] of them.
List<Bite> topUp(
  List<Dish> dishes, {
  required Set<String> have,
  required int room,
}) => [
  for (final dish in dishes)
    if (!dish.film)
      ?dish.servings
          .map((s) => Bite.of(dish, s))
          .where((b) => !have.contains(b.id))
          .firstOrNull,
].take(max(0, room)).toList();

/// What a second of video takes, by the quality asked for.
int _bytesPerSecond(int quality) => switch (quality) {
  > 0 && <= 360 => 70000,
  > 0 && <= 480 => 100000,
  > 0 && <= 720 => 170000,
  _ => 300000,
};

/// About how many bytes [bites] take. What earlier downloads took, [saved] as
/// bytes and seconds, tells more than the [quality].
int bentoBytes(
  Iterable<Bite> bites, {
  required int quality,
  Iterable<(int, int)> saved = const [],
}) {
  var bytes = 0, seconds = 0;
  for (final (b, s) in saved) {
    bytes += b;
    seconds += s;
  }
  final each = seconds > 0 ? bytes / seconds : _bytesPerSecond(quality);
  return (bites.fold(0, (sum, b) => sum + b.length) * each).round();
}
