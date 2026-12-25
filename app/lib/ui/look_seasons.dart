import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'look_scenes.dart';
import 'tokens.dart';

// The looks of spring, summer and autumn, and of Halloween.

/// Along the top of the phone's banner, clear of the header and the title.
Rect _overBanner(LookPage page) => Rect.fromLTRB(
  page.width * .34,
  page.header - 10,
  page.width + 40,
  page.header + 46,
);

class SpringScene extends LookScene {
  const SpringScene();

  @override
  void back(Canvas canvas, LookPage page) => drawMoon(
    canvas,
    page.wide
        ? Offset(page.width * .48, page.height * .24)
        : Offset(page.width * .52, page.header - 14),
    (page.wide ? 46 : 32) * page.scale,
    face: SpringColors.moon,
    light: SpringColors.moonGlow,
  );

  /// A cherry bough in bloom.
  @override
  void hang(Canvas canvas, LookPage page) {
    final z = page.scale, random = math.Random(12);
    final ends = drawBough(
      canvas,
      page.wide
          ? Offset(page.width + 10, 70 * z)
          : Offset(page.width + 8, page.header + 8),
      turn: 3.02,
      long: (page.wide ? 500 : 236) * z,
      thick: (page.wide ? 13 : 8) * z,
      color: SpringColors.wood,
      seed: page.wide ? 45 : 166,
      room: page.wide ? null : _overBanner(page),
    );
    for (final end in ends) {
      for (var i = 0; i < 2; i++) {
        if (random.nextDouble() > .8) continue;
        _blossom(
          canvas,
          end +
              Offset(random.nextDouble() - .5, random.nextDouble() - .5) *
                  20 *
                  z,
          (4.5 + random.nextDouble() * 5) * z,
          random.nextDouble() * 6,
        );
      }
    }
  }

  static final _petals = Drift(
    count: 22,
    size: (7, 14),
    speed: (14, 38),
    wind: -14,
    sway: 16,
    spin: .7,
    stamps: Stamps(3, 5, (canvas, kind, turn) {
      canvas.scale(1, 1 - turn * .65);
      canvas.drawPath(_petal, Paint()..color = SpringColors.petals[kind]);
    }),
    kind: (near) => (near * 97).floor() % 3,
    alpha: (.6, .95),
  );

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) =>
      _petals.paint(canvas, page, seconds, strength);

  @override
  bool get lies => true;

  @override
  void lie(Canvas canvas, double width, double deep, int seed) {
    final random = math.Random(seed + 40);
    for (var i = 0; i < width / 26 * (deep / 10).clamp(.4, 1.2); i++) {
      final along = math.pow(random.nextDouble(), .7) * width;
      canvas
        ..save()
        ..translate(along, -1 - random.nextDouble() * 3)
        ..rotate(random.nextDouble() * 6)
        ..scale(3.6 + random.nextDouble() * 2.2)
        ..scale(1, .55)
        ..drawPath(_petal, Paint()..color = SpringColors.petals[i % 3])
        ..restore();
    }
  }
}

/// One cherry petal, a unit long each way.
final _petal = Path()
  ..moveTo(0, 1)
  ..cubicTo(1.1, .3, .8, -.9, .2, -.85)
  ..lineTo(0, -.62)
  ..lineTo(-.2, -.85)
  ..cubicTo(-.8, -.9, -1.1, .3, 0, 1);

void _blossom(Canvas canvas, Offset middle, double radius, double turn) {
  final petal = Path()
    ..cubicTo(.75, -.35, .62, -1.08, .14, -1)
    ..lineTo(0, -.84)
    ..lineTo(-.14, -1)
    ..cubicTo(-.62, -1.08, -.75, -.35, 0, 0);
  final color = Paint()
    ..shader = ui.Gradient.radial(
      Offset.zero,
      1.05,
      SpringColors.blossom,
      const [0, .35, 1],
    );
  canvas
    ..save()
    ..translate(middle.dx, middle.dy)
    ..rotate(turn)
    ..scale(radius);
  for (var i = 0; i < 5; i++) {
    canvas
      ..drawPath(petal, color)
      ..rotate(math.pi * 2 / 5);
  }
  for (var i = 0; i < 7; i++) {
    canvas.drawCircle(
      Offset(math.cos(i * .9), math.sin(i * .9)) * .26,
      .08,
      Paint()..color = SpringColors.pollen,
    );
  }
  canvas.restore();
}

