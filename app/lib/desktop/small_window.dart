import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

import '../data/app_log.dart';
import '../host.dart';
import '../player/small_window.dart';
import 'tiling.dart';
import 'window_frame.dart';

/// The app's own window as the small one: a little picture in a corner that
/// stays on top of the other windows.
class DesktopSmallWindow {
  DesktopSmallWindow._();
  static final instance = DesktopSmallWindow._();

  static const _minimum = Size(256, 144);
  static const _margin = 24.0;

  /// How the window was before. Null while it is the big one.
  _BigWindow? _before;
  TiledWindow? _tiled;

  /// Where the small window was left, for the next time it is opened.
  Rect? _last;

  /// One change of the window at a time.
  Future<void> _work = Future.value();
  Future<void> _then(Future<void> Function() change) =>
      _work = _work.then((_) async {
        try {
          await change();
        } catch (caught) {
          logCaught('small window', caught);
        }
      });

  /// As big as 480 by 270, in the shape of the picture.
  @visibleForTesting
  static Size sizeFor(double ratio, {double area = 480 * 270}) {
    final width = math.sqrt(area * ratio);
    return Size(width.roundToDouble(), (width / ratio).roundToDouble());
  }

  Future<void> enter(double ratio) {
    smallWindow.value = true;
    return _then(() => _shrink(ratio));
  }

  /// Makes it the big window again, as it was before. [fullScreen] decides
  /// whether it fills the screen, and [minimize] puts it out of the way.
  Future<void> leave({bool? fullScreen, bool minimize = false}) {
    smallWindow.value = false;
    return _then(() => _grow(fullScreen: fullScreen, minimize: minimize));
  }

  /// Whether the small window was made out of a full screen.
  bool get fromFullScreen => _before?.fullScreen ?? false;

  /// The picture has another shape now, as with the next episode.
  Future<void> reshape(double ratio) => _then(() async {
    if (_before == null || _tiled != null) return;
    final now = await windowManager.getBounds();
    final size = sizeFor(ratio, area: now.width * now.height);
    if ((size.width - now.width).abs() < 2) return;
    await windowManager.setAspectRatio(ratio);
    // The corner it sits in stays where it is.
    await windowManager.setBounds(
      Rect.fromLTWH(
        now.right - size.width,
        now.bottom - size.height,
        size.width,
        size.height,
      ),
    );
  });

  Future<void> _shrink(double ratio) async {
    if (_before != null) return;
    final full = await windowManager.isFullScreen();
    if (full) {
      await windowManager.setFullScreen(false);
      // The system moves the window out of full screen in its own time.
      await Future<void>.delayed(
        Duration(milliseconds: Host.macOS ? 900 : 200),
      );
    }
    final wide = !tilingWindowManager && await windowManager.isMaximized();
    if (wide) await windowManager.unmaximize();
    _before = _BigWindow(
      place: await windowManager.getBounds(),
      minimum: windowMinimumSize,
      maximized: wide,
      fullScreen: full,
    );
    final size = sizeFor(ratio);
    await windowManager.setMinimumSize(_minimum);
    _tiled = await smallWindowOnTiler(size, margin: _margin);
    if (_tiled != null) return;
    final corner = await calcWindowPosition(size, Alignment.bottomRight);
    final last = _last;
    final at = last == null
        ? (corner - const Offset(_margin, _margin)) & size
        : Rect.fromLTWH(
            last.right - size.width,
            last.bottom - size.height,
            size.width,
            size.height,
          );
    await windowManager.setBounds(at);
    await windowManager.setAspectRatio(ratio);
    await windowManager.setAlwaysOnTop(true);
    if (Host.macOS) {
      await windowManager.setVisibleOnAllWorkspaces(
        true,
        visibleOnFullScreen: true,
      );
    }
  }

  Future<void> _grow({bool? fullScreen, required bool minimize}) async {
    final before = _before, tiled = _tiled;
    if (before == null) return;
    _before = null;
    _tiled = null;
    if (tiled != null) {
      await bigWindowOnTiler(tiled, home: minimize);
      await windowManager.setMinimumSize(before.minimum);
    } else {
      _last = await windowManager.getBounds();
      await windowManager.setAlwaysOnTop(false);
      if (Host.macOS) await windowManager.setVisibleOnAllWorkspaces(false);
      await windowManager.setAspectRatio(-1);
      await windowManager.setMinimumSize(before.minimum);
      await windowManager.setBounds(before.place);
      if (before.maximized) await windowManager.maximize();
    }
    if (minimize) {
      await windowManager.minimize();
      return;
    }
    if (fullScreen ?? before.fullScreen) {
      // GTK sizes the window a moment later. Full screen before that would
      // come back out at the small size.
      if (Host.linux) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      await windowManager.setFullScreen(true);
    }
    await windowManager.focus();
  }
}

class _BigWindow {
  const _BigWindow({
    required this.place,
    required this.minimum,
    required this.maximized,
    required this.fullScreen,
  });
  final Rect place;
  final Size minimum;
  final bool maximized, fullScreen;
}
