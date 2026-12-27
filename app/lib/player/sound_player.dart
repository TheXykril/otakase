import 'dart:math' as math;

import 'package:media_kit/media_kit.dart';

/// Plays the app's sounds on a computer, with the player it has for videos.
/// A sound rings on while the next one starts, so there are a few of them.
class SoundPlayer {
  static const _most = 3;
  final List<Player> _players = [];
  int _next = 0;

  Future<void> play(String file, double volume) async {
    final Player player;
    if (_players.length < _most) {
      _players.add(player = Player());
    } else {
      player = _players[_next++ % _most];
    }
    // mpv takes the cube of what it is given.
    await player.setVolume(100 * math.pow(volume, 1 / 3).toDouble());
    await player.open(Media('asset:///assets/sounds/$file.ogg'));
  }
}
