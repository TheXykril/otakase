// Fireflies draw something in molten gold. The gold runs, sags and drips,
// draws together into drops, and the drops fly off as fireflies again.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'gold_fire.dart';
import 'tokens.dart';

double _soft(double v, double from, double to) {
  final s = ((v - from) / (to - from)).clamp(0.0, 1.0);
  return s * s * (3 - 2 * s);
}

final _dice = () {
  final random = math.Random(26);
  return Float64List.fromList([
    for (var i = 0; i < 4096; i++) random.nextDouble(),
  ]);
}();

/// The same scattered number between 0 and 1 for the same [i].
double _scatter(int i) => _dice[i & 4095];

/// A line to draw. [path] and [widths], which follow each other evenly along
/// it, are measured in dp on a screen 720 tall.
class GoldLine {
  const GoldLine(
    this.path, {
    this.widths = const [7],
    this.at,
    this.brushed = false,
    this.drips = true,
  });
  final Path path;
  final List<double> widths;

  /// The second it is begun, any early one when null.
  final double? at;

  /// Drawn in one go, as with a brush.
  final bool brushed;
  final bool drips;
}

/// A stretch of a line that one firefly draws.
class _Stroke {
  _Stroke(
    this.points,
    this.widths,
    this.from,
    this.seed, {
    required this.speed,
    required this.opens,
    required this.shuts,
    required this.drips,
  }) {
    var start = 0;
    while (start < points.length) {
      beads.add(start);
      final dice = _scatter(seed * 53 + beads.length);
      final long =
          (14 + 34 * dice * math.sqrt(dice)) * math.max(1, widths[start] / 14);
      start += math.max(1, (long / gap).round());
      if (start > points.length - 5) break;
    }
  }

  /// Every [gap] along it.
  final List<Offset> points;
  final List<double> widths;
  final double from, speed;
  final int seed;

  /// Whether the line begins and ends here, or goes on in another stroke.
  final bool opens, shuts, drips;

  /// Where each drop it will break into begins.
  final beads = <int>[];
  static const gap = 2.4;

  int beadEnd(int bead) =>
      bead + 1 < beads.length ? beads[bead + 1] : points.length;
  double laid(int i) => i * gap / speed;
}

/// Something the fireflies draw.
class GoldDrawing {
  GoldDrawing(List<GoldLine> lines, {this.sway}) {
    var seed = 0;
    for (final line in lines) {
      for (final metric in line.path.computeMetrics()) {
        Offset at(double along) => metric
            .getTangentForOffset(math.min(along, metric.length))!
            .position;
        double wide(double part) {
          final last = line.widths.length - 1, x = part * last;
          final i = math.min(x.floor(), math.max(0, last - 1));
          return last == 0
              ? line.widths.first
              : line.widths[i] +
                    (line.widths[i + 1] - line.widths[i]) * (x - i);
        }

        final round =
            metric.isClosed || (at(0) - at(metric.length)).distance < 1.5;
        final all = math.max(1, metric.length ~/ _Stroke.gap);
        final parts = line.brushed ? 1 : math.max(1, (all / 137).round());
        for (var part = 0; part < parts; part++) {
          final steps = [
            for (
              var i = all * part ~/ parts;
              i <= all * (part + 1) ~/ parts;
              i++
            )
              i,
          ];
          final first = part == 0 && !round, last = part == parts - 1 && !round;
          // Every second fly comes from the other end.
          final back = part.isOdd;
          final way = back ? steps.reversed : steps;
          _strokes.add(
            _Stroke(
              [for (final i in way) at(i * _Stroke.gap)],
              [for (final i in way) wide(i / all)],
              (line.at ?? 1.3 + 2.6 * _scatter(seed * 3 + 1)) +
                  (line.brushed ? 0 : .3 * _scatter(seed * 5)),
              seed++,
              speed: line.brushed ? math.max(420, metric.length * 2) : 300,
              opens: back ? last : first,
              shuts: back ? first : last,
              drips: line.drips,
            ),
          );
        }
      }
    }
    bounds = lines
        .map((line) => line.path.getBounds())
        .reduce((a, b) => a.expandToInclude(b));
  }

