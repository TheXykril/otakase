import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/blocks.dart';
import 'package:otakase/data/effects.dart';
import 'package:otakase/data/house.dart';
import 'package:otakase/data/movies.dart' show languageListLabel;
import 'package:otakase/data/ready_looks.dart';
import 'package:otakase/words/dates.dart';
import 'package:otakase/words/lithuanian.dart';
import 'package:otakase/words/words.dart';

import 'search_test.dart' show codePoints;

final _place = RegExp(r'\{(\w+)\}');
Set<String> _places(String text) => {
  for (final place in _place.allMatches(text)) place[1]!,
};

/// One text in Dart code, perhaps in pieces under each other.
const _piece = r"""(?:'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*")""";
const _text = '($_piece(?:\\s+$_piece)*)';

String _read(String source) => [
  for (final piece in RegExp(_piece).allMatches(source))
    piece[0]!
        .substring(1, piece[0]!.length - 1)
        .replaceAllMapped(
          RegExp(r'\\(.)'),
          (sign) => sign[1] == 'n' ? '\n' : sign[1]!,
        ),
].join();

/// Every text the app asks for, with the file it stands in.
Iterable<(String file, String text, bool counted)> _asked() sync* {
  final one = RegExp('\\btr\\(\\s*$_text\\s*[,)]');
  final sense = RegExp('\\btrAs\\(\\s*$_text\\s*,\\s*$_text\\s*[,)]');
  final count = RegExp(
    '\\btrn\\((?:(?!;).)*?,\\s*$_text\\s*,\\s*$_text\\s*[,)]',
    dotAll: true,
  );
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    if (file.path.contains('lib/words/words.dart')) continue;
    final code = file.readAsStringSync();
    for (final m in one.allMatches(code)) {
      yield (file.path, _read(m[1]!), false);
    }
    for (final m in sense.allMatches(code)) {
      yield (file.path, '${_read(m[1]!)}|${_read(m[2]!)}', false);
    }
    for (final m in count.allMatches(code)) {
      yield (file.path, _read(m[2]!), true);
    }
  }
}

void main() {
  tearDown(() => appLanguage.value = AppLanguage.english);

  test('every text of the app is there in Lithuanian', () {
    final asked = _asked().toList();
    expect(asked.length, greaterThan(2000));
    expect([
      for (final (file, text, counted) in asked)
        if (!(counted ? lithuanianCounts : lithuanianWords).containsKey(text))
          '$file: $text',
    ], isEmpty);
  });

  test('every name the ruler picks from is there in Lithuanian', () {
    final asked = <String>{
      for (final group in BlockGroup.values) group.label,
      for (final kind in blockKinds.values) ...[
        kind.label,
        for (final setting in kind.all) ...[
          setting.label,
          ...switch (setting) {
            ChoiceSetting(:final choices) ||
            SeveralSetting(:final choices) => choices.values,
            _ => const <String>[],
          },
        ],
      ],
      ...effectLibrary.keys,
      ...readyEffects.keys,
      ...shapeNames.values,
      ...motionNames.values,
      ...lightNames.values,
      ...LookRecipe.colorParts.values,
      for (final look in readyLooks) look.name,
    }..remove('');
    expect(asked.length, greaterThan(200));
    expect(asked.difference(lithuanianWords.keys.toSet()), isEmpty);
  });

  test('a translation has the same places to fill in', () {
    expect([
      for (final MapEntry(:key, :value) in lithuanianWords.entries)
        if (_places(value).difference(_places(key)).isNotEmpty) '$key: $value',
      for (final MapEntry(:key, :value) in lithuanianCounts.entries)
        for (final form in value)
          if (_places(form).difference(_places(key)).isNotEmpty) '$key: $form',
    ], isEmpty);
    expect(lithuanianCounts.values.map((forms) => forms.length).toSet(), {3});
  });

  test('Android has the same texts in Lithuanian, with the same places', () {
    Map<String, String> read(String folder) => {
      for (final m
          in RegExp(
            r'<string name="(\w+)">(.*?)</string>',
            dotAll: true,
          ).allMatches(
            File('android/app/src/main/res/$folder/strings.xml')
                .readAsStringSync(),
          ))
        m[1]!: m[2]!,
    };
    List<String?> places(String text) =>
        [for (final m in RegExp(r'%\d\$[sd]').allMatches(text)) m[0]]..sort();
    final english = read('values'), lithuanian = read('values-lt');
    expect(lithuanian.keys, unorderedEquals(english.keys));
    for (final MapEntry(:key, :value) in english.entries) {
      expect(places(lithuanian[key]!), places(value), reason: key);
    }
  });

  test('a count takes the form that goes with it', () {
    String say(int n) => trn(n, '1 episode', '{n} episodes');
    expect(
      [say(1), say(2), say(21)],
      ['1 episode', '2 episodes', '21 episodes'],
    );
    appLanguage.value = AppLanguage.lithuanian;
    expect([0, 1, 2, 9, 10, 11, 19, 20, 21, 22, 101, 111].map(say), [
      '0 serijų', '1 serija', '2 serijos', '9 serijos', '10 serijų', //
      '11 serijų', '19 serijų', '20 serijų', '21 serija', '22 serijos', //
      '101 serija', '111 serijų',
    ]);
  });

  test('numbers and days are written the way the language does', () {
    final day = DateTime(2026, 12, 24);
    expect(grouped(1204), '1,204');
    expect(fullDate(day), '24 December 2026');
    expect(languageListLabel('japanese,english'), 'Japanese, English');
    appLanguage.value = AppLanguage.lithuanian;
    expect(grouped(1204), '1\u00a0204');
    expect(dayAndMonth(day), 'gruodžio 24 d.');
    expect(monthName(12), 'Gruodis');
    expect(languageListLabel('japanese,english'), 'Japonų, anglų');
  });

  test('an answer in English from the core is said in Lithuanian', () {
    const failed = 'Could not connect to Living room: timed out';
    expect(trHeard(failed), failed);
    appLanguage.value = AppLanguage.lithuanian;
    expect(
      trHeard(failed),
      'Nepavyko prisijungti prie Living room: neatsakė laiku',
    );
    expect(
      trHeard('Subtitle download failed (HTTP 403).'),
      'Nepavyko atsiųsti subtitrų (HTTP 403).',
    );
    expect(trHeard('Nobody knows this one.'), 'Nobody knows this one.');
  });

  test('a language can speak without being the one of the app', () {
    expect(AppLanguage.lithuanian.say('Hello!'), 'Sveiki!');
    expect(tr('Hello!'), 'Hello!');
  });

  test('every Lithuanian capital is in the font of the book spines', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = codePoints(
      await rootBundle.load('assets/fonts/RedHatMono-Spines.ttf'),
    );
    expect(font, containsAll('AĄBCČDEĘĖFGHIĮYJKLMNOPRSŠTUŲŪVZŽ'.runes));
  });
}
