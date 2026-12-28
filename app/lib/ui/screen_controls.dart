// What the page of a show or film shows of another screen that plays it,
// the same for a cast device and an Otakase TV.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../core.dart' show errorMessage;
import '../data/models.dart';
import '../desktop/desktop_core.dart';
import 'community_page.dart' show communityMessage;
import 'components.dart';
import 'note_pile.dart' show largeText;
import 'other_screen.dart';
import 'play_controls.dart';
import 'screen_menu.dart';
import '../words/words.dart';

/// The gold name of the screen something plays on, over a [caption] such as
/// how much is left. Pressing it moves what plays to another screen.
class ScreenName extends StatefulWidget {
  const ScreenName({
    super.key,
    required this.screen,
    required this.icon,
    required this.name,
    required this.caption,
    this.movable = true,
    this.isTV = false,
  });
  final OtherScreen screen;
  final IconData icon;
  final String name;
  final Widget caption;

  /// Off for what no other screen can play.
  final bool movable;
  final bool isTV;
  @override
  State<ScreenName> createState() => _ScreenNameState();
}

class _ScreenNameState extends State<ScreenName> {
  final place = GlobalKey();

  Future<void> choose() async {
    final screen = widget.screen;
    final picked = await openScreenMenu(
      context,
      screen.services,
      under: place,
      selected: screen.target,
    );
    if (picked == null || !mounted) return;
    try {
      await screen.move(context, picked, isTV: widget.isTV);
    } catch (caught) {
      if (mounted) communityMessage(context, errorMessage(caught));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      FrameOutdent(
        child: FocusBox(
          key: const Key('playing-screen'),
          isTV: widget.isTV,
          radius: KageRadius.button,
          semanticHint: widget.movable ? tr('Move it to another screen') : null,
          onPressed: widget.movable ? () => unawaited(choose()) : null,
          child: ConstrainedBox(
            key: place,
            constraints: const BoxConstraints(minHeight: 38),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 20, color: sealGold),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    widget.name,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: uiStyle(
                      context,
                      weight: FontWeight.w600,
                      color: sealGold,
                      height: 1.25,
                    ),
                  ),
                ),
                if (widget.movable) ...[
                  const SizedBox(width: 4),
                  Icon(LucideIcons.chevronDown, size: 16, color: muted),
                ],
              ],
            ),
          ),
        ),
      ),
      widget.caption,
    ],
  );
}

/// The small line under the name of a screen.
class ScreenCaption extends StatelessWidget {
  const ScreenCaption(this.text, {super.key, this._color});
  final String text;
  final Color? _color;
  Color get color => _color ?? muted;

  @override
  Widget build(BuildContext context) => text.isEmpty
      ? const SizedBox.shrink()
      : Text(
          text,
          key: const Key('playing-left'),
          style: uiStyle(context, size: 15, color: color),
        );
}

/// "11 min left", empty when nothing is, and on a computer, where the time
/// line stands right under it and says so.
String minutesLeft(Duration left) => isDesktop || left <= Duration.zero
    ? ''
    : tr('{minutes} min left', {'minutes': math.max(1, left.inMinutes)});

/// The number and the name of the episode that plays.
class PlayingEpisode extends StatelessWidget {
  const PlayingEpisode(this.number, this.name, {super.key});
  final int number;

  /// Empty while it has none, or none to show yet.
  final String name;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: name.isEmpty
          ? [
              TextSpan(text: tr('Episode {number}', {'number': number})),
            ]
          : [
              TextSpan(
                text: '$number',
                style: TextStyle(
                  color: context.accentText,
                  fontWeight: FontWeight.w700,
                ),
              ),
              TextSpan(text: '  $name'),
            ],
    ),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: uiStyle(context, size: 18, color: fgBright, height: 1.3),
  );
}

/// Buttons in place of the controls, in line with the words above them.
class ButtonLine extends StatelessWidget {
  const ButtonLine(this.buttons, {super.key});
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) =>
      FrameOutdent(child: Wrap(spacing: 2, runSpacing: 2, children: buttons));
}

/// What the other screen is busy with, in place of the controls.
class ScreenBusy extends StatelessWidget {
  const ScreenBusy(this.text, this.buttons, {super.key});
  final String text;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 8),
      ExcludeSemantics(child: WorkingLine(label: text)),
      const SizedBox(height: 12),
      Semantics(
        liveRegion: true,
        child: Text(
          text,
          key: const Key('playing-status'),
          style: uiStyle(context),
        ),
      ),
      const SizedBox(height: 10),
      ButtonLine(buttons),
    ],
  );
}

