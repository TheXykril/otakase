// The town of the Print sky on an evening of the year: every season puts its
// own things over it, between its houses and in front of them.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../data/house.dart' show Backdrop;
import 'look_scenes.dart';
import 'look_sky.dart';
import 'tokens.dart';

abstract class TownScene extends LookScene {
  const TownScene();

  /// The sky from the top down to the roofs, and the light along the roofs.
  List<Color> get evening;

  /// How deep the snow on the roofs is.
  double get snow => 0;

  /// In the sky.
  void above(Canvas canvas, LookPage page) {}

  /// Between the far houses and the near ones.
  void among(Canvas canvas, LookPage page) {}

  /// In front of the houses.
  void before(Canvas canvas, LookPage page) {}

  @override
  void back(Canvas canvas, LookPage page) {
    final low = page.ground, z = page.wide ? page.width / 1440 : page.scale;
    final [high, middle, deep, edge] = evening;
    canvas.drawRect(
      Rect.fromLTRB(0, 0, page.width, page.height + LookPage.slide),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, low),
          [high, middle, deep],
          const [0, .5, .96],
        ),
    );
    above(canvas, page);
    for (final (i, (x, down, long)) in const [
      (-.12, .03, 300.0),
      (.52, .1, 330.0),
      (.38, .82, 260.0),
      (-.3, .78, 300.0),
    ].indexed) {
      final wide = page.wide ? 1.7 : 1.0;
      drawHaze(
        canvas,
        Rect.fromLTWH(
          x * page.width,
          down * low,
          long * wide * z,
          30 * wide * z,
        ),
        seed: i + 3,
        back: i.isOdd,
        color: deep.withValues(alpha: .5),
      );
    }
    drawTown(
      canvas,
      page,
      haze: deep,
      edge: edge,
      edges: snow > 0 ? .1 : .26,
      snow: snow,
      tint: deep.withValues(alpha: .3),
      ground: bg,
      among: () => among(canvas, page),
    );
    before(canvas, page);
    shadeTown(canvas, page, bg, .5);
  }
}

/// What the ruler put behind the page: a town out of the parts of others, or
/// something plainer.
class MixedScene extends TownScene {
  const MixedScene({
    required this.evening,
    this.backdrop = Backdrop.town,
    this.kanji = '',
    this.ink,
    this.snow = 0,
    this.sky,
    this.trees,
    this.ropes,
    this.rests,
  });
  @override
  final List<Color> evening;
  final Backdrop backdrop;

  /// The one that fills a page of kanji, and its colour.
  final String kanji;
  final Color? ink;
  @override
  final double snow;

  /// Whose moon, whose trees and whose lanterns.
  final TownScene? sky, trees, ropes;

  /// What lies on the cards.
  final LookScene? rests;

  @override
  void back(Canvas canvas, LookPage page) {
    if (backdrop == Backdrop.town) return super.back(canvas, page);
    if (backdrop != Backdrop.kanji) return;
    final side = math.min(page.width * 1.05, page.height * .8);
    drawKanji(
      canvas,
      kanji,
      Offset(page.width * (page.wide ? .72 : .56), page.height * .38),
      side,
      (ink ?? sealGold).withValues(alpha: .13),
    );
  }

  @override
  void above(Canvas canvas, LookPage page) => sky?.above(canvas, page);
  @override
  void among(Canvas canvas, LookPage page) => trees?.among(canvas, page);
  @override
  void before(Canvas canvas, LookPage page) => ropes?.before(canvas, page);
  @override
  bool get lies => rests?.lies ?? false;
  @override
  void lie(Canvas canvas, TopEdge edge, double deep, int seed) =>
      rests?.lie(canvas, edge, deep, seed);
}

/// Where a moon stands low over the roofs, next to the pagoda.
Offset lowMoon(LookPage page) => page.wide
    ? Offset(page.width * .575, page.ground - 84 * page.scale)
    : Offset(page.width * .7, page.ground - 74 * page.scale);

/// All of the page that no card covers.
Path besideCards(LookPage page) {
  final cards = Path();
  for (final card in [...page.cards, ?page.bar]) {
    cards.addRRect(card.edge);
  }
  return Path.combine(
    PathOperation.difference,
    Path()..addRect(Offset.zero & page.size),
    cards,
  );
}

