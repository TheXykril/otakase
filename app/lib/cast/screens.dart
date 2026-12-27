import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/app_log.dart';
import '../data/models.dart';
import '../data/tv_remote.dart';
import '../host.dart';
import '../services.dart';
import 'cast.dart';

/// Where to play: this screen, an Otakase TV or computer this phone
/// controls fully, or a cast device.
sealed class PlayTarget {
  const PlayTarget();
}

class PlayHere extends PlayTarget {
  const PlayHere();
}

class PlayOnTV extends PlayTarget {
  const PlayOnTV(this.tv);
  final TVDevice tv;
}

class PlayOnCast extends PlayTarget {
  const PlayOnCast(this.device);
  final CastDevice device;
}

/// The screens something can play on, and the one it plays on from now on:
/// picked once on the page of a show and remembered on this device.
class Screens extends ChangeNotifier {
  Screens(this.services);
  final AppServices services;
  late final client = CastClient(services.core);

  /// The cast devices found since the app started.
  List<CastDevice> casts = const [];

  /// The TVs of the Otakase account, which need not be on this network.
  List<TVDevice> account = const [];

  Future<void>? _searching;
  bool get searching => _searching != null;

  /// Every Otakase TV and computer this phone can control.
  List<TVDevice> get tvs => {
    for (final tv in [...account, ...services.tvRemote.paired]) tv.id: tv,
  }.values.toList();

  String get _key => '${services.store.namespace}Screen';

  PlayTarget? _chosen;
  PlayTarget get chosen => _chosen ??= _read();

  /// The chosen screen, or the first TV this phone knows while titles play
  /// here. Null when there is no other one.
  PlayTarget? get elsewhere => switch (chosen) {
    PlayHere() => switch (tvs.firstOrNull) {
      final tv? => PlayOnTV(tv),
      null => null,
    },
    final other => other,
  };

  /// The screen's name, or null when it is this one.
  String? get chosenName => switch (chosen) {
    PlayHere() => null,
    PlayOnTV(:final tv) => tv.name,
    PlayOnCast(:final device) => device.screenName,
  };

  PlayTarget _read() {
    if (Host.tv) return const PlayHere();
    try {
      final saved = jsonDecode(
        services.store.preferences.getString(_key) ?? 'null',
      );
      if (saved case {'tv': final Map tv}) {
        return PlayOnTV(TVDevice.fromJson(tv.cast<String, dynamic>()));
      }
      if (saved case {'cast': final Map device}) {
        return PlayOnCast(CastDevice.fromJson(device.cast<String, dynamic>()));
      }
    } catch (caught) {
      logCaught('screens', caught);
    }
    return const PlayHere();
  }

  void choose(PlayTarget target) {
    _chosen = target;
    final Json? saved = switch (target) {
      PlayHere() => null,
      PlayOnTV(:final tv) => {'tv': tv.toJson()},
      PlayOnCast(:final device) => {'cast': device.toJson()},
    };
    final preferences = services.store.preferences;
    unawaited(
      saved == null
          ? preferences.remove(_key)
          : preferences.setString(_key, jsonEncode(saved)),
    );
    notifyListeners();
  }

  /// Looks for screens. One search at a time: whoever asks meanwhile waits
  /// for the same.
  Future<void> search() {
    final going = _searching;
    if (going != null) return going;
    final search = _searching = _search().whenComplete(() {
      _searching = null;
      if (!services.closed) notifyListeners();
    });
    notifyListeners();
    return search;
  }

  Future<void> _search() async {
    if (services.store.flag('RemoteAnywhere')) {
      unawaited(
        services.relay
            .tvs()
            .then((found) {
              account = found;
              if (!services.closed) notifyListeners();
            })
            .catchError((Object _) {}),
      );
    }
    try {
      casts = await client.devices();
    } catch (caught) {
      logCaught('screens', caught);
      // Otakase TVs and this screen still work.
    }
  }

  /// [wanted] once it was found on the network, as the core plays only on
  /// devices it found itself; null when it is not there. With [again] it is
  /// looked for even when it was there before.
  Future<CastDevice?> find(CastDevice wanted, {bool again = false}) async {
    CastDevice? known() => casts.where((d) => d.id == wanted.id).firstOrNull;
    if (!again) {
      final there = known();
      if (there != null) return there;
    }
    await search();
    return known();
  }
}
