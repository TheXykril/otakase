// What the ruler's side is made of.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart' show errorMessage;
import '../data/watch_party.dart' show partyStartLabel;
import '../data/world.dart';
import 'components.dart';
import 'gold_fire.dart';

/// What the ruler's pages know of the world, and what they do to it.
class Reign extends ChangeNotifier {
  Reign(this.throne) {
    unawaited(ask(throne.look));
    // Apps come and go meanwhile.
    _watch = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!busy) unawaited(ask(throne.look, quiet: true));
    });
  }
  final Throne throne;
  WorldState? world;
  String? failure;
  bool busy = false;
  int _asked = 0;
  bool _over = false;
  late final Timer _watch;

  /// Whether the server did it. A [quiet] ask fails without a word.
  Future<bool> ask(
    Future<WorldState> Function() what, {
    bool quiet = false,
  }) async {
    if (!quiet) {
      busy = true;
      failure = null;
      notifyListeners();
    }
    final asked = ++_asked;
    try {
      final answer = await what();
      // A slow count must not undo what was sent after it.
      if (asked == _asked) world = answer;
      return true;
    } catch (e) {
      if (!quiet) failure = errorMessage(e);
      return false;
    } finally {
      if (!quiet) busy = false;
      if (!_over) notifyListeners();
    }
  }

  /// Forgets what went wrong on another page.
  void clear() {
    failure = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _over = true;
    _watch.cancel();
    super.dispose();
  }
}

/// When something that lasts [until] these milliseconds is over.
String untilLabel(int until) =>
    partyStartLabel(DateTime.fromMillisecondsSinceEpoch(until), DateTime.now());

/// Fills up while it is held and calls [onHeld] once full. Letting go or
/// sliding off empties it.
class HoldToFill extends StatefulWidget {
  const HoldToFill({
    super.key,
    required this.builder,
    required this.onHeld,
    this.canHold,
    this.focusable = false,
  });
  final Widget Function(BuildContext context, double filled, bool focused)
  builder;
  final VoidCallback onHeld;

  /// Asked as it is pressed.
  final bool Function()? canHold;

  /// Whether a held Enter key fills it too.
  final bool focusable;
  @override
  State<HoldToFill> createState() => _HoldToFillState();
}

class _HoldToFillState extends State<HoldToFill>
    with SingleTickerProviderStateMixin {
  late final filled = AnimationController(
    vsync: this,
    duration: KageMotion.hold,
    reverseDuration: KageMotion.slow,
    // It has to be held as long with reduced motion.
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(full);
  Offset pressed = Offset.zero;
  bool focused = false;

  void full(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    unawaited(HapticFeedback.heavyImpact());
    unawaited(filled.reverse());
    widget.onHeld();
  }

  void hold() {
    if (widget.canHold?.call() ?? true) unawaited(filled.forward());
  }

  void leave() {
    if (filled.status == AnimationStatus.forward) unawaited(filled.reverse());
  }

  KeyEventResult key(FocusNode _, KeyEvent event) {
    if (![
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.numpadEnter,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.select,
    ].contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) hold();
    if (event is KeyUpEvent) leave();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    filled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: widget.focusable,
    skipTraversal: !widget.focusable,
    onKeyEvent: widget.focusable ? key : null,
    onFocusChange: (value) {
      setState(() => focused = value);
      if (!value) leave();
    },
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        pressed = event.position;
        hold();
      },
      onPointerMove: (event) {
        if ((event.position - pressed).distance > 24) leave();
      },
      onPointerUp: (_) => leave(),
      onPointerCancel: (_) => leave(),
      child: AnimatedBuilder(
        animation: filled,
        builder: (context, _) =>
            widget.builder(context, filled.value, focused && FocusRings.show),
      ),
    ),
  );
}

/// What stands in every app now, and the way to take it back.
class StandsNow extends StatelessWidget {
  const StandsNow(
    this.what, {
    super.key,
    required this.where,
    required this.until,
    required this.isTV,
    required this.onTakeBack,
  });
  final String what, where;

