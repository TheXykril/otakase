import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'look_scenes.dart';
import 'look_town.dart';
import 'tokens.dart';

// The looks of the cold months: winter, Christmas and New Year.

class WinterScene extends TownScene {
  const WinterScene();

  @override
  List<Color> get evening => WinterColors.evening;

  @override
  double get snow => 1;

  @override
  void above(Canvas canvas, LookPage page) {
    drawStars(
      canvas,
      Size(page.width, page.ground * .9),
      page.wide ? 150 : 70,
      WinterColors.star,
      seed: 5,
    );
    drawMoon(
      canvas,
      lowMoon(page),
      (page.wide ? 44 : 23) * page.scale,
      face: WinterColors.moon,
      light: WinterColors.moonGlow,
    );
  }

  @override
  void among(Canvas canvas, LookPage page) {
    for (final (x, up, high) in const [
      (.05, 24.0, 52.0),
      (.14, 26.0, 38.0),
      (.5, 26.0, 46.0),
      (.66, 24.0, 40.0),
      (.98, 24.0, 56.0),
    ]) {
      drawFir(
        canvas,
        Offset(x * page.width, page.ground - up * page.scale),
        high * page.scale,
        WinterColors.fir,
        WinterColors.firSnow,
      );
    }
  }

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) =>
      _snowfall.paint(canvas, page, seconds, strength);

  @override
  bool get lies => true;

  @override
  void lie(Canvas canvas, TopEdge edge, double deep, int seed) =>
      _snowOn(canvas, edge, deep, seed);
}

class ChristmasScene extends TownScene {
  const ChristmasScene();

  @override
  List<Color> get evening => ChristmasColors.evening;

  @override
  double get snow => .8;

  @override
  void above(Canvas canvas, LookPage page) => drawStars(
    canvas,
    Size(page.width, page.ground * .9),
    page.wide ? 140 : 70,
    ChristmasColors.star,
    seed: 5,
  );

  /// The town's tree, with its star.
  @override
  void among(Canvas canvas, LookPage page) {
    final z = page.scale, high = 74 * z;
    final foot = Offset(
      page.width * (page.wide ? .47 : .7),
      page.ground - 22 * z,
    );
    final random = math.Random(8);
    drawGlow(
      canvas,
      foot.translate(0, -high * .5),
      high * .9,
      ChristmasColors.bulbs[1],
      .26,
    );
    drawFir(canvas, foot, high, ChristmasColors.fir, ChristmasColors.firSnow);
    for (var i = 0; i < 22; i++) {
      final down = .14 + i / 22 * .8;
      drawBulb(
        canvas,
        foot +
            Offset(
              (random.nextDouble() - .5) * high * .5 * down,
              -high * (1 - down),
            ),
        1.25 * z,
        ChristmasColors.bulbs[i % ChristmasColors.bulbs.length],
      );
    }
    final top = foot.translate(0, -high - 2 * z);
    drawGlow(canvas, top, 15 * z, ChristmasColors.star, .7);
    canvas.drawPath(
      Path()..addPolygon([
        for (var i = 0; i < 10; i++)
          top +
              Offset.fromDirection(
                (i / 5 - .5) * math.pi,
                (i.isEven ? 5 : 2.1) * z,
              ),
      ], true),
      Paint()..color = ChristmasColors.star,
    );
  }

  /// Strings of lights from roof to roof.
  @override
  void before(Canvas canvas, LookPage page) {
    const bulbs = ChristmasColors.bulbs;
    for (final (i, line) in ropes(page, up: 40).indexed) {
      drawRope(canvas, line);
      final many = (line.width / (15 * page.scale)).round();
      for (var k = 1; k < many; k++) {
        drawBulb(
          canvas,
          line.at(k / many).translate(0, 2.4 * page.scale),
          1.8 * page.scale,
          bulbs[(k + i) % bulbs.length],
        );
      }
    }
  }

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) =>
      _snowfall.paint(canvas, page, seconds, strength * .55);

  @override
  bool get lies => true;

  @override
  void lie(Canvas canvas, TopEdge edge, double deep, int seed) =>
      _snowOn(canvas, edge, deep * .62, seed);
}