  /// How far the air moves a place at a second.
  final Offset Function(Offset place, double seconds)? sway;

  late final Rect bounds;
  final _strokes = <_Stroke>[];

  /// Seconds from one drawing to the next.
  static const every = 11.8;

  /// Seconds of a drawing between which its words are lit.
  static const wordsFrom = 3.6, wordsTo = 8.2;

  /// The gold stays until here.
  static const _stays = 7.4;
}

/// Where a drawing goes, and its words.
typedef GoldPlace = ({double scale, Offset shift, Rect words});

/// The place of [drawing] in [round] on [screen], each time another one, with
/// room for words of the size [words] under it, over it or beside it.
GoldPlace goldPlace(
  GoldDrawing drawing,
  int round,
  Size screen, {
  required Size words,
  required double margin,
}) {
  final box = drawing.bounds, gap = screen.height * .05;
  final wide = screen.width - 2 * margin, tall = screen.height - 2 * margin;
  final beside =
      round % 3 != 0 &&
      box.width < box.height * 1.6 &&
      wide > tall * 1.4 &&
      words.width < wide * .42;
  final scale = math.min(
    (beside ? wide - words.width - gap * 2 : wide * .9) / box.width,
    math.min(tall * .66, beside ? tall : tall - words.height - gap) /
        box.height,
  );
  final size = box.size * scale;
  final all = beside
      ? Size(size.width + gap * 2 + words.width, size.height)
      : Size(
          math.max(size.width, words.width),
          size.height + gap + words.height,
        );
  // Even steps that never come back to the same place.
  final free = Offset(
    margin + (wide - all.width) * ((.5 + round * .5698) % 1),
    margin + math.max(0, tall - all.height) * ((.5 + round * .7549) % 1),
  );
  final (gold, text) = beside
      ? round % 3 == 1
            ? (
                free,
                Offset(size.width + gap * 2, (size.height - words.height) / 2),
              )
            : (
                free.translate(words.width + gap * 2, 0),
                Offset(0, (size.height - words.height) / 2),
              )
      : (
          free.translate((all.width - size.width) / 2, 0),
          Offset((all.width - words.width) / 2, size.height + gap),
        );
  return (
    scale: scale,
    shift: gold - box.topLeft * scale,
    words: free + text & words,
  );
}

/// A round spot, drawn by the thousand in one go.
class _Dot {
  _Dot(List<double> alphas, List<double> stops, this.reach)
    : image = _draw(alphas, stops);
  final ui.Image image;

  /// The radius in the image.
  final double reach;
  static const _side = 64.0;

  static final hard = _Dot(const [1, 1, 0], const [0, .92, 1], 30.5);
  static final soft = _Dot(const [1, 1, 0], const [0, .45, 1], 26);
  static final glow = _Dot(const [1, .6, .13, 0], const [0, .25, .6, 1], 32);

  static ui.Image _draw(List<double> alphas, List<double> stops) {
    const middle = Offset(_side / 2, _side / 2);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawCircle(
      middle,
      _side / 2,
      Paint()
        ..shader = RadialGradient(
          colors: [for (final a in alphas) qrPaper.withValues(alpha: a)],
          stops: stops,
        ).createShader(Rect.fromCircle(center: middle, radius: _side / 2)),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_side.toInt(), _side.toInt());
    picture.dispose();
    return image;
  }

  static var _moves = Float32List(0), _parts = Float32List(0);

  /// Draws every [each]th of [spots], [times] as big but not under [least],
  /// moved [by] parts of its radius.
  void paint(
    Canvas canvas,
    _Spots spots,
    Paint paint, {
    double times = 1,
    double least = 0,
    Offset by = Offset.zero,
    int each = 1,
  }) {
    final count = (spots.count + each - 1) ~/ each;
    if (count == 0) return;
    if (_moves.length < count * 4) {
      _moves = Float32List(count * 8);
      _parts = Float32List(count * 8);
      for (var i = 0; i < _parts.length; i += 4) {
        _parts[i + 2] = _parts[i + 3] = _side;
      }
    }
    for (var i = 0, from = 0; i < count * 4; i += 4, from += 3 * each) {
      final radius = spots.all[from + 2];
      final scale =
          math.max(least * math.min(1, radius / 2), radius * times) / reach;
      _moves[i] = scale;
      _moves[i + 2] = spots.all[from] + by.dx * radius - _side / 2 * scale;
      _moves[i + 3] = spots.all[from + 1] + by.dy * radius - _side / 2 * scale;
    }
    final colors = spots.colors;
    canvas.drawRawAtlas(
      image,
      Float32List.sublistView(_moves, 0, count * 4),
      Float32List.sublistView(_parts, 0, count * 4),
      colors == null ? null : Int32List.sublistView(colors, 0, count),
      colors == null ? null : BlendMode.modulate,
      null,
      paint..filterQuality = FilterQuality.low,
    );
  }
}

