import 'dart:async';

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
// How large a picture is drawn is only in here on Android.
// ignore_for_file: implementation_imports
import 'package:media_kit_video/src/video_controller/android_video_controller/android_video_controller.dart';
import 'package:media_kit_video/src/video_controller/native_video_controller/native_video_controller.dart';

import '../host.dart';

/// How large the player draws its picture. The library draws it in the
/// video's own size and leaves the rest to the screen, so a filter that
/// makes it larger has nothing to draw on.
class PictureOutput {
  PictureOutput(this.player, this.controller);
  final Player player;
  final VideoController controller;
  static const _channel = MethodChannel('com.alexmercerind/media_kit_video');

  /// Whether the size is set from here, no longer by the library.
  bool taken = false;
  Size? _drawn;

  Future<void> draw(Size size) async {
    final output = await controller.platform.future;
    await _take(output);
    if (size == _drawn) return;
    _drawn = size;
    final width = size.width.round(), height = size.height.round();
    if (!Host.android) {
      return output.setSize(width: width, height: height);
    }
    await _channel.invokeMethod<void>('VideoOutputManager.SetSurfaceSize', {
      'handle': '${await player.handle}',
      'width': '$width',
      'height': '$height',
    });
  }

  /// The library puts the size back with every new picture. On Android that
  /// starts the picture again, which would never end.
  Future<void> _take(PlatformVideoController output) async {
    if (taken) return;
    taken = true;
    if (output is AndroidVideoController) {
      await output.videoParamsSubscription?.cancel();
      await output.lock.synchronized(() {});
    } else if (output is NativeVideoController) {
      await output.videoParamsSubscription?.cancel();
      await output.lock.synchronized(() {});
    }
  }
}