void drawGlow(
  Canvas canvas,
  Offset middle,
  double radius,
  Color color,
  double light,
) => canvas.drawCircle(
  middle,
  radius,
  Paint()
    ..blendMode = BlendMode.plus
    ..shader = ui.Gradient.radial(middle, radius, [
      color.withValues(alpha: light),
      color.withValues(alpha: 0),
    ]),
);

/// A line that sags between two roofs.
class Rope {
  const Rope(this.from, this.to, this.sag);
  final Offset from, to;
  final double sag;
  double get width => to.dx - from.dx;
  Offset at(double part) =>
      Offset.lerp(from, to, part)!.translate(0, math.sin(part * math.pi) * sag);
}

/// The ropes over the town, [up] over the ground.
List<Rope> ropes(LookPage page, {required double up}) {
  final z = page.scale, low = page.ground;
  return [
    for (final (from, to, more, less)
        in page.wide
            ? const [
                (-.02, .22, 22.0, 12.0),
                (.2, .46, 12.0, 24.0),
                (.44, .72, 26.0, 14.0),
                (.7, 1.02, 14.0, 26.0),
              ]
            : const [
                (-.03, .36, 14.0, 6.0),
                (.34, .74, 6.0, 16.0),
                (.72, 1.04, 16.0, 8.0),
              ])
      Rope(
        Offset(from * page.width, low - (up + more) * z),
        Offset(to * page.width, low - (up + less) * z),
        15 * z,
      ),
  ];
}

void drawRope(Canvas canvas, Rope rope) {
  final line = Path()..moveTo(rope.from.dx, rope.from.dy);
  for (var i = 1; i <= 20; i++) {
    final at = rope.at(i / 20);
    line.lineTo(at.dx, at.dy);
  }
  canvas.drawPath(
    line,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = SkyColors.ridge,
  );
}

void drawBulb(Canvas canvas, Offset at, double radius, Color color) {
  drawGlow(canvas, at, radius * 5.5, color, .5);
  canvas.drawCircle(
    at,
    radius,
    Paint()..color = Color.lerp(color, fgBright, .3)!,
  );
}

/// A small paper lantern under [from]. Its [colors]: its heart, its rim, its
/// light and its wood.
void drawPaperLight(
  Canvas canvas,
  Offset from,
  double radius,
  List<Color> colors,
) {
  final [heart, rim, light, wood] = colors;
  final middle = from.translate(0, radius * 1.7);
  drawGlow(canvas, middle, radius * 4.2, light, .4);
  final body = Rect.fromCenter(
    center: middle,
    width: radius * 2,
    height: radius * 2.6,
  );
  canvas.drawRRect(
    RRect.fromRectXY(body, radius * .9, radius * .9),
    Paint()..shader = ui.Gradient.radial(middle, radius * 1.6, [heart, rim]),
  );
  final ring = Paint()
    ..color = wood.withValues(alpha: .28)
    ..strokeWidth = radius * .1;
  for (final y in const [-.5, 0.0, .5]) {
    canvas.drawLine(
      middle.translate(-radius * .95, y * radius),
      middle.translate(radius * .95, y * radius),
      ring,
    );
  }
  for (final y in [body.top, body.bottom]) {
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(middle.dx, y),
        width: radius * 1.1,
        height: radius * .34,
      ),
      Paint()..color = wood,
    );
  }
}

/// A fir with snow on its boughs, [high] over [foot].
void drawFir(Canvas canvas, Offset foot, double high, Color color, Color snow) {
  const tiers = 5;
  for (var i = tiers - 1; i >= 0; i--) {
    final top = foot.dy - high * (1 - i / tiers * .82);
    final down = top + high * .3, half = high * (.1 + i * .052);
    canvas
      ..drawPath(
        Path()
          ..moveTo(foot.dx, top)
          ..quadraticBezierTo(
            foot.dx + half * .3,
            down - high * .08,
            foot.dx + half,
            down,
          )
          ..quadraticBezierTo(foot.dx, down - high * .05, foot.dx - half, down)
          ..quadraticBezierTo(
            foot.dx - half * .3,
            down - high * .08,
            foot.dx,
            top,
          ),
        Paint()..color = color,
      )
      ..drawPath(
        Path()
          ..moveTo(foot.dx, top)
          ..quadraticBezierTo(
            foot.dx - half * .3,
            down - high * .08,
            foot.dx - half,
            down,
          )
          ..quadraticBezierTo(
            foot.dx - half * .34,
            down - high * .1,
            foot.dx + half * .1,
            top + high * .13,
          )
          ..close(),
        Paint()..color = snow,
      );
  }
}