/// x, y and radius in turn.
class _Spots {
  _Spots({bool colored = false}) : colors = colored ? Int32List(512) : null;
  var all = Float32List(1536);
  Int32List? colors;
  int count = 0;

  void add(double x, double y, double radius, [Color? color]) {
    if (radius < .3) return;
    final i = count * 3;
    if (i == all.length) {
      all = Float32List(i * 2)..setAll(0, all);
      if (colors case final old?) {
        colors = Int32List(old.length * 2)..setAll(0, old);
      }
    }
    all[i] = x;
    all[i + 1] = y;
    all[i + 2] = radius;
    if (color != null) colors![count] = color.toARGB32();
    count++;
  }

  /// What they cover.
  Rect get bounds {
    var left = double.infinity, top = double.infinity;
    var right = double.negativeInfinity, bottom = double.negativeInfinity;
    for (var i = 0; i < count * 3; i += 3) {
      final x = all[i], y = all[i + 1], r = all[i + 2];
      if (x - r < left) left = x - r;
      if (x + r > right) right = x + r;
      if (y - r < top) top = y - r;
      if (y + r > bottom) bottom = y + r;
    }
    return count == 0 ? Rect.zero : Rect.fromLTRB(left, top, right, bottom);
  }
}

/// Paints the fireflies and what they draw, one after another.
class LiquidGold extends CustomPainter {
  LiquidGold(
    this.seconds, {
    required this.drawing,
    required this.place,
    required this.sharp,
    required this.tallest,
  }) : super(repaint: seconds);
  final ValueListenable<double> seconds;

  /// What it draws in a round.
  final GoldDrawing Function(int round) drawing;
  final GoldPlace Function(int round) place;

  /// Pixels for a dp.
  final double sharp;

  /// The gold is drawn at most this many pixels tall. A slow TV gets fewer.
  final double tallest;

  @override
  bool shouldRepaint(LiquidGold old) => true;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final fine = math.min(sharp, tallest / size.shortestSide);
    final recorder = ui.PictureRecorder();
    _Moment(
      Canvas(recorder)..scale(fine),
      size,
      seconds.value,
      step: fine * size.shortestSide > 500 ? 1 : 2,
    ).paint(drawing, place);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (size.width * fine).ceil(),
      (size.height * fine).ceil(),
    );
    picture.dispose();
    canvas.drawImageRect(
      image,
      Offset.zero & size * fine,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    image.dispose();
  }
}

class _Moment {
  _Moment(this.canvas, this.size, this.t, {required this.step})
    : s = size.shortestSide / 720;
  final Canvas canvas;
  final Size size;
  final double t;

  /// Every how many points of a line are drawn. A small picture shows no gaps.
  final int step;

  /// The screen's size against one 720 tall.
  final double s;

  final bodies = _Spots(), hot = _Spots(), flies = _Spots(colored: true);

  static Color get _warm => Color.lerp(sealGold, sealGlint, .3)!;
  static Color get _pale => Color.lerp(sealGold, sealGlint, .8)!;
  static Color get _shade => Color.lerp(sealChar, sealGold, .3)!;
  static Color get _light => Color.lerp(sealGold, sealEmber, .2)!;

