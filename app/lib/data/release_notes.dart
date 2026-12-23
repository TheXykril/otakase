/// One change in a release: its short headline and the rest of the text.
class ReleaseNote {
  const ReleaseNote(this.title, this.text);
  final String title, text;
}

/// A part of the release notes, such as Added or Fixed. The heading is empty
/// for text above the first one.
class ReleaseNoteGroup {
  ReleaseNoteGroup(this.heading);
  final String heading;
  final notes = <ReleaseNote>[];
}

final _image = RegExp(r'!\[[^\]]*\]\([^)]*\)'),
    _link = RegExp(r'\[([^\]]+)\]\([^)]*\)'),
    _comment = RegExp(r'<!--.*?-->', dotAll: true),
    _bold = RegExp(r'^\*\*(.+?)\*\*\s*(.*)$'),
    _heading = RegExp(r'^#{1,6}\s+(.*)$'),
    _bullet = RegExp(r'^\s{0,3}[-*]\s+(.*)$');

String _plain(String text) => text
    .replaceAll('**', '')
    .replaceAll('`', '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Reads release notes written like CHANGELOG.md (headings, and bullets that
/// start with a bold headline) into something the app can lay out. Pictures
/// are left out and links keep only their words.
List<ReleaseNoteGroup> releaseNotes(String markdown) {
  final groups = <ReleaseNoteGroup>[];
  final open = <String>[];

  void close() {
    final text = open.join(' ').trim();
    open.clear();
    if (_plain(text).isEmpty) return;
    if (groups.isEmpty) groups.add(ReleaseNoteGroup(''));
    final match = _bold.firstMatch(text);
    groups.last.notes.add(
      match == null
          ? ReleaseNote('', _plain(text))
          : ReleaseNote(_plain(match.group(1)!), _plain(match.group(2)!)),
    );
  }

  final lines = markdown
      .replaceAll(_comment, '')
      .replaceAll(_image, '')
      .replaceAllMapped(_link, (m) => m.group(1)!)
      .split(RegExp(r'\r?\n'));
  for (final line in lines) {
    if (_heading.firstMatch(line) case final match?) {
      close();
      groups.add(ReleaseNoteGroup(_plain(match.group(1)!)));
    } else if (_bullet.firstMatch(line) case final match?) {
      close();
      open.add(match.group(1)!);
    } else if (line.trim().isEmpty) {
      close();
    } else {
      open.add(line.trim());
    }
  }
  close();
  return [
    for (final g in groups)
      if (g.notes.isNotEmpty) g,
  ];
}
