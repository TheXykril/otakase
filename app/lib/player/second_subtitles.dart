import 'package:media_kit/media_kit.dart';

import '../data/external_subtitles.dart';
import '../data/models.dart';
import '../data/play_request.dart';
import '../ui/mpv.dart';

/// Subtitles in a second language, shown with the first. The player reads
/// their track unseen and the app draws the words, so they keep their own
/// size and colour.
class SecondSubtitles {
  SecondSubtitles(this.player, this.load);
  final Player player;

  /// Puts a subtitle file into the player's tracks without showing it;
  /// returns its track id, or null when it can't be read.
  final Future<String?> Function(Json file) load;

  /// The player's own track that is read, or null while none is.
  String? id;

  /// The tracks of the files loaded so far, by link.
  final _loaded = <String, String>{};
  int _request = 0;

  /// Lets go of a copy's tracks, before the next one opens.
  Future<void> reset() {
    _loaded.clear();
    return off();
  }

  /// The player is going away: a file still loading is left alone.
  void close() => _request++;

  Future<void> off() async {
    _request++;
    id = null;
    await player.mpvSet('secondary-sid', 'no');
  }

  /// Reads the best track in one of the [languages], in their order, of those
  /// inside the video and the [files] beside it. The first subtitles' own
  /// track, or their file [first], is left out: the player can't read one
  /// twice.
  Future<void> show(
    String languages, {
    required Iterable<Json> files,
    Json? first,
  }) async {
    if (languages == 'off') return off();
    final request = ++_request;
    // A loaded file has another name in the player's state than its track.
    final main = await player.mpvGet('sid') ?? player.state.track.subtitle.id;
    if (request != _request) return;
    final candidates = <({String? id, Json? file, String? code, String? name})>[
      for (final t in player.state.tracks.subtitle)
        if (t.id != 'auto' && t.id != 'no' && t.id != main)
          (id: t.id, file: null, code: t.language, name: t.title),
      for (final f in files)
        if (f['url'] != first?['url'])
          (
            id: null,
            file: f,
            code: f['language'] as String?,
            name: f['label'] as String?,
          ),
    ];
    for (final c in [
      for (final language in languages.split(','))
        ...dialogueSubtitleOrder(
          candidates.where((c) => languageMatches(c.code, c.name, language)),
          language: (c) => c.code,
          label: (c) => c.name,
        ),
    ]) {
      final url = c.file?['url'] as String?;
      var track = c.id ?? _loaded[url];
      if (track == null && c.file != null) {
        track = await load(c.file!);
        if (request != _request) return;
        if (track != null) _loaded[url!] = track;
      }
      if (track == null) continue;
      if (track == id) return;
      id = track;
      return player.mpvSet('secondary-sid', track);
    }
    if (request == _request) await off();
  }

  /// The first subtitles were switched to the track read here, which the
  /// player refuses while it is in use: lets go of it and switches again.
  Future<bool> giveUp(String track) async {
    if (track != id) return false;
    await off();
    await player.mpvSet('sid', track);
    return true;
  }
}