  void paint(
    GoldDrawing Function(int round) things,
    GoldPlace Function(int round) place,
  ) {
    for (var i = 0; i < 80; i++) {
      final id = 5000 + i;
      _fly(
        _stray(id),
        id,
        _soft(t, .1 + _scatter(i), 1.4 + _scatter(i)) *
            (.12 + .75 * _blink(id)),
      );
    }
    final now = t ~/ GoldDrawing.every;
    for (var round = math.max(0, now - 1); round <= now + 1; round++) {
      final u = t - round * GoldDrawing.every;
      if (u < -.4) continue;
      final drawing = things(round);
      final (:scale, :shift, words: _) = place(round);
      for (final stroke in drawing._strokes) {
        _StrokeNow(this, drawing, stroke, scale, shift, u, round).paint();
      }
    }
    _pour();
  }

  void _fly(Offset at, int id, double lit, [double big = 1]) {
    if (lit <= .02) return;
    final radius = (2 + 1.4 * _scatter(id)) * s * big;
    final warm = Color.lerp(sealGold, _warm, _scatter(id + 7))!;
    flies
      ..add(
        at.dx,
        at.dy,
        radius * 4.6,
        warm.withValues(alpha: math.min(1, .34 * lit)),
      )
      ..add(
        at.dx,
        at.dy,
        radius * 1.5,
        _pale.withValues(alpha: math.min(1, lit)),
      );
  }

  /// Where fly [id] is while it only flies about.
  Offset _stray(int id) {
    final a = _scatter(id), b = _scatter(id + 900);
    final c = _scatter(id + 1800), d = _scatter(id + 2700);
    return Offset(
      size.width *
          (a +
              .09 * math.sin(t * (.25 + .3 * b) + c * 6.28) +
              .03 * math.sin(t * (.9 + d) + a * 9)),
      size.height *
          (.04 +
              .9 * b +
              .09 * math.sin(t * (.3 + .3 * d) + a * 6.28) +
              .03 * math.cos(t * (1.1 + c) + b * 9)),
    );
  }

  double _blink(int id) {
    final wave = math.sin(
      t * (1.1 + 1.6 * _scatter(id + 1800)) + _scatter(id + 2700) * 6.28,
    );
    final lit = .5 + .5 * wave;
    return lit * lit * lit;
  }

  Offset _glide(Offset from, Offset to, double g, int id) {
    final way = to - from;
    final bend = .2 * math.sin(math.pi * g) * (_scatter(id + 41) > .5 ? 1 : -1);
    return from + way * g + Offset(-way.dy, way.dx) * bend;
  }

  void _pour() {
    _Dot.glow.paint(
      canvas,
      bodies,
      Paint()
        ..blendMode = BlendMode.plus
        ..colorFilter = ColorFilter.mode(
          _light.withValues(alpha: .11),
          BlendMode.srcIn,
        ),
      times: 4.6,
      each: 5,
    );
    if (bodies.count > 0) {
      final box = bodies.bounds.inflate(8 * s).intersect(Offset.zero & size);
      if (!box.isEmpty) _skin(box);
    }
    _Dot.glow.paint(
      canvas,
      hot,
      Paint()
        ..blendMode = BlendMode.plus
        ..colorFilter = ColorFilter.mode(
          sealGlint.withValues(alpha: .33),
          BlendMode.srcIn,
        ),
      times: 1.7,
    );
    _Dot.glow.paint(canvas, flies, Paint()..blendMode = BlendMode.plus);
  }

  /// One skin round everything that touches, as on a liquid.
  void _skin(Rect box) {
    canvas
      ..saveLayer(box, Paint())
      ..saveLayer(
        box,
        Paint()
          ..imageFilter = ui.ImageFilter.compose(
            outer: const ColorFilter.matrix([
              ...[0, 0, 0, 0, 255],
              ...[0, 0, 0, 0, 255],
              ...[0, 0, 0, 0, 255],
              ...[0, 0, 0, 9, -900],
            ]),
            inner: ui.ImageFilter.blur(
              sigmaX: 1.7 * s,
              sigmaY: 1.7 * s,
              tileMode: TileMode.decal,
            ),
          ),
      );
    _Dot.hard.paint(
      canvas,
      bodies,
      Paint(),
      times: 1.12,
      least: step * 1.7 * s,
    );
    canvas
      ..restore()
      ..drawRect(
        box,
        Paint()
          ..blendMode = BlendMode.srcIn
          ..shader = MoltenGold.shader(
            Offset.zero & size,
            seconds: t * 1.6 % 600,
            grain: 70 * s,
          ),
      );
    // Dark below and a light on top make it round.
    for (final (color, alpha, times, by) in [
      (_shade, .6, .75, const Offset(.42, .70)),
      (sealGlint, .78, .34, const Offset(-.24, -.42)),
    ]) {
      canvas.saveLayer(
        box,
        Paint()
          ..blendMode = BlendMode.srcATop
          ..color = color.withValues(alpha: alpha),
      );
      _Dot.soft.paint(
        canvas,
        bodies,
        Paint()..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
        times: times,
        least: (times < .5 ? 1 + step : 2 * step - 2) * s,
        by: by,
      );
      canvas.restore();
    }
    canvas.restore();
  }
}

