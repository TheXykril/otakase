// The gates of black wood the ruler's answers stand behind. Votes push their
// doors open, and molten gold shines out.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/finish.dart';
import 'components.dart';
import 'gold.dart';
import 'gold_fire.dart';
import 'home_blocks.dart' show EffectView;

double _part(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// A gate that fills its box, the light around it and on the floor aside. Its
/// doors swing to where [open] says.
class Gate extends StatelessWidget {
  const Gate(
    this.kanji, {
    super.key,
    this.open = 0,
    this.lit = 0,
    this.hot = false,
    this.time = KageMotion.gate,
    this.wait = Duration.zero,
    this.from,
  });
  final String kanji;

  /// How far the doors stand apart, from 0 to 1.
  final double open;

  /// How much light falls through the crack of closed doors, from 0 to 1.
  final double lit;

  /// Its beam and kanji are molten: the one that is picked or leads.
  final bool hot;

  /// How long the doors take, and how long they [wait] first.
  final Duration time, wait;

  /// How far they stood open before it was there.
  final double? from;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final whole = time + wait;
    final late = wait.inMicroseconds / whole.inMicroseconds;
    return ExcludeSemantics(
      child: Burning(
        burns: null,
        builder: (clock) => TweenAnimationBuilder(
          tween: Tween(begin: from ?? open, end: open),
          duration: still ? Duration.zero : whole,
          curve: Interval(late, 1, curve: KageMotion.gateSwing),
          builder: (context, open, _) => TweenAnimationBuilder(
            tween: Tween(begin: lit, end: lit),
            duration: still ? Duration.zero : KageMotion.slow,
            builder: (context, lit, _) => CustomPaint(
              size: Size.infinite,
              painter: _GatePainter(kanji, open, lit, hot, clock),
            ),
          ),
        ),
      ),
    );
  }
}

class _GatePainter extends CustomPainter {
  _GatePainter(this.kanji, this.open, this.lit, this.hot, this.clock)
    : super(repaint: open > 0 || lit > 0 || hot ? clock : null);
  final String kanji;
  final double open, lit;
  final bool hot;
  final FireClock clock;

  @override
  void paint(Canvas canvas, Size size) => paintGate(
    canvas,
    Offset.zero & size,
    kanji,
    open: open,
    lit: lit,
    hot: hot,
    seconds: clock.seconds,
  );

  @override
  bool shouldRepaint(_GatePainter old) =>
      old.kanji != kanji ||
      old.open != open ||
      old.lit != lit ||
      old.hot != hot ||
      old.clock != clock;
}

/// Draws a gate into [box], its beam from edge to edge.
void paintGate(
  Canvas canvas,
  Rect box,
  String kanji, {
  double open = 0,
  double lit = 0,
  bool hot = false,
  double seconds = FireClock.calm,
}) {
  // The beam reaches over the posts at both sides.
  final wide = box.width / 1.15, beam = wide * .12, post = wide * .075;
  final frame = Rect.fromLTRB(
    box.left + wide * .075,
    box.top + beam * .3,
    box.right - wide * .075,
    box.bottom,
  );
  final hole = Rect.fromLTRB(
    frame.left + post,
    frame.top + beam,
    frame.right - post,
    frame.bottom,
  );
  final light = math.max(open, lit * .12);
  final apart = 1 - open * .93;
  if (light > .01) _glow(canvas, frame, hole.width * (1 - apart), light);

  canvas
    ..save()
    ..clipRect(hole)
    ..drawRect(hole, Paint()..color = gateDark);
  if (light > .005) {
    canvas
      ..drawRect(
        hole,
        Paint()
          ..shader = MoltenGold.shader(
            hole,
            seconds: seconds,
            grain: hole.width * .8,
          ),
      )
      ..drawRect(
        hole,
        Paint()
          ..shader = ui.Gradient.radial(
            hole.center,
            hole.height * .62,
            [
              fgBright,
              gateGlare.withValues(alpha: .86),
              gateLight.withValues(alpha: .35),
              gateEmber.withValues(alpha: .18),
            ],
            const [0, .28, .65, 1],
          ),
      );
  }
  final shown = _part(open, .62, .85);
  if (shown > 0) {
    _Kanji.of(
      kanji,
      math.min(hole.width * .62, hole.height * .46),
      sealChar.withValues(alpha: .92 * shown),
    ).paint(canvas, hole.center - Offset(0, hole.height * .03));
  }
  for (final left in const [true, false]) {
    _door(canvas, hole, kanji, left, math.acos(apart), hot, seconds);
  }
  if (open < .06) {
    final crack = Rect.fromCenter(
      center: hole.center,
      width: math.max(1.4, wide * .011),
      height: hole.height,
    );
    final bright = math.max(lit, math.min(1.0, open * 14));
    canvas
      ..drawRect(
        crack.inflate(wide * .02),
        Paint()
          ..color = gateLight.withValues(alpha: .5 * bright)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, wide * .025),
      )
      ..drawRect(crack, Paint()..color = gateGlare.withValues(alpha: bright));
  }
  canvas.restore();
  _posts(canvas, frame, hole, post, light);
  _beam(canvas, box, frame, beam, hot, seconds);
}

