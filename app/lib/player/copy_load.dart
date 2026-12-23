import 'dart:async';

/// The player could not open a copy at all: its host refused it, could not
/// be reached or sent something that is no video.
class CopyRefused implements Exception {
  const CopyRefused(this.reason);

  /// What the player said. It can hold the copy's address, so it is never
  /// shown.
  final String reason;
}

/// Whether a player error means the copy will not load, rather than that
/// one part of it (a subtitle, a segment) failed.
bool refusesCopy(String error) {
  final text = error.toLowerCase();
  return text.startsWith('failed to open http') ||
      text.startsWith('failed to recognize file format');
}

/// Waits for a copy to load. Made before the copy is opened, so an error
/// that comes at once is not missed.
///
/// A copy that cannot be opened used to be waited on for the whole limit,
/// and then again as a stalled one: well over a minute for each, which on a
/// slow TV looked like nothing would play.
class CopyLoad {
  CopyLoad(
    Stream<Duration> duration,
    Stream<String> errors, {
    required Duration limit,
  }) {
    // Nobody may be waiting yet when it fails.
    _done.future.ignore();
    _subscriptions = [
      duration.listen((d) {
        if (d > Duration.zero) _finish(true);
      }),
      errors.listen((message) {
        if (!_done.isCompleted && refusesCopy(message)) {
          _done.completeError(CopyRefused(message));
        }
      }),
    ];
    // Live streams may never report a length.
    _timer = Timer(limit, () => _finish(false));
  }

  final _done = Completer<bool>();
  late final List<StreamSubscription<Object?>> _subscriptions;
  late final Timer _timer;

  void _finish(bool loaded) {
    if (!_done.isCompleted) _done.complete(loaded);
  }

  /// True once the copy has a length, false when the limit passed without
  /// one. Throws [CopyRefused] when the player could not open it.
  Future<bool> get done => _done.future;

  void close() {
    _timer.cancel();
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
  }
}

/// Player options for phones and TVs, over the player library's own.
///
/// The library gives a host five seconds to answer. A TV on weak Wi-Fi, or
/// a copy that comes through the core (which first fetches it itself),
/// needs longer, and failed where a phone played. Its cache is kept in
/// memory: on disk it grows by the whole film, which a TV has no room for.
///
/// What was already watched keeps half the library's 32 MB: a skip back is
/// short, and phones close apps that hold much memory.
const androidPlayback = {
  'network-timeout': '20',
  'cache-on-disk': 'no',
  'demuxer-max-back-bytes': '16MiB',
};
