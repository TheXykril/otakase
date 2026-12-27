import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'components.dart';
import 'gold_fire.dart';

/// The paper strip over a locked profile's book. It tears left and right in
/// turn, whatever the arrow was, so the room never sees which one.
class PaperSeal extends StatefulWidget {
  const PaperSeal({
    super.key,
    required this.width,
    required this.height,
    this.tears = 0,
    this.refused = 0,
    this.checking = false,
    this.broken = false,
  });
  final double width, height;

  /// How many arrows are in, up to [most].
  final int tears;

  /// How many codes were wrong so far. One more runs gold into the tears.
  final int refused;

  /// A code is being checked: the tears glow until it is right or wrong.
  final bool checking;

  /// The code was right: the strip melts away.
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
  late final glow = AnimationController(
    vsync: this,
    duration: KageMotion.sealGlow,
  );

  /// The tears a wrong code left, which [mend] closes.
  double mending = 0;

  bool get still => MediaQuery.disableAnimationsOf(context);

  @override
  void didUpdateWidget(PaperSeal old) {
    super.didUpdateWidget(old);
    if (widget.checking && !old.checking) {
      if (still) {
        glow.value = 1;
      } else {
        glow.forward(from: 0).whenComplete(() {
          if (widget.checking) glow.repeat(min: .6, max: 1, reverse: true);
        });
      }
    } else if (!widget.checking && old.checking) {
      // What comes next goes on from this heat.
      glow.stop();
    }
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
    glow.dispose();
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
    : super(
        repaint: Listenable.merge([seal.tear, seal.mend, seal.burn, seal.glow]),
      );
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
    final w = size.width, tears = seal.tear.value, open = _open(tears);
    final heat = seal.widget.checking ? seal.glow.value : 0.0;
    canvas.save();
    // A tug on the paper with every tear.
    canvas.translate(w / 2, 0);
    canvas.rotate(math.sin((tears - tears.floor()) * math.pi) * .018);
    canvas.translate(-w / 2, 0);
    _paintHot(canvas, size, open, heat);
    canvas.restore();
  }

  /// The strip with its tears glowing by [heat], which reaches the stamp too.
  void _paintHot(Canvas canvas, Size size, List<double> open, double heat) {
    _paintStrip(canvas, size, open, heat: heat);
    if (heat > 0) {
      for (var i = 0; i < open.length; i++) {
        if (open[i] == 0) continue;
        final edge = Path()..addPolygon(_notch(i, size, open[i]), false);
        _paintHotEdge(canvas, edge, size.width, heat);
      }
    }
    _paintKanji(canvas, size, ink: Color.lerp(shu, sealEmber, heat)!);
  }

  void _paintHotEdge(Canvas canvas, Path edge, double w, double heat) => canvas
    ..drawPath(edge, _stroke(w * .07, sealEmber.withValues(alpha: heat * .4)))
    ..drawPath(edge, _stroke(w * .028, sealGold.withValues(alpha: heat)));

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
    final heat =
        math.max(seal.glow.value, _span(t, 0, .14)) * (1 - _span(t, .6, .95));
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
      if (flow < 1) _paintHotEdge(canvas, edge, w, heat);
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

  /// How far from tear [i] the melt has come at [x], up and down alike.
  static double _melted(int i, double x, double k, double t) {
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

  /// The paper turns to molten gold from the tears on, up and down, and the
  /// gold melts away behind that.
  void _paintBurn(Canvas canvas, Size size) {
    final w = size.width, t = seal.burn.value;
    if (t == 1) return;
    final all = Offset.zero & size;
    final tears = math.max(1, seal.widget.tears);
    final open = _open(tears.toDouble());

    /// What has melted by [k], and [wider] parts of the width around it. It
    /// also takes the shadow beside the paper.
    Path melt(double k, double wider, [double wobble = 0]) {
      const steps = 24;
      final path = Path(), past = w * .4;
      for (var i = 0; i < tears; i++) {
        final y = _line(i, size);
        final rim = [
          for (var s = 0; s <= steps; s++)
            switch (_melted(i, s / steps, k, wobble)) {
              0 => 0.0,
              final far => (far + wider) * w,
            },
        ];
        path.addPolygon([
          Offset(-past, y - rim.first),
          for (var s = 0; s <= steps; s++) Offset(w * s / steps, y - rim[s]),
          Offset(w + past, y - rim.last),
          Offset(w + past, y + rim.last),
          for (var s = steps; s >= 0; s--) Offset(w * s / steps, y + rim[s]),
          Offset(-past, y + rim.first),
        ], true);
      }
      return path;
    }

    Paint soft(Color color, double blur) => Paint()
      ..color = color
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * blur);

    final light = _span(t, 0, .3) * (1 - _span(t, .2, .5));
    canvas.drawRect(
      all,
      Paint()
        ..color = sealEmber.withValues(alpha: .55 * light)
        ..maskFilter = MaskFilter.blur(BlurStyle.outer, w * .11),
    );
    canvas.saveLayer(all.inflate(w * .5), Paint());
    _paintHot(canvas, size, open, seal.glow.value * (1 - _span(t, 0, .25)));
    final gold = KageMotion.sealCatch.transform(_span(t, 0, .82));
    final lit = _span(t, 0, .1);
    canvas
      ..save()
      ..clipPath(_outline(size, open))
      ..drawPath(melt(gold, .12 * lit), soft(sealChar, .04))
      ..drawPath(melt(gold, .035 * lit), soft(sealEmber, .012))
      ..drawPath(
        melt(gold, 0),
        Paint()
          ..shader = MoltenGold.shader(all, seconds: t * 2.4, grain: w * .3),
      )
      ..restore();
    final gone = KageMotion.sealCatch.transform(_span(t, .2, 1));
    if (gone > 0) {
      canvas
        ..save()
        ..clipRect(all)
        ..drawPath(
          melt(gone, .05, t),
          soft(sealGlint, .015)..blendMode = BlendMode.srcATop,
        )
        ..restore()
        ..drawPath(melt(gone, 0, t), Paint()..blendMode = BlendMode.clear);
    }
    canvas.restore();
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
