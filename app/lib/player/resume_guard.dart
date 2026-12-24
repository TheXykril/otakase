import '../data/episode_completion.dart' show reachedEpisodeEnd;

/// A dropped stream often reports position zero just before it errors or
/// "ends". Taking that as where the viewer is would make the reconnect
/// start the episode over, so a sudden fall to the start is ignored
/// unless the viewer asked for it.
///
/// [p] is the reported position, [last] the position playback had reached
/// and [asked] where the viewer last seeked to, if anywhere.
bool droppedToStart(Duration p, Duration last, Duration? asked) =>
    p < const Duration(seconds: 1) &&
    last > const Duration(seconds: 5) &&
    (asked == null || asked > const Duration(seconds: 2));

/// A copy with nothing to send from where playback was moved to, such as a
/// host that refuses the video at the resume spot, makes the player report
/// the last second of [length] and then the end. Taking that as where the
/// viewer is marked titles watched that never played, so a sudden jump
/// there is ignored unless the viewer asked for it.
///
/// [p], [last] and [asked] are as in [droppedToStart].
bool droppedToEnd(
  Duration p,
  Duration last,
  Duration length,
  Duration? asked,
) =>
    length > Duration.zero &&
    p >= length - const Duration(seconds: 1) &&
    p - last > const Duration(seconds: 5) &&
    !reachedEpisodeEnd(asked ?? Duration.zero, length);
