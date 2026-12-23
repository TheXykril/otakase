import 'dart:async';

import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../host.dart';

/// The device's own media volume on Android, so a phone remote shows and
/// moves the TV's real level instead of the player's, which stays at 100
/// there. Devices with a fixed volume (the sound system sets it) and other
/// systems keep using the player's volume.
class SystemVolume {
  SystemVolume({
    this.channel = const MethodChannel('otakase/device'),
    bool? enabled,
    this.every = const Duration(seconds: 1),
  }) : enabled = enabled ?? Host.android;
  final MethodChannel channel;
  final Duration every;

  /// Whether this device's volume can be read and set from the app.
  bool enabled;

  /// The last level read, 0 to 100, or null before the first read.
  int? level;
  DateTime? _read;
  bool _reading = false;

  /// The last level read, starting a fresh read at most every [every], so
  /// a change made with the TV's own remote shows on the phone too.
  int? current() {
    if (!enabled) return null;
    final now = DateTime.now();
    if (!_reading && (_read == null || now.difference(_read!) >= every)) {
      _read = now;
      unawaited(refresh());
    }
    return level;
  }

  Future<void> refresh() async {
    if (!enabled || _reading) return;
    _reading = true;
    try {
      _take(await channel.invokeMethod<int>('systemVolume'));
    } on MissingPluginException {
      enabled = false;
      level = null;
    } catch (caught) {
      logCaught('system_volume', caught);
      /* Read again on the next status. */
    } finally {
      _reading = false;
    }
  }

  /// Sets the device's volume to [to] (0 to 100). False when this device's
  /// volume can't be set, so the player's volume is used instead.
  Future<bool> set(int to) async {
    if (!enabled) return false;
    try {
      _take(
        await channel.invokeMethod<int>('setSystemVolume', {
          'level': to.clamp(0, 100),
        }),
      );
    } on MissingPluginException {
      enabled = false;
      level = null;
    } catch (caught) {
      logCaught('system_volume', caught);
      return false;
    }
    return enabled;
  }

  void _take(int? value) {
    if (value == null || value < 0) {
      // Fixed volume: the player's volume is all there is.
      enabled = false;
      level = null;
    } else {
      level = value.clamp(0, 100);
    }
  }
}
