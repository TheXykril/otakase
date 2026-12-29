import 'dart:async';

import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/models.dart';

/// Whether Android lets the app know that the phone rings silently. [blocked]
/// when it does not ask again, [none] on a tablet without a phone in it.
enum CallAccess { allowed, refused, blocked, none }

/// Pauses the TV or cast device this phone controls while the phone rings or
/// is in a call, and plays on after it. PhoneCalls.kt hears the calls.
class PhoneCalls {
  PhoneCalls(this.control) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'call') _called(call.arguments == true);
    });
  }

  /// Steers what plays, like a button on the lock screen.
  final Future<void> Function(String action) control;

  static const channel = MethodChannel('otakase/calls');

  /// A ringing phone can fall quiet for a moment as it is answered.
  static const settles = Duration(seconds: 2);

  bool _playing = false, _watching = false, _silent = false;

  /// The call paused it, and whether the screen has said so since.
  bool _mine = false, _rests = false;
  Timer? _over;

  /// Takes in what plays [now], null when nothing does or the setting is off.
  /// [silent] also hears a phone that rings without a sound.
  void follow(Json? now, {bool silent = false}) {
    final on = now != null;
    _playing = now?['playing'] == true;
    if (!on) {
      _forget();
    } else if (_mine && !_playing) {
      _rests = true;
    } else if (_mine && _rests) {
      // Somebody pressed play during the call.
      _forget();
    }
    if (on == _watching && silent == _silent) return;
    _watching = on;
    _silent = silent;
    unawaited(_ask<void>('watch', {'on': on, 'silent': silent}));
  }

  void _forget() {
    _over?.cancel();
    _mine = _rests = false;
  }

  void _called(bool calling) {
    _over?.cancel();
    if (calling) {
      if (!_playing || _mine) return;
      _mine = true;
      _rests = false;
      unawaited(_send('pause'));
    } else if (_mine) {
      _over = Timer(settles, () {
        _forget();
        unawaited(_send('play'));
      });
    }
  }

  Future<void> _send(String action) async {
    try {
      await control(action);
    } catch (caught) {
      logCaught('phone_calls', caught);
      _forget();
    }
  }

  void dispose() {
    follow(null);
    channel.setMethodCallHandler(null);
  }

  static Future<T?> _ask<T>(String method, [Object? args]) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } catch (caught) {
      logCaught('phone_calls', caught);
      return null;
    }
  }

  static Future<CallAccess> _access(String method) async =>
      CallAccess.values.asNameMap()[await _ask<String>(method)] ??
      CallAccess.none;

  static Future<CallAccess> access() => _access('access');

  /// Shows Android's own question.
  static Future<CallAccess> ask() => _access('ask');

  /// Opens Android's page about this app.
  static Future<void> openSettings() => _ask<void>('settings');
}
