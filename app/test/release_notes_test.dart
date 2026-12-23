import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/release_notes.dart';

void main() {
  test('reads headings, headlines and wrapped lines', () {
    final groups = releaseNotes('''
![Otakase](https://example.com/banner.png)

A calmer [player](https://example.com).

### Added

- **An inbox.** News stays
  behind the `bell`.
- Plain line
### Fixed

### Changed
* **Only a headline**
''');
    expect(groups.map((g) => g.heading), ['', 'Added', 'Changed']);
    expect(groups[0].notes.single.text, 'A calmer player.');
    expect(groups[1].notes[0].title, 'An inbox.');
    expect(groups[1].notes[0].text, 'News stays behind the bell.');
    expect(groups[1].notes[1].title, '');
    expect(groups[1].notes[1].text, 'Plain line');
    expect(groups[2].notes.single.title, 'Only a headline');
  });

  test('nothing sent shows nothing', () => expect(releaseNotes(''), isEmpty));

  test('the app changelog reads cleanly', () {
    final groups = releaseNotes(File('../CHANGELOG.md').readAsStringSync());
    final notes = groups.expand((g) => g.notes);
    expect(notes.length, greaterThan(20));
    for (final n in notes) {
      expect('${n.title}${n.text}', isNot(contains('**')));
    }
  });
}
