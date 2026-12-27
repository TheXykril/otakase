import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/play_request.dart';
import 'package:otakase/player/resume_guard.dart';
import 'package:otakase/player/track_labels.dart';

void main() {
  test('a dropped stream falling to zero keeps the played spot', () {
    const at = Duration(minutes: 12);
    expect(droppedToStart(Duration.zero, at, null), isTrue);
    expect(droppedToStart(const Duration(milliseconds: 400), at, null), isTrue);
    // Asked for: back to the start on purpose.
    expect(droppedToStart(Duration.zero, at, Duration.zero), isFalse);
    // A seek elsewhere does not excuse a fall to zero.
    expect(
      droppedToStart(Duration.zero, at, const Duration(minutes: 5)),
      isTrue,
    );
    // Early in the episode and ordinary progress are taken as they come.
    expect(
      droppedToStart(Duration.zero, const Duration(seconds: 3), null),
      isFalse,
    );
    expect(droppedToStart(const Duration(minutes: 13), at, null), isFalse);
  });

  test('a jump to the end nobody asked for is a copy with nothing to send', () {
    const length = Duration(minutes: 24), at = Duration(minutes: 12);
    // What the player reports when a host refuses the video at the resume
    // spot, or after a skip.
    expect(droppedToEnd(length, at, length, null), isTrue);
    expect(
      droppedToEnd(length, at, length, const Duration(minutes: 13)),
      isTrue,
    );
    // The viewer skipped to the end.
    expect(droppedToEnd(length, at, length, length), isFalse);
    expect(
      droppedToEnd(
        length,
        at,
        length,
        const Duration(minutes: 23, seconds: 50),
      ),
      isFalse,
    );
    // Played there, or anywhere else.
    expect(
      droppedToEnd(length, length - const Duration(seconds: 2), length, null),
      isFalse,
    );
    expect(
      droppedToEnd(const Duration(minutes: 20), at, length, null),
      isFalse,
    );
    expect(droppedToEnd(at, Duration.zero, Duration.zero, null), isFalse);
  });

  test('the audio playing before a reconnect is found again', () {
    expect(realTrackId('auto'), isFalse);
    expect(realTrackId('no'), isFalse);
    expect(realTrackId('2'), isTrue);
    final code = audioLanguageKey('jpn', 'Japanese')!;
    expect(languageMatches('jpn', null, code), isTrue);
    expect(languageMatches('eng', 'English', code), isFalse);
    // No code: the title is looked for.
    final named = audioLanguageKey('', 'Lithuanian dub')!;
    expect(languageMatches(null, 'Lithuanian dub', named), isTrue);
    expect(audioLanguageKey('und', ''), isNull);
  });

  test('a stream that falls back keeps the spot until it plays there', () {
    const at = Duration(minutes: 1), low = Duration(seconds: 5);
    final fall = Fall()..sample(low, before: at, asked: false);
    expect(fall.from, at);
    fall.sample(low, before: low, asked: false);
    expect(fall.from, at);
    fall.sample(const Duration(seconds: 9), before: low, asked: false);
    expect(fall.from, isNull);
  });

  test('a step back by the viewer or to a keyframe is no fall', () {
    const at = Duration(minutes: 1);
    final fall = Fall()
      ..sample(const Duration(seconds: 5), before: at, asked: true)
      ..sample(const Duration(seconds: 50), before: at, asked: false);
    expect(fall.from, isNull);
  });
}