class SummerScene extends LookScene {
  const SummerScene();

  @override
  void back(Canvas canvas, LookPage page) {
    final wide = page.wide, z = page.scale;
    drawMoon(
      canvas,
      wide
          ? Offset(page.width * .48, page.height * .24)
          : Offset(page.width * .52, page.header - 16),
      (wide ? 40 : 24) * z,
      face: SummerColors.moon,
      light: SummerColors.moonGlow,
    );
    drawStars(
      canvas,
      Size(page.width, page.height * .5),
      wide ? 100 : 60,
      SummerColors.star,
      seed: 7,
    );
    _waves(
      canvas,
      page,
      top: page.height * (wide ? .76 : .44),
      size: (wide ? 40 : 30) * z,
    );
  }

  /// Glass wind chimes.
  @override
  void hang(Canvas canvas, LookPage page) {
    final z = page.scale;
    for (final (x, line, size, lean)
        in page.wide
            ? const [
                (.27, 84.0, 19.0, .06),
                (.69, 118.0, 24.0, -.05),
                (.75, 82.0, 17.0, .07),
              ]
            : const [(.7, 44.0, 16.0, .05), (.58, 24.0, 11.0, -.06)]) {
      _chime(
        canvas,
        Offset(x * page.width, page.wide ? -6 : page.header - 18),
        line * z,
        size * z,
        lean,
      );
    }
  }

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) {
    final random = math.Random(18), many = page.wide ? 26 : 16;
    for (var i = 0; i < many; i++) {
      final at = Offset(
        random.nextDouble() * page.width +
            math.sin(seconds * .5 + i) * 22 * page.scale,
        random.nextDouble() * page.height +
            math.cos(seconds * .4 + i * 2) * 18 * page.scale,
      );
      final size = (1.3 + random.nextDouble() * 1.6) * page.scale;
      final lit =
          (.15 + .85 * math.pow(math.sin(seconds * 1.1 + i * 1.7).abs(), 1.6)) *
          (many * strength - i).clamp(0, 1);
      if (lit == 0) continue;
      canvas
        ..drawCircle(
          at,
          size * 8,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(at, size * 8, [
              SummerColors.firefly.withValues(alpha: .5 * lit),
              SummerColors.firefly.withValues(alpha: 0),
            ]),
        )
        ..drawCircle(
          at,
          size,
          Paint()..color = SummerColors.fireflyHeart.withValues(alpha: lit),
        );
    }
  }
}

/// Rows of waves as woodblocks print them, down to the end of the page.
void _waves(
  Canvas canvas,
  LookPage page, {
  required double top,
  required double size,
}) {
  final edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2;
  final fill = Paint();
  final bottom = page.height + LookPage.slide;
  final rows = ((bottom - top) / (size * .5)).ceil();
  for (var row = 0; row < rows; row++) {
    final y = top + size + row * size * .5;
    // Clear at the top, and quieter where the words of the page are.
    final shown = row < 3
        ? .5 + row * .16
        : math.max(.28, .8 - (row - 3) * .05);
    for (
      var x = row.isOdd ? -size : 0.0;
      x < page.width + size;
      x += size * 2
    ) {
      for (var ring = 0; ring < 4; ring++) {
        final box = Rect.fromCircle(
          center: Offset(x, y),
          radius: size * (1 - ring * .25),
        );
        canvas
          ..drawArc(
            box,
            math.pi,
            math.pi,
            true,
            fill..color = SummerColors.wave[ring % 2],
          )
          ..drawArc(
            box,
            math.pi,
            math.pi,
            false,
            edge..color = SummerColors.foam.withValues(alpha: shown * .62),
          );
      }
    }
  }
}

