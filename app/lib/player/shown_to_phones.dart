import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/models.dart';
import '../host.dart';
import 'lock_screen.dart';

/// Tells Android TV what this TV plays, which shows it to the phones on the
/// same network. PlayingHere.kt holds it there.
class ShownToPhones {
  ShownToPhones({required this.status, required this.command}) {
    if (!tv) return;
    _latest = this;
    _channel.setMethodCallHandler(_pressed);
    _look = Timer.periodic(every, (_) => _tell());
  }

  /// What plays, null while there is nothing to show.
  final Json? Function() status;
  final Future<void> Function(String action, Json args) command;

  static const _channel = MethodChannel('otakase/playing_here');
  static const every = Duration(seconds: 1);

  /// The next player opens before the one it follows closes.
  static ShownToPhones? _latest;

  /// Tests stand in for an Android TV.
  @visibleForTesting
  static bool? debugTV;
  static bool get tv => debugTV ?? (Host.android && Host.tv);

  Timer? _look;
  Json? _shown;
  final _since = Stopwatch();

  void _tell() {
    final now = status();
    final next = now == null
        ? null
        : {
            ...playingNote(now),
            'loading': now['loaded'] == false,
            'position': number(now['position']) * 1000,
          };
    if (ranOn(next, _shown, _since.elapsedMilliseconds)) return;
    _shown = next;
    _since
      ..reset()
      ..start();
    unawaited(_show(next));
  }

  static Future<void> _show(Json? next) async {
    try {
      await _channel.invokeMethod<void>('show', next);
    } catch (caught) {
      logCaught('shown_to_phones', caught);
    }
  }

  Future<void> _pressed(MethodCall call) async {
    if (call.method != 'pressed') return;
    final (name, args) = pressedNote(
      (call.arguments as Map).cast<String, dynamic>(),
    );
    try {
      await command(name == 'close' ? 'stop' : name, args);
    } catch (caught) {
      logCaught('shown_to_phones', caught);
    }
  }

  void close() {
    _look?.cancel();
    if (!identical(_latest, this)) return;
    _latest = null;
    _channel.setMethodCallHandler(null);
    unawaited(_show(null));
  }
}
