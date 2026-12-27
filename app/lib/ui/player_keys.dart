import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import '../data/pictures.dart';
import '../player/track_labels.dart';
import 'components.dart';
import 'mpv.dart';
import '../words/words.dart';

/// What a key does in the desktop player. The keys are mpv's own, so muscle
/// memory from mpv keeps working.
enum PlayerAction {
  playPause,
  seekBack,
  seekForward,
  stepBack,
  stepForward,
  volumeUp,
  volumeDown,
  volumeUpSmall,
  volumeDownSmall,
  mute,
  fullscreen,
  leaveFullscreen,
  smallWindow,
  skipSegment,
  nextSubtitle,
  previousSubtitle,
  toggleSubtitles,
  nextAudio,
  subtitleEarlier,
  subtitleLater,
  previousEpisode,
  nextEpisode,
  previousChapter,
  nextChapter,
  slower,
  faster,
  halfSpeed,
  doubleSpeed,
  normalSpeed,
  frameBack,
  frameForward,
  screenshot,
  keys,
  quit,
  markOpening,
  markEnding,
  sendMarks,
  forgetMarks,
  upvoteSkip,
  downvoteSkip,
  partySkip,
  partyNext,
}

/// The action for a key press, or null when the key is not a player key.
/// [character] is what the key types, so symbol keys (#, <, ?, [) work on
/// every keyboard layout.
PlayerAction? playerActionFor(
  LogicalKeyboardKey key,
  String? character, {
  bool shift = false,
  bool alt = false,
  bool control = false,
}) {
  if (control) return null;
  if (alt) {
    return switch (key) {
      LogicalKeyboardKey.keyO => PlayerAction.markOpening,
      LogicalKeyboardKey.keyE => PlayerAction.markEnding,
      LogicalKeyboardKey.keyS => PlayerAction.sendMarks,
      LogicalKeyboardKey.keyR => PlayerAction.forgetMarks,
      LogicalKeyboardKey.keyU => PlayerAction.upvoteSkip,
      LogicalKeyboardKey.keyD => PlayerAction.downvoteSkip,
      LogicalKeyboardKey.keyK => PlayerAction.partySkip,
      LogicalKeyboardKey.keyN => PlayerAction.partyNext,
      _ => null,
    };
  }
  switch (key) {
    case LogicalKeyboardKey.space:
    case LogicalKeyboardKey.mediaPlayPause:
      return PlayerAction.playPause;
    case LogicalKeyboardKey.arrowLeft:
      return shift ? PlayerAction.stepBack : PlayerAction.seekBack;
    case LogicalKeyboardKey.arrowRight:
      return shift ? PlayerAction.stepForward : PlayerAction.seekForward;
    case LogicalKeyboardKey.arrowUp:
      return PlayerAction.volumeUp;
    case LogicalKeyboardKey.arrowDown:
      return PlayerAction.volumeDown;
    case LogicalKeyboardKey.pageUp:
      return PlayerAction.previousChapter;
    case LogicalKeyboardKey.pageDown:
      return PlayerAction.nextChapter;
    case LogicalKeyboardKey.enter:
    case LogicalKeyboardKey.numpadEnter:
      return PlayerAction.skipSegment;
    case LogicalKeyboardKey.escape:
      return PlayerAction.leaveFullscreen;
    case LogicalKeyboardKey.backspace:
      return PlayerAction.normalSpeed;
    case LogicalKeyboardKey.mediaTrackNext:
      return PlayerAction.nextEpisode;
    case LogicalKeyboardKey.mediaTrackPrevious:
      return PlayerAction.previousEpisode;
  }
  // Symbols differ between layouts: go by what the key types.
  switch (character) {
    case '#':
      return PlayerAction.nextAudio;
    case '<':
      return PlayerAction.previousEpisode;
    case '>':
      return PlayerAction.nextEpisode;
    case '[':
      return PlayerAction.slower;
    case ']':
      return PlayerAction.faster;
    case '{':
      return PlayerAction.halfSpeed;
    case '}':
      return PlayerAction.doubleSpeed;
    case ',':
      return PlayerAction.frameBack;
    case '.':
      return PlayerAction.frameForward;
    case '?':
      return PlayerAction.keys;
    case '9':
      return PlayerAction.volumeDownSmall;
    case '0':
      return PlayerAction.volumeUpSmall;
  }
  return switch (key) {
    LogicalKeyboardKey.keyP => PlayerAction.playPause,
    LogicalKeyboardKey.keyM => PlayerAction.mute,
    LogicalKeyboardKey.keyF => PlayerAction.fullscreen,
    LogicalKeyboardKey.keyT => PlayerAction.smallWindow,
    LogicalKeyboardKey.keyJ =>
      shift ? PlayerAction.previousSubtitle : PlayerAction.nextSubtitle,
    LogicalKeyboardKey.keyV => PlayerAction.toggleSubtitles,
    LogicalKeyboardKey.keyZ => PlayerAction.subtitleEarlier,
    LogicalKeyboardKey.keyX => PlayerAction.subtitleLater,
    LogicalKeyboardKey.keyS => PlayerAction.screenshot,
    LogicalKeyboardKey.keyQ => PlayerAction.quit,
    _ => null,
  };
}