  /// In milliseconds.
  final int until;
  final bool isTV;
  final VoidCallback? onTakeBack;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
    decoration: BoxDecoration(
      color: panel,
      borderRadius: BorderRadius.circular(KageRadius.tile),
      border: Border.all(color: line),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                what,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: uiStyle(context, weight: FontWeight.w600),
              ),
              Text(
                '$where until ${untilLabel(until)}',
                style: uiStyle(context, size: 14, color: muted),
              ),
            ],
          ),
        ),
        AppButton(
          key: const Key('ruler-take-back'),
          label: 'Take it back',
          variant: ButtonVariant.text,
          size: ButtonSize.sm,
          isTV: isTV,
          onPressed: onTakeBack,
        ),
      ],
    ),
  );
}

/// Gold flows into it while it is held.
class HoldButton extends StatelessWidget {
  const HoldButton({
    super.key,
    required this.label,
    required this.busyLabel,
    required this.isTV,
    required this.busy,
    required this.onHeld,
  });
  final String label, busyLabel;
  final bool isTV, busy;
  final VoidCallback? onHeld;

  @override
  Widget build(BuildContext context) {
    final on = onHeld != null;
    return Semantics(
      button: true,
      enabled: on,
      onLongPress: onHeld,
      child: HoldToFill(
        focusable: on,
        canHold: () => on,
        onHeld: () => onHeld?.call(),
        builder: (context, filled, focused) {
          Widget words(Color color) => Center(
            child: Text(
              busy
                  ? busyLabel
                  : filled > 0
                  ? 'Keep holding'
                  : label,
              textAlign: TextAlign.center,
              style: uiStyle(context, weight: FontWeight.w600, color: color),
            ),
          );
          return Container(
            constraints: BoxConstraints(
              minHeight: AppButton.heightOf(ButtonSize.md, isTV),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KageRadius.button),
              border: Border.all(
                color: focused
                    ? fgBright
                    : on
                    ? sealGold
                    : line,
                width: focused ? 2 : 1.5,
              ),
            ),
            decoration: BoxDecoration(
              color: bgDeep,
              borderRadius: BorderRadius.circular(KageRadius.button),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                words(on ? fgBright : muted),
                if (filled > 0)
                  Positioned.fill(
                    child: ClipRect(
                      clipper: _Filled(filled),
                      child: CustomPaint(
                        painter: _Gold(filled),
                        child: words(sealChar),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The left part of a box, [share] of it.
class _Filled extends CustomClipper<Rect> {
  const _Filled(this.share);
  final double share;
  @override
  Rect getClip(Size size) =>
      Offset.zero & Size(size.width * share, size.height);
  @override
  bool shouldReclip(_Filled old) => old.share != share;
}

class _Gold extends CustomPainter {
  const _Gold(this.share);
  final double share;
  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & Size(size.width * share, size.height);
    canvas.drawRect(
      box,
      Paint()
        ..shader = MoltenGold.shader(
          box,
          seconds: share * 1.1,
          grain: size.height,
          along: true,
        ),
    );
  }

  @override
  bool shouldRepaint(_Gold old) => old.share != share;
}

/// For how long apps that open later get it.
class StaysFor extends StatelessWidget {
  const StaysFor({
    super.key,
    required this.label,
    required this.hours,
    required this.isTV,
    required this.onChanged,
  });
  final String label;
  final int hours;
  final bool isTV;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: uiStyle(context, color: muted)),
      const SizedBox(height: KageSpace.s2),
      AppSegmented<int>(
        options: const [
          (1, '1 hour'),
          (24, '1 day'),
          (72, '3 days'),
          (168, '1 week'),
        ],
        selected: hours,
        isTV: isTV,
        expand: true,
        onChanged: onChanged,
      ),
    ],
  );
}