/// One stroke of a drawing, [u] seconds after the drawing began.
class _StrokeNow {
  _StrokeNow(
    this.now,
    this.drawing,
    this.stroke,
    this.scale,
    this.shift,
    double time,
    int round,
  ) : u = time - stroke.from,
      id = stroke.seed + round * 331;
  final _Moment now;
  final GoldDrawing drawing;
  final _Stroke stroke;
  final double scale, u;
  final Offset shift;
  final int id;

  Offset spot(int i) {
    var at = stroke.points[i];
    if (drawing.sway case final sway?) at += sway(at, now.t);
    return at * scale + shift;
  }

  /// How far the gold has sunk after [age] seconds, more where it is thick.
  double sag(int i, double age, double holds) {
    if (age < 1) return 0;
    final long = math.min(3, age - 1), at = stroke.points[i];
    return (.35 * long * math.sqrt(long) +
            9 * _soft(age, holds - 1.6, holds + .5)) *
        now.s *
        (.5 + .5 * math.sin(at.dx * .035 + at.dy * .021)) *
        math.min(1.6, .5 + stroke.widths[i] / 14);
  }

  void paint() {
    final s = now.s, last = stroke.points.length - 1, done = stroke.laid(last);
    if (u < -1.7) return;
    final fly = id * 2 + 1009;
    if (u < 0) {
      final g = _soft(u, -1.6, 0);
      now._fly(
        now._glide(now._stray(fly), spot(0), g, fly),
        fly,
        _soft(u, -1.7, -1) * (.35 + .65 * g),
        1 + .3 * g,
      );
      return;
    }
    if (u < done) {
      final i = (u * stroke.speed / _Stroke.gap).floor().clamp(0, last);
      now._fly(spot(i), fly, 1, 1.7 + math.min(1, stroke.widths[i] / 28));
    } else if (u < done + 9) {
      final g = _soft(u, done, done + 2.2),
          goes = 1 - _soft(u, done + 6, done + 9);
      now._fly(
        now._glide(spot(last), now._stray(fly), g, fly),
        fly,
        (1 - .8 * g + .6 * g * now._blink(fly)) * goes,
        1.5 - .5 * g,
      );
    }

    final hold = math.max(
      2.4,
      GoldDrawing._stays + 1.7 * _scatter(id + 300) - stroke.from,
    );
    for (var bead = 0; bead < stroke.beads.length; bead++) {
      final from = stroke.beads[bead], end = stroke.beadEnd(bead);
      if (u < stroke.laid(from)) break;
      final middle = (from + end - 1) ~/ 2, one = id * 7 + bead * 3;
      // It lets go from where it began, drop after drop.
      final holds =
          hold -
          stroke.laid(middle) +
          middle * _Stroke.gap / 190 +
          .25 * _scatter(one + 11);
      final away =
          u - stroke.laid(middle) - holds - .1 - .45 * _scatter(one + 12);
      final radius =
          .56 *
          scale *
          math.sqrt(
            (end - from) * _Stroke.gap * stroke.widths[middle] / math.pi,
          );
      if (away >= 0) {
        if (away < 7) {
          _leave(one, spot(middle), sag(middle, holds, holds), away, radius);
        }
        continue;
      }
      for (var i = from; i < end; i += now.step) {
        final age = u - stroke.laid(i);
        if (age < 0) break;
        final width = stroke.widths[i], gather = _soft(age, holds - .8, holds);
        final thin = math.max(1, width / 9);
        final fat = age > 2.5 ? 1 : 1 + .9 * math.exp(-age * 2.4) / thin;
        final place = stroke.points[i];
        final runs =
            1 +
            .24 /
                thin *
                math.sin((place.dx + place.dy) * .047 - now.t * 3) *
                (1 - gather);
        final x = i * _Stroke.gap;
        final ends = math.min(
          stroke.opens ? x + 4 : 15.0,
          stroke.shuts ? (last - i) * _Stroke.gap + 4 : 15.0,
        );
        var tip = math.min(1.0, ends / 15);
        if (width > 14) tip = .55 + .45 * tip;
        final at = gather == 0
            ? spot(i)
            : Offset.lerp(spot(i), spot(middle), gather * .97)!;
        final r =
            width * scale * .5 * fat * runs * tip * (1 - gather) +
            radius * gather;
        now.bodies.add(
          at.dx,
          at.dy + sag(i, age, holds) * (1 - .4 * gather),
          r,
        );
        if (age < .55) now.hot.add(at.dx, at.dy, r * (1 - age / .55));
      }
    }
    if (stroke.drips && u + stroke.from < GoldDrawing._stays + 2.6) _drip(s);
  }

