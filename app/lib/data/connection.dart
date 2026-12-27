import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_log.dart';

/// Knows whether the device has internet, so that pages say so instead of
/// blaming a service, and load by themselves once it is back.
///
/// It looks only after a request failed. As long as requests get through,
/// this does nothing.
class Connection extends ChangeNotifier {
  Connection({this.look = reachable});

  static final instance = Connection();

  final Future<bool> Function() look;

  bool get offline => _offline;
  bool _offline = false, _watching = false, _looking = false;
  Timer? _again;

  static const _soon = Duration(seconds: 3), _late = Duration(seconds: 30);

  /// Whether the internet can be reached.
  static Future<bool> reachable() async {
    try {
      return (await InternetAddress.lookup('graphql.anilist.co')
              .timeout(const Duration(seconds: 6)))
          .isNotEmpty;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Nothing is looked up before this, so tests stay away from the network.
  void watch() => _watching = true;

  /// A request got no answer at all.
  void missed() {
    if (!_watching || _offline || _looking) return;
    unawaited(_check(_soon));
  }

  /// Something answered, an error included.
  void reached() {
    if (_offline) _set(false);
  }

  Future<void> _check(Duration next) async {
    _looking = true;
    var found = true;
    try {
      found = await look();
    } catch (caught) {
      logCaught('connection', caught);
    }
    _looking = false;
    if (!_watching) return;
    _set(!found);
    if (found) return;
    final later = next * 2;
    _again = Timer(
      next,
      () => unawaited(_check(later < _late ? later : _late)),
    );
  }

  void _set(bool offline) {
    _again?.cancel();
    if (_offline == offline) return;
    _offline = offline;
    appLog('connection', offline ? 'no internet' : 'back online');
    notifyListeners();
  }

  @override
  void dispose() {
    _watching = false;
    _again?.cancel();
    super.dispose();
  }
}
