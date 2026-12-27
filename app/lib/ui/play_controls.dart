// The controls of something that plays on another screen, shared by the page
// of a cast and the phone remote. They take what plays in the words of the
// remote, see [ScreenControls.status].
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/models.dart';
import 'components.dart';
import 'gold.dart';
import 'skip_marker.dart';
import '../words/words.dart';

typedef SendControl = Future<void> Function(String action, {Json args});

/// Opens a list of [choices], each with an id, a label and whether it is on,
/// and sends the picked one as [action].
Future<void> pickTrack(
  BuildContext context, {
  required String title,
  required List<Json> choices,
  required String action,
  required SendControl send,
}) async {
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
              key: Key('remote-choice-${c['id']}'),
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
  if (chosen != null) await send(action, args: {'id': '${chosen['id']}'});
}

/// The tracks listed under [key] in [status].
List<Json> tracksOf(Json status, String key) => [
  for (final t in status[key] as List? ?? const [])
    if (t is Map) t.cast<String, dynamic>(),
];

/// A track as wide as its slider, so that it ends in line with the rest of
/// the page; the knob stands half over at either end.
class _WideTrack extends RoundedRectSliderTrackShape {
  const _WideTrack();
  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final height = sliderTheme.trackHeight!;
    return Rect.fromLTWH(
      offset.dx,
      offset.dy + (parentBox.size.height - height) / 2,
      parentBox.size.width,
      height,
    );
  }
}

/// Where it is, in liquid gold, with the opening and ending marked under the
/// line and the time gone and left at its ends.
class TimeLine extends StatefulWidget {
  const TimeLine({
    super.key,
    required this.position,
    required this.duration,
    required this.playing,
    required this.onSeek,
    this.spans = const [],
    this.middle,
    this.middleHeight = 0,
  });

  /// In seconds.
  final double position, duration;
  final bool playing;
  final ValueChanged<double> onSeek;
  final List<(num, num)> spans;

  /// Between the two times, such as the button that skips the opening.
  final Widget? middle;

  /// The room kept for it, so that nothing below moves when it comes.
  final double middleHeight;
  @override
  State<TimeLine> createState() => _TimeLineState();
}

class _TimeLineState extends State<TimeLine> {
  double? dragging;

  /// Keeps the dragged spot until the other screen says so too.
  Timer? hold;

  @override
  void dispose() {
    hold?.cancel();
    super.dispose();
  }

  void sought(double to) {
    widget.onSeek(to);
    hold?.cancel();
    hold = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => dragging = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final length = widget.duration, known = length > 0;
    final at = (dragging ?? widget.position).clamp(0.0, known ? length : 0.0);
    return Column(
      children: [
        SizedBox(
          height: 36,
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              alignment: Alignment.center,
              children: [
                if (known)
                  for (final (start, end) in widget.spans)
                    Positioned(
                      left: box.maxWidth * (start / length),
                      width: math.max(2, box.maxWidth * (end - start) / length),
                      top: 25,
                      height: 3,
                      child: const ColoredBox(color: fg),
                    ),
                GoldBar(
                  known ? at / length : 0,
                  height: 4,
                  round: 2,
                  track: trackRest,
                  burning: widget.playing,
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    trackShape: const _WideTrack(),
                    activeTrackColor: Colors.transparent,
                    inactiveTrackColor: Colors.transparent,
                    disabledActiveTrackColor: Colors.transparent,
                    disabledInactiveTrackColor: Colors.transparent,
                    thumbColor: fgBright,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7,
                      disabledThumbRadius: 0,
                    ),
                    overlayShape: SliderComponentShape.noOverlay,
                  ),
                  child: Slider(
                    key: const Key('remote-scrubber'),
                    semanticFormatterCallback: (v) => tr(
                      'Position {clock} of {total}',
                      {'clock': clock(v), 'total': clock(length)},
                    ),
                    value: at,
                    max: known ? length : 1,
                    onChangeStart: (_) => hold?.cancel(),
                    onChanged: known
                        ? (v) => setState(() => dragging = v)
                        : null,
                    onChangeEnd: known ? sought : null,
                  ),
                ),
              ],
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(clock(at), style: mono),
            Expanded(
              child: Container(
                constraints: BoxConstraints(minHeight: widget.middleHeight),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.topCenter,
                child: widget.middle,
              ),
            ),
            Text('−${clock(math.max(0, length - at))}', style: mono),
          ],
        ),
      ],
    );
  }
}

/// How loud the other screen is.
class VolumeLine extends StatefulWidget {
  const VolumeLine({super.key, required this.level, required this.onChanged});

  /// From 0 to 100, null while the other screen does not say.
  final num? level;
  final ValueChanged<int> onChanged;
  @override
  State<VolumeLine> createState() => _VolumeLineState();
}

