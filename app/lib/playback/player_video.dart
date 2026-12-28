import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../host.dart';
import 'tizen.dart';

/// A player: mpv, or the TV's own on a Samsung TV.
Player newPlayer(PlayerConfiguration configuration) => Player(
  configuration: configuration,
  platformPlayer: Host.tizen ? TizenPlayer(configuration: configuration) : null,
);

/// The picture of a [newPlayer].
class PlayerVideo {
  PlayerVideo(
    this._player, {
    required VideoControllerConfiguration configuration,
  }) : controller = Host.tizen
           ? null
           : VideoController(_player, configuration: configuration);
  final Player _player;

  /// What mpv draws on; null on a Samsung TV.
  final VideoController? controller;

  Widget view() => switch (controller) {
    final controller? => Video(
      controller: controller,
      controls: NoVideoControls,
    ),
    null => TizenPicture(_player.platform! as TizenPlayer),
  };
}
