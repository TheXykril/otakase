import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../player/small_window.dart';
import 'components.dart';
import 'gold.dart';
import 'phone_player.dart';
import 'seal.dart';
import '../words/words.dart';

/// What lies over the video in its small window: how far it is, in gold, and
/// on a computer the [controls]. On a phone Android draws its own buttons.
class SmallPlayer extends StatelessWidget {
  const SmallPlayer({
    super.key,
    required this.position,
    required this.duration,
    this.loading = false,
    this.error = '',
    this.ended = false,
    this.controls,
  });
  final ValueListenable<Duration> position;
  final Duration duration;
  final bool loading;
  final String error;

  /// Nothing comes after this one.
  final bool ended;
  final Widget? controls;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (ended)
        const ColoredBox(
          color: bgDeep,
          child: Center(child: KanjiMark('完', size: 64)),
        )
      else if (error.isNotEmpty)
        ColoredBox(
          color: bgDeep90,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                error,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: roleStyle(context, TextRole.body, color: fgBright),
              ),
            ),
          ),
        )
      else if (loading)
        const Center(child: LoadingMark(size: 48)),
      ?controls,
      Align(
        alignment: Alignment.bottomCenter,
        child: ValueListenableBuilder(
          valueListenable: position,
          builder: (context, position, _) => GoldBar(
            ended
                ? 1
                : duration > Duration.zero
                ? position.inMilliseconds / duration.inMilliseconds
                : 0,
            height: 4,
            track: shade80,
          ),
        ),
      ),
    ],
  );
}

/// The small window's own controls on a computer. Dragging the picture moves
/// the window, a double click makes it big again.
class SmallControls extends StatelessWidget {
  const SmallControls({
    super.key,
    required this.shown,
    required this.title,
    required this.playing,
    required this.onBig,
    required this.onClose,
    this.onPlayPause,
    this.onSeekBy,
    this.offer,
  });
  final bool shown, playing;
  final String title;
  final VoidCallback onBig, onClose;

  /// Null while there is nothing to play or skip in.
  final VoidCallback? onPlayPause;
  final ValueChanged<int>? onSeekBy;

  /// The opening that can be skipped, or what comes next.
  final ({IconData icon, String label, VoidCallback onPressed})? offer;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (shown) ...const [
        ColoredBox(color: shade40),
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: 52,
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [shade80, shadeClear],
                ),
              ),
            ),
          ),
        ),
      ],
      // Below the buttons, which would wait for a second click otherwise.
      GestureDetector(
        key: const Key('small-window-drag'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onPanStart: (_) => unawaited(windowManager.startDragging()),
        onDoubleTap: onBig,
        // The system's menu can keep it on top where an app is not allowed to.
        onSecondaryTap: () => unawaited(windowManager.popUpWindowMenu()),
      ),
      if (shown) ...[
        Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: IgnorePointer(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: roleStyle(
                        context,
                        TextRole.meta,
                        color: fgBright,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                _Button(
                  key: const Key('small-window-big'),
                  icon: LucideIcons.maximize2,
                  tooltip: tr('Big window'),
                  onPressed: onBig,
                ),
                _Button(
                  key: const Key('small-window-close'),
                  icon: LucideIcons.x,
                  tooltip: tr('Close the video'),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
        ),
        if (onPlayPause != null)
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 20,
              children: [
                _Button(
                  icon: LucideIcons.rotateCcw,
                  tooltip: tr('Back 10 seconds'),
                  onPressed: onSeekBy == null ? null : () => onSeekBy!(-10),
                ),
                _Button(
                  key: const Key('small-window-play'),
                  icon: playing ? LucideIcons.pause : LucideIcons.play,
                  tooltip: playing ? tr('Pause') : trAs('control', 'Play'),
                  size: 40,
                  onPressed: onPlayPause,
                ),
                _Button(
                  icon: LucideIcons.rotateCw,
                  tooltip: tr('Forward 10 seconds'),
                  onPressed: onSeekBy == null ? null : () => onSeekBy!(10),
                ),
              ],
            ),
          ),
        if (offer case final offer?)
          Positioned(
            right: 10,
            bottom: 14,
            child: PlayerChip(
              icon: offer.icon,
              label: offer.label,
              isTV: false,
              onPressed: offer.onPressed,
            ),
          ),
      ],
    ],
  );
}

class _Button extends StatelessWidget {
  const _Button({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 22,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    iconSize: size,
    color: fgBright,
    hoverColor: panelRaised,
    focusColor: panelRaised,
    visualDensity: VisualDensity.compact,
    icon: Icon(icon),
  );
}

/// The app has no video to show in the phone's small window any more. Its
/// pages are not made for that size, so the seal stands there instead.
class SmallWindowCover extends StatelessWidget {
  const SmallWindowCover({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: smallWindow,
    child: child,
    builder: (context, small, child) => Stack(
      fit: StackFit.expand,
      children: [
        child!,
        if (small && !PhoneSmallWindow.instance.offered)
          const ColoredBox(
            color: bgDeep,
            child: Center(child: OtakaseSeal(size: 56)),
          ),
      ],
    ),
  );
}
