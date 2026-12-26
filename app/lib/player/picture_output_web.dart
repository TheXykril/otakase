import 'dart:ui';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class PictureOutput {
  PictureOutput(Player player, VideoController controller);
  bool get taken => false;
  Future<void> draw(Size size) async {}
}
