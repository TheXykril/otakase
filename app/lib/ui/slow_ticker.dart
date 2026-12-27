import 'dart:async';

import 'package:flutter/scheduler.dart';

/// A [Ticker] for things that move by themselves, like gold that flows or
/// rain. A plain one asks for a picture at every refresh of the screen, and
/// each of those is put together from the whole page even if nothing on it
/// changed. This one asks for [rate] a second.
///
/// Those of the same rate share their moments, so that several on one page
/// cost no more than one.
class SlowTicker {
  SlowTicker(TickerProvider vsync, this.onTick, {this.rate = calm}) {
    _ticker = vsync.createTicker(_tick);
  }

  /// Enough for gold, and for a TV.
  static const calm = 30;

  /// Gets the time since [start].
  final TickerCallback onTick;
  int rate;
  late final Ticker _ticker;
  Timer? _rest;
  Duration? _began;

  bool get isActive => _active;
  bool _active = false;

  /// When each rate had its last moment.
  static final _moments = <int, Duration>{};

  /// Asked for this much ahead, the picture comes with the refresh it is
  /// meant for and not with the one after.
  static const _ahead = 8000;

  void start() {
    stop();
    _active = true;
    // Lit while a picture is being made, it began with that picture.
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase != SchedulerPhase.idle &&
        phase != SchedulerPhase.postFrameCallbacks) {
      _began = SchedulerBinding.instance.currentFrameTimeStamp;
    }
    unawaited(_ticker.start());
  }

  void stop() {
    _active = false;
    _began = null;
    _rest?.cancel();
    _rest = null;
    _ticker.stop();
  }

  void _tick(Duration _) {
    _ticker.stop();
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    onTick(now - (_began ??= now));
    // It may have been stopped or lit again just now.
    if (!_active || _ticker.isActive) return;
    final wait = Duration.microsecondsPerSecond ~/ rate - _ahead;
    var since = (now - (_moments[rate] ?? now)).inMicroseconds;
    if (since <= 0 || since >= wait) {
      _moments[rate] = now;
      since = 0;
    }
    _rest = Timer(Duration(microseconds: wait - since), () {
      _rest = null;
      unawaited(_ticker.start());
    });
  }

  void dispose() {
    stop();
    _ticker.dispose();
  }
}