class NewYearScene extends TownScene {
  const NewYearScene();

  @override
  List<Color> get evening => NewYearColors.evening;

  @override
  void above(Canvas canvas, LookPage page) => drawStars(
    canvas,
    Size(page.width, page.ground * .9),
    page.wide ? 150 : 70,
    NewYearColors.star,
    seed: 5,
  );

  /// The gate of the shrine people go to on the first night.
  @override
  void among(Canvas canvas, LookPage page) => drawGate(
    canvas,
    Offset(page.width * (page.wide ? .47 : .7), page.ground - 16 * page.scale),
    62 * page.scale,
    NewYearColors.gate,
    NewYearColors.gateDark,
  );

  static final _leaf = Drift(
    count: 34,
    size: (3, 8.5),
    speed: (9, 26),
    wind: -7,
    sway: 14,
    spin: .9,
    stamps: Stamps(3, 4, (canvas, kind, turn) {
      final gold = Paint()..color = NewYearColors.goldLeaf[kind];
      if (kind == 2) {
        canvas.drawCircle(
          Offset.zero,
          1,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              1,
              [gold.color, gold.color.withValues(alpha: 0)],
              [.2, 1],
            ),
        );
        return;
      }
      // Beaten gold turning over as it falls.
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: 1.7,
          height: 1.2 * (1 - turn * .8),
        ),
        gold,
      );
    }),
    kind: (near) => near < .5 ? 2 : (near * 50).floor() % 2,
    alpha: (.45, .95),
  );

  /// Where they open, how big they are and how long until the next.
  static const _phoneFires = [
        (.5, .08, 52.0, 3.9),
        (.8, .07, 50.0, 5.3),
        (.4, .84, 44.0, 4.7),
        (.93, .82, 32.0, 6.1),
      ],
      _wideFires = [
        (.84, .42, 132.0, 5.2),
        (.655, .3, 88.0, 7.1),
        (.93, .2, 70.0, 9.4),
      ];

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) {
    canvas
      ..save()
      ..clipPath(besideCards(page));
    for (final (i, (x, y, size, every))
        in (page.wide ? _wideFires : _phoneFires).indexed) {
      final time = seconds + i * 1.7, round = (time / every).floor();
      final aside = page.wide ? 46.0 : 22.0;
      _firework(
        canvas,
        Offset(x * page.width, y * page.ground) +
            Offset(math.sin(round * 2.4), math.cos(round * 1.7) * .5) * aside,
        size * page.scale,
        time % every,
        NewYearColors.sparks[(round + i) % NewYearColors.sparks.length],
        math.min(1, strength),
        seed: round * 7 + i,
      );
    }
    canvas.restore();
    _leaf.paint(canvas, page, seconds, strength);
  }
}

final _snowfall = Drift(
  count: 86,
  size: (1.8, 11),
  speed: (20, 84),
  wind: 11,
  sway: 9,
  stamps: Stamps(2, 1, (canvas, kind, _) {
    // The near ones are soft, as they are out of focus.
    canvas.drawCircle(
      Offset.zero,
      kind == 0 ? .84 : 1,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            WinterColors.flake,
            WinterColors.flake.withValues(alpha: kind == 0 ? 1 : .75),
            WinterColors.flake.withValues(alpha: 0),
          ],
          [0, kind == 0 ? .7 : .4, 1],
        ),
    );
  }),
  kind: (near) => near > .62 ? 1 : 0,
  alpha: (.35, .9),
);

