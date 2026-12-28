// Toggles, sliders, check marks and the loading mark: small seals and strokes
// of a brush.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../words/words.dart';
import 'looks.dart';
import 'tokens.dart';

final _marks = <(String, double, Color), TextPainter>{};

/// One [kanji] in the letters of a seal, set once for each size.
void _paintKanji(
  Canvas canvas,
  Offset middle,
  String kanji,
  double size,
  Color ink,
) {
  final mark = _marks[(kanji, size, ink)] ??= TextPainter(
    text: TextSpan(
      text: kanji,
      style: TextStyle(
        fontFamily: 'NotoSerifJP',
        fontWeight: FontWeight.w900,
        fontSize: size,
        height: 1,
        color: ink,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  mark.paint(canvas, middle - Offset(mark.width / 2, mark.height / 2));
}

void _paintSeal(
  Canvas canvas,
  Offset middle,
  double side,
  Color fill, {
  Color? ink,
  String kanji = '任',
}) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: middle, width: side, height: side),
      Radius.circular(side * .16),
    ),
    Paint()..color = fill,
  );
  // The light colours of some looks need a dark mark.
  ink ??= fill.computeLuminance() > .3 ? bgDeep : fgBright;
  _paintKanji(canvas, middle, kanji, side * .68, ink);
}

/// On or off, as on Japanese switches: the seal slides off 入, on, or 切, off.
/// The row it stands in is what gets pressed.
class SealSwitch extends StatelessWidget {
  const SealSwitch({
    super.key,
    required this.value,
    this.enabled = true,
    this.large = false,
  });
  final bool value, enabled;

  /// For a TV across the room.
  final bool large;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: enabled ? 1 : .4,
    child: TweenAnimationBuilder(
      tween: Tween(end: value ? 1.0 : 0.0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : KageMotion.base,
      curve: KageMotion.enter,
      builder: (context, on, _) => CustomPaint(
        size: large ? const Size(67, 36) : const Size(56, 30),
        painter: _SwitchPainter(on, context.accent, context.accentText),
      ),
    ),
  );
}

class _SwitchPainter extends CustomPainter {
  const _SwitchPainter(this.on, this.accent, this.accentText);
  final double on;
  final Color accent, accentText;

  @override
  void paint(Canvas canvas, Size size) {
    final high = size.height, side = high * .8, y = high / 2;
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(high * .2),
    );
    canvas
      ..drawRRect(box, Paint()..color = bgDeep)
      ..drawRRect(
        box.deflate(.75),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Color.lerp(lineStrong, accent.withValues(alpha: .7), on)!,
      );
    final from = high / 2, to = size.width - high / 2;
    if (on > 0) {
      _paintKanji(
        canvas,
        Offset(from, y),
        '入',
        high * .5,
        accentText.withValues(alpha: on),
      );
    }
    if (on < 1) {
      _paintKanji(
        canvas,
        Offset(to, y),
        '切',
        high * .5,
        muted.withValues(alpha: 1 - on),
      );
    }
    final light = accent.computeLuminance() > .3;
    _paintSeal(
      canvas,
      Offset(from + (to - from) * on, y),
      side,
      Color.lerp(trackRest, accent, on)!,
      ink: Color.lerp(muted, light ? bgDeep : fgBright, on),
    );
  }

  @override
  bool shouldRepaint(_SwitchPainter old) =>
      old.on != on || old.accent != accent;
}

/// One stroke of a brush that gets thicker, for how loud something is.
class BrushTrack extends SliderTrackShape {
  const BrushTrack({this.inset = 0});

  /// Room at either end.
  final double inset;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) => Rect.fromCenter(
    center: offset + parentBox.size.center(Offset.zero),
    width: math.max(0, parentBox.size.width - inset * 2),
    height: 14,
  );

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final at = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    final canvas = context.canvas, y = at.center.dy, wide = at.width;
    final stroke = Path()
      ..moveTo(at.left, y + 1)
      ..cubicTo(
        at.left + wide * .2,
        y - 2,
        at.right - wide * .25,
        y - 4,
        at.right - 4,
        y - 7,
      )
      ..quadraticBezierTo(at.right + 3, y - 1, at.right - 2, y + 6)
      ..cubicTo(
        at.right - wide * .3,
        y + 3,
        at.left + wide * .2,
        y + 3,
        at.left,
        y + 1,
      )
      ..close();
    canvas.drawPath(stroke, Paint()..color = sliderTheme.inactiveTrackColor!);
    if (!isEnabled) return;
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(at.left, at.top - 2, thumbCenter.dx, at.bottom + 2),
      )
      ..drawPath(stroke, Paint()..color = sliderTheme.activeTrackColor!)
      ..restore();
  }
}

/// The seal at the end of a slider's line.
class SealThumb extends SliderComponentShape {
  const SealThumb({this.side = 22});
  final double side;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size.square(side);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    if (enableAnimation.value == 0) return;
    final canvas = context.canvas, held = 1 + .12 * activationAnimation.value;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(held);
    _paintSeal(canvas, Offset.zero, side, sliderTheme.thumbColor!);
    canvas.restore();
  }
}

/// What is chosen, stamped. An [empty] one stands where it can be.
class SealCheck extends StatelessWidget {
  const SealCheck({super.key, this.size = 22, this.empty = false});
  final double size;
  final bool empty;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _CheckPainter(context.accent, empty),
  );
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.accent, this.empty);
  final Color accent;
  final bool empty;

  @override
  void paint(Canvas canvas, Size size) {
    if (!empty) {
      _paintSeal(
        canvas,
        size.center(Offset.zero),
        size.width,
        accent,
        kanji: '済',
      );
      return;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(.75),
        Radius.circular(size.width * .16),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = lineStrong,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.accent != accent || old.empty != empty;
}

/// Something is loading: a ring drawn with a brush goes round.
class SealBusy extends StatefulWidget {
  const SealBusy({super.key, this.size = 40});
  final double size;

  @override
  State<SealBusy> createState() => _SealBusyState();
}

class _SealBusyState extends State<SealBusy>
    with SingleTickerProviderStateMixin {
  late final turn = AnimationController(vsync: this, duration: KageMotion.ring);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      turn.stop();
    } else if (!turn.isAnimating) {
      turn.repeat();
    }
  }

  @override
  void dispose() {
    turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Loading'),
    child: RotationTransition(
      turns: turn,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _RingPainter(context.accent),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero), across = size.width * .39;
    // Dots so close that they are one stroke, thin where the brush set down.
    const dots = 90, sweep = 5.2;
    for (var i = 0; i < dots; i++) {
      final along = i / dots, angle = along * sweep - math.pi / 2;
      canvas.drawCircle(
        middle + Offset(math.cos(angle), math.sin(angle)) * across,
        size.width * (.02 + along * .07),
        Paint()..color = Color.lerp(bg, accent, .25 + .75 * along)!,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.accent != accent;
}