class _VolumeLineState extends State<VolumeLine> {
  double? picked;

  /// Some TVs walk to the picked volume a step at a time, so the line keeps
  /// the pick until the TV reaches it, or a few seconds pass, instead of
  /// jumping back to a level on the way.
  Timer? hold;

  @override
  void dispose() {
    hold?.cancel();
    super.dispose();
  }

  void changed(double to) {
    widget.onChanged(to.round());
    hold?.cancel();
    hold = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => picked = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final known = widget.level != null;
    final told = (widget.level ?? 0).toDouble().clamp(0.0, 100.0);
    if (hold?.isActive == true &&
        picked != null &&
        (told - picked!).abs() <= 2) {
      hold?.cancel();
      picked = null;
    }
    final level = picked ?? told;
    return Row(
      children: [
        const Icon(LucideIcons.volume2, size: 20, color: muted),
        const SizedBox(width: 12),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              trackShape: const _WideTrack(),
              activeTrackColor: fgBright,
              inactiveTrackColor: trackRest,
              thumbColor: fgBright,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: SliderComponentShape.noOverlay,
            ),
            child: Slider(
              key: const Key('remote-volume'),
              semanticFormatterCallback: (v) =>
                  tr('Volume {volume}', {'volume': v.round()}),
              value: level,
              max: 100,
              onChangeStart: (_) => hold?.cancel(),
              onChanged: known ? (v) => setState(() => picked = v) : null,
              onChangeEnd: changed,
            ),
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            known ? '${level.round()}' : '',
            textAlign: TextAlign.right,
            style: mono,
          ),
        ),
      ],
    );
  }
}

/// Before and after, back and forward, and the one red button between them.
class TransportRow extends StatelessWidget {
  const TransportRow({
    super.key,
    required this.status,
    required this.send,
    this.tight = false,
    this.isTV = false,
  });
  final Json status;
  final SendControl send;

  /// Smaller and close together, in line with other controls.
  final bool tight;
  final bool isTV;

  @override
  Widget build(BuildContext context) {
    final playing = status['playing'] == true;
    final small = tight ? 48.0 : 52.0, icon = tight ? 22.0 : 26.0;
    // All five fit beside each other on a narrow phone.
    final gap = tight ? 5.0 : 1.0;
    return Row(
      mainAxisSize: tight ? MainAxisSize.min : MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        RoundButton(
          key: const Key('remote-previous'),
          icon: LucideIcons.skipBack,
          label: tr('Previous episode'),
          size: small,
          iconSize: icon - 2,
          isTV: isTV,
          frameGap: gap,
          onPressed: status['can_previous'] == true
              ? () => send('previous')
              : null,
        ),
        RoundButton(
          key: const Key('remote-back'),
          icon: LucideIcons.rewind,
          label: tr('Back 10 seconds'),
          size: small,
          iconSize: icon,
          isTV: isTV,
          frameGap: gap,
          onPressed: () => send('seek', args: {'seconds': -10}),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: tight ? 8 : 0),
          child: RoundButton(
            key: const Key('remote-play'),
            icon: playing ? LucideIcons.pause : LucideIcons.play,
            label: playing ? tr('Pause') : trAs('control', 'Play'),
            size: tight ? 56 : 72,
            iconSize: tight ? 24 : 30,
            fill: context.accent,
            color: bgDeep,
            isTV: isTV,
            frameGap: gap,
            onPressed: () => send(playing ? 'pause' : 'play'),
          ),
        ),
        RoundButton(
          key: const Key('remote-forward'),
          icon: LucideIcons.fastForward,
          label: tr('Forward 10 seconds'),
          size: small,
          iconSize: icon,
          isTV: isTV,
          frameGap: gap,
          onPressed: () => send('seek', args: {'seconds': 10}),
        ),
        RoundButton(
          key: const Key('remote-next'),
          icon: LucideIcons.skipForward,
          label: tr('Next episode'),
          size: small,
          iconSize: icon - 2,
          isTV: isTV,
          frameGap: gap,
          onPressed: status['can_next'] != false ? () => send('next') : null,
        ),
      ],
    );
  }
}

/// A round button that shows only [icon]; [label] is its tooltip and spoken
/// name.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.size = 52,
    this.iconSize = 24,
    this.fill = Colors.transparent,
    this.color = fgBright,
    this.isTV = false,
    this.frameGap = 5,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final double size, iconSize, frameGap;
  final Color fill, color;
  final bool isTV;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: FocusBox(
      isTV: isTV,
      radius: KageRadius.full,
      frameGap: frameGap,
      onPressed: onPressed,
      semanticLabel: label,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
        child: Icon(
          icon,
          size: iconSize,
          color: onPressed == null ? disabled : color,
        ),
      ),
    ),
  );
}