/// The light on the wall around it and on the floor before it.
void _glow(Canvas canvas, Rect frame, double gap, double light) {
  final reach = frame.width * (.75 + light * .6);
  final around = Rect.fromCircle(center: frame.center, radius: reach);
  canvas.drawRect(
    around,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(
        colors: [
          gateFire.withValues(alpha: .34 * light + .05),
          gateFire.withValues(alpha: .12 * light),
          gateFire.withValues(alpha: 0),
        ],
        stops: const [0, .5, 1],
      ).createShader(around),
  );
  final long = frame.height * (.2 + .22 * light);
  final half = math.max(3.0, gap * .5), foot = frame.bottomCenter;
  final floor = Rect.fromLTRB(
    frame.left - frame.width * .3,
    foot.dy,
    frame.right + frame.width * .3,
    foot.dy + long,
  );
  canvas.drawPath(
    Path()..addPolygon([
      foot - Offset(half, 0),
      foot + Offset(half, 0),
      foot + Offset(half * 1.4 + frame.width * .16, long),
      foot + Offset(-half * 1.4 - frame.width * .16, long),
    ], true),
    Paint()
      ..blendMode = BlendMode.plus
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, frame.width * .02)
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          gateLight.withValues(alpha: .42 * light + .05),
          gateLight.withValues(alpha: 0),
        ],
      ).createShader(floor),
  );
}

/// One of the doors, turned inwards around its hinge.
void _door(
  Canvas canvas,
  Rect hole,
  String kanji,
  bool left,
  double turned,
  bool hot,
  double seconds,
) {
  final size = Size(hole.width / 2, hole.height);
  final hinge = left ? 0.0 : size.width;
  canvas
    ..save()
    ..translate(left ? hole.left : hole.right, hole.center.dy)
    ..transform(
      (Matrix4.identity()
            // Seen from about three gates away.
            ..setEntry(3, 2, 1 / (hole.width * 3.2))
            ..rotateY(left ? -turned : turned))
          .storage,
    )
    ..translate(-hinge, -size.height / 2)
    ..drawPicture(_wood(kanji, size, left));
  final door = Offset.zero & size;
  if (hot) {
    // The gold stays on the half of the kanji that is on this door.
    canvas
      ..save()
      ..clipRect(door)
      ..saveLayer(door, Paint());
    _onDoors(kanji, size, sealGold).paint(canvas, _seam(size, left));
    canvas
      ..drawRect(
        door,
        Paint()
          ..blendMode = BlendMode.srcIn
          ..shader = MoltenGold.shader(
            door,
            seconds: seconds,
            grain: size.width * .7,
          ),
      )
      ..restore()
      ..restore();
  }
  final open = math.sin(turned);
  if (open > 0) {
    canvas.drawRect(
      door,
      Paint()
        ..shader = LinearGradient(
          begin: left ? Alignment.centerLeft : Alignment.centerRight,
          end: left ? Alignment.centerRight : Alignment.centerLeft,
          colors: [
            gateDark.withValues(alpha: .62 * open),
            gateDark.withValues(alpha: .34 * open),
            gateLight.withValues(alpha: .5 * math.min(1, open * 1.4)),
          ],
          stops: const [0, .8, 1],
        ).createShader(door),
    );
  }
  canvas.restore();
}

/// Where the doors meet, at the height of the kanji.
Offset _seam(Size door, bool left) =>
    Offset(left ? door.width : 0, door.height * .455);

_Kanji _onDoors(String kanji, Size door, Color color) =>
    _Kanji.of(kanji, math.min(door.width * 1.52, door.height * .5), color);

final _doors = <(String, Size, bool), ui.Picture>{};

