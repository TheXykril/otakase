/// The app's words in the viewer's language.
///
/// English stands in the code itself, `tr('Try again')`, and every other
/// language is a map from the English text to its own, in a file of its own.
/// A text that a language does not have yet shows in English.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;

import 'lithuanian.dart';

enum AppLanguage {
  english('en', 'English'),
  lithuanian('lt', 'Lietuvių');

  const AppLanguage(this.code, this.title);

  /// What a profile keeps, and what the device calls it.
  final String code;

  /// What the people who speak it call it.
  final String title;

  static AppLanguage? of(String code) =>
      values.where((language) => language.code == code).firstOrNull;

  /// The first language the device is set to that the app speaks.
  static AppLanguage get ofDevice =>
      PlatformDispatcher.instance.locales
          .map((locale) => of(locale.languageCode))
          .nonNulls
          .firstOrNull ??
      english;

  Locale get locale => Locale(code);

  /// [text] in this language, whichever one the app speaks now.
  String say(String text) => _words[text] ?? text;

  Map<String, String> get _words => switch (this) {
    english => const {},
    lithuanian => lithuanianWords,
  };

  Map<String, List<String>> get _counts => switch (this) {
    english => const {},
    lithuanian => lithuanianCounts,
  };

  /// Which of a text's forms goes with [n].
  int _form(num n) => switch (this) {
    english => n == 1 ? 0 : 1,
    // 1 serija, 2 serijos, 10 serijų, 21 serija.
    lithuanian => switch ((n % 10, n % 100)) {
      (_, > 10 && < 20) => 2,
      (1, _) => 0,
      (> 1, _) => 1,
      _ => 2,
    },
  };
}

/// The language everything is said in now.
final appLanguage = ValueNotifier(AppLanguage.english);

/// Texts that were asked for and that the language does not have, for tests.
@visibleForTesting
final missingWords = <String>{};

String? _missed(String text) {
  assert(() {
    if (appLanguage.value != AppLanguage.english) missingWords.add(text);
    return true;
  }());
  return null;
}

/// [text] in the viewer's language. A `{name}` in it is filled from [values].
String tr(String text, [Map<String, Object?> values = const {}]) =>
    _fill(appLanguage.value._words[text] ?? _missed(text) ?? text, values);

/// A [text] from somewhere else, such as a genre or what a TV answers: in the
/// viewer's language where the app knows it, or else as it came.
String trKnown(String text) => appLanguage.value._words[text] ?? text;

/// A [text] with the reason or the name of a device in it, from the core or
/// from Android, which speak English only.
String trHeard(String text) {
  final words = appLanguage.value._words;
  if (words.isEmpty || words.containsKey(text)) return trKnown(text);
  for (final known in _heard) {
    final parts = known.split(_name);
    final names = _name.allMatches(known).map((name) => name[1]!).toList();
    final said = RegExp('^${parts.map(RegExp.escape).join('(.+?)')}\$')
        .firstMatch(text);
    if (said == null) continue;
    return tr(known, {
      for (final (i, name) in names.indexed) name: trHeard(said[i + 1]!),
    });
  }
  return text;
}

const _heard = [
  'Allow this device on {name} to start the cast.',
  'Could not connect to {name}: {why}',
  'Could not read the device status: {why}',
  'Could not start playback: {why}',
  'Nothing is playing on {name}',
  'Otakase {version} is out',
  'Source request failed ({why}).',
  'Subtitle download failed (HTTP {status}).',
  'The source did not send the video (error {status}). Try again later.',
  '{name} does not take volume commands',
  '{name} is on your street already.',
  'A question has at most {most} letters.',
  'A question has 2 to {most} answers.',
  'A street has room for {most} friends.',
  'A wish has at most {most} letters.',
  'An account holds {most} devices. Remove one in Devices first.',
  'An account holds {most} profiles.',
  'An answer has at most {most} letters.',
  'A message has at most {most} letters.',
  'The street of {name} is full.',
  'Too many people wait for {name}. Try again later.',
];

/// [text] where English has one word for two things: "Clear" is weather and a
/// button. [sense] says which one is meant.
String trAs(
  String sense,
  String text, [
  Map<String, Object?> values = const {},
]) => _fill(
  appLanguage.value._words['$sense|$text'] ?? _missed('$sense|$text') ?? text,
  values,
);

/// [one] or [many] with the count [n], which fills `{n}`.
String trn(
  num n,
  String one,
  String many, [
  Map<String, Object?> values = const {},
]) {
  final language = appLanguage.value;
  final forms = language._counts[many];
  if (forms == null) _missed(many);
  return _fill(
    (forms ?? [one, many])[forms == null
        ? AppLanguage.english._form(n)
        : language._form(n)],
    {'n': n, ...values},
  );
}

/// [n] with its thousands apart: "1,204" in English, "1 204" in Lithuanian.
String grouped(int n) => '$n'.replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (digit) =>
      '${digit[1]}${appLanguage.value == AppLanguage.english ? ',' : '\u00a0'}',
);

/// A place in a text that gets filled in.
final _name = RegExp(r'\{(\w+)\}');

String _fill(String text, Map<String, Object?> values) => values.isEmpty
    ? text
    : text.replaceAllMapped(
        _name,
        (name) => values.containsKey(name[1]) ? '${values[name[1]]}' : name[0]!,
      );
