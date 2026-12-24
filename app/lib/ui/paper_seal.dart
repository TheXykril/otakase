import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'components.dart';

/// The paper strip over a locked profile's book. It tears left and right in
/// turn, whatever the arrow was, so the room never sees which one.
class PaperSeal extends StatefulWidget {
  const PaperSeal({
    super.key,
    required this.width,
    required this.height,
    this.tears = 0,
    this.refused = 0,
    this.broken = false,
  });
  final double width, height;

  /// How many arrows are in, up to [most].
  final int tears;

  /// How many codes were wrong so far. One more runs gold into the tears.
  final int refused;

  /// The code was right: the strip burns away.
  final bool broken;

  static const most = 8;

  /// A strip is this much taller than it is wide.
  static const shape = 3.3;

  @override
  State<PaperSeal> createState() => _PaperSealState();
}

class _PaperSealState extends State<PaperSeal> with TickerProviderStateMixin {
  late final tear = AnimationController(
    vsync: this,
    value: widget.tears.toDouble(),
    upperBound: PaperSeal.most.toDouble(),
  );
  late final mend = AnimationController(
    vsync: this,
    duration: KageMotion.sealMend,
  );
  late final burn = AnimationController(
    vsync: this,
    duration: KageMotion.sealBurn,
  );

  /// The tears a wrong code left, which [mend] closes.
  double mending = 0;

  bool get still => MediaQuery.disableAnimationsOf(context);

  @override
  void didUpdateWidget(PaperSeal old) {
    super.didUpdateWidget(old);
    if (widget.broken && !old.broken) {
      if (still) {
        burn.value = 1;
      } else {
        burn.forward();
      }
    } else if (widget.refused != old.refused) {
      mending = old.tears.toDouble();
      tear.value = widget.tears.toDouble();
      if (!still) mend.forward(from: 0);
    } else if (widget.tears != old.tears) {
      // The next try does not wait for the paper to mend.
      mend.value = 0;
      if (still) {
        tear.value = widget.tears.toDouble();
      } else {
        tear.animateTo(
          widget.tears.toDouble(),
          duration: KageMotion.sealTear,
          curve: KageMotion.enter,
        );
      }
    }
  }

  @override
  void dispose() {
    tear.dispose();
    mend.dispose();
    burn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(widget.width, widget.height),
      painter: _SealPainter(this),
    ),
  );
}

class _SealPainter extends CustomPainter {
  _SealPainter(this.seal)
    : super(repaint: Listenable.merge([seal.tear, seal.mend, seal.burn]));
  final _PaperSealState seal;

  // One torn edge, from the paper's side to the tip and back, as parts of
  // the strip's width.
  static const _upper = [(0.0, -.06), (.15, -.034), (.2, -.052), (.41, -.012)];
  static const _tip = (.56, .012);
  static const _lower = [(.37, .026), (.29, .056), (.13, .036), (0.0, .066)];

  // No two tears are the same length.
  static const _reach = [1.0, .84, .95, 1.1, .88, 1.04, .92, 1.06];

  /// Part of [t] between [from] and [to].
  static double _span(double t, double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);

  /// The same scattered number from 0 to 1 for [i] in every frame.
  static double _scatter(int i) {
    final x = math.sin(i * 127.1 + 311.7) * 43758.5453;
    return x - x.floorToDouble();
  }

  static double _line(int i, Size size) => size.height * (.36 + i * .077);
  static bool _left(int i) => i.isEven;

  /// How far each tear is open after [tears] arrows.
  static List<double> _open(double tears) =>
      List.generate(PaperSeal.most, (i) => (tears - i).clamp(0.0, 1.0));