/// Snow in soft lumps that hang over the edge a little. It follows the round
/// corners and thins out where they get steep.
void _snowOn(Canvas canvas, TopEdge edge, double deep, int seed) {
  final random = math.Random(seed * 97 + 5);
  final from = edge.from, to = edge.to, long = to - from;
  // From 0 at either end to 1 where it lies as deep as it gets.
  double full(double x) => math.sin(
    math.pi / 2 * (math.min(x - from, to - x) / (deep * 1.6)).clamp(0, 1),
  );
  final humps = math.max(5, (long / 16).round());
  final heights = [
    for (var i = 0; i <= humps; i++) .55 + random.nextDouble() * .4,
  ];
  double height(double x) {
    final at = (x - from) / long * humps;
    final i = at.floor().clamp(0, humps - 1);
    final part = (1 - math.cos((at - i) * math.pi)) / 2;
    return deep * full(x) * ui.lerpDouble(heights[i], heights[i + 1], part)!;
  }

  final path = Path()..moveTo(from, edge.down(from));
  final steps = math.max(12, (long / 3).round());
  for (var i = 1; i <= steps; i++) {
    final x = from + long * i / steps;
    path.lineTo(x, edge.down(x) - height(x));
  }
  var x = to;
  while (x > from) {
    final step = (8 + random.nextDouble() * 20) * math.max(1, deep / 14);
    final hang =
        deep *
        (random.nextDouble() < .24
            ? .6 + random.nextDouble() * .5
            : .12 + random.nextDouble() * .3);
    var next = x - step;
    if (next < from + 6) next = from;
    final near = x - (x - next) * .12, far = next + (x - next) * .12;
    path.cubicTo(
      near,
      edge.down(near) + hang * 1.25 * (.3 + .7 * full(near)),
      far,
      edge.down(far) + hang * 1.25 * (.3 + .7 * full(far)),
      next,
      edge.down(next) + deep * .13 * full(next),
    );
    x = next;
  }
  path.close();
  canvas.drawPath(
    path.shift(Offset(0, math.max(1.5, deep * .16))),
    Paint()..color = shade40,
  );
  canvas.drawPath(
    path,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, -deep),
        Offset(0, deep * .8),
        WinterColors.snow,
        const [0, .45, .75, 1],
      ),
  );
}

/// One firework, [age] seconds after it was lit.
void _firework(
  Canvas canvas,
  Offset middle,
  double reach,
  double age,
  Color color,
  double strength, {
  required int seed,
}) {
  const climb = .55, life = 3.1;
  if (age > life || strength <= 0) return;
  final paint = Paint()
    ..blendMode = BlendMode.plus
    ..strokeCap = StrokeCap.round;
  if (age < climb) {
    final up = KageMotion.enter.transform(age / climb);
    final head = middle.translate(0, reach * 2.2 * (1 - up));
    canvas.drawLine(
      head,
      head.translate(0, reach * .22 * (1 - up) + 4),
      paint
        ..color = color.withValues(alpha: .8 * strength)
        ..strokeWidth = reach * .014,
    );
    return;
  }
  final t = (age - climb) / (life - climb);
  final open = KageMotion.enter.transform(math.min(1, t * 2.1));
  final glow = math.pow(1 - t, 1.6) * strength;
  final random = math.Random(seed);
  canvas.drawCircle(
    middle,
    reach * .9,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(middle, reach * .9, [
        color.withValues(alpha: .28 * glow),
        color.withValues(alpha: 0),
      ]),
  );
  final white = Color.lerp(color, fgBright, .7)!;
  for (final (count, size) in const [(46, 1.0), (26, .62)]) {
    for (var i = 0; i < count; i++) {
      final turn = (i + random.nextDouble() * .7) / count * 2 * math.pi;
      final far = reach * size * (.84 + random.nextDouble() * .22);
      final way = Offset(math.cos(turn), math.sin(turn));
      final fall = Offset(0, reach * .34 * t * t);
      final tip = middle + way * far * open + fall;
      final tail = middle + way * far * open * (.3 + .55 * t) + fall * .6;
      final twinkle = t < .5
          ? 1.0
          : .45 + .55 * math.sin(age * 31 + i * 2.7).abs();
      canvas
        ..drawLine(
          tail,
          tip,
          paint
            ..color = color.withValues(alpha: .5 * glow * twinkle)
            ..strokeWidth = reach * .011,
        )
        ..drawCircle(
          tip,
          reach * .013,
          paint..color = white.withValues(alpha: glow * twinkle),
        );
    }
  }
}
