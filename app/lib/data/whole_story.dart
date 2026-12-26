// The whole story: every season, film and side story of one anime, in the
// order they came out, which is the order to watch them in.
import 'dart:math' as math;

import 'models.dart';

/// One season, film or side story.
class StoryPart {
  const StoryPart(
    this.anime, {
    required this.name,
    this.number = 0,
    this.released = (0, 0, 0),
    this.retells = const {},
  });
  final Anime anime;

  /// Its title without the words it shares with the first part.
  final String name;

  /// Its place in the main story, or 0 for a side story.
  final int number;

  /// The day it came or comes out: year, month and day, each 0 while unknown.
  final (int, int, int) released;

  /// The ids of parts that tell all of this one too, as a film and the season
  /// made of it.
  final Set<int> retells;

  bool get side => number == 0;
  bool get film => anime.format == 'MOVIE';
  bool get out => anime.airedEpisodes > 0;
}

class WholeStory {
  const WholeStory(this.title, this.parts);

  /// What the first part is called.
  final String title;

  /// In the order to watch them.
  final List<StoryPart> parts;

  List<StoryPart> get main => [
    for (final p in parts)
      if (!p.side) p,
  ];
  bool get hasSides => parts.any((p) => p.side);

  StoryPart? part(Anime anime) =>
      parts.where((p) => p.anime.id == anime.id).firstOrNull;
}

/// What is asked about each part. Relations of relations come along, so the
/// next request can skip a step of the chain.
const _light = '''id idMal type title{romaji english native} isAdult
  coverImage{large extraLarge} bannerImage averageScore format status
  seasonYear episodes duration startDate{year month day}
  nextAiringEpisode{episode airingAt}''';
const familyQuery =
    '''query(\$ids:[Int]){Page(perPage:50){media(id_in:\$ids,type:ANIME){$_light
  relations{edges{relationType node{$_light
    relations{edges{relationType node{id type}}}}}}}}}''';

/// Finds everything that belongs to one anime, by asking for the relations of
/// more and more parts until none is new.
class StoryWalk {
  StoryWalk(this.start) : _ask = {start};
  final int start;

  final _nodes = <int, Json>{};
  final _links = <int, List<(String, int)>>{};
  final _asked = <int>{};
  Set<int> _ask;
  late int _root = start;
  Set<int> _main = {};

  /// The parts to ask for next, or none when the story is complete.
  List<int> get next => _ask.take(50).toList();

  /// Takes the answer to [next].
  void add(Iterable<Json> media) {
    _asked.addAll(next);
    for (final m in media) {
      final edges = _edges(m);
      _nodes[number(m['id'])] = m;
      _links[number(m['id'])] = _linksOf(edges);
      for (final (_, node) in edges) {
        final id = number(node['id']);
        _nodes.putIfAbsent(id, () => node);
        _links.putIfAbsent(id, () => _linksOf(_edges(node)));
      }
    }
    _main = _chain(_root);
    // A film beside a series tells little alone: its story is the series.
    if (_root == start && _main.length == 1) {
      final parent = _links[start]
          ?.where((link) => link.$1 == 'PARENT')
          .firstOrNull;
      if (parent != null) _main = _chain(_root = parent.$2);
    }
    _ask = _main.difference(_asked);
  }

  static List<(String, Json)> _edges(Json media) => [
    for (final edge
        in ((media['relations'] as Map?)?['edges'] as List? ?? [])
            .whereType<Map>())
      if (edge['node'] case final Map node when node['type'] == 'ANIME')
        ('${edge['relationType']}', node.cast<String, dynamic>()),
  ];

  static List<(String, int)> _linksOf(List<(String, Json)> edges) => [
    for (final (type, node) in edges) (type, number(node['id'])),
  ];

  Set<int> _chain(int from) {
    final found = {from}, open = [from];
    while (open.isNotEmpty) {
      for (final (type, id)
          in _links[open.removeLast()] ?? const <(String, int)>[]) {
        if (const {'SEQUEL', 'PREQUEL'}.contains(type) && found.add(id)) {
          open.add(id);
        }
      }
    }
    return found;
  }

  /// The story as far as it was found, or null when there is only one part.
  WholeStory? story({required bool adult}) {
    bool belongs(int id) {
      final node = _nodes[id];
      return node != null &&
          node['format'] != 'MUSIC' &&
          node['title'] != null &&
          (adult || node['isAdult'] != true);
    }

    final main = {..._main.where(belongs)};
    final sides = {
      for (final id in main)
        for (final (type, other) in _links[id] ?? const <(String, int)>[])
          if (type == 'SIDE_STORY' &&
              !_main.contains(other) &&
              belongs(other) &&
              _long(_nodes[other]!))
            other,
    };
    if (main.length + sides.length < 2 || main.isEmpty) return null;
    final ids = [...main, ...sides]
      ..sort((a, b) => _order(a).compareTo(_order(b)));
    final shows = {for (final id in ids) id: Anime.fromJson(_nodes[id]!)};
    final first = shows[ids.firstWhere(main.contains)]!;
    var count = 0;
    return WholeStory(first.title, [
      for (final id in ids)
        StoryPart(
          shows[id]!,
          name: _name(shows[id]!, first),
          number: main.contains(id) ? ++count : 0,
          released: _released(id),
          retells: main.contains(id) ? _retells(id, main, shows) : const {},
        ),
    ]);
  }

  /// What is not out yet often has only its Japanese name so far.
  static String _name(Anime anime, Anime first) {
    for (final name in first.titles.take(2)) {
      final short = partName(anime.title, name);
      if (short != anime.title) return short;
    }
    return anime.title;
  }