  /// Tear [i], pulled [open] into the paper and gaping by [gap].
  List<Offset> _notch(int i, Size size, double open, [double gap = 1]) {
    final w = size.width, y = _line(i, size);
    return [
      for (final (dx, dy) in [..._upper, _tip, ..._lower])
        Offset(
          _left(i) ? dx * w * open * _reach[i] : w - dx * w * open * _reach[i],
          y + dy * w * open * gap,
        ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (seal.burn.value > 0) return _paintBurn(canvas, size);
    if (seal.mend.isAnimating) return _paintMend(canvas, size);
    final w = size.width, tears = seal.tear.value;
    canvas.save();
    // A tug on the paper with every tear.
    canvas.translate(w / 2, 0);
    canvas.rotate(math.sin((tears - tears.floor()) * math.pi) * .018);
    canvas.translate(-w / 2, 0);
    _paintStrip(canvas, size, _open(tears));
    _paintKanji(canvas, size);
    canvas.restore();
  }

  Path _outline(Size size, List<double> open) {
    final w = size.width, h = size.height;
    return Path()..addPolygon([
      Offset.zero,
      Offset(w, 0),
      for (var i = 0; i < open.length; i++)
        if (!_left(i) && open[i] > 0) ..._notch(i, size, open[i]),
      Offset(w, h),
      Offset(0, h),
      for (var i = open.length - 1; i >= 0; i--)
        if (_left(i) && open[i] > 0) ..._notch(i, size, open[i]).reversed,
    ], true);
  }

  void _paintStrip(
    Canvas canvas,
    Size size,
    List<double> open, {
    double heat = 0,
  }) {
    final w = size.width;
    final paper = _outline(size, open);
    canvas.drawPath(
      paper.shift(Offset(0, w * .03 * (1 - heat))),
      Paint()
        ..color = Color.lerp(shade40, sealEmber, heat * .8)!
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          w * (.03 + .09 * heat),
        ),
    );
    canvas
      ..drawPath(paper, Paint()..color = sealPaper)
      ..drawPath(paper, _stroke(1, sealEdge));
    canvas.save();
    canvas.clipPath(paper);
    canvas.drawRect(
      (Offset.zero & size).deflate(w * .07),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, w * .015)
        ..color = shu,
    );
    canvas.restore();
    final fibre = _stroke(math.max(1, w * .022), sealFibre)
      ..strokeCap = StrokeCap.butt;
    for (var i = 0; i < open.length; i++) {
      if (open[i] > 0) {
        canvas.drawPath(
          Path()..addPolygon(_notch(i, size, open[i]), false),
          fibre,
        );
      }
    }
  }

  static Paint _stroke(double width, Color color) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width
    ..color = color;

