import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/effects.dart';
import 'effect_shapes.dart';

/// Where a finger was, and when.
typedef Touched = ({Offset at, double seconds, int id});

/// Draws an [Effect]. Its shapes are drawn once into a picture and stamped
/// from there, all in one call.
class EffectArt {
  EffectArt._(this.effect);

  /// The same one for the same effect, so its picture is drawn once.
  factory EffectArt.of(Effect effect) => _known[effect] ??= EffectArt._(effect);
  static final _known = Expando<EffectArt>();

  final Effect effect;

  /// The distance over which things come in and leave at the edges.
  static const _edge = 60.0;

  /// A number from 0 to 1 that is always the same for [i] and [k].
  static double _hash(int i, int k) {
    final x = math.sin(i * 127.1 + k * 311.7) * 43758.5453;
    return x - x.floorToDouble();
  }

  late final _letters = effect.shape == 'text'
      ? math.max(1, effect.text.characters.length)
      : 1;
  late final _colors = math.max(1, effect.colors.length);
  late final (double, int) _room = () {
    final (reach, steps) = shapeRoom(effect.path.isEmpty ? effect.shape : '');
    return (
      effect.glow == 0 ? reach : math.max(reach, 1.5 + effect.glow * 2.5),
      steps,
    );
  }();

  /// A cell for each colour and letter, below each other its own movement.
  static const _cell = 96.0;
  late final ui.Image _sheet = () {
    final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
    final (reach, steps) = _room;
    final columns = _colors * _letters;
    for (var column = 0; column < columns; column++) {
      for (var step = 0; step < steps; step++) {
        canvas
          ..save()
          ..clipRect(Rect.fromLTWH(column * _cell, step * _cell, _cell, _cell))
          ..translate((column + .5) * _cell, (step + .5) * _cell)
          ..scale(_cell / 2 / reach);
        final color = column % _colors;
        if (effect.glow > 0 && effect.colors.isNotEmpty) {
          drawGlow(canvas, 1.5 + effect.glow * 2.5, effect.colors[color], .75);
        }
        drawShape(
          canvas,
          effect,
          index: color,
          letter: column ~/ _colors,
          phase: step / steps,
        );
        canvas.restore();
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (columns * _cell).toInt(),
      (steps * _cell).toInt(),
    );
    picture.dispose();
    return image;
  }();

  Float32List _places = Float32List(0), _cells = Float32List(0);
  Int32List _tints = Int32List(0);
  int _count = 0;

  /// Paints it over [size] after [seconds]. [strength] is 1 for all of it.
  /// [most] keeps a small picture of it from getting too full, and a wide
  /// page takes a [crowd] of 2.
  void paint(
    Canvas canvas,
    Size size,
    double seconds, {
    double strength = 1,
    List<Touched> touches = const [],
    int? most,
    int crowd = 1,
  }) {
    final e = effect;
    if (strength <= 0 || e.off || size.isEmpty) return;
    if (e.light != null) {
      canvas.saveLayer(
        null,
        Paint()..color = Colors.white.withValues(alpha: math.min(1, strength)),
      );
      _light(canvas, size, seconds);
      canvas.restore();
      return;
    }
    final w = size.width, h = size.height, t = seconds, v = e.speed;
    final shown = math.min(e.n * crowd, most ?? 600) * strength;
    final n = shown.ceil();
    final trail = e.motion == 'shoot' ? 14 : 1;
    final room = e.motion == 'touch'
        ? touches.length * math.max<int>(1, e.n ~/ 12)
        : n * trail;
    if (_tints.length < room) {
      _places = Float32List(room * 4);
      _cells = Float32List(room * 4);
      _tints = Int32List(room);
    }
    _count = 0;
    double wrap(double x, double length) => (x + _edge) % length - _edge;
    double sizeOf(int i) =>
        e.size * (1 - e.vary * .6 + e.vary * 1.2 * _hash(i, 1));
    void one(int i, double x, double y, double turn, double s, [double a = 1]) {
      if (_count >= _tints.length) return;
      // The last one comes and goes softly while [strength] changes.
      final whole = e.motion == 'touch' ? strength : shown - i;
      var alpha = e.alpha * a * whole.clamp(0.0, 1.0);
      if (e.shape == 'firefly') {
        alpha *= .25 + .75 * math.max(0, math.sin(t * 1.6 + i * 2.4));
      }
      final reach = s * _room.$1;
      if (alpha <= .01 ||
          x < -reach ||
          x > w + reach ||
          y < -reach ||
          y > h + reach) {
        return;
      }
      final scale = reach * 2 / _cell;
      final cos = math.cos(turn) * scale, sin = math.sin(turn) * scale;
      final at = _count * 4;
      _places
        ..[at] = cos
        ..[at + 1] = sin
        ..[at + 2] = x - (cos - sin) * _cell / 2
        ..[at + 3] = y - (sin + cos) * _cell / 2;
      final column = i % _colors + (i ~/ _colors) % _letters * _colors;
      final step = _room.$2 == 1
          ? 0
          : ((t * (e.shape == 'butterfly' ? 2.2 : .32) + i * .37) %
                    1 *
                    _room.$2)
                .floor();
      _cells
        ..[at] = column * _cell
        ..[at + 1] = step * _cell
        ..[at + 2] = (column + 1) * _cell
        ..[at + 3] = (step + 1) * _cell;
      _tints[_count++] = (alpha.clamp(0, 1) * 255).round() << 24 | 0xffffff;
    }

    const turnAll = math.pi * 2;
    if (e.motion == 'touch') {
      final each = math.max<int>(1, e.n ~/ 12);
      for (final touch in touches) {
        final f = (t - touch.seconds) / 1.2;
        if (f < 0 || f > 1) continue;
        for (var j = 0; j < each; j++) {
          final a = _hash(touch.id, j) * turnAll;
          final far = 40 * f * _hash(touch.id, j + 9);
          one(
            touch.id % 7 + j,
            touch.at.dx + math.cos(a) * far * e.sway,
            touch.at.dy + math.sin(a) * far + f * f * 40 * v,
            a * e.spin + t * e.spin,
            sizeOf(touch.id + j),
            1 - f,
          );
        }
      }
      return _stamp(canvas);
    }
    for (var i = 0; i < n; i++) {
      final a = _hash(i, 2), b = _hash(i, 3), d = _hash(i, 4);
      final s = sizeOf(i), k = .6 + d * .8;
      final spin = e.spin * (t * (d - .5) * 2.4 + a * turnAll);
      final sway = math.sin(t * v * (.6 + b) + a * turnAll) * e.sway * 22;
      double across(double x) => wrap(x, w + _edge * 2);
      double down(double y) => wrap(y, h + _edge * 2);
      final blown = a * w + e.wind * t * 40 * k + sway;
      switch (e.motion) {
        case 'rise':
          final y = down(b * h - t * v * 34 * k);
          one(i, across(blown), y, spin * .4, s, (y / h * 2.2).clamp(0, 1));
        case 'drift':
          final x =
              a * w +
              t * v * 26 * k * (e.wind < 0 ? -1 : 1) * (1 + e.wind.abs());
          one(i, across(x), b * h + sway, spin * .3, s);
        case 'float':
          one(
            i,
            a * w + math.sin(t * v * .31 * k + b * 9) * 60 * (.4 + e.sway),
            b * h + math.cos(t * v * .27 * k + a * 9) * 50 * (.4 + e.sway),
            spin * .4,
            s,
          );
        case 'twinkle':
          final q = t * v * .35 * k + a, m = q.floor();
          final lit = math.sin((q - m) * math.pi);
          one(
            i,
            _hash(i + m * 53, 5) * w,
            _hash(i + m * 53, 6) * h,
            spin * .3,
            s * (.5 + .5 * lit),
            lit,
          );
        case 'rain':
          final lean = e.wind * .35;
          one(
            i,
            across(a * w + lean * t * v * 420 * k),
            down(b * h + t * v * 420 * k),
            -lean,
            s * (e.shape == 'line' ? 1.6 : 1),
            .35 + .65 * d,
          );
        case 'shoot':
          final q = t * v * .22 * k + a, m = q.floor(), f = (q - m) * 4;
          if (f > 1) break;
          final x = _hash(i + m * 7, 5) * w * 1.2;
          final y = _hash(i + m * 7, 6) * h * .5;
          for (var j = 0; j < trail; j++) {
            final far = math.max(0, f - j * .02) * 260;
            one(
              i,
              x - far,
              y + far * .55,
              0,
              s * (1 - j / 15),
              math.sin(f * math.pi) * (1 - j / 14),
            );
          }
        case 'swirl':
          final far = (b * .9 + .1) * math.max(w, h) * .6;
          final turn = t * v * .35 * (1.4 - b) + a * turnAll;
          one(
            i,
            w / 2 + math.cos(turn) * far,
            h * .45 + math.sin(turn) * far * .75,
            turn + spin,
            s,
          );
        case 'swim':
          final way = i.isEven ? -1 : 1;
          one(
            i,
            across(a * w + way * t * v * 34 * k),
            b * h + math.sin(t * v * 1.2 + a * 9) * 14 * e.sway,
            way < 0 ? math.pi : 0,
            s,
          );
        case 'burst' || 'fountain':
          const each = 28;
          final group = i ~/ each;
          final q = t * v * .38 + _hash(group, 7), m = q.floor();
          final f = (q - m) * 1.25;
          if (f >= 1) break;
          final up = e.motion == 'fountain';
          final x = up
              ? w * (.2 + .6 * _hash(group, 8))
              : w * (.15 + .7 * _hash(group + m * 31, 5));
          final y = up ? h + 10 : h * (.1 + .45 * _hash(group + m * 31, 6));
          final way = up
              ? -math.pi / 2 + (a - .5) * .9
              : i % each / each * turnAll;
          final far =
              (1 - math.pow(1 - f, 3)) *
              (up ? h * (.35 + .4 * b) : 95 * (.7 + .3 * b)) *
              (e.sway == 0 ? 1 : e.sway);
          one(
            // All of one burst are of one colour.
            n < each * _colors ? i : (group + m) % _colors,
            x + math.cos(way) * far,
            y + math.sin(way) * far + f * f * (up ? h * .6 : 46),
            way,
            s * (1 - f * .5),
            1 - f * f,
          );
        case 'hang':
          final x = (i + .5) / n * w + (a - .5) * w / n * .5;
          final long = s * (1.2 + b * 6);
          final swing =
              math.sin(t * v * .9 + a * turnAll) * .12 * (e.sway + e.wind);
          final end = Offset(
            x + math.sin(swing) * long,
            math.cos(swing) * long,
          );
          canvas.drawLine(
            Offset(x, 0),
            end,
            Paint()
              ..color =
                  (e.colors.isEmpty
                          ? Colors.white
                          : e.colors[1 % e.colors.length])
                      .withValues(alpha: e.alpha * .5 * math.min(1, strength)),
          );
          one(i, end.dx, end.dy + s * .8, -swing * 1.5, s);
        case 'grow':
          one(
            i,
            (i + a) / n * w,
            h + 2,
            math.sin(t * v * .9 + a * 5) * .13 * e.sway + e.wind * .12,
            s,
          );
        case 'bounce':
          final high = math.sin(t * v * 1.6 * k + a * 9).abs();
          one(
            i,
            across(a * w + e.wind * t * 40 + sway),
            h - s - high * h * (.12 + .3 * b),
            spin,
            s,
          );
        default:
          one(i, across(blown), down(b * h + t * v * 38 * k), spin, s);
      }
    }
    _stamp(canvas);
  }

  void _stamp(Canvas canvas) {
    if (_count == 0) return;
    canvas.drawRawAtlas(
      _sheet,
      Float32List.sublistView(_places, 0, _count * 4),
      Float32List.sublistView(_cells, 0, _count * 4),
      Int32List.sublistView(_tints, 0, _count),
      BlendMode.modulate,
      null,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..blendMode =
            glowingShapes.contains(effect.shape) && effect.path.isEmpty
            ? BlendMode.plus
            : BlendMode.srcOver,
    );
  }

  static final ui.Image _soft = () {
    final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
    canvas.translate(64, 64);
    drawGlow(canvas, 64, Colors.white);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(128, 128);
    picture.dispose();
    return image;
  }();

  /// Soft round lights, all in one call.
  void _spots(
    Canvas canvas,
    Iterable<(Offset, double, Color, double)> spots, {
    bool plus = false,
  }) => canvas.drawAtlas(
    _soft,
    [
      for (final (at, radius, _, _) in spots)
        RSTransform(radius / 64, 0, at.dx - radius, at.dy - radius),
    ],
    [for (final _ in spots) const Rect.fromLTWH(0, 0, 128, 128)],
    [
      for (final (_, _, color, much) in spots)
        color.withValues(alpha: (effect.alpha * much).clamp(0, 1)),
    ],
    BlendMode.modulate,
    null,
    Paint()
      ..filterQuality = FilterQuality.low
      ..blendMode = plus ? BlendMode.plus : BlendMode.srcOver,
  );

  /// Rows of arcs like fish scales, one tile of it.
  ui.Image? _scales;

  void _light(Canvas canvas, Size size, double seconds) {
    final e = effect, colors = e.colors;
    final a = colors.elementAtOrNull(0) ?? Colors.white,
        b = colors.elementAtOrNull(1) ?? a,
        c = colors.elementAtOrNull(2) ?? b;
    final w = size.width, h = size.height, z = e.size / 8, al = e.alpha;
    final t = seconds * e.speed;
    Color of(Color color, double alpha) =>
        color.withValues(alpha: (al * alpha).clamp(0, 1));
    switch (e.light) {
      case 'aurora':
        for (final (j, color) in [a, b, c].indexed) {
          final points = <Offset>[], tints = <Color>[];
          final none = of(color, 0), lit = of(color, .26);
          for (var x = -10.0; x < w + 20; x += 9) {
            final y =
                h * (.12 + j * .06) +
                math.sin(x * .011 + t * .5 + j * 2) * 34 +
                math.sin(x * .023 - t * .3) * 16;
            final tall = h * .26 * z * (.7 + .3 * math.sin(x * .05 + t + j));
            points.addAll([
              Offset(x, y - tall * .3),
              Offset(x, y + tall * .09),
              Offset(x, y + tall),
            ]);
            tints.addAll([none, lit, none]);
          }
          canvas.drawVertices(
            ui.Vertices(
              VertexMode.triangles,
              points,
              colors: tints,
              indices: [
                for (var i = 0; i + 3 < points.length; i += 3)
                  for (final k in const [0, 1]) ...[
                    i + k,
                    i + k + 1,
                    i + k + 3,
                    i + k + 1,
                    i + k + 3,
                    i + k + 4,
                  ],
              ],
            ),
            BlendMode.dst,
            Paint()..blendMode = BlendMode.plus,
          );
        }
      case 'fog':
        _spots(canvas, [
          for (var i = 0; i < 9; i++)
            (
              Offset(
                (_hash(i, 1) * w + t * 14 * (i.isOdd ? 1 : -.7)) % (w + 300) -
                    150,
                h * (.35 + .65 * _hash(i, 2)),
              ),
              150 * z * (.8 + _hash(i, 3)),
              i.isOdd ? a : b,
              .3,
            ),
        ]);
      case 'rays':
        canvas
          ..save()
          ..translate(w * .85, -30);
        for (var i = 0; i < 7; i++) {
          canvas
            ..save()
            ..rotate(.35 + i * .2 + math.sin(t * .3 + i) * .05)
            ..drawPath(
              Path()..addPolygon([
                const Offset(-4, 0),
                const Offset(4, 0),
                Offset(34 * z, h * 1.1),
                Offset(-34 * z, h * 1.1),
              ], true),
              Paint()
                ..blendMode = BlendMode.plus
                ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h * 1.1), [
                  of(i.isOdd ? a : b, .3),
                  of(a, 0),
                ]),
            )
            ..restore();
        }
        canvas.restore();
      case 'pulse':
        _spots(canvas, [
          (
            Offset(w / 2, h * .3),
            math.max(w, h) * .6 * z,
            a,
            .35 + .3 * math.sin(t * 1.4),
          ),
        ]);
      case 'waves':
        for (final (j, color) in [a, b, c, a].indexed) {
          final path = Path()..moveTo(0, h);
          for (var x = 0.0; x <= w + 8; x += 8) {
            final up = math.sin(x * .02 + t * (.8 + j * .2) + j * 1.7) * 9;
            path.lineTo(x, h - (76 - j * 17 - up) * z);
          }
          path.lineTo(w + 8, h);
          canvas.drawPath(path, Paint()..color = of(color, .28 + j * .12));
        }
      case 'grain':
        final m = (seconds * 14 * e.speed).floor(), points = <Offset>[];
        for (var i = 0; i < 420 * z; i++) {
          points.add(
            Offset(_hash(i, m % 97 + 3) * w, _hash(i, m % 89 + 5) * h),
          );
        }
        for (final (k, much) in const [.08, .17, .3].indexed) {
          final part = points.length ~/ 3;
          canvas.drawPoints(
            ui.PointMode.points,
            points.sublist(k * part, (k + 1) * part),
            Paint()
              ..color = of(a, much)
              ..strokeWidth = 1.4,
          );
        }
      case 'scan':
        final page = Offset.zero & size;
        canvas
          ..drawRect(
            page,
            Paint()
              ..shader = ui.Gradient.linear(
                Offset.zero,
                const Offset(0, 4),
                [of(a, .2), of(a, .2), of(a, 0), of(a, 0)],
                const [0, .35, .35, 1],
                TileMode.repeated,
              ),
          )
          ..drawRect(
            Rect.fromLTWH(0, t * 90 % (h + 80) - 80, w, 60 * z),
            Paint()..color = of(a, .12),
          );
      case 'edge':
        canvas.drawRect(
          Offset.zero & size,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset(w / 2, h / 2),
              math.max(w, h) * .68,
              [of(a, 0), of(a, 0), of(a, .8 * z)],
              [0, math.min(w, h) * .35 / (math.max(w, h) * .68), 1],
            ),
        );
      case 'fire':
        _spots(canvas, plus: true, [
          for (var i = 0; i < 46; i++)
            if ((t * (.5 + .5 * _hash(i, 1)) + _hash(i, 2)) % 1 case final q)
              (
                Offset(
                  _hash(i, 3) * w + math.sin(seconds * 3 + i) * 8,
                  h + 8 - q * 110 * z,
                ),
                34 * z * (1 - q * .7) * math.max(1, w / 420),
                q < .35
                    ? a
                    : q < .7
                    ? b
                    : c,
                .55 * (1 - q),
              ),
        ]);
      case 'ripples':
        for (var i = 0; i < 7; i++) {
          final q = t * .3 + _hash(i, 1), m = q.floor(), f = q - m;
          for (final k in const [1.0, .65]) {
            canvas.drawOval(
              Rect.fromCenter(
                center: Offset(
                  _hash(i + m * 9, 2) * w,
                  _hash(i + m * 9, 3) * h,
                ),
                width: f * 180 * z * k,
                height: f * 68 * z * k,
              ),
              Paint()
                ..color = of(a, (1 - f) * .8)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5,
            );
          }
        }
      case 'spots':
        _spots(canvas, plus: true, [
          for (var i = 0; i < 10; i++)
            (
              Offset(
                w * (_hash(i, 1) + .1 * math.sin(t * .3 + i)),
                h * (_hash(i, 2) + .08 * math.cos(t * .26 + i * 2)),
              ),
              60 * z * (.6 + _hash(i, 3)),
              [a, b, c][i % 3],
              .4,
            ),
        ]);
      case 'storm':
        final q = t * .3, m = q.floor(), f = (q - m) / .12;
        if (f >= 1) break;
        canvas.drawRect(
          Offset.zero & size,
          Paint()..color = of(b, (1 - f) * .5),
        );
        var x = (.2 + .6 * _hash(m, 1)) * w;
        final path = Path()..moveTo(x, 0);
        for (var j = 1; j < 10; j++) {
          x += (_hash(m, j + 2) - .5) * 60;
          path.lineTo(x, j * h * .07);
        }
        for (final (wide, color, much) in [(11.0, b, .3), (2.4, a, 1.0)]) {
          canvas.drawPath(
            path,
            Paint()
              ..color = of(color, (1 - f) * much)
              ..style = PaintingStyle.stroke
              ..strokeWidth = wide * z,
          );
        }
      case 'seigaiha':
        final r = (22 * z).roundToDouble();
        final tile = _scales ??= () {
          final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
          canvas.scale(2);
          final line = Paint()
            ..color = of(a, .4)
            ..style = PaintingStyle.stroke;
          for (var row = 0; row < 4; row++) {
            for (var x = row.isOdd ? r : 0.0; x <= r * 2; x += r * 2) {
              for (final part in const [1, .68, .36]) {
                canvas.drawArc(
                  Rect.fromCircle(
                    center: Offset(x, row * r / 2),
                    radius: r * part,
                  ),
                  math.pi,
                  math.pi,
                  false,
                  line,
                );
              }
            }
          }
          final picture = recorder.endRecording();
          final image = picture.toImageSync((r * 4).toInt(), (r * 2).toInt());
          picture.dispose();
          return image;
        }();
        canvas.drawRect(
          Offset.zero & size,
          Paint()
            ..shader = ui.ImageShader(
              tile,
              TileMode.repeated,
              TileMode.repeated,
              (Matrix4.translationValues(
                -(t * 6 % (r * 2)),
                0,
                0,
              )..scaleByDouble(.5, .5, 1, 1)).storage,
            ),
        );
      case 'stars':
        for (var i = 0; i < 90 * z; i++) {
          final lit = math.sin(t * .8 * _hash(i, 4) + i).abs();
          canvas.drawCircle(
            Offset(_hash(i, 1) * w, _hash(i, 2) * h * .7),
            .6 + _hash(i, 3) * 1.5,
            Paint()..color = of([a, b, c][i % 3], .25 + .75 * lit),
          );
        }
    }
  }
}
