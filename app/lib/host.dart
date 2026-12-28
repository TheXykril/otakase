import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

/// The operating system the app runs on. The website's demo build runs in a
/// browser, where dart:io's [Platform] throws, so it reads as none of them.
abstract final class Host {
  static bool get android => !kIsWeb && Platform.isAndroid;

  /// A Samsung TV. Dart calls its system Linux, so scripts/build-tpk.sh says
  /// it: `--dart-define OTAKASE_TIZEN=true`.
  static const tizen = bool.fromEnvironment('OTAKASE_TIZEN');
  static bool get linux => !kIsWeb && !tizen && Platform.isLinux;
  static bool get macOS => !kIsWeb && Platform.isMacOS;
  static bool get windows => !kIsWeb && Platform.isWindows;
  static String get name => kIsWeb
      ? 'web'
      : tizen
      ? 'tizen'
      : Platform.operatingSystem;

  /// A phone or a TV: short of memory, and with roots as old as itself.
  static bool get smallDevice => android || tizen;

  /// Set at start-up when the app runs on a TV.
  static bool tv = false;

  /// The system as the Discord bot names it (Go's GOOS): Dart says "macos"
  /// where Go says "darwin", and a Samsung TV is Linux to Go.
  static String get goos => switch (name) {
    'macos' => 'darwin',
    'tizen' => 'linux',
    final name => name,
  };
  static Map<String, String> get environment =>
      debugEnvironment ?? (kIsWeb ? const {} : Platform.environment);

  /// Set by tests so the developer's own desktop session (Hyprland, KDE,
  /// Wayland) does not change what the app draws.
  @visibleForTesting
  static Map<String, String>? debugEnvironment;

  /// A Linux window under X11, where the player draws its picture on the
  /// processor because it finds no graphics card to share.
  static bool get x11 =>
      linux &&
      (environment['GDK_BACKEND'] == 'x11' ||
          (environment['DISPLAY'] ?? '').isNotEmpty &&
              (environment['WAYLAND_DISPLAY'] ?? '').isEmpty);

  /// The short name of the local time zone, like "EET".
  static String get timeZoneName =>
      debugTimeZoneName ?? DateTime.now().timeZoneName;

  /// Set by tests so screens look the same in every time zone.
  @visibleForTesting
  static String? debugTimeZoneName;
  static String get pathSeparator => kIsWeb ? '/' : Platform.pathSeparator;
  static String get executable => kIsWeb ? '' : Platform.resolvedExecutable;
}