  /// The tears glow, molten gold runs into them from the paper's edge, the
  /// last tear first, then it sets, shines and cools to whole paper.
  void _paintMend(Canvas canvas, Size size) {
    final w = size.width, h = size.height, t = seal.mend.value;
    final open = _open(seal.mending);
    final heat = _span(t, 0, .14) * (1 - _span(t, .6, .95));
    final set = KageMotion.move.transform(_span(t, .54, .72));
    final cool = _span(t, .8, 1);
    // Under gold in every tear the paper is whole.
    final whole = t >= .54;

    canvas.save();
    final shake = _span(t, 0, .24);
    canvas.translate(math.sin(shake * math.pi * 6) * w * .05 * (1 - shake), 0);
    _paintStrip(canvas, size, whole ? const [] : open, heat: heat);

    for (var i = 0; i < open.length; i++) {
      if (open[i] == 0) continue;
      final from = .1 + (seal.mending - 1 - i) / PaperSeal.most * .22;
      final flow = KageMotion.enter.transform(_span(t, from, from + .24));
      final y = _line(i, size);
      final notch = _notch(i, size, open[i], 1 - .72 * set);
      final edge = Path()..addPolygon(notch, false);
      if (flow < 1) {
        canvas.drawPath(
          edge,
          _stroke(w * .07, sealEmber.withValues(alpha: heat * .4)),
        );
        canvas.drawPath(
          edge,
          _stroke(w * .028, sealGold.withValues(alpha: heat)),
        );
      }
      if (flow == 0) continue;
      final reach = _tip.$1 * w * _reach[i] * flow;
      final shine = 1 - cool;
      final filled = flow < 1 ? reach : w;
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(_left(i) ? 0 : w - filled, 0, _left(i) ? filled : w, h),
      );
      final pool = Path()..addPolygon(notch, true);
      canvas.drawPath(
        pool,
        _stroke(w * .11, sealEmber.withValues(alpha: .55 * heat * shine))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * .025),
      );
      final gold = Paint()
        ..shader = ui.Gradient.linear(
          Offset(_left(i) ? 0 : w, y),
          Offset(w * (_left(i) ? .6 : .4), y + w * .06),
          [
            for (final color in [
              sealGold,
              Color.lerp(sealGlint, sealGold, set * .7)!,
              sealGold,
            ])
              color.withValues(alpha: shine),
          ],
          const [0, .45, .9],
        );
      canvas.drawPath(pool, gold);
      canvas.drawPath(
        pool,
        gold
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = w * .022,
      );
      canvas.restore();
      if (flow < 1) {
        _paintSpark(
          canvas,
          Offset(_left(i) ? reach : w - reach, y + w * .01),
          w * .04,
          sealGlint,
          1,
        );
      }
    }

    // The heat reaches the stamp too.
    _paintKanji(
      canvas,
      size,
      ink: Color.lerp(shu, sealEmber, heat)!,
      scale: 1 + .07 * math.sin(_span(t, .5, .82) * math.pi),
    );

    final glint = _span(t, .56, .88);
    if (glint > 0 && glint < 1) {
      final x = w * (-.5 + glint * 2);
      canvas.save();
      canvas.clipRect(Offset.zero & size);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(x - w * .3, h * .5),
            Offset(x + w * .3, h * .5 + w * .2),
            [
              sealGlint.withValues(alpha: 0),
              sealGlint.withValues(alpha: .85),
              sealGlint.withValues(alpha: 0),
            ],
            const [0, .5, 1],
          ),
      );
      canvas.restore();
    }
    canvas.restore();

    for (var i = 0; i < 16; i++) {
      final int tear = i % math.max(1, seal.mending.round());
      final age = _span(t, .16 + _scatter(i) * .36, .58 + _scatter(i) * .36);
      final side = _scatter(i + 40) * .5;
      _paintSpark(
        canvas,
        Offset(
          w * (_left(tear) ? side : 1 - side) + math.sin(age * 5 + i) * w * .08,
          _line(tear, size) - age * w * (.35 + _scatter(i + 20) * .5),
        ),
        w * .022 * (1 - age * .5),
        i.isEven ? sealGold : sealEmber,
        age == 0 ? 0 : 1 - age,
      );
    }
  }

  void _paintSpark(
    Canvas canvas,
    Offset at,
    double radius,
    Color color,
    double alpha,
  ) {
    if (alpha <= 0) return;
    canvas.drawCircle(
      at,
      radius * 2.4,
      Paint()..color = sealEmber.withValues(alpha: alpha * .2),
    );
    canvas.drawCircle(
      at,
      radius,
      Paint()..color = color.withValues(alpha: alpha),
    );
  }

  /// How far from tear [i] the paper has burnt at [x], up and down alike.
  static double _burnt(int i, double x, double k, double t) {
    final far = _left(i) ? x : 1 - x;
    final reach = _tip.$1 * _reach[i] + k * 1.7;
    if (far >= reach) return 0;
    final ragged =
        math.sin(x * 13 + i * 2.3) * .05 +
        math.sin(x * 29 + i + t * 9) * .028 +
        math.sin(x * 6 - i * 1.7) * .06;
    final round = math.sqrt(1 - far * far / reach / reach);
    return math.max(0, (.05 + k * 1.85) * round + ragged * math.min(1, k * 6));
  }

  /// Golden fire starts in the tears and eats the paper up and down from
  /// there, in front of a burst of light.
  void _paintBurn(Canvas canvas, Size size) {
    final w = size.width, h = size.height, t = seal.burn.value;
    if (t == 1) return;
    final tears = math.max(1, seal.widget.tears);
    final open = _open(tears.toDouble());
    final k = KageMotion.sealCatch.transform(_span(t, .06, .72));

    final light = _span(t, .04, .4) * (1 - _span(t, .56, 1));
    canvas.save();
    canvas.translate(w / 2, h * .48);
    canvas.scale(w * 1.1, h * .56);
    canvas.drawCircle(
      Offset.zero,
      1,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            Color.lerp(
              sealGold,
              sealGlint,
              light,
            )!.withValues(alpha: .9 * light),
            sealGold.withValues(alpha: .5 * light),
            sealGold.withValues(alpha: 0),
          ],
          const [0, .45, 1],
        ),
    );
    canvas.restore();

    const steps = 16;
    // [past] also takes the shadow beside the paper.
    Path hole(double wider, {double past = 0}) {
      final path = Path();
      for (var i = 0; i < tears; i++) {
        final y = _line(i, size);
        final burnt = [
          for (var s = 0; s <= steps; s++) _burnt(i, s / steps, k, t),
        ];
        double rim(int s) => burnt[s] == 0 ? 0 : (burnt[s] + wider) * w;
        path.addPolygon([
          Offset(-past, y - rim(0)),
          for (var s = 0; s <= steps; s++) Offset(w * s / steps, y - rim(s)),
          Offset(w + past, y - rim(steps)),
          Offset(w + past, y + rim(steps)),
          for (var s = steps; s >= 0; s--) Offset(w * s / steps, y + rim(s)),
          Offset(-past, y + rim(0)),
        ], true);
      }
      return path;
    }

    if (k < 1) {
      canvas.saveLayer((Offset.zero & size).inflate(w * .4), Paint());
      _paintStrip(canvas, size, open);
      _paintKanji(canvas, size);
      final lit = _span(t, 0, .12);
      canvas.save();
      canvas.clipRect(Offset.zero & size);
      canvas.drawPath(
        hole(.1 * lit),
        Paint()
          ..blendMode = BlendMode.srcATop
          ..color = sealChar
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * .035),
      );
      for (final (wider, color) in [(.05, sealEmber), (.025, sealGlint)]) {
        canvas.drawPath(
          hole(wider * lit),
          Paint()
            ..blendMode = BlendMode.srcATop
            ..color = color,
        );
      }
      canvas.restore();
      canvas.drawPath(
        hole(0, past: w * .4),
        Paint()..blendMode = BlendMode.clear,
      );
      canvas.restore();

      final blaze = _span(k, .01, .08) * (1 - _span(k, .85, 1));
      // A rim that left the paper on one side burns on in separate stretches.
      final top = [<Offset>[]], bottom = [<Offset>[]];
      void follow(List<List<Offset>> rims, double x, double y) {
        if (y > 0 && y < h) {
          rims.last.add(Offset(x * w, y));
        } else if (rims.last.isNotEmpty) {
          rims.add([]);
        }
      }

      for (var s = 0; s <= steps; s++) {
        final x = s / steps;
        var high = h, low = 0.0;
        for (var i = 0; i < tears; i++) {
          final burnt = _burnt(i, x, k, t) * w;
          if (burnt == 0) continue;
          high = math.min(high, _line(i, size) - burnt);
          low = math.max(low, _line(i, size) + burnt);
        }
        follow(top, x, high);
        follow(bottom, x, low);
      }
      for (final rim in top) {
        _paintFire(canvas, rim, w * .34, w, t, blaze);
      }
      for (final rim in bottom) {
        _paintFire(canvas, rim, w * .62, w, t, blaze);
      }
    }

    for (var i = 0; i < 30; i++) {
      final born = .04 + _scatter(i) * .5;
      final age = _span(t, born, born + .42);
      final spread = (_scatter(i + 60) - .5) * 2;
      final start =
          h * (.36 + (tears - 1) * .0385) + spread * h * (.1 + born * .75);
      _paintSpark(
        canvas,
        Offset(
          w * _scatter(i + 9) + math.sin(age * 6 + i) * w * .14,
          start - age * h * (.14 + _scatter(i + 30) * .24),
        ),
        w * (.02 + _scatter(i + 5) * .014) * (1 - age * .5),
        switch (i % 3) {
          0 => sealEmber,
          1 => sealGold,
          _ => sealGlint,
        },
        age == 0 ? 0 : 1 - age,
      );
    }
  }

  /// Tongues of fire, up to [tall], along the [rim] of the burning paper.
  void _paintFire(
    Canvas canvas,
    List<Offset> rim,
    double tall,
    double w,
    double t,
    double alpha,
  ) {
    if (rim.length < 2) return;
    for (final (part, color) in [
      (1.0, sealEmber.withValues(alpha: alpha * .7)),
      (.68, sealGold.withValues(alpha: alpha * .85)),
      (.36, sealGlint.withValues(alpha: alpha * .95)),
    ]) {
      final fire = Path()..moveTo(rim.first.dx, rim.first.dy + w * .03);
      for (var i = 1; i < rim.length; i++) {
        final from = rim[i - 1], to = rim[i];
        final column = (to.dx / w * 16).round();
        final flicker =
            .55 +
            .25 * math.sin(t * 38 + column * 2.4) +
            .2 * math.sin(t * 23 - column * 1.3);
        final tip = Offset(
          (from.dx + to.dx) / 2 +
              math.sin(t * 19 + column * .9) * w * .06 * part,
          math.min(from.dy, to.dy) -
              tall * part * flicker * (.45 + _scatter(column) * .75),
        );
        fire
          ..quadraticBezierTo(
            from.dx,
            from.dy - tall * .12 * part,
            tip.dx,
            tip.dy,
          )
          ..quadraticBezierTo(
            to.dx + w * .01,
            to.dy - tall * .16 * part,
            to.dx,
            to.dy - (i == rim.length - 1 ? 0 : tall * .1 * part),
          );
      }
      for (final point in rim.reversed) {
        fire.lineTo(point.dx, point.dy + w * .03);
      }
      canvas.drawPath(
        fire..close(),
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * .012),
      );
    }
  }

  void _paintKanji(
    Canvas canvas,
    Size size, {
    Color ink = shu,
    double scale = 1,
  }) {
    final w = size.width;
    final text = TextPainter(
      text: TextSpan(
        text: '封',
        style: TextStyle(
          fontFamily: 'NotoSerifJPMarks',
          fontWeight: FontWeight.w900,
          fontSize: w * .62 * scale,
          height: 1,
          color: ink,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(
      canvas,
      Offset((w - text.width) / 2, w * .545 - text.height / 2),
    );
    text.dispose();
  }

  @override
  bool shouldRepaint(_SealPainter old) => false;
}