/// A closed door with its half of the kanji. It never changes, so it is
/// drawn once.
ui.Picture _wood(String kanji, Size size, bool left) {
  final key = (kanji, size, left);
  if (_doors[key] case final kept?) return kept;
  // A window being resized asks for a new size with every frame.
  if (_doors.length > 60) _doors.clear();
  return _doors[key] = _drawWood(kanji, size, left);
}

ui.Picture _drawWood(String kanji, Size size, bool left) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final Size(:width, :height) = size;
  final door = Offset.zero & size;
  canvas
    ..clipRect(door)
    ..drawRect(
      door,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [gateWood, gateDeep],
        ).createShader(door),
    );
  const boards = 4;
  final chance = math.Random(left ? 3 : 8);
  final thin = Paint()..style = PaintingStyle.stroke;
  for (var i = 0; i < 26; i++) {
    final x = chance.nextDouble() * width, sway = chance.nextDouble() * 2 - 1;
    canvas.drawPath(
      Path()
        ..moveTo(x, 0)
        ..quadraticBezierTo(
          x + sway * width * .03,
          height * chance.nextDouble(),
          x + sway * width * .015,
          height,
        ),
      thin
        ..strokeWidth = width * (.006 + .008 * chance.nextDouble())
        ..color = (i.isEven ? gateDark : gateGrain).withValues(
          alpha: .2 + .35 * chance.nextDouble(),
        ),
    );
  }
  for (var i = 1; i < boards; i++) {
    final x = width * i / boards;
    canvas
      ..drawRect(
        Rect.fromLTWH(x - width * .008, 0, width * .016, height),
        Paint()..color = gateDark,
      )
      ..drawRect(
        Rect.fromLTWH(x + width * .008, 0, width * .01, height),
        Paint()..color = fgBright.withValues(alpha: .07),
      );
  }
  for (final at in const [.07, .86]) {
    final band = Rect.fromLTWH(0, height * at, width, height * .062);
    canvas.drawRect(
      band,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [gateIron, gateWood, gateDark],
          stops: [0, .4, 1],
        ).createShader(band),
    );
    final edge = Paint()..color = sealGold.withValues(alpha: .5);
    for (final y in [band.top, band.bottom]) {
      canvas.drawRect(Rect.fromLTWH(0, y, width, width * .012), edge);
    }
    for (var i = 0; i < boards; i++) {
      final nail = Rect.fromCircle(
        center: Offset(width * (i + .5) / boards, band.center.dy),
        radius: width * .036,
      );
      canvas.drawOval(
        nail,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(-.3, -.3),
            colors: [sealGlint, sealGold, gateBrass],
            stops: [0, .5, 1],
          ).createShader(nail),
      );
    }
  }
  _onDoors(kanji, size, gateGold).paint(canvas, _seam(size, left));
  final inner = left ? width : 0.0;
  canvas.drawRect(
    Rect.fromLTRB(
      left ? inner - width * .02 : 0,
      0,
      left ? inner : width * .02,
      height,
    ),
    Paint()..color = left ? fgBright.withValues(alpha: .09) : gateDark,
  );
  final pull = Offset(width * (left ? .86 : .14), height * .755);
  final ring = width * .085;
  for (final (color, part) in [(gateDark, .4), (sealGold, .26)]) {
    canvas.drawCircle(
      pull + Offset(0, ring * .9),
      ring,
      thin
        ..strokeWidth = ring * part
        ..color = color,
    );
  }
  canvas.drawCircle(pull, ring * .42, Paint()..color = sealGold);
  return recorder.endRecording();
}

void _posts(Canvas canvas, Rect frame, Rect hole, double post, double light) {
  for (final x in [frame.left, frame.right - post]) {
    final box = Rect.fromLTRB(x, hole.top - 1, x + post, frame.bottom);
    canvas
      ..drawRect(
        box,
        Paint()
          ..shader = const LinearGradient(
            colors: [gateDark, gateIron, gateDark],
            stops: [0, .35, 1],
          ).createShader(box),
      )
      ..drawRect(
        Rect.fromLTWH(x, frame.bottom - post * .8, post, post * .1),
        Paint()..color = sealGold,
      );
  }
  if (light < .01) return;
  final edge = Paint()
    ..color = gateLight.withValues(alpha: .75 * math.min(1, light * 2.2));
  for (final x in [hole.left - post * .1, hole.right]) {
    canvas.drawRect(
      Rect.fromLTRB(x, hole.top, x + post * .1, hole.bottom),
      edge,
    );
  }
}

