import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../player/track_labels.dart';
import 'components.dart';
import 'skip_marker.dart';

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
/// The phone remote and the cast screen both are this page.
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
    this.state = '',
    this.art,
    this.offer,
    this.stop = 'Stop',
    this.onStop,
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

  /// What the other screen is busy with, such as "Buffering on Office TV", or
  /// something to know about this video.
  final String state;

  /// In place of the cover.
  final Widget? art;

  /// In place of the skip button and [state].
  final Widget? offer;

  /// What the stop button says, and what it does when that is not "stop".
  final String stop;
  final VoidCallback? onStop;
  @override
  State<NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<NowPlaying> {
  double? dragging, volume;

  /// Keeps the dragged spot until the other screen says so too.
  Timer? seekHold;

  Future<void> send(String action, {Json args = const {}}) =>
      widget.send(action, args: args);

  @override
  void dispose() {
    seekHold?.cancel();
    volumeHold?.cancel();
    super.dispose();
  }

  Future<void> pick(
    String title,
    List<Json> choices,
    String action,
    String Function(Json) value,
  ) async {
    if (choices.isEmpty) return;
    final chosen = await showModalBottomSheet<Json>(
      context: context,
      backgroundColor: panel,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Text(
                title,
                style: uiStyle(sheet, size: 20, weight: FontWeight.w700),
              ),
            ),
            for (final c in choices)
              ListTile(
                key: Key('remote-choice-${value(c)}'),
                title: Text('${c['label']}', style: uiStyle(sheet)),
                trailing: c['on'] == true
                    ? Icon(LucideIcons.check, color: context.accent)
                    : null,
                onTap: () => Navigator.pop(sheet, c),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) await send(action, args: {'id': value(chosen)});
  }

  Future<void> quality(Json status) async {
    final values = [
      for (final q in status['qualities'] as List? ?? const []) '$q',
    ];
    if (values.isEmpty) return;
    final chosen = await chooseQuality(
      (labels, selected) =>
          chooseValue(context, 'Quality', labels, selected: selected),
      values,
      '${status['quality'] ?? ''}',
    );
    if (chosen != null) await send('quality', args: {'value': chosen});
  }

  Future<void> episodes(Json status) async {
    final ep = await chooseValue(
      context,
      'Episode',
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
        position = dragging ?? number(status['position']).toDouble(),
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
                        Center(child: widget.art ?? art(cover, box.biggest)),
                        const SizedBox(height: 20),
                        Text(
                          visible
                              ? '${status['title'] ?? ''}'
                              : 'Playing on ${widget.device}',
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
                              'EPISODE ${remoteEpisode(status)}',
                              style: mono.copyWith(letterSpacing: 1.2),
                            ),
                          ),
                        const SizedBox(height: 14),
                        scrubber(status, duration, position),
                        Row(
                          children: [
                            Text(clock(position), style: mono),
                            const Spacer(),
                            Text(
                              '−${clock(math.max(0, duration - position))}',
                              style: mono,
                            ),
                          ],
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: widget.offer != null
                              ? Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: widget.offer,
                                )
                              : Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        widget.state,
                                        key: const Key('now-state'),
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: uiStyle(
                                          context,
                                          size: 14,
                                          color: muted,
                                        ),
                                      ),
                                    ),
                                    ?skipButton(status),
                                  ],
                                ),
                        ),
                        transport(status),
                        const SizedBox(height: 18),
                        volumeRow(status),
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
          const GroupHeading(
            'Up next on TV',
            padding: EdgeInsets.only(bottom: 6),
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
                  tooltip: 'Remove from queue',
                  icon: const Icon(LucideIcons.x, size: 18, color: muted),
                  onPressed: () => send('unqueue', args: {'id': q['id']}),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget scrubber(Json status, double duration, double position) {
    final spans = [
      for (final s in status['spans'] as List? ?? const [])
        if (s is Map) (number(s['start']), number(s['end'])),
    ];
    return SizedBox(
      height: 36,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          alignment: Alignment.center,
          children: [
            if (duration > 0)
              for (final (start, end) in spans)
                Positioned(
                  left: 12 + (box.maxWidth - 24) * (start / duration),
                  width: math.max(
                    2,
                    (box.maxWidth - 24) * ((end - start) / duration),
                  ),
                  top: 25,
                  height: 3,
                  child: const ColoredBox(color: fg),
                ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 5,
                activeTrackColor: context.accent,
                inactiveTrackColor: trackRest,
                thumbColor: fgBright,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                key: const Key('remote-scrubber'),
                semanticFormatterCallback: (v) =>
                    'Position ${clock(v)} of ${clock(duration)}',
                value: duration <= 0 ? 0 : position.clamp(0, duration),
                max: duration <= 0 ? 1 : duration,
                onChangeStart: (_) => seekHold?.cancel(),
                onChanged: duration <= 0
                    ? null
                    : (v) => setState(() => dragging = v),
                onChangeEnd: duration <= 0
                    ? null
                    : (v) {
                        unawaited(
                          send('seek_to', args: {'position': v.round()}),
                        );
                        seekHold?.cancel();
                        seekHold = Timer(const Duration(seconds: 1), () {
                          if (mounted) setState(() => dragging = null);
                        });
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget round(
    IconData icon,
    String tip,
    VoidCallback? tap, {
    double size = 52,
    Color fill = panel,
    Color color = fgBright,
    Key? key,
  }) => Semantics(
    button: true,
    enabled: tap != null,
    label: tip,
    excludeSemantics: true,
    onTap: tap,
    child: Tooltip(
      message: tip,
      excludeFromSemantics: true,
      child: Material(
        color: fill,
        shape: const CircleBorder(),
        child: InkWell(
          key: key,
          customBorder: const CircleBorder(),
          onTap: tap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              size: size * .42,
              color: tap == null ? disabled : color,
            ),
          ),
        ),
      ),
    ),
  );

  Widget transport(Json status) {
    final playing = status['playing'] == true;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        round(
          LucideIcons.skipBack,
          'Previous episode',
          status['can_previous'] == true ? () => send('previous') : null,
          fill: Colors.transparent,
          key: const Key('remote-previous'),
        ),
        round(
          LucideIcons.rewind,
          'Back 10 seconds',
          () => send('seek', args: {'seconds': -10}),
          key: const Key('remote-back'),
        ),
        round(
          playing ? LucideIcons.pause : LucideIcons.play,
          playing ? 'Pause' : 'Play',
          () => send(playing ? 'pause' : 'play'),
          size: 76,
          fill: context.accent,
          color: bgDeep,
          key: const Key('remote-play'),
        ),
        round(
          LucideIcons.fastForward,
          'Forward 10 seconds',
          () => send('seek', args: {'seconds': 10}),
          key: const Key('remote-forward'),
        ),
        round(
          LucideIcons.skipForward,
          'Next episode',
          status['can_next'] != false ? () => send('next') : null,
          fill: Colors.transparent,
          key: const Key('remote-next'),
        ),
      ],
    );
  }

  /// When the picked volume was sent. Some TVs walk there a step at a
  /// time, so the slider keeps the pick until the TV reaches it (or a few
  /// seconds pass) instead of jumping back to a level on the way.
  Timer? volumeHold;

  Widget volumeRow(Json status) {
    final known = status['volume'] is num;
    final reported = number(status['volume']).toDouble().clamp(0, 100);
    final picked = volume;
    if (volumeHold?.isActive == true &&
        picked != null &&
        (reported - picked).abs() <= 2) {
      volumeHold?.cancel();
      volume = null;
    }
    final level = volume ?? reported;
    return Row(
      children: [
        const Icon(LucideIcons.volume2, size: 18, color: muted),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: context.accent,
              inactiveTrackColor: trackRest,
              thumbColor: fgBright,
              overlayShape: SliderComponentShape.noOverlay,
            ),
            child: Slider(
              key: const Key('remote-volume'),
              semanticFormatterCallback: (v) => 'Volume ${v.round()}',
              value: level.toDouble(),
              max: 100,
              onChangeStart: (_) => volumeHold?.cancel(),
              onChanged: known ? (v) => setState(() => volume = v) : null,
              onChangeEnd: (v) {
                unawaited(send('volume', args: {'volume': v.round()}));
                volumeHold?.cancel();
                volumeHold = Timer(const Duration(seconds: 6), () {
                  if (mounted) setState(() => volume = null);
                });
              },
            ),
          ),
        ),
        SizedBox(
          width: 32,
          child: Text(
            known ? '${level.round()}' : '',
            textAlign: TextAlign.right,
            style: mono,
          ),
        ),
      ],
    );
  }

  Widget tools(Json status, bool visible) {
    List<Json> list(String key) => [
      for (final t in status[key] as List? ?? const [])
        if (t is Map) t.cast<String, dynamic>(),
    ];
    final subtitles = list('subtitles'), audio = list('audio');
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
            'Episodes',
            LucideIcons.list,
            canEpisodes ? () => episodes(status) : null,
          ),
        tool(
          'Subtitles',
          LucideIcons.captions,
          subtitles.isEmpty
              ? null
              : () => pick(
                  'Subtitles',
                  subtitles,
                  'subtitle',
                  (c) => '${c['id']}',
                ),
        ),
        tool(
          'Audio',
          LucideIcons.audioLines,
          audio.length < 2
              ? null
              : () => pick('Audio', audio, 'audio', (c) => '${c['id']}'),
        ),
        // A cast always plays the best one.
        if (status['qualities'] case final List qualities)
          tool(
            'Quality',
            LucideIcons.gauge,
            qualities.length < 2 ? null : () => quality(status),
          ),
        tool(
          widget.stop,
          LucideIcons.square,
          widget.onStop ?? () => send('stop'),
        ),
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
        tooltip: 'More',
        icon: const Icon(LucideIcons.ellipsis, color: fgBright),
        onPressed: onMore,
      ),
    ],
  );
}
