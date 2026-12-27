import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../player/track_labels.dart';
import 'components.dart';
import 'play_controls.dart';
import '../words/words.dart';

/// The episode number worth naming for what the TV plays, 0 for none: a
/// film, an anime film of one episode, or a series episode whose title
/// already carries its season and number.
int remoteEpisode(Json status) {
  final ep = number(status['episode']);
  if (ep <= 0 || status['kind'] == 'movie' || number(status['episodes']) == 1) {
    return 0;
  }
  return ep;
}

/// Whether there are other episodes to pick from on the TV.
bool remoteHasEpisodes(Json status) =>
    status['room'] != true && number(status['episodes']) > 1;

/// What another screen plays, on a phone held upright: the cover, a scrubber
/// with the opening and ending marked, skip, volume, episodes and tracks.
class NowPlaying extends StatefulWidget {
  const NowPlaying({
    super.key,
    required this.status,
    required this.device,
    required this.send,
    required this.header,
    this.visible = true,
    this.idle,
    this.problem,
  });

  /// What plays there, as a TV tells it to a phone remote.
  final Json status;

  /// The name of the other screen.
  final String device;

  /// Asks the other screen for something a phone remote can ask for.
  final Future<void> Function(String action, {Json args}) send;

  /// The top of the page, a [NowPlayingBar].
  final Widget header;

  /// Whether the title may be shown here.
  final bool visible;

  /// Shown in place of the controls while nothing plays.
  final Widget? idle;
  final String? problem;

  @override
  State<NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<NowPlaying> {
  Future<void> send(String action, {Json args = const {}}) =>
      widget.send(action, args: args);

  Future<void> quality(Json status) async {
    final values = [
      for (final q in status['qualities'] as List? ?? const []) '$q',
    ];
    if (values.isEmpty) return;
    final chosen = await chooseQuality(
      (labels, selected) =>
          chooseValue(context, tr('Quality'), labels, selected: selected),
      values,
      '${status['quality'] ?? ''}',
    );
    if (chosen != null) await send('quality', args: {'value': chosen});
  }

  Future<void> episodes(Json status) async {
    final ep = await chooseValue(
      context,
      tr('Episode'),
      List.generate(
        number(status['episodes']).clamp(1, 10000),
        (i) => '${i + 1}',
      ),
      selected: '${number(status['episode'])}',
    );
    if (ep != null) await send('episode', args: {'episode': int.parse(ep)});
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status,
        visible = widget.visible,
        cover = visible ? '${status['cover'] ?? ''}' : '',
        duration = number(status['duration']).toDouble(),
        problem = widget.problem;
    return Scaffold(
      backgroundColor: bgDeep,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (cover.isNotEmpty)
            Opacity(
              opacity: .35,
              child: CoverImage(cover, width: 400, height: 800, wash: true),
            ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight - 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      widget.header,
                      if (widget.idle case final idle?)
                        idle
                      else ...[
                        const SizedBox(height: 20),
                        Center(child: art(cover, box.biggest)),
                        const SizedBox(height: 20),
                        Text(
                          visible
                              ? '${status['title'] ?? ''}'
                              : tr('Playing on {device}', {
                                  'device': widget.device,
                                }),
                          key: const Key('remote-title'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: uiStyle(
                            context,
                            size: 24,
                            weight: FontWeight.w700,
                            color: fgBright,
                          ),
                        ),
                        if (visible && remoteEpisode(status) > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              tr('EPISODE {episode}', {
                                'episode': remoteEpisode(status),
                              }),
                              style: mono.copyWith(letterSpacing: 1.2),
                            ),
                          ),
                        const SizedBox(height: 14),
                        TimeLine(
                          position: number(status['position']).toDouble(),
                          duration: duration,
                          playing: status['playing'] == true,
                          spans: [
                            for (final s
                                in status['spans'] as List? ?? const [])
                              if (s is Map)
                                (number(s['start']), number(s['end'])),
                          ],
                          onSeek: (to) => unawaited(
                            send('seek_to', args: {'position': to.round()}),
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: skipButton(status),
                          ),
                        ),
                        TransportRow(status: status, send: send),
                        const SizedBox(height: 18),
                        VolumeLine(
                          level: status['volume'] is num
                              ? number(status['volume'])
                              : null,
                          onChanged: (to) =>
                              unawaited(send('volume', args: {'volume': to})),
                        ),
                        const SizedBox(height: 18),
                        const Divider(color: line, height: 1),
                        const SizedBox(height: 12),
                        tools(status, visible),
                        queueList(status),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (problem != null)
            Positioned(
              left: 20,
              right: 20,
              top: MediaQuery.viewPaddingOf(context).top + 60,
              child: Center(child: problemChip(problem)),
            ),
        ],
      ),
    );
  }

  /// The cover, smaller on a low screen so that the rest of the page, about
  /// 570 high under a title of two lines, stays in sight.
  Widget art(String cover, Size room) {
    final height = math.min(
          (room.height - 570).clamp(160.0, 310.0),
          room.width * .79,
        ),
        width = height * 22 / 31;
    return ClipRRect(
      borderRadius: BorderRadius.circular(KageRadius.md),
      child: SizedBox(
        width: width,
        height: height,
        child: cover.isEmpty
            ? const ColoredBox(
                color: panelRaised,
                child: Icon(LucideIcons.tv, size: 48, color: muted),
              )
            : CoverImage(cover, width: width, height: height),
      ),
    );
  }

  Widget? skipButton(Json status) => status['skip'] is! String
      ? null
      : OutlinedButton.icon(
          key: const Key('remote-skip'),
          style: OutlinedButton.styleFrom(
            foregroundColor: fgBright,
            backgroundColor: bgDeep.withValues(alpha: .8),
            side: BorderSide(color: context.accent),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(KageRadius.button),
            ),
          ),
          onPressed: () => send('party_skip'),
          icon: const Icon(LucideIcons.fastForward),
          label: Text(
            '${status['skip']}',
            style: uiStyle(
              context,
              size: 14,
              weight: FontWeight.w600,
              color: fgBright,
            ),
          ),
        );