/// The time line, the five round buttons, the volume and the [tools].
class ScreenControls extends StatelessWidget {
  const ScreenControls({
    super.key,
    required this.status,
    required this.position,
    required this.duration,
    required this.spans,
    required this.send,
    required this.tools,
    this.middle,
    this.note = '',
    this.isTV = false,
  });

  /// What plays there, in the words of the phone remote.
  final Json status;
  final ValueListenable<Duration> position;

  /// In seconds, as are the [spans] of the opening and the ending.
  final double duration;
  final List<(num, num)> spans;
  final SendControl send;

  /// The rows of buttons under the volume. They leave their icons out when
  /// asked for tight ones.
  final List<List<AppButton>> Function(bool tight) tools;

  /// Between the two times.
  final Widget? middle;

  /// A line under everything.
  final String note;
  final bool isTV;

  @override
  Widget build(BuildContext context) {
    final wide = isDesktop;
    final transport = TransportRow(
      status: status,
      send: send,
      tight: wide,
      isTV: isTV,
    );
    final volume = VolumeLine(
      level: status['volume'] is num ? number(status['volume']) : null,
      onChanged: (to) => unawaited(send('volume', args: {'volume': to})),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder(
          valueListenable: position,
          builder: (context, position, _) => TimeLine(
            position: position.inMilliseconds / 1000,
            duration: duration,
            playing: status['playing'] == true,
            spans: spans,
            onSeek: (to) =>
                unawaited(send('seek_to', args: {'position': to.round()})),
            middleHeight: 48,
            middle: middle,
          ),
        ),
        if (wide)
          FrameOutdent(
            child: Wrap(
              spacing: 17,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                transport,
                Container(
                  width: 207,
                  padding: const EdgeInsets.only(left: 7),
                  child: volume,
                ),
                Wrap(
                  spacing: 4,
                  runSpacing: 8,
                  children: [for (final row in tools(false)) ...row],
                ),
              ],
            ),
          )
        else ...[
          transport,
          const SizedBox(height: 14),
          volume,
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, box) {
              // The icons go where they leave no room for the words.
              final rows = tools(false);
              final tight = rows.any(
                (row) =>
                    row.fold(0, (sum, b) => sum + _width(context, b)) >
                    box.maxWidth + 2 * _frame,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final row in tight ? tools(true) : rows)
                    beside(context, row),
                ],
              );
            },
          ),
        ],
        if (note.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            note,
            key: const Key('playing-note'),
            style: uiStyle(context, size: 15, color: muted),
          ),
        ],
      ],
    );
  }

  /// The buttons side by side across the page, under each other for large
  /// text.
  Widget beside(BuildContext context, List<AppButton> buttons) =>
      largeText(context)
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: buttons,
        )
      : FrameOutdent(
          child: Row(
            children: [
              for (final button in buttons)
                Expanded(flex: _width(context, button), child: button),
            ],
          ),
        );

  /// How wide [button] is with its word in full, so that a row gives each
  /// one its share.
  int _width(BuildContext context, AppButton button) {
    final word = TextPainter(
      text: TextSpan(
        text: button.label,
        style: DefaultTextStyle.of(context).style
            .merge(uiStyle(context, weight: FontWeight.w600)),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = word.width + (button.icon == null ? 0 : 28) + 26;
    word.dispose();
    return (width + 2 * _frame).ceil();
  }

  /// The room a button keeps on each side for its focus ring.
  static const _frame = 7;
}

/// Subtitles and Audio, where there is something to pick from.
List<AppButton> trackButtons(
  BuildContext context,
  Json status,
  SendControl send, {
  required bool tight,
  required bool isTV,
}) => [
  for (final (key, action, label, icon, least) in [
    ('subtitles', 'subtitle', tr('Subtitles'), LucideIcons.captions, 1),
    ('audio', 'audio', tr('Audio'), LucideIcons.audioLines, 2),
  ])
    if (tracksOf(status, key) case final choices when choices.length >= least)
      AppButton(
        key: Key('playing-$key'),
        label: label,
        icon: tight ? null : icon,
        size: ButtonSize.sm,
        isTV: isTV,
        onPressed: () => unawaited(
          pickTrack(
            context,
            title: label,
            choices: choices,
            action: action,
            send: send,
          ),
        ),
      ),
];
