import 'package:flutter/services.dart';

import '../host.dart';
import 'app_log.dart';
import 'models.dart' show Json;

/// What the notification of work in the background says. The [picture] is a
/// cover, [percent] null while nobody knows how far it is. Saved episodes,
/// [downloads], can be stopped for a while from there.
typedef WorkNote = ({
  String title,
  String text,
  String picture,
  int? percent,
  bool downloads,
});

WorkNote workNote(
  String title, {
  String text = '',
  String picture = '',
  double? progress,
  bool downloads = false,
}) => (
  title: title,
  text: text,
  picture: picture,
  percent: progress == null ? null : (progress * 100).round(),
  downloads: downloads,
);

/// Keeps the Android screen on while the app is busy, and the app running
/// while it downloads, so an update or a saved episode does not stop when
/// the phone goes to sleep. A playing video keeps the screen on by itself.
class StayAwake {
  StayAwake({Future<void> Function(bool screen, WorkNote? work)? apply})
    : _apply = apply ?? _android;

  /// The one the app uses; profiles come and go, the device stays.
  static final instance = StayAwake();

  final Future<void> Function(bool screen, WorkNote? work) _apply;
  final Map<String, ({WorkNote? said, bool screen})> _work = {};
  bool _always = false, _night = false, _watched = false;
  (bool, WorkNote?)? _sent;

  /// The screen stays on whenever the app is open (the KeepScreenOn setting).
  set always(bool value) {
    _always = value;
    _sync();
  }

  /// Nobody watches any more: the screen may go dark whatever that setting
  /// says.
  set night(bool value) {
    _night = value;
    _sync();
  }

  /// People look at a page without touching anything here.
  set watched(bool value) {
    _watched = value;
    _sync();
  }

  bool get screen =>
      (_always || _watched) && !_night ||
      _work.values.any((work) => work.screen);

  /// What the background notification says, or null with nothing running.
  WorkNote? get work =>
      _work.values.map((work) => work.said).nonNulls.lastOrNull;

  /// Marks [reason] busy, or done with [on] off. [said] is what Android shows
  /// while it runs; without it something else keeps the app running and says
  /// so. Without [screen] it goes on in the background when the screen turns
  /// off.
  void busy(String reason, bool on, {WorkNote? said, bool screen = true}) {
    if (on) {
      _work[reason] = (said: said, screen: screen);
    } else {
      _work.remove(reason);
    }
    _sync();
  }

  bool _waits = false;

  /// Shows that downloads wait to go on, or takes that away.
  void paused(WorkNote? note) {
    if (note == null && !_waits) return;
    _waits = note != null;
    if (!Host.android) return;
    _device
        .invokeMethod<void>(
          'pausedDownloads',
          note == null ? null : _json(note),
        )
        .catchError((Object caught) => logCaught('stay_awake', caught));
  }

  void _sync() {
    final next = (screen, work);
    if (next == _sent) return;
    _sent = next;
    _apply(next.$1, next.$2).catchError((_) {});
  }

  static const _device = MethodChannel('otakase/device');

  static Json _json(WorkNote note) => {
    'title': note.title,
    'text': note.text,
    'picture': note.picture,
    'percent': note.percent,
    'downloads': note.downloads,
  };

  static Future<void> _android(bool screen, WorkNote? work) async {
    if (!Host.android) return;
    await _device.invokeMethod<void>('keepAwake', {
      'screen': screen,
      'work': work == null ? null : _json(work),
    });
  }
}
