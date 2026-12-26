import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

/// Notices that the same picture has been on the screen for a while and nobody
/// touches anything. That burns into a TV, so black goes over it.
class StillPicture extends ChangeNotifier {
  StillPicture({required this.still}) {
    HardwareKeyboard.instance.addHandler(_key);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    _timer = Timer.periodic(_every, (_) => _look());
  }

  /// Whether the picture stands still now.
  final bool Function() still;

  static const after = Duration(minutes: 2), _every = Duration(seconds: 5);

  bool covered = false;

  late final Timer _timer;
  var _stood = Duration.zero;

  void _look() {
    if (!still()) return wake();
    _stood += _every;
    if (covered || _stood < after) return;
    covered = true;
    notifyListeners();
  }

  /// Somebody is there.
  void touch() => _stood = Duration.zero;

  /// The picture comes back.
  void wake() {
    touch();
    if (!covered) return;
    covered = false;
    notifyListeners();
  }

  bool _key(KeyEvent event) {
    touch();
    return false;
  }

  void _pointer(PointerEvent event) {
    if (event is! PointerHoverEvent || event.delta != Offset.zero) touch();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    _timer.cancel();
    super.dispose();
  }
}