  /// A drop that has let go becomes fireflies.
  void _leave(int one, Offset home, double low, double away, double radius) {
    final up = _soft(away, 0, 2.6), from = home + Offset(0, low * .6);
    final hop = Offset(
      0,
      26 * now.s * math.sin(math.pi * math.min(1, away / 1.6)),
    );
    final at = now._glide(from, now._stray(one), up, one) - hop;
    now.bodies.add(at.dx, at.dy, radius * (1 - _soft(away, 0, .8)));
    final many = (radius / (7 * now.s)).ceil().clamp(1, 4);
    for (var i = 0; i < many; i++) {
      final fly = one + i * 409;
      // Most go out on the way, or there would be more with every drawing.
      final lit = _scatter(fly + 13) < .3
          ? 1 - up + up * (1 - _soft(away, 4, 7)) * (.1 + .75 * now._blink(fly))
          : 1 - _soft(away, .6, 2.2);
      now._fly(
        now._glide(from, now._stray(fly), up, fly) - hop,
        fly,
        _soft(away, 0, .4) * lit,
      );
    }
  }

  /// What runs down and falls.
  void _drip(double s) {
    final count = stroke.points.length;
    final drops = count > 55 ? 2 : (stroke.seed % 3 == 0 ? 1 : 0);
    for (var drop = 0; drop < drops; drop++) {
      final one = id * 5 + drop * 7;
      var i = (count * (.15 + .7 * _scatter(one + 500))).floor();
      // It hangs from the lowest place near there.
      for (var j = math.max(0, i - 17); j < math.min(count, i + 17); j++) {
        if (stroke.points[j].dy > stroke.points[i].dy) i = j;
      }
      for (var turn = 0; turn < 2; turn++) {
        final late = turn * 2.7;
        final age =
            u - stroke.laid(i) - .5 - late - 1.8 * _scatter(one + turn + 501);
        if (age < 0 || age > 2.6) continue;
        final full = stroke.widths[i] * scale, wide = math.min(full, 13 * s);
        final grow = _soft(age, 0, 1), fall = math.max(0.0, age - .95);
        final root = spot(i) + Offset(0, full > 14 * s ? full * .3 : 0);
        final low = (8 * grow + 330 * fall * fall) * s;
        final r =
            (wide * .34 + 3 * s) *
            grow *
            (1 - .55 * _soft(fall, .3, 1.3)) *
            (1 - _soft(fall, 1, 1.6));
        final neck = 1 - fall / .32;
        for (var y = 0.0; y < low && neck > 0; y += 2) {
          final slim = 1 - .55 * math.sin(math.pi * y / math.max(1, low));
          now.bodies.add(root.dx, root.dy + y, wide * .3 * grow * neck * slim);
        }
        for (var tail = 0; tail <= 5; tail++) {
          now.bodies.add(
            root.dx,
            root.dy + low - tail * r * .55 * math.min(1, fall * 3),
            r * (1 - tail * .17),
          );
        }
      }
    }
  }
}
