import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications_linux/flutter_local_notifications_linux.dart';
import 'package:flutter_local_notifications_windows/flutter_local_notifications_windows.dart';

import '../data/app_log.dart';
import '../host.dart';
import '../words/words.dart';

/// Pop-ups of the computer's own notification system. Android has its own
/// (Notices.kt, EpisodeAlerts.kt).
class SystemPopups {
  SystemPopups();
  static SystemPopups instance = SystemPopups();

  static const _mac = MethodChannel('otakase/popups');

  /// Opens the page a pressed pop-up is about; '' only brings the window to
  /// the front. Set by the app shell.
  void Function(String page)? onOpen;

  LinuxFlutterLocalNotificationsPlugin? _linux;
  FlutterLocalNotificationsWindows? _windows;
  Future<bool>? _ready;
  bool _markup = false;
  int _next = DateTime.now().millisecondsSinceEpoch ~/ 1000 % 1000000000;

  Future<bool> _setUp() async {
    try {
      if (Host.linux) {
        final linux = LinuxFlutterLocalNotificationsPlugin();
        await linux.initialize(
          settings: LinuxInitializationSettings(
            defaultActionName: tr('Open'),
            defaultIcon: AssetsLinuxIcon('assets/otakase.png'),
          ),
          onDidReceiveNotificationResponse: (r) =>
              onOpen?.call(r.payload ?? ''),
        );
        _markup = (await linux.getCapabilities()).bodyMarkup;
        _linux = linux;
        return true;
      }
      if (Host.windows) {
        final windows = FlutterLocalNotificationsWindows();
        final ready = await windows.initialize(
          settings: WindowsInitializationSettings(
            appName: 'Otakase',
            appUserModelId: 'Xykril.Otakase',
            // Names Otakase's pop-ups to Windows. Never change it.
            guid: '6f0b7a52-3f0e-4c57-9d5e-2b8f6f1c7a94',
            iconPath: _windowsIcon,
          ),
          onDidReceiveNotificationResponse: (r) =>
              onOpen?.call(r.payload ?? ''),
        );
        if (ready) _windows = windows;
        return ready;
      }
      if (Host.macOS) {
        _mac.setMethodCallHandler((call) async {
          if (call.method == 'open') onOpen?.call('${call.arguments ?? ''}');
        });
        return true;
      }
    } catch (caught) {
      // A desktop with no notification service, for one.
      logCaught('popups', caught);
    }
    return false;
  }

  static String get _windowsIcon {
    final exe = Host.executable;
    final folder = exe.substring(0, exe.lastIndexOf(r'\') + 1);
    return '${folder}data\\flutter_assets\\assets\\otakase.png';
  }

  /// Shows a pop-up; false when the system can't.
  Future<bool> show({
    required String title,
    String text = '',
    String page = '',
  }) async {
    if (!await (_ready ??= _setUp())) {
      _ready = null;
      return false;
    }
    final id = _next++;
    try {
      if (_linux case final linux?) {
        await linux.show(
          id: id,
          title: title,
          body: _markup ? _plain(text) : text,
          payload: page,
        );
      } else if (_windows case final windows?) {
        await windows.show(id: id, title: title, body: text, payload: page);
      } else {
        return await _mac.invokeMethod<bool>('show', {
              'id': '$id',
              'title': title,
              'text': text,
              'page': page,
            }) ??
            false;
      }
      return true;
    } catch (caught) {
      logCaught('popups', caught);
      return false;
    }
  }

  /// Linux desktops read simple tags in the text; these show as typed.
  static String _plain(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}