  /// A connection problem as one small line over the page, never pushing
  /// the controls down; a tap shows all of it.
  Widget problemChip(String problem) => Material(
    color: panel.withValues(alpha: .92),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(KageRadius.toast),
      side: const BorderSide(color: warn),
    ),
    child: Semantics(
      container: true,
      button: true,
      child: InkWell(
        key: const Key('remote-problem'),
        borderRadius: BorderRadius.circular(KageRadius.toast),
        onTap: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          placeNote(
            context,
            SnackBar(
              content: Text(problem),
              duration: const Duration(seconds: 6),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.wifiOff, size: 16, color: warn),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  problem,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: uiStyle(context, size: 13, color: fgBright),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// What the phone queued on the TV, in order, each with a way off.
  Widget queueList(Json status) {
    final queue = [
      for (final q in status['queue'] as List? ?? const [])
        if (q is Map) q,
    ];
    if (queue.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        key: const Key('remote-queue'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GroupHeading(
            tr('Up next on TV'),
            padding: const EdgeInsets.only(bottom: 6),
          ),
          for (final (i, q) in queue.indexed)
            Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text('${i + 1}', style: mono.copyWith(color: muted)),
                ),
                Expanded(
                  child: Text(
                    '${q['label'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: uiStyle(context, color: fgBright),
                  ),
                ),
                IconButton(
                  key: Key('remote-unqueue-$i'),
                  tooltip: tr('Remove from queue'),
                  icon: const Icon(LucideIcons.x, size: 18, color: muted),
                  onPressed: () => send('unqueue', args: {'id': q['id']}),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget tools(Json status, bool visible) {
    final subtitles = tracksOf(status, 'subtitles'),
        audio = tracksOf(status, 'audio'),
        qualities = status['qualities'] as List? ?? const [];
    final canEpisodes = visible && remoteHasEpisodes(status);
    // A film has no episodes to pick, so the tool is left out.
    final episodic =
        number(status['episodes']) > 1 ||
        status['kind'] != 'movie' && number(status['episodes']) == 0;
    Widget tool(String label, IconData icon, VoidCallback? tap) => Expanded(
      child: Semantics(
        button: true,
        enabled: tap != null,
        label: label,
        excludeSemantics: true,
        onTap: tap,
        child: InkWell(
          key: Key('remote-tool-$label'),
          borderRadius: BorderRadius.circular(KageRadius.md),
          onTap: tap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                Icon(icon, color: tap == null ? disabled : fg),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: uiStyle(
                    context,
                    size: 12,
                    color: tap == null ? disabled : muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Row(
      // A long word under one of them leaves the icons in line.
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (episodic)
          tool(
            tr('Episodes'),
            LucideIcons.list,
            canEpisodes ? () => episodes(status) : null,
          ),
        tool(
          tr('Subtitles'),
          LucideIcons.captions,
          subtitles.isEmpty
              ? null
              : () => pickTrack(
                  context,
                  title: tr('Subtitles'),
                  choices: subtitles,
                  action: 'subtitle',
                  send: send,
                ),
        ),
        tool(
          tr('Audio'),
          LucideIcons.audioLines,
          audio.length < 2
              ? null
              : () => pickTrack(
                  context,
                  title: tr('Audio'),
                  choices: audio,
                  action: 'audio',
                  send: send,
                ),
        ),
        tool(
          tr('Quality'),
          LucideIcons.gauge,
          qualities.length < 2 ? null : () => quality(status),
        ),
        tool(tr('Stop'), LucideIcons.square, () => send('stop')),
      ],
    );
  }
}

/// The top of [NowPlaying]: the way out, which screen it is about with a dot
/// that says whether it answers, and more.
class NowPlayingBar extends StatelessWidget {
  const NowPlayingBar({
    super.key,
    required this.leading,
    required this.icon,
    required this.device,
    required this.state,
    required this.good,
    required this.onMore,
  });
  final Widget leading;
  final IconData icon;
  final String device, state;
  final bool good;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      leading,
      Expanded(
        child: Center(
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
            decoration: BoxDecoration(
              color: panel.withValues(alpha: .85),
              borderRadius: BorderRadius.circular(KageRadius.toast),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: context.accent),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    device,
                    overflow: TextOverflow.ellipsis,
                    style: uiStyle(
                      context,
                      weight: FontWeight.w600,
                      color: fgBright,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: state,
                  child: Container(
                    key: const Key('remote-link-dot'),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: good ? ok : warn,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      IconButton(
        key: const Key('remote-menu'),
        tooltip: tr('More'),
        icon: const Icon(LucideIcons.ellipsis, color: fgBright),
        onPressed: onMore,
      ),
    ],
  );
}