  /// Shorts of a few minutes are left out: adverts, clips, a talk with the
  /// cast. One that is not out has no length yet.
  static bool _long(Json node) {
    final minutes = number(node['episodes']) * number(node['duration']);
    return minutes >= 20 ||
        minutes == 0 && const {'MOVIE', 'TV'}.contains(node['format']);
  }

  (int, int, int) _released(int id) {
    final date = (_nodes[id]!['startDate'] as Map?) ?? {};
    return (number(date['year']), number(date['month']), number(date['day']));
  }

  /// Sorts by day; what has no day yet comes after what has one.
  String _order(int id) {
    final (year, month, day) = _released(id);
    String two(int n) => '${n == 0 ? 99 : n}'.padLeft(2, '0');
    return '${year == 0 ? 9999 : year}${two(month)}${two(day)}'
        '${'$id'.padLeft(9, '0')}';
  }

  /// The parts of [main] that have all of [id] in them. AniList calls every
  /// other telling an alternative, also whole routes of a game, so only a
  /// single film beside a single season counts, and not a long part beside a
  /// short one.
  Set<int> _retells(int id, Set<int> main, Map<int, Anime> shows) {
    Iterable<int> others(int id) => (_links[id] ?? const <(String, int)>[])
        .where((link) => link.$1 == 'ALTERNATIVE')
        .map((link) => link.$2);
    int minutes(int id) => shows[id]!.episodes * shows[id]!.duration;
    if (others(id).length > 2) return const {};
    return {
      for (final other in others(id))
        if (main.contains(other) &&
            (shows[id]!.format == 'MOVIE') !=
                (shows[other]!.format == 'MOVIE') &&
            others(other).length <= 2 &&
            minutes(id) > 0 &&
            minutes(id) <= minutes(other) * 1.5)
          other,
    };
  }
}

/// [title] without the words it shares with [first], the title of the first
/// part: "Demon Slayer: Kimetsu no Yaiba Mugen Train Arc" is "Mugen Train
/// Arc" there.
String partName(String title, String first) {
  if (title == first) return title;
  final word = RegExp(r"[\p{L}\p{N}'’]+", unicode: true);
  final words = word.allMatches(title).toList();
  List<String> of(String text) => [
    for (final m in word.allMatches(text)) m[0]!.toLowerCase(),
  ];
  final whole = of(first), short = of(first.split(':').first);
  bool starts(List<String> start) =>
      start.isNotEmpty &&
      words.length > start.length &&
      [
        for (var i = 0; i < start.length; i++)
          words[i][0]!.toLowerCase() == start[i],
      ].every((same) => same);
  final shared = [whole, short].where(starts).firstOrNull;
  if (shared == null) return title;
  var rest = title
      .substring(words[shared.length - 1].end)
      .replaceFirst(RegExp(r'^[^\p{L}\p{N}(\[]+', unicode: true), '')
      .replaceFirst(
        RegExp(r'^(?:the )?movie\s*[:\-–]\s*', caseSensitive: false),
        '',
      )
      .replaceFirst(
        RegExp(r'\s*[\-–—:]\s*the movie$', caseSensitive: false),
        '',
      )
      .trim();
  // A bare number or letter says too little: "Jujutsu Kaisen 0".
  if (!RegExp(r'\p{L}{2}', unicode: true).hasMatch(rest)) return title;
  return '${rest[0].toUpperCase()}${rest.substring(1)}';
}

/// How far someone is with one part.
typedef Seen = ({int episodes, bool done});

/// The story as one person has seen it.
class StoryPlace {
  StoryPlace(this.story, Seen Function(Anime) seen)
    : _seen = {for (final p in story.parts) p.anime.id: seen(p.anime)};
  final WholeStory story;
  final Map<int, Seen> _seen;

  Seen _of(StoryPart part) => _seen[part.anime.id]!;
  bool done(StoryPart part) => _of(part).done;
  bool begun(StoryPart part) => _of(part).episodes > 0 || done(part);

  /// The part that tells the same as [part], so that it can be left out: a
  /// film once its season was seen, or the later of two nobody has begun.
  StoryPart? sameAs(StoryPart part) {
    if (begun(part)) return null;
    for (final other in story.main) {
      if (!part.retells.contains(other.anime.id)) continue;
      final both = other.retells.contains(part.anime.id);
      if (!both || begun(other) || other.number < part.number) return other;
    }
    return null;
  }

  bool _open(StoryPart part) =>
      !part.side &&
      !done(part) &&
      _of(part).episodes < part.anime.airedEpisodes &&
      sameAs(part) == null;

  /// The part to go on with: the first after the last one seen, then what was
  /// left out before it.
  late final StoryPart? next = () {
    final last = story.main.lastWhere(begun, orElse: () => story.main.first);
    return [
      ...story.main.where((p) => p.number >= last.number),
      ...story.main,
    ].where(_open).firstOrNull;
  }();

  /// The part after [part] once that one is finished.
  StoryPart? after(StoryPart part) =>
      story.main.where((p) => p.number > part.number && _open(p)).firstOrNull;

  /// The first episode of [part] not seen yet.
  int episode(StoryPart part) =>
      math.min(_of(part).episodes + 1, math.max(1, part.anime.airedEpisodes));

  /// What is left of the main story and out: minutes, episodes and films.
  late final ({int minutes, int episodes, int films}) left = () {
    var minutes = 0, episodes = 0, films = 0;
    for (final part in story.main.where(_open)) {
      final more = part.anime.airedEpisodes - _of(part).episodes;
      minutes += more * part.anime.duration;
      part.film ? films++ : episodes += more;
    }
    return (minutes: minutes, episodes: episodes, films: films);
  }();
}
