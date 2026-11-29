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