/// The action for [event] with the modifiers held now.
PlayerAction? playerActionForEvent(KeyEvent event) {
  final keyboard = HardwareKeyboard.instance;
  return playerActionFor(
    event.logicalKey,
    event.character,
    shift: keyboard.isShiftPressed,
    alt: keyboard.isAltPressed,
    control: keyboard.isControlPressed || keyboard.isMetaPressed,
  );
}

/// One line of the keys list.
class PlayerKeyHelp {
  const PlayerKeyHelp(this.keys, this.label);
  final String keys, label;
}

/// The keys list, in sections. [episodes] adds the episode and skip keys
/// that only the anime player has.
List<(String, List<PlayerKeyHelp>)> playerKeyHelp({
  bool episodes = true,
  bool party = false,
}) => [
  (
    tr('Playback'),
    [
      PlayerKeyHelp('Space / P', tr('Play / pause')),
      PlayerKeyHelp('← / →', tr('Seek 10 seconds')),
      PlayerKeyHelp('Shift + ← / →', tr('Seek 1 second')),
      PlayerKeyHelp('PgUp / PgDn', tr('Previous / next chapter')),
      if (episodes) PlayerKeyHelp('Enter', tr('Skip opening or ending')),
      if (episodes) PlayerKeyHelp('< / >', tr('Previous / next episode')),
      PlayerKeyHelp('[ / ]', tr('Slower / faster')),
      PlayerKeyHelp('{ / }', tr('Half / double speed')),
      PlayerKeyHelp('Backspace', tr('Normal speed')),
      if (!party)
        PlayerKeyHelp(tr('Hold mouse'), tr('Double speed while you hold')),
      PlayerKeyHelp(', / .', tr('Frame back / forward')),
      PlayerKeyHelp('Q', tr('Quit the player')),
    ],
  ),
  (
    tr('Sound and picture'),
    [
      PlayerKeyHelp('↑ / ↓', tr('Volume')),
      PlayerKeyHelp('9 / 0', tr('Volume, small steps')),
      PlayerKeyHelp('M', tr('Mute')),
      PlayerKeyHelp('F', tr('Fullscreen')),
      PlayerKeyHelp('Esc', tr('Leave fullscreen')),
      PlayerKeyHelp('T', tr('Small window on top')),
      PlayerKeyHelp('S', tr('Screenshot')),
    ],
  ),
  (
    tr('Subtitles and audio'),
    [
      PlayerKeyHelp('J / Shift + J', tr('Next / previous subtitles')),
      PlayerKeyHelp('V', tr('Subtitles on / off')),
      PlayerKeyHelp('Z / X', tr('Subtitles earlier / later')),
      PlayerKeyHelp('#', tr('Next audio track')),
    ],
  ),
  if (episodes)
    (
      tr('Skip times'),
      [
        PlayerKeyHelp('Alt + O', tr('Mark the opening (again: its end)')),
        PlayerKeyHelp('Alt + E', tr('Mark the ending (again: its end)')),
        PlayerKeyHelp('Alt + S', tr('Send marks to AniSkip')),
        PlayerKeyHelp('Alt + R', tr('Forget marks')),
        PlayerKeyHelp('Alt + U / Alt + D', tr('This skip is right / wrong')),
      ],
    ),
  if (party)
    (
      tr('Watch party'),
      [
        PlayerKeyHelp('Alt + K', tr('Vote to skip')),
        PlayerKeyHelp('Alt + N', tr('Vote for the next episode')),
      ],
    ),
  ('', [PlayerKeyHelp('?', tr('This list'))]),
];

