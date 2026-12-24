// The paper seal's gold fire for anything else that burns. Nothing stands out
// of a thing: molten gold flows inside its shape, and runs along lines like
// a fuse.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'tokens.dart';

double _span(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// The same scattered number between 0 and 1 for the same [i].
double _scatter(int i) {
  final v = math.sin(i * 127.1 + 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// The seconds a fire has burned. It moves 24 times a second, burns for
/// [KageMotion.fireBurn] and sinks to a glow, so that a page left open does
/// not draw for ever. One that is [lasting] burns until it is put out.
class FireClock extends ChangeNotifier {
  FireClock(TickerProvider vsync, {this.lasting = false}) {
    _ticker = vsync.createTicker(_tick);
  }
  late final Ticker _ticker;
  final bool lasting;

  /// Everything has caught.
  static const calm = 3.0;

  double get seconds => _seconds;
  double _seconds = 0;

  /// 1 while it burns, 0 once it only glows.
  double get heat => lasting
      ? 1
      : 1 -
            _span(
              (_seconds - _in(KageMotion.fireBurn)) / _in(KageMotion.fireSink),
              0,
              1,
            );

  static double _in(Duration time) => time.inMilliseconds / 1000;

  /// Lights it from the start, or shows it burning without moving.
  void light({bool still = false}) {
    _ticker.stop();
    _seconds = still ? calm : 0;
    if (!still) _ticker.start();
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    final now = (elapsed.inMicroseconds * 24 ~/ 1000000) / 24;
    if (now == _seconds) return;
    _seconds = now;
    if (heat == 0) _ticker.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Gold that flows, to paint a number, a kanji, a bar or a line with.
abstract final class MoltenGold {
  static ui.FragmentShader? _flow;

  /// Gets it ready as the app starts. Until then, and where the graphics chip
  /// can't draw it, the gold stands still.
  static Future<void> load() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/molten_gold.frag',
      );
      _flow = program.fragmentShader();
    } catch (e) {
      debugPrint('Molten gold stands still: $e');
    }
  }

  static final _deep = Color.lerp(sealGold, sealChar, .3)!,
      _light = Color.lerp(sealGold, sealGlint, .35)!;

  /// The gold in [box] after [seconds], with bands about [grain] wide. In a
  /// bar it flows [along] to the right end and is brightest there. Draw with
  /// it before asking for the next one.
  static Shader shader(
    Rect box, {
    required double seconds,
    required double grain,
    double heat = 1,
    bool along = false,
  }) {
    final flow = _flow;
    if (flow == null) {
      return LinearGradient(
        begin: along ? Alignment.centerLeft : Alignment.topCenter,
        end: along ? Alignment.centerRight : Alignment.bottomCenter,
        colors: along
            ? const [sealGold, sealGold, sealGlint]
            : [sealGold, _light, sealGold, _deep],
        stops: along ? const [0, .6, 1] : const [0, .35, .7, 1],
      ).createShader(box);
    }
    for (final (i, value) in [
      box.left,
      box.top,
      box.width,
      box.height,
      seconds,
      grain,
      along ? 1.0 : 0.0,
      heat,
      for (final Color(:r, :g, :b) in [_deep, sealGold, _light, sealGlint]) ...[
        r,
        g,
        b,
        1.0,
      ],
    ].indexed) {
      flow.setFloat(i, value);
    }
    return flow;
  }
}

/// A line the fire runs along [from] one second [to] another.
class FireLine {
  FireLine(Path path, {required this.from, required this.to, this.width = 3})
    : _path = path.computeMetrics().first;

  /// Round [box] both ways from the place nearest to [near].
  static List<FireLine> round(
    RRect box, {
    required Offset near,
    required double from,
    required double to,
    double width = 3,
  }) {
    final whole = (Path()..addRRect(box)).computeMetrics().first;
    final length = whole.length, half = length / 2;
    Offset at(double d) => whole.getTangentForOffset(d % length)!.position;
    var start = 0.0;
    for (var d = 0.0; d < length; d += 2) {
      if ((at(d) - near).distanceSquared < (at(start) - near).distanceSquared) {
        start = d;
      }
    }
    return [
      for (final way in [1, -1])
        FireLine(
          Path()..addPolygon([
            for (var d = 0.0; d < half; d += 1.5) at(start + way * d),
            at(start + way * half),
          ], false),
          from: from,
          to: to,
          width: width,
        ),
    ];
  }

  final double from, to, width;
  final ui.PathMetric _path;

  double _burnt(double seconds) => _path.length * _span(seconds, from, to);

  /// What has caught by now, or nothing.
  Path? _lit(double seconds) {
    final burnt = _burnt(seconds);
    return burnt == 0 ? null : _path.extractPath(0, burnt);
  }
}

Paint _stroke(double width, Color color, [double soft = 0]) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..strokeWidth = width
  ..color = color
  ..maskFilter = soft == 0 ? null : MaskFilter.blur(BlurStyle.normal, soft);

/// The [lines] that have caught after [seconds], as glowing molten gold with
/// a bright head where the fire runs on.
void paintFuse(
  Canvas canvas,
  List<FireLine> lines, {
  required double seconds,
  double heat = 1,
}) {
  final lit = [
    for (final line in lines)
      if (line._lit(seconds) case final path?) (line.width, path),
  ];
  for (final (width, path) in lit) {
    canvas.drawPath(
      path,
      _stroke(
        width * 2.4,
        sealEmber.withValues(alpha: .25 + .3 * heat),
        width * 2,
      ),
    );
  }
  for (final (width, path) in lit) {
    canvas.drawPath(
      path,
      _stroke(width, sealGold)
        ..shader = MoltenGold.shader(
          path.getBounds().inflate(width),
          seconds: seconds,
          grain: 20,
          heat: heat,
        ),
    );
  }
  _paintHeads(canvas, lines, seconds);
}

void _paintHeads(Canvas canvas, List<FireLine> lines, double seconds) {
  for (final line in lines) {
    final burnt = line._burnt(seconds);
    if (burnt == 0 || burnt == line._path.length) continue;
    final at = line._path.getTangentForOffset(burnt)!.position;
    for (final (size, color) in [(7.0, sealGold), (3.5, sealGlint)]) {
      canvas.drawCircle(
        at,
        size,
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, size / 2),
      );
    }
  }
}

/// From [a] to [b] in [parts] that go up to [off] astray.
List<Offset> _jagged(Offset a, Offset b, int parts, double off, int seed) {
  final way = b - a, across = Offset(-way.dy, way.dx) / way.distance;
  double chance(int i) => _scatter(seed * 2 + i) - .5;
  return [
    a,
    for (var i = 1; i < parts; i++)
      a +
          way * ((i + chance(i) * .5) / parts) +
          across * (chance(i + 40) * 2 * off),
    b,
  ];
}

/// A crack from [a] to [b] for a [FireLine].
Path jaggedPath(Offset a, Offset b, {int seed = 0}) => Path()
  ..addPolygon(
    _jagged(a, b, math.max(3, (b - a).distance ~/ 45), 8, seed),
    false,
  );

/// A kanji that breaks along a burning crack and catches fire inside.
class BurningMark {
  /// Fills [box]. The crack runs through it towards [toward], and has
  /// reached [end] by the second [to].
  BurningMark(
    String mark, {
    required this.box,
    required Offset toward,
    this.from = .25,
    this.to = .75,
  }) : _mark = TextPainter(
         text: TextSpan(
           text: mark,
           style: TextStyle(
             fontFamily: 'NotoSerifJP',
             fontFamilyFallback: const ['NotoSansJP'],
             fontWeight: FontWeight.w900,
             fontSize: box.height,
             height: 1,
             color: shu,
           ),
         ),
         textDirection: TextDirection.ltr,
       )..layout() {
    var seed = mark.codeUnitAt(0);
    List<Offset> jagged(Offset a, Offset b, int parts, double off) =>
        _jagged(a, b, parts, off, seed += parts);
    final size = box.shortestSide, middle = box.center;
    final way = (toward - middle).direction;

    /// Where the box ends that way.
    Offset edge(double direction) {
      final to = Offset.fromDirection(direction);
      return middle +
          Offset(to.dx * box.width, to.dy * box.height) *
              (.47 / math.max(to.dx.abs(), to.dy.abs()));
    }

    // A crack that would run straight across or down slants instead, and
    // comes from above.
    final slant = .5 * math.cos(way * 2).abs() * (math.cos(way) < 0 ? -1 : 1);
    end = edge(way);
    _seam = jagged(edge(way + math.pi + slant), end, 9, size * .043);
    FireLine line(List<Offset> points, double lit, double burnt, double wide) =>
        FireLine(
          Path()..addPolygon(points, false),
          from: lit,
          to: burnt,
          width: size * wide,
        );
    cracks = [
      line(_seam, from, to, .014),
      for (final (at, turn, long) in [
        (3, .95, .42),
        (5, -1.0, .42),
        (6, 1.05, .36),
      ])
        () {
          final far = _seam[at] + Offset.fromDirection(way + turn, size * long);
          final lit = from + (to - from) * at / 9;
          return line(
            jagged(
              _seam[at],
              Offset(
                far.dx.clamp(box.left, box.right),
                far.dy.clamp(box.top, box.bottom),
              ),
              4,
              size * .028,
            ),
            lit,
            lit + .28,
            .009,
          );
        }(),
    ];
  }

  final Rect box;
  final double from, to;
  final TextPainter _mark;
  late final List<Offset> _seam;

  /// What burns in it, for [paintFuse].
  late final List<FireLine> cracks;

  /// Where the crack leaves it.
  late final Offset end;

  void paint(Canvas canvas, double seconds, {double heat = 1}) {
    final size = box.shortestSide;
    canvas.saveLayer(
      box.inflate(size * .05),
      Paint()..color = shu.withValues(alpha: _span(seconds, 0, .2)),
    );
    final apart = KageMotion.enter.transform(_span(seconds, to - .1, to + .35));
    final along = _seam.last - _seam.first;
    final far = along / along.distance * size * 3;
    final across = Offset(-far.dy, far.dx);
    for (final side in [1.0, if (apart > 0) -1.0]) {
      canvas.save();
      if (apart > 0) {
        canvas.clipPath(
          Path()..addPolygon([
            _seam.first - far,
            ..._seam,
            _seam.last + far,
            _seam.last + far + across * side,
            _seam.first - far + across * side,
          ], true),
        );
      }
      if (side < 0) {
        canvas.translate(size * .016 * apart, -size * .012 * apart);
      }
      _mark.paint(
        canvas,
        box.center - Offset(_mark.width / 2, _mark.height / 2),
      );
      canvas.restore();
    }
    // It melts from the crack on, behind an edge of embers.
    final melted = _span(seconds, from + .2, to + 1);
    final all = box.inflate(size * .05);
    void pour(BlendMode mode) => canvas.drawRect(
      all,
      Paint()
        ..blendMode = mode
        ..shader = MoltenGold.shader(
          box,
          seconds: seconds,
          grain: size * .3,
          heat: heat,
        ),
    );
    if (melted == 1) {
      pour(BlendMode.srcATop);
    } else if (cracks.first._lit(seconds) case final seam? when melted > 0) {
      final wide = size * 2.4 * KageMotion.sealCatch.transform(melted);
      canvas
        ..drawPath(
          seam,
          _stroke(wide + size * .1, sealEmber, size * .02)
            ..blendMode = BlendMode.srcATop,
        )
        ..saveLayer(all, Paint()..blendMode = BlendMode.srcATop)
        ..drawPath(seam, _stroke(wide, sealGold, size * .01));
      pour(BlendMode.srcIn);
      canvas.restore();
    }
    // Scorched along the cracks.
    for (final line in cracks) {
      if (line._lit(seconds) case final path?) {
        canvas.drawPath(
          path,
          _stroke(line.width * 4, sealChar, line.width)
            ..blendMode = BlendMode.srcATop,
        );
      }
    }
    canvas.restore();
  }

  void dispose() => _mark.dispose();
}
