// The story so far: what happened in the episodes someone has seen, for when
// they come back to a show after weeks.
import 'dart:math' as math;

import '../words/words.dart';

/// A watched episode with a picture and a line about it.
class Scene {
  const Scene({
    this.season = 0,
    required this.episode,
    required this.still,
    required this.words,
  });

  /// 0 for anime, where every season is a show of its own.
  final int season;
  final int episode;
  final String still, words;
}

class StorySoFar {
  const StorySoFar._(this.scenes, this.since);

  /// Oldest first.
  final List<Scene> scenes;

  /// When the show was last watched.
  final DateTime since;

  /// After so long people forget what happened.
  static const _weeks = Duration(days: 21);
  static bool forgotten(DateTime since) =>
      DateTime.now().difference(since) >= _weeks;

  /// Fewer pictures than this tell nothing.
  static const _least = 3;

  /// Further back than this a long show tells another story.
  static const reach = 24;

  /// The story of [watched], oldest first, or null when it was seen lately or
  /// there is too little to tell it with.
  static StorySoFar? of(Iterable<Scene> watched, DateTime since) {
    if (!forgotten(since)) return null;
    final all = [
      for (final s in watched)
        if (s.still.isNotEmpty && s.words.isNotEmpty) s,
    ];
    if (all.length < _least) return null;
    return StorySoFar._(all.sublist(math.max(0, all.length - reach)), since);
  }

  /// [count] of the scenes: where it began, and closer together towards the
  /// end.
  List<Scene> pick(int count) {
    final last = scenes.length - 1;
    if (last < count) return scenes;
    final places = <int>[];
    for (var i = 0; i < count; i++) {
      final back = last * math.pow(i / (count - 1), 1.6);
      final at = (last - back).round();
      places.add(i == 0 ? at : math.min(at, places.last - 1));
    }
    // Near the end they can crowd each other out at the front.
    for (var i = count - 1, least = 0; i >= 0; i--, least++) {
      places[i] = math.max(places[i], least);
    }
    return [for (final at in places.reversed) scenes[at]];
  }

  /// "5 weeks", "3 months", "a year".
  String get away => _length(DateTime.now().difference(since).inDays);

  static String _length(int days) {
    if (days < 70) return tr('{days} weeks', {'days': days ~/ 7});
    if (days < 365) {
      return tr('{n} months', {'n': (days / 30.4).round().clamp(2, 11)});
    }
    final years = days ~/ 365;
    return trn(years, 'a year', '{n} years');
  }
}

/// The end of a sentence, not of "Mr." or "Mt.".
final _ends = RegExp(
  r'(?<!\b(?:Mr|Mrs|Ms|Dr|St|Mt|Jr|Sr|No|vs|etc|i\.e|e\.g|[A-Z]))'
  r'''([.!?…]+["'”’)]*)\s+(?=["'“‘(]*[A-Z0-9])''',
);
final _credit = RegExp(r'\s*[(\[](?:Source|From|Written)\b[^)\]]*[)\]]\s*$');
final _aside = RegExp(r'\s*\((?:i\.e|e\.g)\.[^)]*\)');

final _teases = RegExp(r'''(?:\?|\.\.\.|…)["'”’)]*$''');
final _question = RegExp(r'(?:[,;:]| [-–—]) (?!.*(?:[,;:]| [-–—] )).*\?.*$');

/// The part before the comma that only says when or why.
final _lead = RegExp(
  r'^(?:While|After|As|When|Once|With|In|On|At|During|Despite|Though|Although|'
  r'Upon|Following|Having|Still|Now|Because|Since|\w+ing)\b[^,]*, ',
);

/// One short line out of the summary of an episode: what it says first that
/// tells something. Questions and cliffhangers are for people who have not
/// seen it.
String storyLine(String summary, {int most = 125}) {
  final text = summary
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(_credit, '')
      .replaceAll(_aside, '');
  if (text.isEmpty) return '';
  final sentences = text
      .replaceAllMapped(_ends, (m) => '${m[1]}\n')
      .split('\n')
      .map((s) => s.trim());
  final told = [
    for (final s in sentences)
      if (s.isNotEmpty && !_teases.hasMatch(s)) s,
  ];
  if (told.isEmpty) {
    final first = sentences.first;
    final said = first.replaceFirst(_question, '');
    return _cut(said == first ? first : '$said.', most);
  }
  var line = told.first;
  for (final next in told.skip(1)) {
    if (line.length > 45 || line.length + next.length + 1 > most) break;
    line = '$line $next';
  }
  return _cut(line, most);
}

/// [line] in [most] letters: without the part that only leads to what
/// happened, or up to the end of a part of it.
String _cut(String line, int most) {
  if (line.length <= most) return line;
  if (_lead.firstMatch(line) case final lead?) {
    final rest = line.substring(lead.end);
    if (rest.length > 24) {
      return _cut('${rest[0].toUpperCase()}${rest.substring(1)}', most);
    }
  }
  final room = line.substring(0, most);
  final part = room.lastIndexOf(RegExp(r'[,;:]| [-–—] '));
  if (part > most * .45) return '${room.substring(0, part).trimRight()}.';
  final word = room.lastIndexOf(' ');
  return '${room.substring(0, word > 0 ? word : most).trimRight()}…';
}
