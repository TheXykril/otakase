import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app_log.dart';

/// Whether Android lets the app do something while it is closed.
enum Allowed {
  yes,

  /// Once the viewer turns it on in Android's settings.
  ask,

  /// This device gives no app that permission.
  never,
}

/// Android's "Display over other apps". With it the app may open itself while
/// it is closed, after an update or for a phone, and a TV may show a card over
/// what is on.
class OverOthers extends ChangeNotifier with WidgetsBindingObserver {
  static final instance = OverOthers();
  static const _channel = MethodChannel('otakase/updates');

  /// Opening itself. Before Android 10 every app may. Nothing is promised
  /// before [look].
  Allowed opens = Allowed.never;

  /// The card over other apps.
  Allowed draws = Allowed.never;

  /// Android has answered, so this is an Android device.
  bool known = false;

  /// Its settings have no page for the switch.
  bool noPage = false;

  /// The viewer came back from Android's settings with the switch still off.
  bool refused = false;

  Completer<void>? _away;

  /// It was on already, so turning it off is no refusal.
  bool _wasOn = false;

  /// In Android's settings now. [back] ends with it.
  bool get away => _away != null;
  Future<void> get back => _away?.future ?? Future.value();

  Future<void> look() async {
    try {
      final j = await _channel.invokeMapMethod<String, String>('overOthers');
      final names = Allowed.values.asNameMap();
      final before = (known, opens, draws, refused);
      known = true;
      opens = names[j?['opens']] ?? Allowed.never;
      draws = names[j?['draws']] ?? Allowed.never;
      if (draws != Allowed.ask) refused = false;
      if (noPage) _none();
      if (before == (known, opens, draws, refused)) return;
      appLog(
        'app',
        'over other apps: opens ${opens.name}, draws ${draws.name}',
      );
      notifyListeners();
    } on MissingPluginException {
      // Not on an Android device.
    } on PlatformException catch (e) {
      logCaught('over_others', e);
    }
  }

  /// Opens Android's switch.
  Future<void> allow() => _leave('allowOverOthers');

  /// Opens the page Android's settings have about this app.
  Future<void> appInfo() => _leave('appSettings');

  Future<void> _leave(String page) async {
    if (away) return;
    _away = Completer();
    _wasOn = draws == Allowed.yes;
    WidgetsBinding.instance.addObserver(this);
    var opened = false;
    try {
      opened = await _channel.invokeMethod<bool>(page) ?? false;
    } on PlatformException catch (e) {
      logCaught('over_others', e);
    }
    if (opened) return;
    // No such page here, so nobody is asked again.
    noPage = true;
    _none();
    _return();
    notifyListeners();
  }

  void _none() {
    if (opens == Allowed.ask) opens = Allowed.never;
    if (draws == Allowed.ask) draws = Allowed.never;
  }

  void _return() {
    WidgetsBinding.instance.removeObserver(this);
    _away?.complete();
    _away = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && away) unawaited(_look());
  }

  Future<void> _look() async {
    await look();
    if (draws == Allowed.ask && !_wasOn) {
      refused = true;
      notifyListeners();
    }
    if (away) _return();
  }
}
