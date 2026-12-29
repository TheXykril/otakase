import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'app_log.dart';
import 'over_others.dart';

/// How a phone opens Otakase on a TV where it is closed: the TV leaves an
/// address of Google's push service with the account, and the server rings
/// there when a phone asks (`Door.kt`, `worker/account/src/hub.js`).
class TVDoor {
  TVDoor(this.preferences, {DateTime Function()? now, OverOthers? over})
    : now = now ?? DateTime.now,
      over = over ?? OverOthers.instance;
  final SharedPreferences preferences;
  final DateTime Function() now;
  final OverOthers over;
  static const _channel = MethodChannel('otakase/device');

  /// Google may change an address, so it is told again.
  static const _again = Duration(days: 7);

  String _key(AccountSession session) => 'door.${session.id}';
  bool _busy = false;

  /// Leaves this TV's address with the account of [session]. [remote] is what
  /// phones know the TV by.
  Future<void> keep(AccountSession session, String remote) async {
    if (_busy || remote.isEmpty) return;
    await over.look();
    if (over.opens != Allowed.yes) return drop(session);
    final told = preferences.getStringList(_key(session));
    if (told != null && told.first == remote) {
      final at = DateTime.fromMillisecondsSinceEpoch(int.parse(told.last));
      if (now().difference(at).abs() < _again) return;
    }
    _busy = true;
    try {
      final door = await _channel.invokeMapMethod<String, String>('door');
      if (door == null) return;
      await session.request(
        'POST',
        '/devices/door',
        body: {...door, 'remote': remote},
      );
      await preferences.setStringList(_key(session), [
        remote,
        '${now().millisecondsSinceEpoch}',
      ]);
    } catch (e) {
      logCaught('tv_door', e);
    } finally {
      _busy = false;
    }
  }

  /// Takes it back: phones control this TV on its own network only.
  Future<void> drop(AccountSession session) async {
    if (!preferences.containsKey(_key(session))) return;
    try {
      await session.request('POST', '/devices/door', body: {'off': true});
      await preferences.remove(_key(session));
    } catch (e) {
      logCaught('tv_door', e);
    }
  }
}

/// Asks the account's server to open Otakase on the TV called [remote]. True
/// when it rang there.
Future<bool> ringTV(AccountSession session, String remote) async {
  try {
    final answer = await session.request(
      'POST',
      '/devices/ring',
      body: {'remote': remote},
    );
    return answer['ring'] == 'rung';
  } catch (e) {
    logCaught('tv_door', e);
    return false;
  }
}
