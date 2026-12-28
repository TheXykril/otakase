import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'components.dart';
import 'gold_fire.dart';

/// Says that a tab can be held: a short line of molten gold on its top edge.
/// Under a finger the gold runs around the tab, and once it is closed the
/// hold counts. It stays closed while what the hold opened is [open].
class HoldSeam extends StatefulWidget {
  const HoldSeam({
    super.key,
    required this.open,
    this.quiet = false,
    required this.child,
  });
  final ValueListenable<bool> open;

  /// Leaves the gold away, where a hold does something else.
  final bool quiet;
  final Widget child;

  @override
  State<HoldSeam> createState() => _HoldSeamState();
}

class _HoldSeamState extends State<HoldSeam>
    with SingleTickerProviderStateMixin {
  // As long as the hold itself takes.
  late final run = AnimationController(
    vsync: this,
    duration: kLongPressTimeout,
    reverseDuration: KageMotion.slow,
  );
  Offset? from;

  @override
  void initState() {
    super.initState();
    widget.open.addListener(follow);
  }

  @override
  void didUpdateWidget(HoldSeam old) {
    super.didUpdateWidget(old);
    if (old.open == widget.open) return;
    old.open.removeListener(follow);
    widget.open.addListener(follow);
  }

  @override
  void dispose() {
    widget.open.removeListener(follow);
    run.dispose();
    super.dispose();
  }

  void follow() {
    if (widget.open.value) {
      run.value = 1;
    } else {
      back();
    }
  }

  void press(PointerDownEvent event) {
    from = event.position;
    if (!widget.quiet && !MediaQuery.disableAnimationsOf(context)) {
      run.forward();
    }
  }

  void move(PointerMoveEvent event) {
    // Too far for a hold, unless it already counted.
    if (from case final from?
        when (event.position - from).distance > kTouchSlop) {
      back();
    }
  }

  void back() {
    from = null;
    if (widget.open.value) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      run.value = 0;
    } else {
      run.reverse();
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: press,
    onPointerMove: move,
    onPointerUp: (_) => back(),
    onPointerCancel: (_) => back(),
    child: CustomPaint(
      foregroundPainter: widget.quiet ? null : _Seam(run),
      // The gold answers the finger here, so no ink spreads under it.
      child: Theme(
        data: Theme.of(context).copyWith(
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
        ),
        child: widget.child,
      ),
    ),
  );
}

class _Seam extends CustomPainter {
  _Seam(this.run) : super(repaint: run);
  final Animation<double> run;
  static const _width = 2.4, _rest = 34.0;

  @override
  void paint(Canvas canvas, Size size) {
    // Along the middle of the edge of the tile behind the chosen tab.
    final box = (Offset.zero & size).deflate(2 + _width / 2);
    final radius = math.min(KageRadius.navTile - _width / 2, box.height / 2);
    // One half, from the middle of the top to the middle of the bottom. The
    // other is its mirror, so the gold cannot lie off the middle.
    final half = Path()
      ..moveTo(box.center.dx, box.top)
      ..lineTo(box.right - radius, box.top)
      ..arcToPoint(
        Offset(box.right, box.top + radius),
        radius: Radius.circular(radius),
      )
      ..lineTo(box.right, box.bottom - radius)
      ..arcToPoint(
        Offset(box.right - radius, box.bottom),
        radius: Radius.circular(radius),
      )
      ..lineTo(box.center.dx, box.bottom);
    final way = half.computeMetrics().single;
    final right = way.extractPath(
      0,
      _rest / 2 + (way.length - _rest / 2) * run.value,
    );
    final left = right.transform(
      (Matrix4.identity()
            ..translateByDouble(size.width, 0, 0, 1)
            ..scaleByDouble(-1, 1, 1, 1))
          .storage,
    );
    final gold = Path()
      ..addPath(right, Offset.zero)
      ..addPath(left, Offset.zero);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawPath(
        gold,
        line
          ..strokeWidth = _width * 2
          ..color = sealGold.withValues(alpha: .35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawPath(
        gold,
        line
          ..strokeWidth = _width
          ..color = sealGold
          ..maskFilter = null
          ..shader = MoltenGold.shader(
            box,
            // It flows with the finger and stands still at rest.
            seconds: run.value,
            grain: 22,
          ),
      );
  }

  @override
  bool shouldRepaint(_Seam old) => old.run != run;
}
