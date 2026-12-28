import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../desktop/desktop_core.dart';
import 'components.dart';
import 'seal_controls.dart';
import 'player_notes.dart';
import '../words/words.dart';

/// One still picture of what plays, half as it came and half with sharper
/// lines, with a gold line between them to drag. Pops with true to keep the
/// sharper one, false to go without, null when left with Back.
class SharperCompare extends StatefulWidget {
  const SharperCompare({
    super.key,
    required this.picture,
    required this.shape,
    required this.prepare,
    required this.show,
    required this.on,
    required this.isTV,
  });

  /// The player's picture.
  final Widget picture;

  /// Its width over its height.
  final double shape;

  /// Puts the filter on and gives the picture without it; null when the
  /// player can't hand that out.
  final Future<Uint8List?> Function() prepare;

  /// Shows the player's picture with the filter or without it.
  final Future<void> Function(bool sharper) show;

  /// Whether it was on before.
  final bool on;

  /// Computers have the large layout too.
  final bool isTV;

  @override
  State<SharperCompare> createState() => _SharperCompareState();
}

class _SharperCompareState extends State<SharperCompare>
    with SingleTickerProviderStateMixin {
  late final sweep = AnimationController(
    vsync: this,
    duration: KageMotion.compare,
  );
  Uint8List? before;
  bool ready = false, close = false, held = false;

  /// Where the line is, from the left edge to the right one.
  double line = 1;
  Alignment spot = Alignment.center;

  @override
  void initState() {
    super.initState();
    sweep.addListener(
      () =>
          setState(() => line = 1 - KageMotion.move.transform(sweep.value) / 2),
    );
    unawaited(prepare());
  }

  Future<void> prepare() async {
    Uint8List? picture;
    try {
      picture = await widget.prepare();
    } catch (caught) {
      // Without the first picture, holding OK or a finger shows it instead.
      logCaught('player', caught);
    }
    if (!mounted) return;
    if (picture != null) await precacheImage(MemoryImage(picture), context);
    if (!mounted) return;
    setState(() {
      before = picture;
      ready = true;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => line = .5);
    } else {
      unawaited(sweep.forward());
    }
  }

  @override
  void dispose() {
    sweep.dispose();
    super.dispose();
  }

  void moveTo(double to) {
    sweep.stop();
    setState(() => line = to.clamp(0, 1));
  }

  KeyEventResult onKey(FocusNode node, KeyEvent event) {
    if (before == null || event is KeyUpEvent) return KeyEventResult.ignored;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -.02,
      LogicalKeyboardKey.arrowRight => .02,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    moveTo(line + step);
    return KeyEventResult.handled;
  }

  static String percent(double at) => '${(at.clamp(0, 1) * 100).round()}%';

  void hold(bool now) {
    if (before != null || !ready || held == now) return;
    setState(() => held = now);
    unawaited(widget.show(!now));
  }

  Widget zoomed(Widget child) => AnimatedScale(
    scale: close ? 2.5 : 1,
    alignment: spot,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KageMotion.slow,
    curve: KageMotion.enter,
    child: child,
  );

  Widget name(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: KageSpace.s3,
      vertical: KageSpace.s2,
    ),
    decoration: BoxDecoration(
      color: panel90,
      borderRadius: BorderRadius.circular(KageRadius.thumb),
    ),
    child: Text(
      text,
      style: uiStyle(context, weight: FontWeight.w600, color: color),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final picture = before;
    return Scaffold(
      // The bars beside the picture, as the player has them.
      backgroundColor: Colors.black,
      body: Focus(
        skipTraversal: true,
        onKeyEvent: onKey,
        child: LayoutBuilder(
          builder: (context, box) {
            final x = box.maxWidth * line;
            final fit = applyBoxFit(
              BoxFit.contain,
              Size(widget.shape, 1),
              box.biggest,
            ).destination;
            final bars = close
                ? EdgeInsets.zero
                : EdgeInsets.symmetric(
                    horizontal: (box.maxWidth - fit.width) / 2,
                    vertical: (box.maxHeight - fit.height) / 2,
                  );
            return Stack(
              fit: StackFit.expand,
              children: [
                Semantics(
                  slider: picture != null,
                  label: picture == null
                      ? tr('The sharper picture')
                      : tr('Line between before and sharper'),
                  value: picture == null ? null : percent(line),
                  increasedValue: picture == null ? null : percent(line + .1),
                  decreasedValue: picture == null ? null : percent(line - .1),
                  onIncrease: picture == null ? null : () => moveTo(line + .1),
                  onDecrease: picture == null ? null : () => moveTo(line - .1),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: picture == null
                        ? null
                        : (d) => moveTo(d.localPosition.dx / box.maxWidth),
                    onLongPressStart: (_) => hold(true),
                    onLongPressEnd: (_) => hold(false),
                    onTapUp: (d) => setState(() {
                      if (!close) {
                        spot = Alignment(
                          d.localPosition.dx / box.maxWidth * 2 - 1,
                          d.localPosition.dy / box.maxHeight * 2 - 1,
                        );
                      }
                      close = !close;
                    }),
                    child: ExcludeSemantics(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRect(child: zoomed(widget.picture)),
                          if (picture != null)
                            ClipRect(
                              clipper: _LeftOf(x),
                              child: zoomed(
                                Image.memory(
                                  picture,
                                  key: const Key('sharper-before'),
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.low,
                                  gaplessPlayback: true,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (picture != null) ...[
                  Positioned(
                    left: x - 2,
                    top: bars.top,
                    bottom: bars.bottom,
                    width: 4,
                    child: const IgnorePointer(
                      child: ColoredBox(color: subtitleGold),
                    ),
                  ),
                  Positioned(
                    left: x - 18,
                    top: box.maxHeight / 2 - 18,
                    child: const IgnorePointer(child: _Grip()),
                  ),
                ],
                if (!ready)
                  const Center(child: SealBusy())
                else
                  SafeArea(
                    minimum: bars + const EdgeInsets.all(KageSpace.s4),
                    child: Stack(
                      children: [
                        if (picture != null && x > 140 || held)
                          Align(
                            alignment: Alignment.topLeft,
                            child: name(tr('Before'), fgBright),
                          ),
                        if (x < box.maxWidth - 200 && !held)
                          Align(
                            alignment: Alignment.topRight,
                            child: name(tr('Sharper picture'), subtitleGold),
                          ),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: choices(context, picture != null),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget choices(BuildContext context, bool line) => Container(
    padding: const EdgeInsets.fromLTRB(
      KageSpace.s4,
      KageSpace.s2,
      KageSpace.s2,
      KageSpace.s2,
    ),
    decoration: BoxDecoration(
      color: panel,
      borderRadius: BorderRadius.circular(KageRadius.tile),
    ),
    child: Wrap(
      spacing: KageSpace.s3,
      runSpacing: KageSpace.s2,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          line
              ? isDesktop
                    ? tr('Click the picture to look closer')
                    : tr('Tap the picture to look closer')
              : tr('Hold the picture to see it as it was'),
          style: uiStyle(context, color: fgBright),
        ),
        AppButton(
          label: widget.on ? tr('Turn it off') : tr('Leave it'),
          variant: ButtonVariant.secondary,
          size: ButtonSize.sm,
          isTV: widget.isTV,
          onPressed: () => Navigator.pop(context, false),
        ),
        AppButton(
          label: widget.on ? tr('Keep it') : tr('Use it'),
          filled: true,
          autofocus: true,
          size: ButtonSize.sm,
          isTV: widget.isTV,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    ),
  );
}

class _LeftOf extends CustomClipper<Rect> {
  const _LeftOf(this.x);
  final double x;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, 0, x, size.height);
  @override
  bool shouldReclip(_LeftOf old) => old.x != x;
}

/// What a finger takes the line by.
class _Grip extends StatelessWidget {
  const _Grip();
  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: const BoxDecoration(
      color: subtitleGold,
      shape: BoxShape.circle,
    ),
    child: Icon(LucideIcons.moveHorizontal, size: 20, color: bgDeep),
  );
}

/// Says once that a small copy of something drawn can be sharper.
class SharperNote extends StatelessWidget {
  const SharperNote({
    super.key,
    required this.quality,
    required this.isTV,
    required this.onShow,
  });

  /// The copy's height in lines.
  final int quality;
  final bool isTV;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) => PlayerSideNote(
    key: const Key('sharper-note'),
    kanji: '鮮',
    text: tr('This copy is {quality}p. Its lines can be sharper.', {
      'quality': quality,
    }),
    button: tr('Show me'),
    onPressed: onShow,
    isTV: isTV,
  );
}
