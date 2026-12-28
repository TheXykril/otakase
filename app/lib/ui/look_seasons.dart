import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'look_scenes.dart';
import 'look_town.dart';
import 'tokens.dart';

// The looks of spring, summer and autumn.

class SpringScene extends TownScene {
  const SpringScene();

  @override
  List<Color> get evening => SpringColors.evening;

  @override
  void above(Canvas canvas, LookPage page) => drawMoon(
    canvas,
    lowMoon(page),
    (page.wide ? 50 : 27) * page.scale,
    face: SpringColors.moon,
    light: SpringColors.moonGlow,
  );

  /// Cherry trees in bloom between the houses.
  @override
  void among(Canvas canvas, LookPage page) => drawTrees(
    canvas,
    page,
    wood: SpringColors.wood,
    leaves: SpringColors.bloom,
  );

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
  void lie(Canvas canvas, TopEdge edge, double deep, int seed) {
    final random = math.Random(seed + 40);
    for (var i = 0; i < edge.width / 26 * (deep / 10).clamp(.4, 1.2); i++) {
      final along =
          edge.from + math.pow(random.nextDouble(), .7) * (edge.to - edge.from);
      canvas
        ..save()
        ..translate(along, edge.down(along) - .5 - random.nextDouble() * 1.6)
        ..rotate(edge.lean(along))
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

class SummerScene extends TownScene {
  const SummerScene();

  @override
  List<Color> get evening => SummerColors.evening;

  @override
  void above(Canvas canvas, LookPage page) {
    drawStars(
      canvas,
      Size(page.width, page.ground * .9),
      page.wide ? 220 : 110,
      SummerColors.star,
      seed: 7,
    );
    drawMoon(
      canvas,
      lowMoon(page),
      (page.wide ? 40 : 22) * page.scale,
      face: SummerColors.moon,
      light: SummerColors.moonGlow,
    );
  }

  /// The lanterns of the summer festival.
  @override
  void before(Canvas canvas, LookPage page) {
    for (final line in ropes(page, up: 50)) {
      drawRope(canvas, line);
      final many = (line.width / (29 * page.scale)).round();
      for (var k = 1; k < many; k++) {
        drawPaperLight(
          canvas,
          line.at(k / many),
          5.2 * page.scale,
          SummerColors.lantern,
        );
      }
    }
  }

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) {
    final random = math.Random(18), shown = (page.wide ? 26 : 16) * strength;
    final many = shown.ceil();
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
          (shown - i).clamp(0, 1);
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

class AutumnScene extends TownScene {
  const AutumnScene();

  @override
  List<Color> get evening => AutumnColors.evening;

  @override
  void above(Canvas canvas, LookPage page) => drawMoon(
    canvas,
    lowMoon(page),
    (page.wide ? 66 : 36) * page.scale,
    face: AutumnColors.moon,
    light: AutumnColors.moonGlow,
  );

  /// Maples between the houses.
  @override
  void among(Canvas canvas, LookPage page) => drawTrees(
    canvas,
    page,
    wood: AutumnColors.wood,
    leaves: AutumnColors.crown,
  );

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
  void lie(Canvas canvas, TopEdge edge, double deep, int seed) {
    final random = math.Random(seed + 60);
    for (var i = 0; i < edge.width / 34 * (deep / 10).clamp(.4, 1.2); i++) {
      final along =
          edge.from +
          math.pow(random.nextDouble(), .75) * (edge.to - edge.from);
      canvas
        ..save()
        ..translate(along, edge.down(along) - 1.5 - random.nextDouble() * 3.5)
        ..rotate(edge.lean(along))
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
