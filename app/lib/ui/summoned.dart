// What a title looks like on Home while the ruler has it there.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'components.dart';
import 'gold.dart';
import 'gold_fire.dart';
import 'gold_ink.dart';

/// Who put it there.
class SummonedLine extends StatelessWidget {
  const SummonedLine({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      RulerSeal(size: size * 1.5),
      SizedBox(width: size * .6),
      Flexible(
        child: Text(
          'The Shihaisha put this here',
          style: uiStyle(
            context,
            size: size,
            weight: FontWeight.w600,
            color: sealGlint,
          ),
        ),
      ),
    ],
  );
}

/// An edge of molten gold around [child], with its light on the page.
class GoldFrame extends StatelessWidget {
  const GoldFrame({super.key, required this.radius, required this.child});
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: [
              BoxShadow(color: sealGold.withValues(alpha: .45), blurRadius: 18),
            ],
          ),
        ),
      ),
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: Burning(
            builder: (clock) => CustomPaint(painter: _Edge(radius, clock)),
          ),
        ),
      ),
    ],
  );
}

class _Edge extends CustomPainter {
  _Edge(this.radius, this.clock) : super(repaint: clock);
  final double radius;
  final FireClock clock;
  static const _width = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, Radius.circular(radius)).deflate(_width / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _width
        ..shader = MoltenGold.shader(
          box,
          seconds: clock.seconds,
          grain: 90,
          heat: clock.heat,
        ),
    );
  }

  @override
  bool shouldRepaint(_Edge old) => old.radius != radius || old.clock != clock;
}

/// Molten gold along the foot of a picture as wide as the screen, and its
/// light on it.
class GoldHorizon extends StatelessWidget {
  const GoldHorizon({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Burning(
      builder: (clock) => CustomPaint(
        size: const Size(double.infinity, 170),
        painter: _Horizon(clock),
      ),
    ),
  );
}

class _Horizon extends CustomPainter {
  _Horizon(this.clock) : super(repaint: clock);
  final FireClock clock;

  @override
  void paint(Canvas canvas, Size size) {
    final high = size.height, half = size.width / 2;
    final line = Rect.fromLTWH(0, high - 3, size.width, 3);
    // A round light, stretched to the width.
    canvas
      ..save()
      ..translate(half, high)
      ..scale(half / high, 1)
      ..drawRect(
        Rect.fromLTRB(-high, -high, high, 0),
        Paint()
          ..shader = ui.Gradient.radial(Offset.zero, high, [
            sealGold.withValues(alpha: .26 + .1 * clock.heat),
            sealGold.withValues(alpha: 0),
          ]),
      )
      ..restore()
      ..saveLayer(line, Paint())
      ..drawRect(
        line,
        Paint()
          ..shader = MoltenGold.shader(
            line,
            seconds: clock.seconds,
            grain: 160,
            heat: clock.heat,
          ),
      )
      ..drawRect(
        line,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = LinearGradient(
            colors: [
              sealGold.withValues(alpha: 0),
              sealGold,
              sealGold,
              sealGold.withValues(alpha: 0),
            ],
            stops: const [0, .2, .8, 1],
          ).createShader(line),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Horizon old) => old.clock != clock;
}

/// Uncovers [child] from the bottom up behind a line of gold as [arrival]
/// runs.
class Rising extends StatelessWidget {
  const Rising({super.key, required this.arrival, required this.child});
  final Animation<double> arrival;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: arrival,
      child: child,
      builder: (context, child) {
        final risen = still ? 1.0 : KageMotion.enter.transform(arrival.value);
        return CustomPaint(
          foregroundPainter: risen < 1 ? _Line(risen) : null,
          child: ClipRect(
            clipBehavior: risen < 1 ? Clip.hardEdge : Clip.none,
            clipper: _Risen(risen),
            child: child,
          ),
        );
      },
    );
  }
}

class _Risen extends CustomClipper<Rect> {
  const _Risen(this.share);
  final double share;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    -40,
    size.height * (1 - share),
    size.width + 40,
    size.height + 40,
  );
  @override
  bool shouldReclip(_Risen old) => old.share != share;
}

class _Line extends CustomPainter {
  const _Line(this.share);
  final double share;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * (1 - share);
    final fades = LinearGradient(
      colors: [
        sealGlint.withValues(alpha: 0),
        sealGlint,
        sealGlint.withValues(alpha: 0),
      ],
    ).createShader(Rect.fromLTWH(0, y - 1, size.width, 2));
    canvas
      ..drawRect(
        Rect.fromLTWH(0, y, size.width, 28),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              sealGold.withValues(alpha: .5),
              sealGold.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(0, y, size.width, 28)),
      )
      ..drawRect(
        Rect.fromLTWH(0, y - 1, size.width, 2),
        Paint()..shader = fades,
      );
  }

  @override
  bool shouldRepaint(_Line old) => old.share != share;
}
