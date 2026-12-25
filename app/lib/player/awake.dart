import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../data/nap.dart';

/// What time it is for [AwakeWatch]; tests set it to the middle of a night.
DateTime Function() nightClock = DateTime.now;

/// Notices that whoever watches fell asleep: at night, episodes follow each
/// other by themselves for an hour and nobody touches anything.
class AwakeWatch {
  DateTime now() => nightClock();

  static const quiet = Duration(hours: 1);

  /// So many episodes start by themselves before it asks. A film, or one
  /// long episode, is no sign of sleep.
  static const alone = 2;

  /// An episode that starts this soon after a touch was started by it.
  static const _asked = Duration(minutes: 2);

  /// What played since the last touch, first the episode that was in.
  var spots = <NapSpot>[];

  /// How many episodes the trackers had then.
  int before = 0;

  DateTime? _touched;

  /// Whether a touch just now is worth noting, so a moving mouse isn't
  /// written down all the time.
  bool get listens {
    final last = _touched;
    return last == null || now().difference(last).inSeconds.abs() >= 1;
  }

  /// Somebody is there: they pressed something at [spot].
  void touched(NapSpot spot, {required int before}) {
    _touched = now();
    this.before = before;
    spots = [spot];
  }

  /// Whether [spot] is in another episode than the last one that played.
  bool isNew(NapSpot spot) {
    final last = spots.lastOrNull;
    return last?.season != spot.season || last?.episode != spot.episode;
  }

  /// [spot]'s episode starts to play. The one before it is [done] when it
  /// counted as watched.
  void began(NapSpot spot, {required int before, required bool done}) {
    final touch = _touched;
    if (touch == null ||
        spots.isEmpty ||
        spots.length == 1 && now().difference(touch) < _asked) {
      _touched = touch ?? now();
      this.before = before;
      spots = [spot];
      return;
    }
    spots = [
      ...spots.take(spots.length - 1),
      spots.last.copyWith(done: done),
      spot,
    ];
  }

  static bool night(DateTime at) => at.hour >= 21 || at.hour < 6;

  /// Whether the last episodes all came by themselves, at night.
  bool get slept => spots.length > alone && night(now());

  /// Whether to ask now if anybody is still awake.
  bool get due => slept && now().difference(_touched!) >= quiet;
}

enum NightPhase { watching, asking, stopped }

/// Asks "Still awake?" when [AwakeWatch] is due, fades picture and sound out
/// and stops. The player tells it what plays and does what it says.
class NightWatch extends ChangeNotifier {
  NightWatch({
    required this.here,
    required this.before,
    required this.watched,
    required this.volume,
    required this.stop,
  }) {
    HardwareKeyboard.instance.addHandler(_key);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
  }

  final watch = AwakeWatch();

  /// The episode on screen and where it is; null when nothing is that could
  /// be gone back to.
  final NapSpot? Function() here;

  /// How many episodes the trackers have now.
  final int Function() before;

  /// Whether an episode counts as watched now.
  final bool Function(NapSpot spot) watched;

  /// Plays at this share of the loudness it had.
  final void Function(double share) volume;

  /// Stops playing, at the end of the show or in the middle of an episode.
  final Future<void> Function({required bool ended}) stop;

  static const fadeFor = Duration(minutes: 2);

  /// How long an end screen waits for someone.
  static const endFor = Duration(minutes: 10);

  NightPhase phase = NightPhase.watching;

  /// How far picture and sound are gone, 0 to 1.
  final faded = ValueNotifier<double>(0);

  /// When it stopped by itself.
  DateTime? stoppedAt;

  /// Called once with the first sign of life after that.
  VoidCallback? onWoken;

  Timer? _fade, _end;

  bool _key(KeyEvent event) {
    event is KeyUpEvent ? stir() : touch();
    return false;
  }

  void _pointer(PointerEvent event) {
    if (event is PointerDownEvent ||
        event is PointerSignalEvent ||
        event is PointerHoverEvent && event.delta != Offset.zero) {
      touch();
    }
    if (event is PointerUpEvent ||
        event is PointerHoverEvent && event.delta != Offset.zero) {
      stir();
    }
  }

  /// After it stopped, a key or finger let go opens what comes next, so the
  /// same press does nothing there.
  void stir() {
    if (phase != NightPhase.stopped || !_through) return;
    final woken = onWoken;
    onWoken = null;
    woken?.call();
  }

  /// Somebody pressed, touched or moved something.
  void touch() {
    if (phase != NightPhase.watching) return;
    _end?.cancel();
    if (!watch.listens) return;
    final spot = here();
    if (spot == null) return;
    watch.touched(spot, before: before());
  }

  /// Playback goes on. [asks] is false while something else is on screen
  /// that the question would only disturb.
  void playing({required bool asks}) {
    if (phase != NightPhase.watching) return;
    final spot = here();
    if (spot == null) return;
    if (watch.isNew(spot)) {
      final last = watch.spots.lastOrNull;
      watch.began(spot, before: before(), done: last != null && watched(last));
    }
    if (!asks || !watch.due) return;
    phase = NightPhase.asking;
    faded.value = 0;
    final steps = fadeFor.inSeconds;
    _fade = Timer.periodic(const Duration(seconds: 1), (timer) {
      faded.value = timer.tick / steps;
      volume(1 - faded.value);
      if (timer.tick >= steps) unawaited(_stop(ended: false));
    });
    notifyListeners();
  }

  /// The show came to its end: when nobody takes the end screen either, the
  /// night is over.
  void ended() {
    if (!watch.slept) return;
    _end?.cancel();
    _end = Timer(endFor, () {
      if (phase == NightPhase.watching) unawaited(_stop(ended: true));
    });
  }

  /// "I'm awake".
  void wake() {
    if (phase != NightPhase.asking) return;
    _fade?.cancel();
    faded.value = 0;
    volume(1);
    phase = NightPhase.watching;
    touch();
    notifyListeners();
  }

  Future<void> _stop({required bool ended}) async {
    _fade?.cancel();
    phase = NightPhase.stopped;
    stoppedAt = watch.now();
    notifyListeners();
    await stop(ended: ended);
    if (_closed) return;
    volume(1);
    _through = true;
  }

  /// It has stopped and the night is written down.
  bool _through = false;
  bool _closed = false;

  /// What played while nobody was there, the last episode up to [now].
  List<NapSpot> get spots {
    final last = watch.spots.last, now = here();
    return [
      ...watch.spots.take(watch.spots.length - 1),
      last.copyWith(
        position: now?.position,
        length: now?.length,
        at: watch.now().millisecondsSinceEpoch,
        done: watched(last),
      ),
    ];
  }

  @override
  void dispose() {
    _closed = true;
    HardwareKeyboard.instance.removeHandler(_key);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    _fade?.cancel();
    _end?.cancel();
    faded.dispose();
    super.dispose();
  }
}
