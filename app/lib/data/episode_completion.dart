import 'dart:async';
import 'dart:math' as math;

import 'models.dart';

/// An EOF alone also occurs when a source stops delivering the episode.
/// Some copies are up to [slack] shorter than the length they give.
bool reachedEpisodeEnd(
  Duration position,
  Duration duration, {
  Duration slack = const Duration(seconds: 15),
}) {
  if (position <= Duration.zero || duration <= Duration.zero) return false;
  final tolerance = math.min(
    slack.inMilliseconds,
    duration.inMilliseconds ~/ 50,
  );
  return position.inMilliseconds >= duration.inMilliseconds - tolerance;
}

/// Whether a copy reporting [duration] is about as long as an episode that
/// usually runs [expectedSeconds] (0 when unknown). A copy under half of it is
/// cut short or a placeholder clip, and never counts as watched.
bool copyLengthPlausible(Duration duration, int expectedSeconds) =>
    expectedSeconds <= 0 || duration.inSeconds * 2 >= expectedSeconds;

/// The ending credits playback is in at [position]: a marked ending that
/// starts in the last quarter, else null.
SkipSpan? creditsAt(
  Duration position,
  Duration duration,
  List<SkipSpan> spans,
) {
  if (duration <= Duration.zero) return null;
  final at = position.inMilliseconds;
  for (final span in spans) {
    final start = (span.start * 1000).round();
    if (span.type == 'ed' &&
        start >= duration.inMilliseconds * .75 &&
        at >= start) {
      return span;
    }
  }
  return null;
}

/// Whether playback is in ending credits with nothing after them.
bool finalCredits(Duration position, Duration duration, List<SkipSpan> spans) {
  final span = creditsAt(position, duration, spans);
  return span != null &&
      reachedEpisodeEnd(
        Duration(milliseconds: (span.end * 1000).round()),
        duration,
        slack: const Duration(seconds: 5),
      );
}

/// Whether leaving at [position] counts as watched: going [toNext] always
/// does, otherwise playback has to be past [percent] or in the ending
/// credits. How the viewer got there does not matter, so skipping ahead
/// counts like watching. With [nearEnd] (films and series) the percentage
/// only counts within ten minutes of the end: 85% of a long film leaves a
/// good part of it.
bool leavingCounts(
  Duration position,
  Duration duration,
  List<SkipSpan> spans, {
  required int percent,
  bool toNext = false,
  bool nearEnd = false,
}) {
  if (position <= Duration.zero || duration <= Duration.zero) return false;
  if (toNext) return true;
  final early = nearEnd && (duration - position).inSeconds >= 600;
  if (!early &&
      percent > 0 &&
      percent <= 100 &&
      position.inMilliseconds * 100 >= duration.inMilliseconds * percent) {
    return true;
  }
  return creditsAt(position, duration, spans) != null;
}

/// How long playback has run since it last jumped. Something that happens
/// on its own while playing waits for this, so passing over a spot while
/// looking for another does not set it off.
class SeekSettle {
  Duration _last = Duration.zero, _landed = Duration.zero;
  Duration _ran = Duration.zero;

  /// Whether this copy ran by itself at all. One that only stood at the
  /// resume spot, or fell from there to its end, did not.
  bool get ran => _ran >= const Duration(seconds: 1);

  /// Playback was moved to [to].
  void seek(Duration to) => _last = _landed = to;

  /// Playback is at [position]; a jump the player did not ask for, such as
  /// one made on a cast device, counts as one too.
  void sample(Duration position) {
    final moved = position - _last;
    if (moved.abs() > const Duration(seconds: 5)) {
      _landed = position;
    } else if (moved > Duration.zero) {
      _ran += moved;
    }
    _last = position;
  }

  bool playedFor(Duration time) => _last - _landed >= time;
}

/// A one-shot timeout rearmed whenever the player advances.
class PlaybackStallWatchdog {
  Timer? _timer;

  void arm(void Function() onStall) {
    cancel();
    _timer = Timer(const Duration(seconds: 25), onStall);
  }

  void cancel() => _timer?.cancel();
}