/// A glass bell on [line], with a goldfish in it and its paper below.
void _chime(
  Canvas canvas,
  Offset from,
  double line,
  double radius,
  double lean,
) {
  final string = Paint()
    ..color = SummerColors.string
    ..strokeWidth = radius * .07;
  final bell = Path()
    ..moveTo(-.62, .72)
    ..cubicTo(-1.3, .1, -.9, -.98, 0, -.98)
    ..cubicTo(.9, -.98, 1.3, .1, .62, .72)
    ..quadraticBezierTo(0, .88, -.62, .72)
    ..close();
  canvas
    ..save()
    ..translate(from.dx, from.dy)
    ..rotate(lean)
    ..drawLine(Offset.zero, Offset(0, line), string)
    ..translate(0, line + radius * .95)
    ..save()
    ..scale(radius)
    ..drawPath(
      bell,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(-.3, -.4),
          1.5,
          SummerColors.glass,
          const [.06, .6, 1],
        ),
    )
    ..save()
    ..clipPath(bell)
    ..drawRect(
      const Rect.fromLTWH(-1.2, .42, 2.4, .14),
      Paint()..color = SummerColors.glassWater,
    )
    ..restore();
  final fish = Paint()..color = SummerColors.fish;
  canvas
    ..drawPath(
      Path()
        ..moveTo(.2, -.12)
        ..quadraticBezierTo(.66, -.5, .62, -.02)
        ..quadraticBezierTo(.44, -.04, .2, -.12),
      fish,
    )
    ..save()
    ..translate(-.06, -.02)
    ..rotate(-.35)
    ..drawOval(
      Rect.fromCenter(center: Offset.zero, width: .68, height: .38),
      fish,
    )
    ..restore()
    ..drawPath(
      bell,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .09
        ..color = SummerColors.glassEdge,
    )
    ..save()
    ..translate(-.46, -.4)
    ..rotate(.5)
    ..drawOval(
      Rect.fromCenter(center: Offset.zero, width: .2, height: .5),
      Paint()..color = Colors.white.withValues(alpha: .7),
    )
    ..restore()
    ..restore()
    ..rotate(lean * 1.4)
    ..drawLine(Offset(0, radius * .8), Offset(0, radius * 1.6), string)
    ..drawRect(
      Rect.fromLTWH(-radius * .3, radius * 1.6, radius * .6, radius * 2),
      Paint()..color = SummerColors.note,
    );
  drawKanji(
    canvas,
    '夏',
    Offset(0, radius * 2.1),
    radius * .5,
    SummerColors.fish,
  );
  canvas.restore();
}

class AutumnScene extends LookScene {
  const AutumnScene();

  @override
  void back(Canvas canvas, LookPage page) => drawMoon(
    canvas,
    page.wide
        ? Offset(page.width * .48, page.height * .27)
        : Offset(page.width * .56, page.header + 4),
    (page.wide ? 80 : 46) * page.scale,
    face: AutumnColors.moon,
    light: AutumnColors.moonGlow,
  );

  /// A maple bough.
  @override
  void hang(Canvas canvas, LookPage page) {
    final z = page.scale, random = math.Random(21);
    final ends = drawBough(
      canvas,
      page.wide
          ? Offset(page.width + 10, 70 * z)
          : Offset(page.width + 8, page.header + 8),
      turn: 3.02,
      long: (page.wide ? 500 : 236) * z,
      thick: (page.wide ? 13 : 8) * z,
      color: AutumnColors.wood,
      seed: page.wide ? 45 : 299,
      room: page.wide ? null : _overBanner(page),
    );
    for (final end in ends) {
      _maple(
        canvas,
        end +
            Offset(
                  (random.nextDouble() - .5) * 10,
                  5 + random.nextDouble() * 8,
                ) *
                z,
        (9 + random.nextDouble() * 7) * z,
        (random.nextDouble() - .5) * 1.6 + math.pi,
        random.nextInt(4),
      );
    }
  }

