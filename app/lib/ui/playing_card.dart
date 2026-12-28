import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/tv_remote.dart';
import '../player/cast_session.dart';
import '../services.dart';
import '../words/words.dart';
import 'components.dart';
import 'gold.dart';
import 'note_pile.dart';
import 'play.dart';
import 'playing_page.dart' show namedEpisode;
import 'tv_controls.dart';
import 'tv_page.dart';

/// The card of what plays on another screen: its cover, where it plays, how
/// far it is, and one button to pause it.
class PlayingCard extends StatelessWidget {
  const PlayingCard({
    super.key,
    required this.cover,
    required this.title,
    required this.episode,
    required this.caption,
    required this.playing,
    required this.progress,
    required this.onToggle,
    required this.onPressed,
    this._captionColor,
    this.icon = LucideIcons.tv,
  });
  final String cover, title, caption;

  /// 0 for a film.
  final int episode;
  final Color? _captionColor;
  Color get captionColor => _captionColor ?? sealGold;
  final IconData icon;
  final bool playing;

  /// From 0 to 1, null while nobody knows.
  final double? progress;

  /// Null while there is nothing to pause yet.
  final VoidCallback? onToggle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => PileCard(
    band: PileCover(cover, icon: icon),
    title: title,
    tail: episode > 0 ? episodeTail(context, episode) : '',
    icon: icon,
    caption: caption,
    captionColor: captionColor,
    trailing: IconButton.filled(
      key: const Key('remote-mini-play'),
      style: IconButton.styleFrom(
        backgroundColor: context.accent,
        foregroundColor: bgDeep,
        disabledBackgroundColor: line,
        disabledForegroundColor: muted,
        fixedSize: const Size.square(48),
        shape: const CircleBorder(),
      ),
      tooltip: playing ? tr('Pause') : trAs('control', 'Play'),
      icon: Icon(playing ? LucideIcons.pause : LucideIcons.play),
      onPressed: onToggle,
    ),
    progress: switch (progress) {
      final progress? => GoldBar(
        progress,
        height: 4,
        track: trackRest,
        burning: playing,
      ),
      null => null,
    },
    onPressed: onPressed,
  );
}

/// The card of a cast. It leads back to the page with its controls.
class CastCard extends StatelessWidget {
  const CastCard({
    super.key,
    required this.services,
    required this.cast,
    required this.isTV,
  });
  final AppServices services;
  final CastSession cast;
  final bool isTV;

  String get caption {
    final seconds = cast.upcoming.seconds.value;
    return cast.problem.isNotEmpty
        ? cast.problem
        : cast.busy && cast.status.isNotEmpty
        ? cast.status
        : cast.upcoming.showing && !cast.asksBeforeNext
        ? trn(seconds, 'Next one in {n} second', 'Next one in {n} seconds')
        : cast.device.screenName;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      cast,
      cast.positionValue,
      cast.upcoming.seconds,
    ]),
    builder: (context, _) {
      final status = cast.basicStatus(playing: cast.playing, volume: 0);
      final length = cast.duration.inMilliseconds;
      return PlayingCard(
        key: const Key('cast-card'),
        cover: '${status['cover'] ?? ''}',
        title: '${status['title'] ?? ''}',
        episode: namedEpisode(status),
        caption: caption,
        captionColor: cast.problem.isEmpty ? sealGold : warn,
        icon: cast.device.screenIcon,
        playing: cast.playing && !cast.busy && cast.problem.isEmpty,
        progress: length > 0 ? cast.position.inMilliseconds / length : null,
        onToggle: cast.busy || cast.problem.isNotEmpty
            ? null
            : () => unawaited(
                cast.upcoming.showing ? cast.next() : cast.control('toggle'),
              ),
        onPressed: () => unawaited(openPlaying(context, services, isTV: isTV)),
      );
    },
  );
}

/// The card above the phone's tabs while a TV this phone controls plays
/// something: art, title, connection and play/pause. Tap opens the TV's page.
class TVCard extends StatefulWidget {
  const TVCard({super.key, required this.services, required this.link});
  final AppServices services;
  final RemoteLink link;

  @override
  State<TVCard> createState() => _TVCardState();
}

class _TVCardState extends State<TVCard> {
  /// What played last, which stays on the card while it goes away.
  Json last = const {};

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.link,
    builder: (context, _) {
      final link = widget.link;
      if (link.status['has_player'] == true) last = link.status;
      final status = last,
          visible = remoteVisible(widget.services, status),
          episode = namedEpisode(status),
          duration = number(status['duration']),
          playing = status['playing'] == true,
          near = link.live && !link.away;
      return PlayingCard(
        key: const Key('remote-mini-bar'),
        cover: visible ? '${status['cover'] ?? ''}' : '',
        title: visible ? '${status['title'] ?? ''}' : tr('Playing'),
        episode: visible ? episode : 0,
        caption: near
            ? link.tv.name
            : '${link.tv.name} · ${remoteStateText(link)}',
        captionColor: near ? sealGold : warn,
        playing: playing,
        progress: duration > 0 ? number(status['position']) / duration : null,
        onToggle: () => unawaited(
          link.send(playing ? 'pause' : 'play').catchError((Object _) {}),
        ),
        onPressed: () => Navigator.push(
          context,
          OtakaseRoute<void>(builder: (_) => TVPage(services: widget.services)),
        ),
      );
    },
  );
}
