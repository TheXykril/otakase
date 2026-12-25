import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'look_scenes.dart';
import 'tokens.dart';

// The looks of the cold months: winter, Christmas and New Year.

class WinterScene extends LookScene {
  const WinterScene();

  @override
  void back(Canvas canvas, LookPage page) {
    final wide = page.wide, h = page.height, z = page.scale;
    drawStars(
      canvas,
      Size(page.width, h * .55),
      wide ? 150 : 90,
      WinterColors.star,
      seed: 5,
    );
    _ridge(
      canvas,
      page,
      y: h * (wide ? .97 : .54),
      rise: (wide ? 128 : 92) * z,
      seed: wide ? 23 : 14,
      color: WinterColors.farRidge,
      snow: WinterColors.ridgeSnow,
    );
    _ridge(
      canvas,
      page,
      y: h * (wide ? 1.01 : .79),
      rise: (wide ? 100 : 62) * z,
      seed: 9,
      color: WinterColors.nearRidge,
    );
  }

  /// Icicles along the top.
  @override
  void hang(Canvas canvas, LookPage page) {
    final random = math.Random(4), z = page.scale, wide = page.wide;
    // On a phone they end above the logo and the clock.
    final longest = wide ? 50 * z : math.max(20.0, page.header - 50);
    for (
      var x = wide ? 0.0 : 4.0;
      x < page.width;
      x += (7 + random.nextDouble() * 15) * z
    ) {
      final length = 6 * z + math.pow(random.nextDouble(), 2.4) * longest,
          half = (2.2 + random.nextDouble() * 3) * z;
      canvas.drawPath(
        Path()
          ..moveTo(x - half, -1)
          ..quadraticBezierTo(x - half * .35, length * .5, x, length)
          ..quadraticBezierTo(x + half * .35, length * .5, x + half, -1)
          ..close(),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, length),
            WinterColors.ice,
          ),
      );
    }
  }

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) =>
      _snowfall.paint(canvas, page, seconds, strength);

  @override
  bool get lies => true;

  @override
  void lie(Canvas canvas, double width, double deep, int seed) =>
      _snowOn(canvas, width, deep, seed);
}

class ChristmasScene extends LookScene {
  const ChristmasScene();

  @override
  void back(Canvas canvas, LookPage page) {
    drawStars(
      canvas,
      Size(page.width, page.height * .7),
      page.wide ? 140 : 90,
      ChristmasColors.star,
      seed: 5,
    );
    // The light of a hearth below the banner.
    final hearth = Offset(
      page.width / 2,
      page.height * (page.wide ? .66 : .42),
    );
    final reach = page.width * (page.wide ? .5 : .75);
    canvas.drawCircle(
      hearth,
      reach,
      Paint()
        ..shader = ui.Gradient.radial(hearth, reach, [
          ChristmasColors.hearth.withValues(alpha: .16),
          ChristmasColors.hearth.withValues(alpha: 0),
        ]),
    );
  }

  /// Fir garlands with lights and baubles.
  @override
  void hang(Canvas canvas, LookPage page) {
    final z = page.scale, width = page.width;
    if (page.wide) {
      for (final (i, (from, to)) in const [(.1, .43), (.57, .95)].indexed) {
        Offset at(double along) =>
            _garlandAt(width * from, width * to, -8 * z, 54 * z, along);
        _garland(canvas, at, width * (to - from), z, seed: 3 + i * 5);
        _bauble(canvas, at(.5), 15 * z, i, kanji: i == 0 ? '任' : null);
        _bauble(canvas, at(.24), 9 * z, 1 + i);
        _bauble(canvas, at(.75), 10 * z, 2 - i);
      }
      return;
    }
    final top = page.header - 2;
    for (var i = 0; i < 2; i++) {
      Offset at(double along) => _garlandAt(
        width / 2 * i - 4,
        width / 2 * (i + 1) + 4,
        top,
        15,
        along,
      );
      _garland(canvas, at, width / 2, z * .92, seed: 3 + i * 5);
    }
    _bauble(canvas, Offset(width / 2, top + 4), 14 * z, 0, kanji: '任');
    _bauble(canvas, Offset(24 * z, top + 7), 9 * z, 1);
    _bauble(canvas, Offset(width - 24 * z, top + 7), 9 * z, 2);
  }

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) =>
      _snowfall.paint(canvas, page, seconds, strength * .55);

  @override
  bool get lies => true;

  @override
  void lie(Canvas canvas, double width, double deep, int seed) =>
      _snowOn(canvas, width, deep * .62, seed);
}