/// Shows the keys list over the player.
Future<void> showPlayerKeys(
  BuildContext context, {
  bool episodes = true,
  bool party = false,
}) => showDialog<void>(
  context: context,
  builder: (dialog) => AlertDialog(
    title: Text(tr('Keys')),
    content: SizedBox(
      width: 560,
      height: 460,
      child: ListView(
        children: [
          for (final (title, rows) in playerKeyHelp(
            episodes: episodes,
            party: party,
          )) ...[
            if (title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(title, style: TextStyle(color: context.accentText)),
              ),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(
                      width: 170,
                      child: Text(row.keys, style: mono.copyWith(color: fg)),
                    ),
                    Expanded(child: Text(row.label)),
                  ],
                ),
              ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        autofocus: true,
        onPressed: () => Navigator.pop(dialog),
        child: Text(tr('Close')),
      ),
    ],
  ),
);

/// A short note in the middle top of the player ("Speed 1.25x"), as mpv's
/// on-screen messages did.
class PlayerFlash extends StatelessWidget {
  const PlayerFlash({super.key, required this.text, this.progress});
  final String text;

  /// A thin line under the text showing where in the episode a skip
  /// landed, on TV when the controls stay hidden.
  final double? progress;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: const Alignment(0, -.78),
      child: AnimatedOpacity(
        opacity: text.isEmpty ? 0 : 1,
        duration: KageMotion.base,
        child: Semantics(
          container: true,
          liveRegion: true,
          child: Container(
            key: const Key('player-flash'),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: bgDeep80,
              borderRadius: BorderRadius.circular(KageRadius.toast),
              border: Border.all(color: line),
            ),
            child: progress == null
                ? Text(text, style: uiStyle(context, color: fgBright))
                : SizedBox(
                    width: 280,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          text,
                          style: uiStyle(context, color: fgBright),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(KageRadius.full),
                          child: LinearProgressIndicator(
                            key: const Key('player-flash-progress'),
                            value: progress!.clamp(0, 1),
                            minHeight: 3,
                            color: context.accent,
                            backgroundColor: trackRest,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}

/// Seconds a phone double tap at [x] across [width] seeks: back 10 on the
/// left third, forward 10 on the right third, nothing in the middle.
int doubleTapSeconds(double x, double width) => x < width / 3
    ? -10
    : x > width * 2 / 3
    ? 10
    : 0;

/// Adds up skips made in quick succession, so three presses of +10 read
/// "+30 s" and land 30 s on even before playback reports the first jump.
/// A pause longer than [window], or a skip the other way, starts over.
class SkipTally {
  SkipTally({
    this.window = const Duration(milliseconds: 1200),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration window;
  final DateTime Function() _clock;
  DateTime? _last;
  int _sign = 0;
  Duration _start = Duration.zero;
  Duration _target = Duration.zero;
  int _streak = 0;

  /// How far one skip of [seconds] goes after [streak] quick skips the
  /// same way: the first three keep their size, then 30 s, then a
  /// minute, so holding or tapping fast covers ground. Small steps, such
  /// as a frame, never grow.
  static int grown(int seconds, int streak) {
    if (seconds.abs() < 10) return seconds;
    final size = streak <= 3
        ? seconds.abs()
        : streak <= 6
        ? math.max(seconds.abs(), 30)
        : math.max(seconds.abs(), 60);
    return size * seconds.sign;
  }

  /// Where a skip of [seconds] from [position] lands, kept within
  /// [length]. Quick skips the same way add up and grow (see [grown]).
  /// Call [label] after it for the running total.
  Duration add(int seconds, Duration position, Duration length) {
    final now = _clock();
    final last = _last;
    final fresh =
        last == null || now.difference(last) > window || seconds.sign != _sign;
    if (fresh) {
      _start = position;
      _streak = 0;
    }
    _streak++;
    final from = fresh ? position : _target;
    final max = length > Duration.zero ? length : Duration.zero;
    final ms = (from.inMilliseconds + grown(seconds, _streak) * 1000).clamp(
      0,
      max.inMilliseconds,
    );
    _target = Duration(milliseconds: ms);
    _last = now;
    _sign = seconds.sign;
    return _target;
  }

  /// The skip so far, such as "+30 s" or "−1:20".
  String get label => skipLabel(
    ((_target - _start).inMilliseconds / 1000).round(),
    sign: _sign,
  );
}

/// [seconds] skipped as a short note: "+10 s", "−40 s", "+1:30". A skip
/// that hit the start or end still shows its direction by [sign].
String skipLabel(int seconds, {int sign = 0}) {
  final back = seconds < 0 || (seconds == 0 && sign < 0);
  final n = seconds.abs();
  final text = n < 60
      ? tr('{n} s', {'n': n})
      : '${n ~/ 60}:${(n % 60).toString().padLeft(2, '0')}';
  return '${back ? '−' : '+'}$text';
}

/// Shows short notes for a moment.
class FlashText extends ValueNotifier<String> {
  FlashText() : super('');
  Timer? _timer;

  /// Where a skip landed, from 0 to 1, drawn as a thin line under the
  /// note; null for a note that is no skip.
  double? progress;

  /// [long] keeps it up long enough to read a sentence, such as an error.
  void show(String text, {bool long = false, double? progress}) {
    this.progress = progress;
    if (value == text) notifyListeners();
    value = text;
    _timer?.cancel();
    _timer = Timer(
      Duration(milliseconds: long ? 4000 : 1400),
      () => value = '',
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

String _trackName(String id, String? title, String? language) =>
    trackLabel(id, title, language, kind: tr('Track'));

/// The next speed after [rate] for a step, kept between 0.25x and 4x.
double nextSpeed(double rate, PlayerAction action) {
  final next = switch (action) {
    PlayerAction.slower => rate / 1.1,
    PlayerAction.faster => rate * 1.1,
    PlayerAction.halfSpeed => rate / 2,
    PlayerAction.doubleSpeed => rate * 2,
    _ => 1.0,
  };
  // Snap near 1x back to 1x, so [ then ] lands where it started.
  final rounded = (next * 100).round() / 100;
  return (rounded - 1).abs() < .02 ? 1 : rounded.clamp(.25, 4).toDouble();
}

/// The key actions both players run the same way on the media_kit player.
extension PlayerKeyOps on Player {
  Future<void> _command(List<String> args) async {
    await mpvCommand(args);
  }

  /// Picks the next (or previous) subtitle track, Off included; returns its
  /// name.
  Future<String> cycleSubtitles({bool back = false}) async {
    final tracks = state.tracks.subtitle.where((t) => t.id != 'auto').toList();
    if (tracks.isEmpty) return tr('No subtitles');
    final now = tracks.indexWhere((t) => t.id == state.track.subtitle.id);
    final step = back ? -1 : 1;
    final next = tracks[(math.max(now, 0) + step) % tracks.length];
    await setSubtitleTrack(next);
    return tr('Subtitles: {track}', {
      'track': _trackName(next.id, next.title, next.language),
    });
  }

  /// Turns subtitles off, or back on to the first track.
  Future<String> toggleSubtitles() async {
    if (state.track.subtitle.id != 'no') {
      await setSubtitleTrack(SubtitleTrack.no());
      return tr('Subtitles off');
    }
    final first = state.tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .firstOrNull;
    if (first == null) return tr('No subtitles');
    await setSubtitleTrack(first);
    return tr('Subtitles: {track}', {
      'track': _trackName(first.id, first.title, first.language),
    });
  }

  Future<String> cycleAudio() async {
    final tracks = state.tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    if (tracks.length < 2) return tr('One audio track');
    final now = tracks.indexWhere((t) => t.id == state.track.audio.id);
    final next = tracks[(math.max(now, 0) + 1) % tracks.length];
    await setAudioTrack(next);
    return tr('Audio: {track}', {
      'track': _trackName(next.id, next.title, next.language),
    });
  }

  Future<String> changeSpeed(PlayerAction action) async {
    final rate = nextSpeed(state.rate, action);
    await setRate(rate);
    return tr('Speed {rate}x', {'rate': rate.toStringAsFixed(2)});
  }

  Future<String> shiftSubtitles(double seconds) async {
    await _command(['add', 'sub-delay', '$seconds']);
    final delay = double.tryParse(await mpvGet('sub-delay') ?? '');
    if (delay != null) {
      return tr('Subtitle delay {delay} ms', {'delay': (delay * 1000).round()});
    }
    return tr('Subtitle delay changed');
  }

  Future<void> stepFrame({bool back = false}) =>
      _command([back ? 'frame-back-step' : 'frame-step']);

  Future<void> stepChapter(int by) => _command(['add', 'chapter', '$by']);

  /// Saves the frame shown now as a PNG in Pictures/Otakase; returns where.
  Future<String> saveScreenshot(String name) async {
    final shot = await screenshot(format: 'image/png');
    if (shot == null) return tr('No picture to save');
    await savePicture(name, shot);
    return tr('Screenshot saved in Pictures/Otakase');
  }
}

/// The tenth of a video that a number button of a TV remote stands for: 0 is
/// the start, 5 the middle. Null for every other key.
int? tenthFor(LogicalKeyboardKey key) => switch (key) {
  LogicalKeyboardKey.digit0 || LogicalKeyboardKey.numpad0 => 0,
  LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => 1,
  LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => 2,
  LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 => 3,
  LogicalKeyboardKey.digit4 || LogicalKeyboardKey.numpad4 => 4,
  LogicalKeyboardKey.digit5 || LogicalKeyboardKey.numpad5 => 5,
  LogicalKeyboardKey.digit6 || LogicalKeyboardKey.numpad6 => 6,
  LogicalKeyboardKey.digit7 || LogicalKeyboardKey.numpad7 => 7,
  LogicalKeyboardKey.digit8 || LogicalKeyboardKey.numpad8 => 8,
  LogicalKeyboardKey.digit9 || LogicalKeyboardKey.numpad9 => 9,
  _ => null,
};

/// Phone remote and watch party actions that only move the playback spot.
const remoteSeekActions = {'skip', 'seek', 'seek_to', 'party_skip'};

/// Whether a remote [action] leaves the controls hidden: on a TV whose
/// controls are hidden, a skip from the phone shows only the small note at
/// the top, the same as a D-pad skip. Everything else brings them up.
bool remoteKeepsControlsHidden(
  String action, {
  required bool tv,
  required bool controlsShown,
}) => tv && !controlsShown && remoteSeekActions.contains(action);
