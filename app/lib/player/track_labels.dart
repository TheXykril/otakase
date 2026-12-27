import '../data/movies.dart';
import '../data/play_request.dart';
import '../words/words.dart';

/// Language names for the codes players and files usually carry.
const _languageCodes = <String, String>{
  'en': 'English',
  'eng': 'English',
  'ja': 'Japanese',
  'jpn': 'Japanese',
  'lt': 'Lithuanian',
  'lit': 'Lithuanian',
  'zh': 'Chinese',
  'chi': 'Chinese',
  'zho': 'Chinese',
  'ru': 'Russian',
  'rus': 'Russian',
  'es': 'Spanish',
  'spa': 'Spanish',
  'fr': 'French',
  'fra': 'French',
  'fre': 'French',
  'de': 'German',
  'deu': 'German',
  'ger': 'German',
  'pt': 'Portuguese',
  'por': 'Portuguese',
  'it': 'Italian',
  'ita': 'Italian',
  'ko': 'Korean',
  'kor': 'Korean',
  'ar': 'Arabic',
  'ara': 'Arabic',
  'id': 'Indonesian',
  'ind': 'Indonesian',
};

/// A language code or name as people read it: "eng" is "English".
String languageLabel(String? language) {
  final value = (language ?? '').trim();
  if (value.isEmpty) return '';
  final code = value.toLowerCase().split(RegExp('[-_]')).first;
  final known = _languageCodes[code];
  return known == null ? languageTitle(value) : trKnown(known);
}

String _english(String? language) {
  final value = (language ?? '').trim().toLowerCase();
  return _languageCodes[value.split(RegExp('[-_]')).first] ?? value;
}

/// The name of a track in the Subtitles & audio menu. [kind] names an
/// unlabelled track ("Audio 2"); [fallback] is the language a lone
/// unlabelled track is known to be in, such as an anime dub's English.
String trackLabel(
  String id,
  String? title,
  String? language, {
  required String kind,
  String? fallback,
}) {
  if (id == 'auto') return tr('Automatic');
  if (id == 'no') return tr('Off');
  final name = (title ?? '').trim();
  final lang = languageLabel(language);
  if (name.isNotEmpty) {
    final same =
        lang.isEmpty ||
        name.toLowerCase() == lang.toLowerCase() ||
        name.toLowerCase() == (language ?? '').trim().toLowerCase() ||
        name.toLowerCase().contains(lang.toLowerCase()) ||
        // Most files name their tracks in English.
        name.toLowerCase().contains(_english(language).toLowerCase());
    return same ? name : '$name · $lang';
  }
  if (lang.isNotEmpty) return lang;
  if (fallback != null && fallback.isNotEmpty) return languageLabel(fallback);
  return id.isEmpty ? kind : '$kind $id';
}

/// The languages [tracks] could add as second subtitles, by the value the
/// setting keeps, with Off first. One without a language can't be found again
/// in the next episode, so it is no choice.
Map<String, String> secondChoices(
  Iterable<({String? language, String? title})> tracks,
) {
  final out = {'off': tr('Off')};
  for (final t in tracks) {
    final code = (t.language ?? '').trim().toLowerCase();
    final known = subtitleNames
        .where((name) => languageMatches(code, t.title, name))
        .firstOrNull;
    if (known != null) {
      out[known] = languageTitle(known);
    } else if (code.isNotEmpty && code != 'und') {
      out[code] = languageLabel(code);
    }
  }
  return out;
}

/// [labels] made tellable apart: a name that appears again gets a number,
/// "English", "English 2".
List<String> distinctLabels(List<String> labels) {
  final seen = <String, int>{};
  return [
    for (final label in labels)
      switch (seen[label] = (seen[label] ?? 0) + 1) {
        1 => label,
        final n => '$label $n',
      },
  ];
}

/// A quality choice as people read it: "best" is "Best available", "1080"
/// is "1080p".
String qualityLabel(String value) => switch (value) {
  'best' => tr('Best available'),
  'worst' => tr('Lowest'),
  _ when int.tryParse(value) != null => '${value}p',
  _ => value,
};

/// Lets the viewer pick one of [values] by its [qualityLabel]; returns the
/// value, not the label.
Future<String?> chooseQuality(
  Future<String?> Function(List<String> labels, String? selected) choose,
  List<String> values,
  String? selected,
) async {
  final labels = {for (final v in values) qualityLabel(v): v};
  final picked = await choose(
    labels.keys.toList(),
    selected == null ? null : qualityLabel(selected),
  );
  return picked == null ? null : labels[picked];
}

/// Whether a player track [id] is a real track, not "auto" or "no".
bool realTrackId(String id) => id != 'auto' && id != 'no';

/// What to look for to find the same audio again on a reopened or other
/// copy: the track's language code, else its title, else nothing.
String? audioLanguageKey(String? language, String? title) {
  final code = (language ?? '').trim();
  if (code.isNotEmpty && code.toLowerCase() != 'und') return code;
  final name = (title ?? '').trim();
  return name.isEmpty ? null : name;
}