class NewYearScene extends LookScene {
  const NewYearScene();

  @override
  void back(Canvas canvas, LookPage page) {
    final wide = page.wide, z = page.scale;
    final middle = Offset(
      page.width / 2,
      wide ? page.height * .71 : page.header + 24 * z,
    );
    final radius = (wide ? 108 : 66) * z;
    final reach = math.max(page.width, page.height);
    final light = Paint()
      ..blendMode = BlendMode.plus
      // Fainter where they go behind the banner's words.
      ..color = Colors.black.withValues(alpha: wide ? .5 : 1)
      ..shader = ui.Gradient.radial(middle, reach * .95, NewYearColors.ray, [
        radius / reach,
        .5,
        1,
      ]);
    const rays = 26;
    for (var i = 0; i < rays; i++) {
      final turn = (i + .5) / rays * 2 * math.pi;
      Offset at(double turn) =>
          middle + Offset(math.cos(turn), math.sin(turn)) * reach * 1.6;
      canvas.drawPath(
        Path()..addPolygon([middle, at(turn - .055), at(turn + .055)], true),
        light,
      );
    }
    canvas
      ..drawCircle(
        middle,
        radius * 2,
        Paint()
          ..shader = ui.Gradient.radial(
            middle,
            radius * 2,
            [
              NewYearColors.sunGlow.withValues(alpha: .5),
              NewYearColors.sunGlow.withValues(alpha: 0),
            ],
            [.4, 1],
          ),
      )
      ..drawCircle(
        middle,
        radius,
        Paint()
          ..shader = ui.Gradient.linear(
            middle.translate(0, -radius),
            middle.translate(0, radius),
            NewYearColors.sun,
            [0, .55, 1],
          ),
      );
    // Below the sun the words of the page need a quieter ground.
    final ground = Rect.fromLTRB(
      0,
      page.height * (wide ? .72 : .4),
      page.width,
      page.height,
    );
    canvas.drawRect(
      ground,
      Paint()
        ..shader = ui.Gradient.linear(
          ground.topCenter,
          ground.bottomCenter,
          [
            NewYearColors.sky.first.withValues(alpha: 0),
            NewYearColors.sky.first.withValues(alpha: .65),
          ],
          const [0, .5],
        ),
    );
  }

