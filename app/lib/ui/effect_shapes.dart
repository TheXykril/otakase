import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/effects.dart';

/// The path of an SVG's d: M, L, H, V, C, Q, A and Z, in both cases. Throws a
/// [FormatException] on anything else.
Path svgPath(String d) {
  final path = Path();
  final parts = _parts.allMatches(d).map((part) => part[0]!).toList();
  if (parts.join().length != d.replaceAll(_between, '').length) {
    throw FormatException('Not a path', d);
  }
  var i = 0, at = Offset.zero, start = Offset.zero, command = '';
  double next() => i < parts.length
      ? double.parse(parts[i++])
      : throw FormatException('A path that ends early', d);
  while (i < parts.length) {
    if (_letter.hasMatch(parts[i])) command = parts[i++];
    final from = command == command.toLowerCase() ? at : Offset.zero;
    Offset point() => from + Offset(next(), next());
    switch (command.toUpperCase()) {
      case 'M':
        at = start = point();
        path.moveTo(at.dx, at.dy);
        command = command == 'm' ? 'l' : 'L';
      case 'L':
        at = point();
        path.lineTo(at.dx, at.dy);
      case 'H':
        at = Offset(from.dx + next(), at.dy);
        path.lineTo(at.dx, at.dy);
      case 'V':
        at = Offset(at.dx, from.dy + next());
        path.lineTo(at.dx, at.dy);
      case 'C':
        final a = point(), b = point();
        at = point();
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, at.dx, at.dy);
      case 'Q':
        final a = point();
        at = point();
        path.quadraticBezierTo(a.dx, a.dy, at.dx, at.dy);
      case 'A':
        final radius = Radius.elliptical(next().abs(), next().abs());
        final turn = next(), large = next() != 0, clockwise = next() != 0;
        at = point();
        path.arcToPoint(
          at,
          radius: radius,
          rotation: turn,
          largeArc: large,
          clockwise: clockwise,
        );
      case 'Z':
        path.close();
        at = start;
        command = '';
      default:
        throw FormatException('Not a path', d);
    }
  }
  return path;
}

final _letter = RegExp(r'^[MmLlHhVvCcQqAaZz]$'),
    _between = RegExp(r'[\s,]'),
    _parts = RegExp(r'[MmLlHhVvCcQqAaZz]|[-+]?(?:\d+\.?\d*|\.\d+)');

const _paths = {
  'petal': 'M0-1C.75-.7.8.3.12.95L0 .72-.12.95C-.8.3-.75-.7 0-1Z',
  'leaf': 'M0-1C.62-.5.62.4 0 1-.62.4-.62-.5 0-1Z',
  'maple':
      'M0-1 .2-.52.5-.68.42-.24.95-.3.7.06.86.22.36.44.4.62.06.55.05 1-.05 1'
      '-.06.55-.4.62-.36.44-.86.22-.7.06-.95-.3-.42-.24-.5-.68-.2-.52Z',
  'ginkgo':
      'M0 .15C.35-.1.75-.1 1-.3.8-.85.35-1 .06-.78L0-.55-.06-.78C-.35-1-.8-.85'
      '-1-.3-.75-.1-.35-.1 0 .15L.04 1-.04 1Z',
  'star': 'M0-1 .24-.32.95-.31.38.12.59.81 0 .4-.59.81-.38.12-.95-.31-.24-.32Z',
  'spark':
      'M0-1C.08-.2.2-.08 1 0 .2.08.08.2 0 1-.08.2-.2.08-1 0-.2-.08-.08-.2 0-1Z',
  'heart':
      'M0 .85C-1.3-.05-.85-.95-.4-.9-.15-.9 0-.65 0-.5 0-.65.15-.9.4-.9.85-.95'
      ' 1.3-.05 0 .85Z',
  'feather': 'M.1-1C.6-.5.5.3.06.66L.03 1-.03 1-.04.66C-.4.3-.4-.5.1-1Z',
  'drop': 'M0-1C.3-.35.6 0 .6.4A.6.6 0 0 1-.6.4C-.6 0-.3-.35 0-1Z',
  'moon': 'M.35-.93A1 1 0 1 0 .93.4.8.8 0 0 1 .35-.93Z',
  'crane': 'M-1-.1-.45-.1-.1-.85.15-.1.5.02 1-.5.62.3.1.5-.5.3Z',
  'koi':
      'M1 0C.75-.32.2-.42-.35-.12L-1-.45-.78 0-1 .45-.35.12C.2.42.75.32 1 0Z',
  'bird':
      'M-1-.3C-.5-.6-.15-.3 0 0 .15-.3.5-.6 1-.3.5-.35.2-.05 0 .3-.2-.05-.5'
      '-.35-1-.3Z',
  'bolt': 'M.2-1-.5.15-.05.15-.2 1 .5-.2.05-.2Z',
  'clover':
      'M0 0C-.7-.2-.6-1 0-.8.6-1 .7-.2 0 0 .2-.7 1-.6.8 0 1 .6.2.7 0 0 .7.2.6 '
      '1 0 .8-.6 1-.7.2 0 0-.2.7-1 .6-.8 0-1-.6-.2-.7 0 0Z',
  'slip': 'M-.35-1H.35V1H-.35Z',
  'square': 'M-.7-.45H.7V.45H-.7Z',
};
const _wing = 'M0 0C.2-1 1-1 .95-.4.93 0 .3.1 0 0 .4.1.8.35.6.75.4 1 .1.6 0 0Z';
final _drawn = <String, Path>{};
Path _path(String d) => _drawn[d] ??= svgPath(d);

