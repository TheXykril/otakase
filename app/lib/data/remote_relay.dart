import 'dart:async';
import 'dart:io';

import 'app_log.dart';
import 'tv_remote.dart';
import '../words/words.dart';

// The phone remote away from home goes through the Otakase account
// (account_live.dart): TVs and computers signed in to it stay connected
// while the app is open, and a phone on the same account controls them
// through it when the local network can't reach them. Both only connect
// out, so no port has to be opened.

/// One connection from the phone to a TV: a WebSocket on the home network,
/// or messages through the Otakase account.
abstract class RemoteChannel {
  StreamSubscription<dynamic> listen(
    void Function(dynamic data) onData, {
    void Function()? onDone,
    Function? onError,
    bool? cancelOnError,
  });
  void add(String data);
  Future<void> close();
  int? get closeCode;
  String? get closeReason;

  /// How the phone reaches the TV away from home, as in "Away, through
  /// your Otakase account"; empty on the local network.
  String get via;
}

class SocketChannel implements RemoteChannel {
  SocketChannel(this.socket, {this.via = ''});
  final WebSocket socket;
  @override
  final String via;
  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic data) onData, {
    void Function()? onDone,
    Function? onError,
    bool? cancelOnError,
  }) => socket.listen(
    onData,
    onDone: onDone,
    onError: onError,
    cancelOnError: cancelOnError,
  );
  @override
  void add(String data) => socket.add(data);
  @override
  Future<void> close() => socket.close();
  @override
  int? get closeCode => socket.closeCode;
  @override
  String? get closeReason => socket.closeReason;
}

/// A way to the member's TVs when the home network can't reach them.
abstract class AwayRoute {
  bool get available;

  /// The TVs and computers online now.
  Future<List<TVDevice>> tvs();
  Future<RemoteChannel> open(TVDevice tv, String phone);

  /// Why [tv] can't be reached this way, in words for the phone.
  Future<String> why(TVDevice tv);
}

/// The ways away from home, tried in order. Says plainly what is missing
/// when none reaches the TV.
class AwayRoutes implements AwayRoute {
  AwayRoutes(this.routes, {this.enabled = true});
  final List<AwayRoute> routes;

  /// The RemoteAnywhere setting.
  final bool enabled;

  Iterable<AwayRoute> get _usable =>
      enabled ? routes.where((r) => r.available) : const [];

  @override
  bool get available => _usable.isNotEmpty;

  /// What this phone still needs before it can reach TVs from another
  /// network, or null when it can.
  String? get setupHint {
    if (!enabled) {
      return tr(
        'Phone remote from anywhere is off in Settings, so TVs are '
        'only reached on the same Wi-Fi.',
      );
    }
    if (available) return null;
    return tr(
      'To control your TVs from another network, sign in to the same '
      'Otakase account on this phone and on the TV.',
    );
  }

  @override
  Future<List<TVDevice>> tvs() async {
    final all = <String, TVDevice>{};
    for (final r in _usable) {
      try {
        for (final tv in await r.tvs()) {
          all.putIfAbsent(tv.id, () => tv);
        }
      } catch (caught) {
        logCaught('remote_relay', caught);
        /* The other ways may still list it. */
      }
    }
    return all.values.toList();
  }

  @override
  Future<RemoteChannel> open(TVDevice tv, String phone) async {
    for (final r in _usable) {
      try {
        if (!(await r.tvs()).any((t) => t.id == tv.id)) continue;
        return await r.open(tv, phone);
      } catch (caught) {
        logCaught('remote_relay', caught);
        /* Try the next way. */
      }
    }
    throw StateError(await why(tv));
  }

  @override
  Future<String> why(TVDevice tv) async {
    if (!enabled) {
      return tr(
        'Phone remote from anywhere is off in Settings, so {name} is only reached on the same Wi-Fi.',
        {'name': tv.name},
      );
    }
    final usable = _usable.toList();
    if (usable.isEmpty) {
      return tr(
        'To control {name} from another network, sign in to the same Otakase account on this phone and on {name}.',
        {'name': tv.name},
      );
    }
    try {
      return await usable.first.why(tv);
    } catch (caught) {
      logCaught('remote_relay', caught);
      return tr('{name} is not online.', {'name': tv.name});
    }
  }
}