  /// A shrine rope with paper streamers.
  @override
  void hang(Canvas canvas, LookPage page) {
    final z = page.scale, wide = page.wide, middle = page.width / 2;
    if (wide) {
      _shrineRope(
        canvas,
        Offset(middle - 520 * z, -16 * z),
        Offset(middle + 520 * z, -16 * z),
        sag: 86 * z,
        thick: 20 * z,
        scale: z,
      );
    } else {
      _shrineRope(
        canvas,
        Offset(-6, page.header - 2),
        Offset(page.width + 6, page.header - 2),
        sag: 16 * z,
        thick: 13 * z,
        scale: .86 * z,
      );
    }
  }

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

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) {
    if (page.wide) {
      for (final (i, (x, y, size, every)) in const [
        (.84, .27, 132.0, 5.2),
        (.655, .2, 88.0, 7.1),
        (.93, .14, 70.0, 9.4),
      ].indexed) {
        final time = seconds + i * 2.6, round = (time / every).floor();
        _firework(
          canvas,
          Offset(x * page.width, y * page.height) +
              Offset(math.sin(round * 2.4) * 46, math.cos(round * 1.7) * 22),
          size * page.scale,
          time % every,
          NewYearColors.sparks[(round + i) % 3],
          strength,
          seed: round * 7 + i,
        );
      }
    }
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

/// Snow in soft lumps that hang over the edge a little.
void _snowOn(Canvas canvas, double width, double deep, int seed) {
  final random = math.Random(seed * 97 + 5);
  final humps = math.max(5, (width / 16).round());
  double end(double along) =>
      math.sin(math.pi * (along * width / (deep * 1.6)).clamp(0, .5));
  final top = [
    for (var i = 0; i <= humps; i++)
      Offset(
        i / humps * width,
        -deep *
            (.55 + random.nextDouble() * .4) *
            end(i / humps) *
            end(1 - i / humps),
      ),
  ];
  final path = Path()..moveTo(-2, 2);
  for (var i = 0; i < top.length - 1; i++) {
    final middle = (top[i] + top[i + 1]) / 2;
    path.quadraticBezierTo(top[i].dx, top[i].dy, middle.dx, middle.dy);
  }
  path
    ..lineTo(width + 1, -deep * .05)
    ..quadraticBezierTo(width + 4, deep * .2, width - 2, deep * .3);
  var x = width - 3;
  while (x > 4) {
    final step = (8 + random.nextDouble() * 20) * math.max(1, deep / 14);
    final hang =
        deep *
        (random.nextDouble() < .24
            ? .6 + random.nextDouble() * .5
            : .12 + random.nextDouble() * .3);
    final next = math.max(0.0, x - step);
    path.cubicTo(
      x - step * .12,
      hang * 1.25,
      next + step * .12,
      hang * 1.25,
      next,
      deep * .13,
    );
    x = next;
  }
  path
    ..quadraticBezierTo(-4, deep * .25, -2, 2)
    ..close();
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

/// A line of mountains with everything below it, and snow on the high ones.
void _ridge(
  Canvas canvas,
  LookPage page, {
  required double y,
  required double rise,
  required int seed,
  required Color color,
  Color? snow,
}) {
  final random = math.Random(seed), width = page.width;
  final peaks = page.wide ? 9 : 7;
  final line = [
    Offset(-10, y),
    for (var i = 0; i <= peaks; i++)
      Offset(
        width * (i + (random.nextDouble() - .5) * .5) / peaks,
        y - rise * (i.isOdd ? 1 : .35) * (.6 + random.nextDouble() * .6),
      ),
    Offset(width + 10, y),
  ];
  final ground = page.height + LookPage.slide;
  final hill = Path()
    ..addPolygon([
      Offset(-10, ground),
      ...line,
      Offset(width + 10, ground),
    ], true);
  canvas.drawPath(hill, Paint()..color = color);
  if (snow == null) return;
  canvas
    ..save()
    ..clipPath(hill);
  for (final top in line.skip(1).take(line.length - 2)) {
    if (top.dy > y - rise * .45) continue;
    final deep = rise * .42;
    canvas.drawPath(
      Path()..addPolygon([
        top.translate(0, -4),
        top.translate(deep * 1.5, deep),
        for (var k = 0; k < 7; k++)
          top.translate(
            deep * (1.4 - (k + .5) * 2.8 / 7),
            deep * (k.isOdd ? 1.05 : .55),
          ),
        top.translate(-deep * 1.5, deep),
      ], true),
      Paint()..color = snow,
    );
  }
  canvas.restore();
}

void _shrineRope(
  Canvas canvas,
  Offset from,
  Offset to, {
  required double sag,
  required double thick,
  required double scale,
}) {
  final long = to.dx - from.dx;
  Offset at(double along) => Offset(
    ui.lerpDouble(from.dx, to.dx, along)!,
    ui.lerpDouble(from.dy, to.dy, along)! + sag * 4 * along * (1 - along),
  );
  // Thickest in the middle, as such ropes are laid.
  double girth(double along) => thick * (.62 + .5 * math.sin(math.pi * along));

  final rope = Path(), under = <Offset>[];
  const steps = 48;
  for (var i = 0; i <= steps; i++) {
    final p = at(i / steps), half = girth(i / steps) / 2;
    i == 0 ? rope.moveTo(p.dx, p.dy - half) : rope.lineTo(p.dx, p.dy - half);
    under.add(p.translate(0, half));
  }
  for (final p in under.reversed) {
    rope.lineTo(p.dx, p.dy);
  }
  rope.close();
  canvas
    ..drawPath(
      rope.shift(Offset(0, 5 * scale)),
      Paint()
        ..color = scrim
        ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, 5 * scale),
    )
    ..drawPath(rope, Paint()..color = NewYearColors.ropeCore)
    ..save()
    ..clipPath(rope);
  final strand = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final turns = (long / (5.4 * scale)).round();
  for (var i = 0; i <= turns; i++) {
    final p = at(i / turns), half = girth(i / turns) * .56;
    for (var k = 0; k < 4; k++) {
      final x = p.dx + k * 1.4 * scale;
      canvas.drawPath(
        Path()
          ..moveTo(x - 5 * scale, p.dy + half)
          ..cubicTo(
            x - scale,
            p.dy + half * .5,
            x + scale,
            p.dy - half * .5,
            x + 5 * scale,
            p.dy - half,
          ),
        strand
          ..color = NewYearColors.rope[k]
          ..strokeWidth = (k == 0 ? 1.8 : 1.25) * scale,
      );
    }
  }
  canvas.restore();

  final papers = math.max(3, (long / (86 * scale)).round());
  final side = 11 * scale;
  for (var i = 1; i < papers; i++) {
    final along = i / papers, top = at(along);
    final mirror = i.isOdd ? 1.0 : -1.0;
    final fold = Rect.fromLTWH(-side * .6, 0, side * 1.2, side * 1.02);
    for (final shadow in [true, false]) {
      for (var k = 0; k < 4; k++) {
        final lean = (k.isOdd ? .55 : -.55) * mirror;
        canvas
          ..save()
          ..translate(
            top.dx + side * lean,
            top.dy +
                girth(along) * .4 +
                k * side * .92 +
                (shadow ? 3 * scale : 0),
          )
          ..skew(0, (k.isOdd ? -.32 : .32) * mirror)
          ..drawRect(
            fold,
            Paint()
              ..color = shadow
                  ? shade40
                  : k.isOdd
                  ? NewYearColors.paperShade
                  : NewYearColors.paper,
          )
          ..restore();
      }
    }
  }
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

/// A point of a garland that sags [sag] in the middle.
Offset _garlandAt(
  double from,
  double to,
  double top,
  double sag,
  double along,
) => Offset(
  ui.lerpDouble(from, to, along)!,
  top + sag * 4 * along * (1 - along),
);

void _garland(
  Canvas canvas,
  Offset Function(double along) at,
  double long,
  double scale, {
  required int seed,
}) {
  final random = math.Random(seed);
  final needle = Paint()..strokeCap = StrokeCap.round;
  final steps = (long / (2.1 * scale)).round();
  // From the dark inside to the lit tips.
  for (var layer = 0; layer < 3; layer++) {
    needle.strokeWidth = (1.7 - layer * .35) * scale;
    for (var i = 0; i <= steps; i++) {
      final from = at(i / steps), way = at(math.min(1, (i + 1) / steps)) - from;
      final along = way == Offset.zero ? 0.0 : way.direction;
      for (var k = 0; k < 3; k++) {
        final turn =
            along +
            (random.nextBool() ? 0 : math.pi) +
            (random.nextBool() ? -1 : 1) * (.5 + random.nextDouble() * .75);
        final length =
            (6 + random.nextDouble() * 8) * scale * (1 - layer * .16);
        canvas.drawLine(
          from,
          from + Offset(math.cos(turn), math.sin(turn)) * length,
          needle..color = ChristmasColors.fir[layer][k % 2],
        );
      }
    }
  }
  final lights = math.max(2, (long / (30 * scale)).round());
  for (var i = 0; i < lights; i++) {
    final light = at((i + .5) / lights)
        .translate(0, (i.isOdd ? 5 : -3) * scale);
    final glow = 17 * scale;
    canvas
      ..drawCircle(
        light,
        glow,
        Paint()
          ..shader = ui.Gradient.radial(
            light,
            glow,
            [
              ChristmasColors.bulbLight.withValues(alpha: .75),
              ChristmasColors.bulbLight.withValues(alpha: .26),
              ChristmasColors.bulbLight.withValues(alpha: 0),
            ],
            const [0, .35, 1],
          ),
      )
      ..drawCircle(light, 2.7 * scale, Paint()..color = ChristmasColors.bulb);
  }
}

/// A glass ball hung from [from], with a [kanji] on it or without.
void _bauble(
  Canvas canvas,
  Offset from,
  double radius,
  int color, {
  String? kanji,
}) {
  final colors = ChristmasColors.baubles[color],
      middle = from.translate(0, radius * 2.2);
  final ball = Rect.fromCircle(center: middle, radius: radius);
  final shine = middle.translate(-radius * .35, -radius * .4);
  canvas
    ..drawLine(
      from,
      middle.translate(0, -radius),
      Paint()
        ..color = ChristmasColors.hook
        ..strokeWidth = radius * .09,
    )
    ..drawCircle(
      middle.translate(0, radius * .3),
      radius,
      Paint()
        ..color = scrim
        ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, radius * .35),
    )
    ..drawOval(
      ball,
      Paint()
        ..shader = ui.Gradient.radial(shine, radius * 1.4, colors, const [
          .02,
          .4,
          1,
        ]),
    )
    ..drawRect(
      Rect.fromCenter(
        center: middle.translate(0, -radius * 1.04),
        width: radius * .4,
        height: radius * .24,
      ),
      Paint()..color = ChristmasColors.hook,
    );
  if (kanji != null) {
    drawKanji(canvas, kanji, middle, radius * 1.05, ChristmasColors.ink);
  }
  canvas
    ..save()
    ..translate(shine.dx, shine.dy)
    ..rotate(-.7)
    ..drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: radius * .4,
        height: radius * .22,
      ),
      Paint()..color = Colors.white.withValues(alpha: .4),
    )
    ..restore();
}
