// Brush strokes and big words in molten gold.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/world.dart';
import 'gold_fire.dart';
import 'tokens.dart';

/// One stroke of a brush, ready to paint up to any length of it.
class InkStroke {
  /// Along [points], [brush] wide. The same [seed] gives the same bristles.
  /// A stroke still being drawn is not [lifted]: its end is wet.
  InkStroke(
    List<Offset> points, {
    required this.brush,
    this.seed = 0,
    this.lifted = true,
  }) {
    _line = _evenly(_rounded(points), brush * _step);
    length = (_line.length - 1) * brush * _step;
  }
  final double brush;
  final int seed;
  final bool lifted;
  static const _step = .1;

  /// How much of a drawing it is. A dot takes time too.
  double get weight => math.max(length, brush);

  /// Points along the middle, all as far apart.
  late final List<Offset> _line;
  late final double length;

  /// Corners cut a few times, so that a finger's line looks drawn in one go.
  static List<Offset> _rounded(List<Offset> points) {
    var line = points;
    for (var i = 0; i < 3 && line.length > 2; i++) {
      line = [
        line.first,
        for (var j = 0; j + 1 < line.length; j++) ...[
          Offset.lerp(line[j], line[j + 1], .25)!,
          Offset.lerp(line[j], line[j + 1], .75)!,
        ],
        line.last,
      ];
    }
    return line;
  }

  static List<Offset> _evenly(List<Offset> line, double step) {
    final out = [line.first];
    var left = step;
    for (var i = 0; i + 1 < line.length; i++) {
      final way = line[i + 1] - line[i], long = way.distance;
      var at = left;
      for (; at <= long; at += step) {
        out.add(line[i] + way * (at / long));
      }
      left = at - long;
    }
    return out;
  }

  /// Half the width at [i]: pressed down at the start, thinner where it
  /// leaves the board.
  double _half(int i) {
    final from = i * _step, to = (_line.length - 1 - i) * _step;
    final landed = 1 - (from / .6).clamp(0.0, 1.0);
    final pressed = 1 - .22 * landed * landed;
    final left = lifted ? .8 + .2 * (to / 1.6).clamp(0.0, 1.0) : 1.0;
    final hand = 1 + .05 * math.sin(from * 1.3 + seed);
    return brush / 2 * pressed * left * hand;
  }

  Offset _across(int i) {
    final way =
        _line[math.min(i + 1, _line.length - 1)] - _line[math.max(i - 1, 0)];
    return way == Offset.zero
        ? Offset.zero
        : Offset(-way.dy, way.dx) / way.distance;
  }

  /// The ink of the first [drawn] of the stroke, in white.
  void paint(Canvas canvas, double drawn) {
    final last = _index(drawn);
    if (last < _line.length - 1) {
      _paint(canvas, last);
    } else {
      canvas.drawPicture(_whole);
    }
  }

  late final ui.Picture _whole = () {
    final recorder = ui.PictureRecorder();
    _paint(Canvas(recorder), _line.length - 1);
    return recorder.endRecording();
  }();

  void _paint(Canvas canvas, int last) {
    final ink = Paint()..color = fgBright;
    canvas.drawCircle(_line.first, _half(0), ink);
    if (last == 0) return;
    final wet = math.min(last, _wet);
    canvas.drawPath(
      _band(0, math.min(last, wet + 1), (_) => -1, (_) => 1),
      ink,
    );
    // The two sides cross in a sharp turn; a round of ink covers it.
    for (var i = 2; i <= wet; i++) {
      if (_turn(i) > .35) canvas.drawCircle(_line[i], _half(i), ink);
    }
    if (last > wet) {
      _dry(canvas, wet, last, ink);
    } else {
      canvas.drawCircle(_line[last], _half(last), ink);
    }
  }

  /// From one point to another, between two places across the brush, which
  /// is -1 to 1 wide.
  Path _band(
    int from,
    int to,
    double Function(int i) left,
    double Function(int i) right,
  ) => Path()
    ..addPolygon([
      for (var i = from; i <= to; i++)
        _line[i] + _across(i) * (_half(i) * left(i)),
      for (var i = to; i >= from; i--)
        _line[i] + _across(i) * (_half(i) * right(i)),
    ], true);

  /// The point [drawn] along the stroke.
  int _index(double drawn) =>
      drawn >= length ? _line.length - 1 : drawn ~/ (brush * _step);