  static final _leaves = Drift(
    count: 13,
    size: (15, 28),
    speed: (18, 44),
    wind: -12,
    sway: 18,
    spin: .8,
    stamps: Stamps(4, 5, (canvas, kind, turn) {
      canvas.scale(1, 1 - turn * .65);
      _maple(canvas, Offset.zero, .92, 0, kind);
    }),
    kind: (near) => (near * 97).floor() % 4,
    alpha: (.8, 1),
  );

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) =>
      _leaves.paint(canvas, page, seconds, strength);

  @override
  bool get lies => true;

  @override
  void lie(Canvas canvas, double width, double deep, int seed) {
    final random = math.Random(seed + 60);
    for (var i = 0; i < width / 34 * (deep / 10).clamp(.4, 1.2); i++) {
      final at = Offset(
        math.pow(random.nextDouble(), .75) * width,
        -2 - random.nextDouble() * 5,
      );
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..scale(1, .72);
      _maple(
        canvas,
        Offset.zero,
        7 + random.nextDouble() * 5,
        random.nextDouble() * 6,
        random.nextInt(4),
      );
      canvas.restore();
    }
  }
}

const _fingers = [
  (-2.45, .5),
  (-1.62, .82),
  (-.8, .95),
  (0.0, 1.08),
  (.8, .95),
  (1.62, .82),
  (2.45, .5),
];

/// A maple leaf with its seven fingers, a unit long.
final _mapleLeaf = () {
  final leaf = Path()..moveTo(0, .12);
  for (final (turn, long) in _fingers) {
    final way = Offset(math.sin(turn), -math.cos(turn));
    final side = Offset(-way.dy, way.dx);
    for (final (along, out) in const [
      (.32, -.1),
      (.55, -.17),
      (.6, -.11),
      (1.0, 0.0),
      (.6, .11),
      (.55, .17),
      (.32, .1),
    ]) {
      final p = way * long * along + side * out;
      leaf.lineTo(p.dx, p.dy);
    }
  }
  return leaf..close();
}();

void _maple(Canvas canvas, Offset at, double size, double turn, int color) {
  final colors = AutumnColors.leaves[color];
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..rotate(turn)
    ..scale(size)
    ..drawPath(
      _mapleLeaf,
      Paint()..shader = ui.Gradient.radial(Offset.zero, 1, colors),
    );
  final vein = Paint()
    ..color = Colors.black.withValues(alpha: .2)
    ..strokeWidth = .035;
  for (final (turn, long) in _fingers) {
    canvas.drawLine(
      Offset.zero,
      Offset(math.sin(turn), -math.cos(turn)) * long * .8,
      vein,
    );
  }
  canvas
    ..drawPath(
      Path()
        ..moveTo(0, .1)
        ..quadraticBezierTo(.05, .5, .18, .72),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .07
        ..color = colors.first,
    )
    ..restore();
}

class HalloweenScene extends LookScene {
  const HalloweenScene();

  static Offset _moon(LookPage page) => page.wide
      ? Offset(page.width * .48, page.height * .27)
      : Offset(page.width * .56, page.header);

  @override
  void back(Canvas canvas, LookPage page) => drawMoon(
    canvas,
    _moon(page),
    (page.wide ? 78 : 42) * page.scale,
    face: HalloweenColors.moon,
    light: HalloweenColors.moonGlow,
  );

