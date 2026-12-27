import 'package:flutter/material.dart';

import '../services.dart';
import 'cast_controls.dart';
import 'open_book.dart';

/// The controls of a cast that has no page of its own, such as a file. The
/// page goes when the cast ends.
class PlayingPage extends StatefulWidget {
  const PlayingPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<PlayingPage> createState() => _PlayingPageState();
}

class _PlayingPageState extends State<PlayingPage> {
  late final casting = widget.services.casting;

  @override
  void initState() {
    super.initState();
    casting.addListener(ended);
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
    body: WithCast(
      services: widget.services,
      plays: (_) => true,
      builder: (context, cast) => OpenBookPage(
        services: widget.services,
        isTV: widget.isTV,
        backKey: const Key('playing-back'),
        title: cast?.fullTitle ?? '',
        cover: cast?.request?.cover ?? '',
        banner: '',
        actions: const SizedBox.shrink(),
        playing: cast == null ? null : castHead(cast, isTV: widget.isTV),
        sections: const [],
      ),
    ),
  );
}