  double _turn(int i) {
    if (i + 1 >= _line.length) return 0;
    final before = _line[i] - _line[i - 1], after = _line[i + 1] - _line[i];
    final turn = (after.direction - before.direction).abs();
    return math.min(turn, 2 * math.pi - turn);
  }

  /// The last point before a long stroke runs dry.
  int get _wet => !lifted || length < brush * 2.2
      ? _line.length - 1
      : (_line.length * .5).round();

  /// The brush runs out of ink: gaps open between its bristles, the outer
  /// ones first, and they leave the board one by one.
  void _dry(Canvas canvas, int from, int last, Paint ink) {
    const bristles = 12;
    final chance = math.Random(seed * 31 + 7);
    final long = _line.length - from;
    final gaps = [
      for (var b = 0; b <= bristles; b++)
        (
          at: b == 0 || b == bristles
              ? b * 2 / bristles - 1
              : b * 2 / bristles - 1 + (chance.nextDouble() - .5) * .08,
          opens:
              from +
              long *
                  (.75 -
                      .5 * (b * 2 / bristles - 1).abs() -
                      .2 * chance.nextDouble()),
          wide: b == 0 || b == bristles
              ? 0.0
              : .02 + .07 * math.pow(chance.nextDouble(), 2),
        ),
    ];
    for (var b = 0; b < bristles; b++) {
      final end = math.min(
        last,
        _line.length - 1 - (chance.nextDouble() * .4 / _step).round(),
      );
      if (end <= from) continue;

      /// Closed gaps overlap a little, or a hairline shows between them.
      double gap(int i, int g) => i < gaps[g].opens
          ? -.05
          : gaps[g].wide * ((i - gaps[g].opens) / 9).clamp(0, 1);
      canvas.drawPath(
        _band(
          from,
          end,
          (i) => gaps[b].at + gap(i, b),
          (i) => gaps[b + 1].at - gap(i, b + 1),
        ),
        ink,
      );
    }
  }

  /// The middle of the first [drawn] of the stroke, for its light, which
  /// ends before the last thin bristles do.
  List<Offset> middle(double drawn) {
    if (_line.length == 1) {
      return [_line.first, _line.first + const Offset(.1, 0)];
    }
    final end = _wet == _line.length - 1 ? _wet : _line.length - 6;
    return _line.sublist(0, math.min(_index(drawn), end) + 1);
  }

  /// Where the brush is after [drawn].
  Offset at(double drawn) => _line[_index(drawn)];

  Rect get bounds {
    var box = _line.first & Size.zero;
    for (final point in _line) {
      box = box.expandToInclude(point & Size.zero);
    }
    return box.inflate(brush / 2);
  }
}

/// [strokes] in flowing gold, the first [drawn] of their length together.
void paintGoldInk(
  Canvas canvas,
  List<InkStroke> strokes, {
  required double seconds,
  double heat = 1,
  double drawn = double.infinity,
}) {
  var left = drawn;
  final shown = <(InkStroke, double)>[];
  for (final stroke in strokes) {
    if (left <= 0) break;
    shown.add((stroke, left));
    left -= stroke.weight;
  }
  if (shown.isEmpty) return;
  final box = shown
      .map((s) => s.$1.bounds)
      .reduce((a, b) => a.expandToInclude(b));
  final brush = strokes.first.brush;
  final light = Path();
  for (final (stroke, long) in shown) {
    light.addPolygon(stroke.middle(long), false);
  }
  canvas
    ..drawPath(
      light,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = brush * 1.1
        ..color = sealGold.withValues(alpha: .28 + .14 * heat)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, brush * .22),
    )
    ..saveLayer(box.inflate(2), Paint());
  for (final (stroke, long) in shown) {
    stroke.paint(canvas, long);
  }
  canvas
    ..drawRect(
      box.inflate(2),
      Paint()
        ..blendMode = BlendMode.srcIn
        ..shader = MoltenGold.shader(
          box,
          seconds: seconds,
          grain: brush * 1.6,
          heat: heat,
        ),
    )
    ..restore();
  final (stroke, long) = shown.last;
  if (long < stroke.length) {
    canvas.drawCircle(
      stroke.at(long),
      brush * .42,
      Paint()
        ..color = sealGlint
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, brush * .2),
    );
  }
}

