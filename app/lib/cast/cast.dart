import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../core.dart';
import '../data/models.dart';
import '../desktop/desktop_core.dart';
import '../ui/components.dart';
import 'car_screen.dart';
import '../words/words.dart';

/// A TV, speaker box or browser the core found to cast to.
class CastDevice {
  CastDevice.fromJson(Json json)
    : id = json['id'] as String? ?? '',
      name = json['name'] as String? ?? 'Device',
      kind = json['kind'] as String? ?? '',
      address = json['address'] as String? ?? '';
  final String id, name, kind, address;

  Json toJson() => {'id': id, 'name': name, 'kind': kind, 'address': address};

  /// What it is called where one screen is picked. The browser entry stands
  /// for whichever one opens its link.
  String get screenName => isBrowser ? tr('Any browser') : name;

  bool get isBrowser => kind.toLowerCase() == 'browser';

  /// What it is, under [screenName].
  String get screenKind => switch (kind.toLowerCase()) {
    'browser' => tr('Opens with a link or a code'),
    'car' => tr('Android Auto, plays while parked'),
    'dlna' => tr('Smart TV'),
    'kodi' => 'Kodi',
    _ => 'Chromecast',
  };

  /// The same in every place that lists screens: a TV is a TV, however it is
  /// reached.
  IconData get screenIcon => switch (kind.toLowerCase()) {
    'browser' => LucideIcons.globe,
    'car' => LucideIcons.car,
    _ => LucideIcons.tv,
  };

  /// What the episode that plays there says under its name.
  String get playsNow => switch (kind.toLowerCase()) {
    'browser' || 'car' => tr('Playing now'),
    _ => tr('On the TV now'),
  };

  String get description => switch (kind.toLowerCase()) {
    'browser' => tr('Any phone, TV or console on this network'),
    'car' => tr('Android Auto · plays while parked'),
    'dlna' => '${tr('Smart TV (DLNA)')}${address.isEmpty ? '' : ' · $address'}',
    'kodi' => 'Kodi${address.isEmpty ? '' : ' · $address'}',
    _ => 'Chromecast${address.isEmpty ? '' : ' · $address'}',
  };
}

/// What the device casting says about itself.
class CastStatus {
  CastStatus.fromJson(Json json)
    : active = json['active'] == true,
      device = json['device'] as String? ?? '',
      kind = json['kind'] as String? ?? '',
      state = json['state'] as String? ?? '',
      position = (json['position'] as num?)?.toDouble() ?? 0,
      duration = (json['duration'] as num?)?.toDouble() ?? 0,
      volume = (json['volume'] as num?)?.toDouble(),
      paused = json['paused'] == true,
      load = (json['load'] as num?)?.toInt() ?? 0,
      note = trHeard(json['note'] as String? ?? ''),
      error = trHeard(json['error'] as String? ?? ''),
      link = json['link'] as String? ?? '',
      viewers = (json['viewers'] as num?)?.toInt() ?? 0,
      blocked = json['blocked'] == true,
      canAllow = json['can_allow'] == true;
  final bool active, paused;

  /// The device never reached this computer, most often a firewall;
  /// [canAllow] when the app can open it.
  final bool blocked, canAllow;
  final String device, kind, state, note, error, link;
  final double position, duration;
  final double? volume;
  final int load, viewers;

  bool get playing => state == 'playing' || state == 'buffering';

  String get label => switch (state) {
    'connecting' => tr('Connecting to {device}', {'device': device}),
    'loading' => tr('Starting on {device}', {'device': device}),
    'buffering' => tr('Buffering on {device}', {'device': device}),
    'paused' => tr('Paused on {device}', {'device': device}),
    'playing' => tr('Playing on {device}', {'device': device}),
    'ended' => tr('Finished on {device}', {'device': device}),
    'error' => tr('Casting stopped'),
    _ => tr('Casting to {device}', {'device': device}),
  };
}

