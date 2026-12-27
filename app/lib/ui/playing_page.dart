import 'package:flutter/material.dart';

import '../data/models.dart';
import '../services.dart';
import 'open_book.dart';
import 'other_screen.dart';
import 'screen_controls.dart';

/// The controls of what plays on another screen and has no page of its own,
/// such as a file. That of a cast goes when the cast ends.
class PlayingPage extends StatefulWidget {
  const PlayingPage({
    super.key,
    required this.services,
    required this.isTV,
    this.onCast = true,
  });
  final AppServices services;
  final bool isTV;

  /// Off for what plays on an Otakase TV.
  final bool onCast;
  @override
  State<PlayingPage> createState() => _PlayingPageState();
}

class _PlayingPageState extends State<PlayingPage> {
  late final casting = widget.services.casting;

  @override
  void initState() {
    super.initState();
    if (widget.onCast) casting.addListener(ended);
  }

  @override
  void dispose() {
    casting.removeListener(ended);
    super.dispose();
  }

  void ended() {
    if (casting.value != null || !mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: WithOtherScreen(
      services: widget.services,
      plays: (screen) => (screen is OnCast) == widget.onCast,
      builder: (context, screen) {
        final (title, cover, episode) = switch (screen) {
          OnCast(:final cast) => (cast.fullTitle, cast.request?.cover ?? '', 0),
          OnTV(:final name, :final link, :final visible)
              when visible && link.starting == null =>
            (name, '${link.status['cover'] ?? ''}', namedEpisode(link.status)),
          OnTV(:final name) => (name, '', 0),
          null => ('', '', 0),
        };
        return OpenBookPage(
          services: widget.services,
          isTV: widget.isTV,
          backKey: const Key('playing-back'),
          title: title,
          cover: cover,
          banner: '',
          actions: const SizedBox.shrink(),
          playing: screen?.head(
            isTV: widget.isTV,
            episode: episode > 0 ? PlayingEpisode(episode, '') : null,
          ),
          sections: const [],
        );
      },
    ),
  );
}

/// The episode number worth naming for what plays on another screen, 0 for
/// none: a film, an anime film of one episode, or a series episode whose
/// title already carries its season and number.
int namedEpisode(Json status) {
  final ep = number(status['episode']);
  return ep <= 0 || status['kind'] == 'movie' || number(status['episodes']) == 1
      ? 0
      : ep;
}