/// A shrine gate, [high] over [foot].
void drawGate(Canvas canvas, Offset foot, double high, Color red, Color dark) {
  final paint = Paint()..color = red, half = high * .46;
  canvas
    ..save()
    ..translate(foot.dx, foot.dy);
  for (final side in const [-1.0, 1.0]) {
    canvas.drawPath(
      Path()..addPolygon([
        Offset(side * half * .74, -high * .9),
        Offset(side * half * .6, -high * .9),
        Offset(side * half * .68, 0),
        Offset(side * half * .84, 0),
      ], true),
      paint,
    );
  }
  Path beam(double y, double thick, double out, double lift) => Path()
    ..moveTo(-out, y - lift)
    ..quadraticBezierTo(0, y + lift, out, y - lift)
    ..lineTo(out * .97, y + thick - lift)
    ..quadraticBezierTo(0, y + thick + lift, -out * .97, y + thick - lift)
    ..close();
  canvas
    ..drawRect(
      Rect.fromLTRB(-half * .9, -high * .72, half * .9, -high * .65),
      paint,
    )
    ..drawRect(
      Rect.fromCenter(
        center: Offset(0, -high * .79),
        width: high * .09,
        height: high * .16,
      ),
      Paint()..color = dark,
    )
    ..drawPath(beam(-high * .93, high * .08, half * 1.16, high * .025), paint)
    ..drawPath(
      beam(-high, high * .07, half * 1.26, high * .03),
      Paint()..color = dark,
    )
    ..restore();
}

/// Trees between the houses. Their [leaves] go from the shaded side to the
/// lit one; without any they are bare.
void drawTrees(
  Canvas canvas,
  LookPage page, {
  required Color wood,
  List<Color> leaves = const [],
  double high = 1,
}) {
  final z = page.scale;
  for (final (i, (x, tall))
      in (page.wide
              ? const [
                  (.03, 60.0),
                  (.16, 46.0),
                  (.34, 54.0),
                  (.66, 50.0),
                  (.8, 44.0),
                  (.95, 60.0),
                ]
              : const [(.04, 50.0), (.5, 44.0), (.63, 34.0), (.97, 48.0)])
          .indexed) {
    final random = math.Random(i * 31 + 7), long = tall * high * z;
    final ends = drawBough(
      canvas,
      Offset(x * page.width, page.ground - 16 * z),
      turn: -math.pi / 2 + (random.nextDouble() - .5) * .3,
      long: long,
      thick: (leaves.isEmpty ? 4.6 : 4) * z,
      color: wood,
      seed: i * 17 + 5,
    );
    if (leaves.isEmpty) continue;
    final middle = page.ground - 16 * z - long * .78;
    final dots = [for (final _ in leaves) <Offset>[]];
    for (var k = 0; k < 420; k++) {
      final turn = random.nextDouble() * 2 * math.pi;
      final far = math.sqrt(random.nextDouble());
      // Three round clouds of leaves beside each other.
      final lump = k % 3 - 1;
      final at = Offset(
        x * page.width + (lump * .42 + math.cos(turn) * far * .42) * long,
        middle +
            (lump == 0 ? -.12 : .06) * long +
            math.sin(turn) * far * .34 * long,
      );
      final light =
          (.5 - math.sin(turn) * far * .5) * .8 + random.nextDouble() * .3;
      dots[(light * leaves.length).floor().clamp(0, leaves.length - 1)].add(at);
    }
    for (final end in ends) {
      if ((end - Offset(x * page.width, middle)).distance < long * .5) {
        dots.last.add(end);
      }
    }
    for (final (tone, of) in dots.indexed) {
      canvas.drawPoints(
        ui.PointMode.points,
        of,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = (4.6 - tone * .7) * z
          ..color = leaves[tone],
      );
    }
  }
}