/// Holds Android's multicast lock while [on], and returns the network
/// interface the phone or TV is on: Android hides the interface list from
/// the core, which then cannot search for Chromecasts by itself.
Future<Json?> holdMulticast(bool on) async {
  if (isDesktop) return null;
  try {
    final found = await const MethodChannel('otakase/device')
        .invokeMethod<Object?>('localDiscovery', on);
    if (found is Map && found['name'] is String && found['index'] is int) {
      return {'name': found['name'], 'index': found['index']};
    }
  } catch (caught) {
    logCaught('cast', caught);
    /* Ethernet and hosts without the lock need none. */
  }
  return null;
}

/// The core's cast operations.
class CastClient {
  CastClient(this.core, {CarScreen? car}) : car = car ?? CarScreen.instance;
  final CoreClient core;

  /// The Android Auto screen, listed first while it is open.
  final CarScreen car;

  /// Whether the last cast went to the car screen.
  bool _onCar = false;

  Future<List<CastDevice>> devices({int seconds = 4}) async {
    final onCar = await car.connected();
    // The car screen stays listed when the network search fails.
    final found = onCar
        ? await _found(seconds).catchError((Object _) => <CastDevice>[])
        : await _found(seconds);
    return [if (onCar) CarScreen.device, ...found];
  }

  Future<List<CastDevice>> _found(int seconds) async {
    // Android drops the multicast answers TVs send unless the app holds a
    // Wi-Fi multicast lock while it listens.
    final network = await holdMulticast(true);
    final Json data;
    try {
      data = await core.request({
        'operation': 'cast_devices',
        'cast': {'timeout': seconds, 'interface': ?network},
      }, timeout: Duration(seconds: seconds + 10));
    } finally {
      await holdMulticast(false);
    }
    return [
      for (final d in data['devices'] as List? ?? const [])
        if (d is Map) CastDevice.fromJson(d.cast<String, dynamic>()),
    ];
  }

  Future<void> start({
    required CastDevice device,
    required ResolvedStream stream,
    required String title,
    String subtitle = '',
    String audio = '',
    double start = 0,
    double duration = 0,
  }) async {
    _onCar = device.kind == 'car';
    if (_onCar) {
      return car.start(
        stream: stream,
        title: title,
        subtitle: subtitle,
        audio: audio,
        start: start,
        duration: duration,
      );
    }
    final headers = Map<String, String>.of(stream.headers);
    if (stream.referrer.isNotEmpty) headers['Referer'] = stream.referrer;
    await core.request({
      'operation': 'cast_start',
      'cast': {
        'device': device.id,
        'url': stream.url,
        'headers': headers,
        'hls': stream.hls || stream.url.contains('.m3u8'),
        'subtitle': subtitle,
        'audio': audio,
        'start': start,
        'duration': duration,
        'title': title,
      },
    }, timeout: const Duration(seconds: 15));
  }

  Future<CastStatus> status() async => _onCar
      ? car.status()
      : CastStatus.fromJson(
          await core.request({
            'operation': 'cast_status',
          }, timeout: const Duration(seconds: 12)),
        );

  /// Opens this computer's firewall for casting, behind the system's own
  /// password or admin prompt. False when it was refused or failed.
  Future<bool> allow() async {
    try {
      await core.request({
        'operation': 'cast_allow',
      }, timeout: const Duration(minutes: 3));
      return true;
    } catch (caught) {
      logCaught('cast', caught);
      return false;
    }
  }

  /// Whether this computer has a firewall the app can open.
  Future<bool> canAllow() async {
    try {
      final data = await core.request({
        'operation': 'cast_firewall',
      }, timeout: const Duration(seconds: 12));
      return data['can_allow'] == true;
    } catch (caught) {
      logCaught('cast', caught);
      return false;
    }
  }

  Future<void> control(String action, [double value = 0]) => _onCar
      ? car.control(action, value)
      : core.request({
          'operation': 'cast_control',
          'cast': {'action': action, 'value': value},
        }, timeout: const Duration(seconds: 12));
}

/// This computer's firewall, as the phone remote page needs it.
abstract interface class RemoteFirewall {
  Future<bool> canAllow();
  Future<bool> allow();
}

/// [RemoteFirewall] through the core, which opens the cast and remote ports
/// together behind one password prompt.
class CoreFirewall implements RemoteFirewall {
  const CoreFirewall(this.client);
  final CastClient client;
  @override
  Future<bool> canAllow() => client.canAllow();
  @override
  Future<bool> allow() => client.allow();
}