  /// Cobwebs and carved lanterns.
  @override
  void hang(Canvas canvas, LookPage page) {
    final z = page.scale, width = page.width;
    if (page.wide) {
      _web(canvas, Offset(0, 62 * z), 92 * z, 0, math.pi / 2, z);
      for (final (x, line, size) in const [
        (.27, 66.0, 20.0),
        (.71, 84.0, 25.0),
        (.77, 58.0, 17.0),
      ]) {
        _lantern(canvas, Offset(x * width, -6), line * z, size * z);
      }
      return;
    }
    _web(canvas, Offset(20, page.header + 12), 84 * z, 0, math.pi / 2, 1);
    _lantern(canvas, Offset(width * .8, page.header - 16), 14 * z, 17 * z);
    _lantern(canvas, Offset(width * .68, page.header - 16), 6 * z, 11 * z);
  }

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) {
    if (strength <= 0) return;
    final z = page.scale, moon = _moon(page);
    // Bats around the moon.
    final bats = page.wide ? 8 : 5;
    for (var i = 0; i < bats; i++) {
      final round =
          seconds * (.16 + i % 3 * .05) * (i.isOdd ? 1 : -1) + i * 1.9;
      final far = (page.wide ? 92 : 38) + i % 4 * (page.wide ? 22 : 12);
      _bat(
        canvas,
        moon +
            Offset(
                  math.cos(round) * far * 1.5,
                  math.sin(round * 1.3) * far * .4,
                ) *
                z,
        (page.wide ? 10 : 8) * z * (1 + i % 3 * .35),
        .6 + .5 * math.sin(seconds * 9 + i * 2),
        strength,
      );
    }
    final wisps = page.wide
        ? const [(.46, .7), (.64, .82), (.3, .86)]
        : const [(.12, .53), (.7, .74)];
    for (final (i, (x, y)) in wisps.indexed) {
      _wisp(
        canvas,
        Offset(
          x * page.width + math.sin(seconds * .7 + i * 2) * 26 * z,
          y * page.height + math.cos(seconds * .9 + i) * 16 * z,
        ),
        (page.wide ? 11 : 9) * z,
        seconds + i,
        strength,
      );
    }
  }
}

void _web(
  Canvas canvas,
  Offset corner,
  double reach,
  double from,
  double to,
  double scale,
) {
  const spokes = 6;
  final thread = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = .9 * scale
    ..color = HalloweenColors.thread;
  double turn(int i) => from + (to - from) * i / spokes;
  Offset at(int i, double far) =>
      corner + Offset(math.cos(turn(i)), math.sin(turn(i))) * far;
  for (var i = 0; i <= spokes; i++) {
    canvas.drawLine(corner, at(i, reach * (i.isOdd ? 1.12 : 1)), thread);
  }
  for (var ring = 1; ring < 7; ring++) {
    final far = reach * ring / 7 * (1 + .03 * ring);
    final line = Path()..moveTo(at(0, far).dx, at(0, far).dy);
    for (var i = 0; i < spokes; i++) {
      final middle = (turn(i) + turn(i + 1)) / 2;
      final low =
          corner + Offset(math.cos(middle), math.sin(middle)) * far * .86;
      final next = at(i + 1, far);
      line.quadraticBezierTo(low.dx, low.dy, next.dx, next.dy);
    }
    canvas.drawPath(line, thread);
  }
}

