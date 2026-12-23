import 'dart:async';

import 'package:media_kit/media_kit.dart';

import '../data/app_log.dart';
import '../ui/mpv.dart';

/// Writes what the video player does to the app log: what it opens, its own
/// warnings, how the video is decoded, waits, the end and errors.
class PlaybackLog {
  PlaybackLog(this.player) {
    appLog('player', 'created, ${memoryText()}');
    final s = player.stream;
    _subscriptions = [
      s.playlist.listen((list) {
        if (list.medias.isEmpty) return;
        _described = false;
        _clock
          ..reset()
          ..start();
        appLog('player', 'opening ${list.medias[list.index].uri}');
      }),
      s.error.listen((e) => appLog('player', 'error: $e, at ${_at()}')),
      s.log.listen((l) => appLog('mpv', '[${l.level}] ${l.prefix}: ${l.text}')),
      s.completed.listen((done) {
        if (done) appLog('player', 'reached the end at ${_at()}');
      }),
      s.buffering.listen(_buffering),
      s.playing.listen(
        (on) => appLog('player', '${on ? 'playing' : 'paused'} at ${_at()}'),
      ),
      s.position.listen((p) {
        if (_described || p <= Duration.zero) return;
        _described = true;
        appLog(
          'player',
          'picture after ${_clock.elapsedMilliseconds} ms, length ${player.state.duration}',
        );
        unawaited(_describe());
      }),
    ];
    _timer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (player.state.playing) {
        appLog('player', 'still playing at ${_at()}, ${memoryText()}');
      }
    });
  }

  final Player player;
  late final List<StreamSubscription<Object?>> _subscriptions;
  late final Timer _timer;
  final _clock = Stopwatch();
  final _wait = Stopwatch();
  bool _described = false;

  String _at() =>
      '${player.state.position.inSeconds} s of ${player.state.duration.inSeconds} s';

  void _buffering(bool on) {
    if (on) {
      _wait
        ..reset()
        ..start();
    } else if (_wait.isRunning) {
      _wait.stop();
      // Short waits are part of every start and skip.
      if (_wait.elapsed > const Duration(seconds: 2)) {
        appLog(
          'player',
          'waited ${_wait.elapsedMilliseconds} ms for data at ${_at()}',
        );
      }
    }
  }

  Future<void> _describe() async {
    try {
      final parts = <String>[];
      for (final name in const [
        'video-codec',
        'width',
        'height',
        'hwdec-current',
        'audio-codec-name',
        'current-vo',
        'file-format',
      ]) {
        final value = await player.mpvGet(name);
        if (value != null && value.isNotEmpty) parts.add('$name=$value');
      }
      if (parts.isNotEmpty) appLog('player', parts.join(', '));
    } catch (e) {
      logCaught('player', e);
    }
  }

  void close() {
    _timer.cancel();
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    appLog('player', 'closed at ${_at()}, ${memoryText()}');
  }
}