void _beam(
  Canvas canvas,
  Rect box,
  Rect frame,
  double beam,
  bool hot,
  double seconds,
) {
  final top = box.top, middle = box.center.dx, under = frame.top + beam * .5;
  final inset = frame.width * .034;
  final roof = Path()
    ..moveTo(box.left, top)
    ..quadraticBezierTo(middle, top + beam * .48, box.right, top)
    ..lineTo(box.right - inset, under)
    ..quadraticBezierTo(middle, under + beam * .36, box.left + inset, under)
    ..close();
  final high = Rect.fromLTRB(box.left, top, box.right, frame.top + beam * .8);
  canvas
    ..drawRect(
      Rect.fromLTRB(frame.left, under, frame.right, frame.top + beam * 1.05),
      Paint()..color = gateDeep,
    )
    ..drawShadow(roof, gateDark, beam * .4, false)
    ..drawPath(
      roof,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [gateIron, gateWood, gateDark],
          stops: [0, .35, 1],
        ).createShader(high),
    )
    ..drawPath(
      roof,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = beam * (hot ? .11 : .065)
        ..color = gateBrass
        ..shader = hot
            ? MoltenGold.shader(high, seconds: seconds, grain: 70)
            : null,
    );
}

/// A kanji set once, to paint with its middle on a point.
class _Kanji {
  _Kanji._(String kanji, double size, Color color)
    : text = TextPainter(
        text: TextSpan(
          text: kanji,
          style: TextStyle(
            fontFamily: 'NotoSerifJP',
            fontFamilyFallback: const ['NotoSansJP'],
            fontWeight: FontWeight.w900,
            fontSize: size,
            height: 1,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  static final _made = <(String, double, Color), _Kanji>{};
  static _Kanji of(String kanji, double size, Color color) {
    if (_made.length > 60) _made.clear();
    return _made[(kanji, size, color)] ??= _Kanji._(kanji, size, color);
  }

  final TextPainter text;

  void paint(Canvas canvas, Offset middle) =>
      text.paint(canvas, middle - text.size.center(Offset.zero));
}

/// The dark hall the gates stand in, with gold dust in its air once one is
/// open.
class GateHall extends StatelessWidget {
  const GateHall({
    super.key,
    this.dust = 0,
    this.finish = Finish.plain,
    this.child,
  });

  /// How the ruler dressed the question.
  final Finish finish;

  /// How much of it there is, from 0 to 1.
  final double dust;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: .9,
              colors: [
                finish.ground ?? gateHall,
                switch (finish.ground) {
                  final ground? => Color.lerp(ground, bgDeep, .6)!,
                  null => gateDeep,
                },
                bgDeep,
              ],
              stops: [0, .6, 1],
            ),
          ),
        ),
      ),
      if (finish.effect case final effect?)
        Positioned.fill(child: IgnorePointer(child: EffectView(effect))),
      ?child,
      if (dust > 0 && !MediaQuery.disableAnimationsOf(context))
        Positioned.fill(
          child: IgnorePointer(
            child: Burning(
              burns: null,
              builder: (clock) => TweenAnimationBuilder(
                tween: Tween(begin: 0.0, end: dust),
                duration: KageMotion.gate,
                builder: (context, dust, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _Dust(dust, clock),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Specks of gold that rise and turn in the light.
class _Dust extends CustomPainter {
  _Dust(this.share, this.clock) : super(repaint: clock);
  final double share;
  final FireClock clock;

  static final _specks = [
    for (final chance in [math.Random(17)])
      for (var i = 0; i < 46; i++)
        (
          x: chance.nextDouble(),
          y: chance.nextDouble(),
          fast: .02 + .05 * chance.nextDouble(),
          size: .8 + 1.8 * chance.nextDouble(),
          turn: chance.nextDouble() * 6,
        ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final speck in _specks) {
      final up = (speck.y - clock.seconds * speck.fast) % 1.0;
      final shine = .35 + .65 * math.sin(clock.seconds * 2 + speck.turn).abs();
      canvas.drawCircle(
        Offset(
          (speck.x + .015 * math.sin(clock.seconds * .7 + speck.turn)) *
              size.width,
          up * size.height,
        ),
        speck.size * (.6 + .4 * shine),
        paint
          ..color = gateLight.withValues(
            alpha: share * shine * math.sin(up * math.pi) * .8,
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_Dust old) => old.share != share || old.clock != clock;
}