/// A carved pumpkin with a candle in it, on a line [line] long.
void _lantern(Canvas canvas, Offset from, double line, double radius) {
  final middle = from.translate(0, line + radius * 1.3);
  final light = radius * 3;
  canvas
    ..drawLine(
      from,
      middle.translate(0, -radius),
      Paint()
        ..color = AutumnColors.wood
        ..strokeWidth = radius * .08,
    )
    ..drawCircle(
      middle,
      light,
      Paint()
        ..shader = ui.Gradient.radial(
          middle,
          light,
          [
            HalloweenColors.candleLight.withValues(alpha: .46),
            HalloweenColors.candleLight.withValues(alpha: 0),
          ],
          const [.13, 1],
        ),
    )
    ..save()
    ..translate(middle.dx, middle.dy)
    ..scale(radius);
  for (final rib in const [-2, 2, -1, 1, 0]) {
    final box = Rect.fromCenter(
      center: Offset(rib * .36, 0),
      width: (.62 - .06 * rib.abs()) * 2,
      height: 1.84,
    );
    canvas
      ..drawOval(
        box,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(rib * .3, 0),
            1.2,
            HalloweenColors.pumpkin,
            const [.08, .55, 1],
          ),
      )
      ..drawOval(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .05
          ..color = HalloweenColors.rib,
      );
  }
  final face = Path();
  for (final side in const [-1.0, 1.0]) {
    face
      ..moveTo(side * .62, -.42)
      ..lineTo(side * .16, -.1)
      ..quadraticBezierTo(side * .42, .06, side * .62, -.42);
  }
  face.moveTo(-.7, .16);
  for (var i = 1; i < 7; i++) {
    face.lineTo(
      -.7 + i * .2,
      .24 + (i.isOdd ? .16 : 0) + .12 * math.sin(math.pi * i / 7),
    );
  }
  face
    ..lineTo(.7, .16)
    ..quadraticBezierTo(0, .98, -.7, .16);
  canvas
    ..drawPath(
      Path()
        ..moveTo(-.16, -.84)
        ..quadraticBezierTo(-.05, -1.3, .28, -1.36)
        ..lineTo(.34, -1.18)
        ..quadraticBezierTo(.12, -1.1, .16, -.84),
      Paint()..color = HalloweenColors.stalk,
    )
    ..drawPath(
      face,
      Paint()
        ..color = HalloweenColors.candle.withValues(alpha: .8)
        ..maskFilter = const ui.MaskFilter.blur(BlurStyle.normal, .14),
    )
    ..drawPath(face, Paint()..color = HalloweenColors.candle)
    ..restore();
}

void _bat(Canvas canvas, Offset at, double size, double flap, double strength) {
  final bat = Path();
  for (final side in const [-1.0, 1.0]) {
    bat
      ..moveTo(0, -.12)
      ..quadraticBezierTo(side * .35, -(.5 * flap + .1), side, -.42 * flap)
      ..quadraticBezierTo(side * .86, .02, side * .74, .18)
      ..quadraticBezierTo(side * .6, -.04, side * .46, .2)
      ..quadraticBezierTo(side * .32, 0, side * .14, .26)
      ..lineTo(0, .3)
      ..close();
  }
  bat
    ..addOval(Rect.fromLTRB(-.11, -.2, .11, .28))
    ..moveTo(-.1, -.14)
    ..lineTo(-.07, -.32)
    ..lineTo(0, -.18)
    ..lineTo(.07, -.32)
    ..lineTo(.1, -.14)
    ..close();
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..scale(size)
    ..drawPath(
      bat,
      Paint()..color = HalloweenColors.bat.withValues(alpha: strength),
    )
    ..restore();
}

/// A will-o'-the-wisp.
void _wisp(
  Canvas canvas,
  Offset at,
  double radius,
  double seconds,
  double strength,
) {
  final light = radius * 3.4, sway = math.sin(seconds * 3) * .1;
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..drawCircle(
      Offset.zero,
      light,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset.zero,
          light,
          [
            HalloweenColors.wisp[1].withValues(alpha: .5 * strength),
            HalloweenColors.wisp[2].withValues(alpha: .2 * strength),
            HalloweenColors.wisp[2].withValues(alpha: 0),
          ],
          const [0, .35, 1],
        ),
    )
    ..scale(radius)
    ..drawPath(
      Path()
        ..moveTo(0, 1)
        ..cubicTo(-1.35, 1, -1.1, -.5, sway, -1.1)
        ..quadraticBezierTo(.2, -1.9, .8 + .2 * math.sin(seconds * 4), -2.4)
        ..cubicTo(.5, -1.4, 1.5, .8, 0, 1),
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(0, .15),
          1.6,
          [
            for (final color in HalloweenColors.wisp)
              color.withValues(alpha: strength),
          ],
          const [0, .45, 1],
        ),
    )
    ..restore();
}