/// [drawing] as large as it fits [box], its brush no wider than [thickest].
List<InkStroke> inkIn(Rect box, Drawing drawing, {required double thickest}) {
  var ink = drawing.strokes.first.first & Size.zero;
  for (final line in drawing.strokes) {
    for (final point in line) {
      ink = ink.expandToInclude(point & Size.zero);
    }
  }
  ink = ink.inflate(drawing.brush / 2);
  final scale = [
    box.width / ink.width,
    box.height / ink.height,
    thickest / drawing.brush,
  ].reduce(math.min);
  final move = box.center - ink.center * scale;
  return [
    for (final (i, line) in drawing.strokes.indexed)
      InkStroke(
        [for (final point in line) point * scale + move],
        brush: drawing.brush * scale,
        seed: i,
      ),
  ];
}

/// Words in flowing gold that light up from the first letter to the last.
class GoldWords {
  /// As large as they fit [box], between [smallest] and [largest].
  GoldWords(
    String words,
    this.box, {
    required TextStyle style,
    required double smallest,
    required double largest,
  }) {
    void set(double size) => _text
      ..text = TextSpan(
        text: words,
        style: style.copyWith(fontSize: size, height: 1.12, color: sealGold),
      )
      ..layout(minWidth: box.width, maxWidth: box.width);

    // No word may break, so the longest one has to fit across.
    final word = TextPainter(textDirection: TextDirection.ltr);
    var widest = 1.0;
    for (final part in words.split(RegExp(r'\s+'))) {
      word
        ..text = TextSpan(text: part, style: style.copyWith(fontSize: 100))
        ..layout();
      widest = math.max(widest, word.width);
    }
    word.dispose();
    var low = smallest;
    var high = math.max(low, math.min(largest, box.width / widest * 98));
    set(high);
    if (_text.height > box.height) {
      while (high - low > 1) {
        final size = (low + high) / 2;
        set(size);
        if (_text.height > box.height) {
          high = size;
        } else {
          low = size;
        }
      }
      set(low);
    }
    size = _text.text!.style!.fontSize!;
    _lines = _text.computeLineMetrics();
    _at = box.topLeft + Offset(0, math.max(0, (box.height - _text.height) / 2));
  }
  final Rect box;
  final _text = TextPainter(
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  );
  late final double size;
  late final List<ui.LineMetrics> _lines;
  late final Offset _at;

  /// Where the light is after [share] of them.
  Offset at(double share) {
    var left = share * _lines.fold(0.0, (sum, line) => sum + line.width);
    for (final line in _lines) {
      if (left <= line.width) {
        return _at + Offset(line.left + left, line.baseline - line.ascent / 3);
      }
      left -= line.width;
    }
    return _at + _text.size.bottomRight(Offset.zero);
  }

  /// The first [share] of them, from 0 to 1.
  void paint(
    Canvas canvas, {
    required double seconds,
    double heat = 1,
    double share = 1,
  }) {
    if (share == 0) return;
    final all = (_at & _text.size).inflate(size * .2);
    canvas.saveLayer(all, Paint());
    _text.paint(canvas, _at);
    canvas.drawRect(
      all,
      Paint()
        ..blendMode = BlendMode.srcIn
        ..shader = MoltenGold.shader(
          _at & _text.size,
          seconds: seconds,
          grain: size * 1.4,
          heat: heat,
        ),
    );
    if (share < 1) {
      final soft = size * .8;
      var left =
          share * _lines.fold(0.0, (sum, line) => sum + line.width + soft);
      canvas.saveLayer(all, Paint()..blendMode = BlendMode.dstIn);
      for (final line in _lines) {
        final top = _at.dy + line.baseline - line.ascent;
        final row = Rect.fromLTWH(all.left, top, all.width, line.height);
        final edge = _at.dx + line.left + left;
        canvas.drawRect(
          row,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(edge - soft, 0),
              Offset(edge, 0),
              const [fgBright, shadeClear],
            ),
        );
        left -= line.width + soft;
        if (left <= 0) break;
      }
      canvas.restore();
    }
    canvas.restore();
  }

  void dispose() => _text.dispose();
}

/// The ruler's seal: their kanji pressed into a square of gold.
class RulerSeal extends StatelessWidget {
  const RulerSeal({super.key, this.size = 28});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KageRadius.tag),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [sealGold, sealGlint, sealGold],
          stops: [0, .45, 1],
        ),
      ),
      child: Text(
        rulerKanji,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontFamily: 'NotoSerifJP',
          fontFamilyFallback: const ['NotoSansJP'],
          fontWeight: FontWeight.w900,
          fontSize: size * .72,
          height: 1,
          color: sealChar,
        ),
      ),
    ),
  );
}
