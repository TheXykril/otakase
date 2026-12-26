import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../host.dart';

/// Whether the video is in its small window: over other apps on a phone, on
/// top of the other windows on a computer.
final smallWindow = ValueNotifier(false);

/// What Android needs to know before the app is left: whether the video may
/// go on in the small window, and what the window looks like.
@immutable
class SmallWindowOffer {
  const SmallWindowOffer({
    required this.leaving,
    required this.playing,
    required this.next,
    required this.width,
    required this.height,
    required this.picture,
  });

  /// Leaving the app opens the window by itself.
  final bool leaving;
  final bool playing;

  /// The last button plays what comes next instead of skipping ahead.
  final bool next;
  final int width, height;

  /// Where the picture is on the screen, in pixels. The window grows out of
  /// it.
  final Rect picture;

  Map<String, Object> toMap() => {
    'leaving': leaving,
    'playing': playing,
    'next': next,
    'width': width,
    'height': height,
    'picture': [
      picture.left.round(),
      picture.top.round(),
      picture.right.round(),
      picture.bottom.round(),
    ],
  };

  @override
  bool operator ==(Object other) =>
      other is SmallWindowOffer &&
      other.leaving == leaving &&
      other.playing == playing &&
      other.next == next &&
      other.width == width &&
      other.height == height &&
      other.picture == picture;

  @override
  int get hashCode =>
      Object.hash(leaving, playing, next, width, height, picture);
}

/// Android's picture in picture. The player that is open offers its video;
/// without one there is no small window.
class PhoneSmallWindow {
  PhoneSmallWindow._();
  static final instance = PhoneSmallWindow._();

  static const _channel = MethodChannel('otakase/small_window');

  /// Tests stand in for an Android phone.
  @visibleForTesting
  static bool? debugPhone;
  static bool get _phone => debugPhone ?? (Host.android && !Host.tv);

  Object? _player;
  void Function(String button)? _press;
  SmallWindowOffer? _offer;

  /// Whether this phone has a small window. Some makers leave it out.
  bool supported = false;
  Future<void>? _asked;

  /// Whether a player has its video there or could move it there.
  bool get offered => _offer != null;

  /// Listens to the phone and asks whether it has the window.
  Future<void> start() => _asked ??= _start();

  Future<void> _start() async {
    if (!_phone) return;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'button':
          _press?.call('${call.arguments}');
        case 'changed':
          smallWindow.value = call.arguments == true;
      }
    });
    supported = await _call<bool>('supported') ?? false;
  }

  /// [player] has a video for the window, whose buttons go to [press].
  void offer(
    Object player,
    SmallWindowOffer offer,
    void Function(String button) press,
  ) {
    if (!supported) return;
    _player = player;
    _press = press;
    if (offer == _offer) return;
    _offer = offer;
    unawaited(_call<void>('offer', offer.toMap()));
  }

  /// [player] closed or has nothing to show there now.
  void withdraw(Object player) {
    if (!identical(player, _player)) return;
    _player = null;
    _press = null;
    _offer = null;
    unawaited(_call<void>('offer'));
  }

  /// Moves the video there now. False when Android refused, such as when the
  /// window was turned off in its settings.
  Future<bool> enter() async => supported && await _call<bool>('enter') == true;

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (caught) {
      logCaught('small window', caught);
      return null;
    }
  }

  @visibleForTesting
  void debugReset() {
    _asked = null;
    _player = _press = _offer = null;
    supported = false;
    smallWindow.value = false;
  }
}