/// Those that lie on what is under them as light.
const glowingShapes = {'soft', 'firefly', 'flame'};

/// How far a shape reaches from its middle, against its size, and in how
/// many steps it moves by itself.
(double, int) shapeRoom(String shape) => switch (shape) {
  'lantern' => (2, 1),
  'sky_lantern' => (1.8, 1),
  'jelly' => (1.65, 8),
  'firefly' || 'flame' => (1.6, 1),
  'chime' => (1.45, 1),
  'grass' => (2, 1),
  'flower' || 'spider_lily' => (2.9, 1),
  'butterfly' => (1.05, 8),
  _ => (1.1, 1),
};

/// Light that thins out from the middle.
void drawGlow(Canvas canvas, double radius, Color color, [double much = 1]) {
  final box = Rect.fromCircle(center: Offset.zero, radius: radius);
  canvas.drawRect(
    box,
    Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: .9 * much),
          color.withValues(alpha: .32 * much),
          color.withValues(alpha: 0),
        ],
        stops: const [0, .35, 1],
      ).createShader(box),
  );
}

/// One [effect]'s shape in a box from -1 to 1, in its colour number [index].
/// [phase] is how far it is in its own movement, from 0 to 1.
void drawShape(
  Canvas canvas,
  Effect effect, {
  int index = 0,
  int letter = 0,
  double phase = 0,
}) {
  final colors = effect.colors.isEmpty ? const [Colors.white] : effect.colors;
  // A flower takes two of them: its own and that of its stem.
  if (const {'flower', 'spider_lily'}.contains(effect.shape)) {
    index = index * 2 % math.max(2, colors.length);
  }
  final a = colors[index % colors.length];
  final b = colors[(index + 1) % colors.length];
  final fill = Paint()..color = a;
  Paint line(double width, [Color? color]) => Paint()
    ..color = color ?? a
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;
  void oval(double w, double h, Paint paint, [Offset at = Offset.zero]) =>
      canvas.drawOval(
        Rect.fromCenter(center: at, width: w * 2, height: h * 2),
        paint,
      );
  void blossom(Color heart) {
    for (var k = 0; k < 5; k++) {
      canvas
        ..save()
        ..rotate(k * math.pi * 2 / 5)
        ..translate(0, -.52)
        ..scale(.42, .5)
        ..drawPath(_path(_paths['petal']!), fill)
        ..restore();
    }
    canvas.drawCircle(Offset.zero, .16, Paint()..color = heart);
  }

  if (effect.path.isNotEmpty) {
    try {
      canvas.drawPath(_path(effect.path), fill);
      return;
    } on FormatException {
      // Drawn as its shape, or as a dot.
    }
  }
  switch (effect.shape) {
    case 'soft':
      drawGlow(canvas, 1, a);
    case 'firefly':
      drawGlow(canvas, 1.6, a);
      canvas.drawCircle(
        Offset.zero,
        .22,
        Paint()..color = Color.lerp(a, Colors.white, .8)!,
      );
    case 'flame':
      canvas
        ..save()
        ..scale(1, 1.6);
      drawGlow(canvas, 1, a);
      canvas.restore();
    case 'flake':
      final path = Path();
      for (var k = 0; k < 6; k++) {
        final turn = k * math.pi / 3, tip = Offset.fromDirection(turn, 1);
        path
          ..moveTo(0, 0)
          ..lineTo(tip.dx, tip.dy);
        for (final side in const [-.95, .95]) {
          final from = tip * .55;
          final to = from + Offset.fromDirection(turn + side, .34);
          path
            ..moveTo(from.dx, from.dy)
            ..lineTo(to.dx, to.dy);
        }
      }
      canvas.drawPath(path, line(.13));
    case 'blossom':
      blossom(b);
    case 'line':
      canvas.drawLine(const Offset(0, -1), const Offset(0, 1), line(.09));
    case 'bubble':
      canvas
        ..drawCircle(Offset.zero, .8, line(.07))
        ..drawArc(
          Rect.fromCircle(center: Offset.zero, radius: .55),
          3.5,
          .9,
          false,
          line(.12),
        );
    case 'ring':
      canvas.drawCircle(Offset.zero, .8, line(.09));
    case 'coin':
      oval(.62, .85, fill);
      oval(.46, .68, line(.1, b));
      canvas.drawRect(
        const Rect.fromLTRB(-.13, -.17, .13, .17),
        line(.1, b)..strokeCap = StrokeCap.butt,
      );
    case 'lantern':
      drawGlow(canvas, 2, a, .7);
      oval(.66, .8, fill);
      for (final y in const [-.4, -.13, .13, .4]) {
        final half = .6 * math.sqrt(1 - y * y);
        canvas.drawLine(
          Offset(-half, y),
          Offset(half, y),
          line(.05, Colors.black.withValues(alpha: .28)),
        );
      }
      canvas
        ..drawRect(
          const Rect.fromLTWH(-.34, -.93, .68, .18),
          Paint()..color = b,
        )
        ..drawRect(
          const Rect.fromLTWH(-.34, .75, .68, .18),
          Paint()..color = b,
        );
    case 'sky_lantern':
      drawGlow(canvas, 1.8, a, .7);
      canvas.drawPath(
        Path()
          ..moveTo(-.45, .8)
          ..quadraticBezierTo(-.85, -.5, 0, -.9)
          ..quadraticBezierTo(.85, -.5, .45, .8),
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, -1),
            const Offset(0, 1),
            [a.withValues(alpha: .55), b],
          ),
      );
    case 'butterfly':
      final open = .25 + .75 * math.sin(phase * math.pi).abs();
      for (final side in const [-1.0, 1.0]) {
        canvas
          ..save()
          ..scale(side * open, 1)
          ..drawPath(_path(_wing), fill)
          ..restore();
      }
      oval(.07, .42, Paint()..color = b);
    case 'jelly':
      final beat = phase * math.pi * 2, wide = .7 * (1 + .12 * math.sin(beat));
      drawGlow(canvas, 1.6, a, .7);
      canvas.drawPath(
        Path()
          ..addArc(
            Rect.fromCircle(center: Offset.zero, radius: wide),
            math.pi,
            math.pi,
          )
          ..quadraticBezierTo(0, .25, -wide, 0),
        Paint()..color = a.withValues(alpha: .5),
      );
      for (var k = -2; k <= 2; k++) {
        canvas.drawPath(
          Path()
            ..moveTo(k * .25, 0)
            ..quadraticBezierTo(
              k * .25 + math.sin(beat + k) * .3,
              .7,
              k * .22,
              1.4,
            ),
          line(.06, a.withValues(alpha: .6)),
        );
      }
    case 'chime':
      canvas
        ..drawLine(const Offset(0, -1.4), const Offset(0, .9), line(.05, b))
        ..drawArc(
          Rect.fromCircle(center: const Offset(0, -.1), radius: .6),
          math.pi * .95,
          math.pi * 1.1,
          false,
          fill,
        )
        ..drawRect(const Rect.fromLTWH(-.16, .55, .32, .8), Paint()..color = b);
    case 'grass':
      final lean = .5 * (index % 3 - 1) * .5;
      canvas.drawPath(
        Path()
          ..moveTo(-.14, 0)
          ..quadraticBezierTo(-.1, -1, lean, -2)
          ..quadraticBezierTo(.16, -1, .14, 0),
        fill,
      );
    case 'flower':
      canvas
        ..drawLine(Offset.zero, const Offset(0, -2), line(.09, b))
        ..translate(0, -2)
        ..scale(.7);
      blossom(Color.lerp(a, Colors.amber, .8)!);
    case 'spider_lily':
      canvas
        ..drawLine(Offset.zero, const Offset(0, -2), line(.09, b))
        ..translate(0, -2);
      for (var k = -4; k <= 4; k++) {
        final d = k * .42, x = math.sin(d) * 1.2;
        canvas.drawPath(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(x, -.9, x, -math.cos(d) * .4 - .1),
          line(.1),
        );
      }
    case 'text':
      final letters = effect.text.characters;
      final painter = TextPainter(
        text: TextSpan(
          text: letters.isEmpty ? '花' : letters.elementAt(letter),
          style: TextStyle(
            fontFamily: 'NotoSansJP',
            fontWeight: FontWeight.w900,
            // Drawn large and made small: a letter of 2 has no detail.
            fontSize: 100,
            color: a,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas
        ..scale(1.8 / 100)
        ..translate(-painter.width / 2, -painter.height / 2);
      painter
        ..paint(canvas, Offset.zero)
        ..dispose();
    case final shape when _paths.containsKey(shape):
      canvas.drawPath(_path(_paths[shape]!), fill);
    default:
      canvas.drawCircle(Offset.zero, .5, fill);
  }
}
