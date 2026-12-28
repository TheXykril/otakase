// The way into the ruler's editor: the logo, held on the owner's account, and
// the gold cracks that run over the page from it.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/account.dart' show AccountSession;
import 'components.dart';
import 'gold_fire.dart';
import 'ruler_parts.dart';

double _part(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// The logo in the top bar. Held on the owner's account it fills with gold
/// and opens the editor; for everybody else it is just the logo.
class RulerDoor extends StatelessWidget {
  const RulerDoor({
    super.key,
    required this.session,
    required this.onEnter,
    this.onTap,
    required this.child,
  });

  /// The account signed in here, asked as the logo is pressed.
  final AccountSession? Function() session;

  /// Told where the kanji of the logo is.
  final void Function(AccountSession owner, Offset from) onEnter;

  /// What a press does while the ruler is in.
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => HoldToFill(
    canHold: () => onTap == null && (session()?.owner ?? false),
    onTap: onTap,
    onHeld: () {
      final owner = session();
      if (owner == null) return;
      final logo = context.findRenderObject()! as RenderBox;
      onEnter(
        owner,
        // The kanji is at its left end.
        logo.localToGlobal(
          Offset(logo.size.height / 2, logo.size.height / 2),
          ancestor: Navigator.of(context).context.findRenderObject(),
        ),
      );
    },
    builder: (context, filled, _) => filled == 0
        ? child
        : ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (box) => LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [sealGold, sealGold, sealGlint, shadeClear],
              stops: [0, filled * .8, filled, filled],
            ).createShader(box),
            child: child,
          ),
  );
}

/// A crack and the smaller ones that leave it, each from its share of the
/// way on.
class Crack {
  const Crack(this.line, this.forks);
  final List<Offset> line;
  final List<(double, List<Offset>)> forks;

  /// From [from] past every edge of a page of this [size].
  static List<Crack> over(Size size, Offset from) {
    const count = 11;
    final chance = math.Random(11);
    double some(double most) => (chance.nextDouble() - .5) * most;
    final far = size.bottomRight(Offset.zero).distance;
    List<Offset> run(Offset at, double way, int steps, double step) => [
      at,
      for (var i = 0; i < steps; i++)
        at += Offset.fromDirection(
          way + some(.85),
          step * (.6 + chance.nextDouble()),
        ),
    ];
    return [
      for (var i = 0; i < count; i++)
        () {
          final way = (i + .5 + some(.55)) / count * 2 * math.pi;
          final line = run(from, way, far ~/ 44, 46);
          return Crack(line, [
            for (var j = 2; j < line.length - 1; j++)
              if (chance.nextDouble() < .34)
                (
                  j / line.length,
                  run(
                    line[j],
                    way + (chance.nextBool() ? 1 : -1) * (.8 + some(.6)),
                    2 + chance.nextInt(3),
                    28,
                  ),
                ),
          ]);
        }(),
    ];
  }
}

class GoldCracks extends CustomPainter {
  GoldCracks(this.cracks, this.way);
  final List<Crack> cracks;
  final double way;

  /// The first [share] of [line] as a blade that is [wide] where it starts
  /// and ends in a point.
  static void _blade(Path path, List<Offset> line, double share, double wide) {
    final reach = (line.length - 1) * share, whole = reach.floor();
    if (reach < .05) return;
    final points = [
      ...line.take(whole + 1),
      if (whole + 1 < line.length)
        Offset.lerp(line[whole], line[whole + 1], reach - whole)!,
    ];
    final left = <Offset>[], right = <Offset>[];
    for (final (i, point) in points.indexed) {
      final along =
          points[math.min(i + 1, points.length - 1)] -
          points[math.max(i - 1, 0)];
      if (along == Offset.zero) continue;
      final across = Offset(-along.dy, along.dx) / along.distance;
      final half = wide / 2 * (1 - .8 * i / line.length);
      left.add(point + across * half);
      right.add(point - across * half);
    }
    path.addPolygon([...left, points.last, ...right.reversed], true);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    final grown = KageMotion.enter.transform(_part(way, 0, .5));
    final light = 1 - _part(way, .55, 1);
    if (light == 0) return;
    final gold = Path();
    final wide = size.shortestSide / 90;
    for (final crack in cracks) {
      _blade(gold, crack.line, grown, wide);
      for (final (from, fork) in crack.forks) {
        _blade(gold, fork, _part(grown, from, from + .15), wide * .45);
      }
    }
    canvas
      ..saveLayer(page, Paint()..color = fgBright.withValues(alpha: light))
      ..drawPath(
        gold,
        Paint()
          ..color = sealEmber.withValues(alpha: .7)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      )
      ..drawPath(
        gold,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = sealChar,
      )
      ..drawPath(
        gold,
        Paint()..shader = MoltenGold.shader(page, seconds: way * 2, grain: 90),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(GoldCracks old) => old.way != way || old.cracks != cracks;
}
