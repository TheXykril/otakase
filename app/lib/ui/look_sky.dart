// The sky outside as an old woodblock print in dark colours: a town, the sun
// or the moon over it, and what comes down.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../data/sky.dart';
import 'look_scenes.dart';
import 'look_winter.dart' show WinterScene;
import 'tokens.dart';

double _part(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

double _mix(double a, double b, double t) => a + (b - a) * t;

Color _blend(Color a, Color b, double t) => Color.lerp(a, b, t)!;

class PrintScene extends LookScene {
  const PrintScene(this.sky);
  final SkyNow sky;

  Weather get weather => sky.weather;
  SkyKind get kind => weather.kind;
  double get hour => sky.hour;

  /// Rain and snow come out of a closed sky, whatever else was said.
  double get cloud => switch (kind) {
    SkyKind.rain || SkyKind.thunder => math.max(.85, weather.cloud),
    SkyKind.snow => math.max(.7, weather.cloud),
    _ => weather.cloud,
  };

  double get fog => kind == SkyKind.fog ? .5 + .5 * weather.much : 0;

  @override
  bool operator ==(Object other) => other is PrintScene && other.sky == sky;

  @override
  int get hashCode => sky.hashCode;

  /// The sky from the top down to the roofs, with [cloud] of it covered.
  static List<Color> colorsAt(double hour, double cloud) {
    const hours = SkyColors.hours;
    var i = 0;
    while (i < hours.length - 2 && hour >= hours[i + 1].$1) {
      i++;
    }
    final (from, a) = hours[i];
    final (to, b) = hours[i + 1];
    return [
      for (var part = 0; part < a.length; part++)
        _blend(
          _blend(a[part], b[part], _part(hour, from, to)),
          SkyColors.covered[part],
          cloud * .8,
        ),
    ];
  }

  @override
  void back(Canvas canvas, LookPage page) {
    final colors = colorsAt(hour, cloud), low = page.ground;
    final wide = page.wide, z = page.scale, width = page.width;
    final whole = Rect.fromLTRB(0, 0, width, page.height + LookPage.slide);
    canvas.drawRect(
      whole,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, low),
          [colors[0], colors[1], colors[2]],
          const [0, .42, .96],
        ),
    );
    _heavens(canvas, page, low);
    _clouds(canvas, page, low);

    final piled = kind == SkyKind.snow ? .5 + .5 * weather.much : 0.0;
    drawTown(
      canvas,
      page,
      haze: colors[2],
      edge: _sunken > .5
          ? SkyColors.edgeLow
          : hour < 5 || hour > 19.5
          ? SkyColors.edgeNight
          : SkyColors.edge,
      edges:
          _mix(.1, .34, sky.day) *
          (1 - cloud * .55) *
          (1 - fog * .5) *
          (1 - piled * .8),
      snow: piled,
      lit: hour < 12 ? 1 - _part(hour, 6.2, 6.9) : _part(hour, 17.6, 19),
    );
    shadeTown(canvas, page, SkyColors.ground, math.max(.3, .68 * piled));
    if (wide) {
      _shade(
        canvas,
        colors[0],
        Rect.fromLTRB(0, 0, width / 2, low - 30 * z),
        strength: .55,
        fade: 130 * z,
      );
    }
  }

  /// How near the sun is to the roofs, from 0 to 1.
  double get _sunken =>
      1 -
      _part(math.min((hour - skyDawn).abs(), (hour - skyDusk).abs()), 0, 2.2);

  /// The stars, the moon or the sun.
  void _heavens(Canvas canvas, LookPage page, double low) {
    final wide = page.wide, z = page.scale;
    final seen = 1 - cloud * .92;
    final up = hour >= 5.4 && hour < 19.4;
    final way = up ? (hour - 5.4) / 14 : (hour - 19.4) % 24 / 10;
    final side = wide ? page.width * .1 : 30 * z;
    final top = wide ? page.height * .17 : page.header - 23;
    final low0 = low - (wide ? 34 : 22) * z;
    final at = Offset(
      _mix(side, page.width - side, _mix(.05, .95, way)),
      _mix(top, low0, 1 - 4 * way * (1 - way)),
    );
    final radius = (wide ? 38 : 25) * z;
    if (!up) {
      final stars = 1 - cloud * 1.1;
      if (stars > 0) {
        drawStars(
          canvas,
          Size(page.width, low * .9),
          wide ? 150 : 70,
          SkyColors.star,
          seed: 5,
          strength: stars,
        );
      }
      canvas.saveLayer(
        Rect.fromCircle(center: at, radius: radius * 3),
        Paint()..color = fgBright.withValues(alpha: seen),
      );
      drawMoon(
        canvas,
        at,
        radius * .86,
        face: SkyColors.moon,
        light: SkyColors.moonGlow,
      );
      canvas.restore();
      return;
    }
    final red =
        1 - _part(math.min((hour - 6).abs(), (hour - 18.6).abs()), 0, 3.2);
    final glow = _blend(SkyColors.sunGlow, SkyColors.sunGlowLow, red);
    final face = _blend(SkyColors.sun, SkyColors.sunLow, red);
    final far = radius * 4.2;
    canvas
      ..drawCircle(
        at,
        far,
        Paint()
          ..shader = ui.Gradient.radial(
            at,
            far,
            [
              glow.withValues(alpha: .21 * seen),
              glow.withValues(alpha: .07 * seen),
              glow.withValues(alpha: 0),
            ],
            const [.2, .5, 1],
          ),
      )
      ..drawCircle(
        at,
        radius,
        Paint()
          ..shader = ui.Gradient.linear(
            at.translate(0, -radius),
            at.translate(0, radius),
            [
              _blend(face, fgBright, .08).withValues(alpha: seen),
              _blend(
                face,
                SkyColors.sunFoot,
                .18 * red,
              ).withValues(alpha: seen),
            ],
          ),
      );
  }

  /// Each cloud: how far down it is, how long and how high, on a phone and on
  /// a wide page.
  static const _phoneClouds = [
        (-6, 230, 34), (30, 260, 30), (52, 300, 34), (8, 190, 26), //
        (372, 300, 30), (392, 240, 26), (-14, 330, 40),
      ],
      _wideClouds = [
        (-10, 560, 62), (70, 520, 54), (150, 640, 60), (30, 420, 48), //
        (250, 560, 56), (380, 600, 52), (-24, 760, 80), (440, 520, 50),
        (320, 420, 40),
      ];

  void _clouds(Canvas canvas, LookPage page, double low) {
    final clouds = page.wide ? _wideClouds : _phoneClouds;
    final z = page.wide ? page.width / 1440 : page.scale;
    final day = sky.day, random = math.Random(19);
    final color = _blend(
      _blend(SkyColors.cloud[0], SkyColors.cloud[1], day),
      _blend(SkyColors.thickCloud[0], SkyColors.thickCloud[1], day),
      cloud,
    );
    // They move on a little with every step of the hour.
    final wind = hour * (30 + weather.wind * 2);
    for (final (i, (down, long, high)) in clouds.indexed) {
      final left = random.nextDouble(), fast = .5 + random.nextDouble();
      final shown = _part(cloud * 1.3 + .1 - i / clouds.length, 0, .25);
      if (shown == 0) continue;
      final back = i.isOdd, width = long * z, height = high * z;
      final room = page.width + width;
      final x =
          (left * room + wind * fast * (back ? -1 : 1)) % room - width * .85;
      drawHaze(
        canvas,
        Rect.fromLTWH(x, down * low / (page.wide ? 632 : 478), width, height),
        seed: i + 3,
        back: back,
        color: _blend(
          color,
          SkyColors.cloudShade,
          i % 3 * .2 * cloud,
        ).withValues(alpha: _mix(.34, .75, cloud) * shown),
      );
    }
  }

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) {
    switch (kind) {
      case SkyKind.clear || SkyKind.clouds:
        break;
      case SkyKind.rain || SkyKind.thunder:
        _rain(canvas, page, seconds, strength);
        _splashes(canvas, page, seconds, strength);
      case SkyKind.snow:
        _flakes.paint(
          canvas,
          page,
          seconds,
          strength * (.45 + .55 * weather.much),
        );
      case SkyKind.fog:
        _mist(canvas, page, seconds, strength * fog);
    }
  }

  /// Whether anything moves in front of the page.
  bool get moves => kind.falls || kind == SkyKind.fog;

  /// How hard it rains, up to 1.7 in a storm.
  double get _pour =>
      (.35 + .65 * weather.much) * (kind == SkyKind.thunder ? 1.7 : 1);

  void _rain(Canvas canvas, LookPage page, double seconds, double strength) {
    final wide = page.wide, z = wide ? page.width / 1440 : page.scale;
    final count = ((wide ? 250 : 112) * _pour).round();
    final random = math.Random(41), height = page.height;
    final lean = .1 + math.min(weather.wind, 60) / 60 * .16;
    // The far ones, then the near ones from faint to bright.
    final lines = [for (var i = 0; i < 4; i++) <double>[]];
    for (var i = 0; i < count; i++) {
      final far = i % 3 == 0, near = random.nextDouble();
      final left = random.nextDouble(), top = random.nextDouble();
      if (i >= count * strength) continue;
      final long = (wide ? 140 : 92) * (.6 + near * 1.1) * z;
      final fast = (wide ? 1050 : 760) * (.75 + near * .6) * z;
      final slant = lean + (far ? .055 : 0);
      final way = height + long * 2;
      final y = (top * way + fast * seconds) % way - long;
      final x = left * (page.width + height * slant) - y * slant;
      lines[far ? 0 : 1 + (near * 3).floor().clamp(0, 2)].addAll([
        x,
        y,
        x - long * slant,
        y + long,
      ]);
    }
    for (final (i, of) in lines.indexed) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.fromList(of),
        Paint()
          ..strokeWidth = (i == 0 ? .8 : .9 + i * .22) * (wide ? 1.25 * z : z)
          ..color = i == 0
              ? SkyColors.farRain.withValues(alpha: .28)
              : SkyColors.rain.withValues(alpha: .08 + i * .088),
      );
    }
  }

  /// Where rain meets the cards: it bursts on their tops, runs along below
  /// them and falls off.
  void _splashes(
    Canvas canvas,
    LookPage page,
    double seconds,
    double strength,
  ) {
    final bar = page.bar;
    if (bar == null) return _wet(canvas, page, page.cards, seconds, strength);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, 0, page.width, bar.edge.top));
    _wet(canvas, page, page.cards, seconds, strength);
    canvas.restore();
    _wet(canvas, page, [bar], seconds, strength);
  }

  void _wet(
    Canvas canvas,
    LookPage page,
    List<LookCard> cards,
    double seconds,
    double strength,
  ) {
    if (cards.isEmpty) return;
    final wide = page.wide, z = wide ? 1.35 : 1.0;
    final wet = strength * (.5 + .5 * weather.much);
    // Fresh ones, older ones, and ones nearly gone.
    final rings = [for (var i = 0; i < 3; i++) Path()];
    final sprays = [for (var i = 0; i < 3; i++) <double>[]];
    final edges = <double>[], places = <double>[], cells = <double>[];
    final tints = <int>[];
    for (final (edge: card, :seed) in cards) {
      final round = card.tlRadiusX * .8;
      edges.addAll([card.left + round, card.top, card.right - round, card.top]);
      final edge = TopEdge(card.width, card.tlRadiusX);
      final count = math.max(3, card.width / (wide ? 34 : 26) * _pour).round();
      for (var i = 0; i < count; i++) {
        final own = math.Random(seed * 71 + i * 13 + 9);
        final turn = seconds / (.42 + own.nextDouble() * .5) + own.nextDouble();
        final gone = turn % 1 / .62;
        if (gone >= 1) continue;
        // Every time somewhere else.
        final random = math.Random(turn.floor() * 7 + i * 131 + seed * 977);
        final along = 6 + random.nextDouble() * (card.width - 12);
        final x = card.left + along, top = card.top + edge.down(along);
        final age = (gone * 3).floor();
        rings[age].addArc(
          Rect.fromCenter(
            center: Offset(x, top),
            width: (3 + gone * 14) * z,
            height: (1.2 + gone * 3.2) * z,
          ),
          math.pi,
          math.pi,
        );
        final t = gone * .5;
        for (final way in const [-1, 0, 1]) {
          sprays[age].addAll([
            x + way * (9 + random.nextDouble() * 7) * t * z,
            top + (70 * t * t - (26 + random.nextDouble() * 22) * t) * z,
          ]);
        }
      }
      final below = math.max(2, card.width / (wide ? 64 : 46)).round();
      for (var i = 0; i < below; i++) {
        final own = math.Random(seed * 57 + i * 29 + 3);
        final time = 1.5 + own.nextDouble() * 1.7;
        final turn = (seconds / time + own.nextDouble()) % 1;
        final along = (i + .2 + own.nextDouble() * .6) * card.width / below;
        // The corners at the foot are as round.
        final x = card.left + along, foot = card.bottom - edge.down(along);
        final fallen = turn < .62 ? 0.0 : (turn - .62) * time;
        final down = 420 * fallen * fallen;
        final light = 1 - down / (wide ? 150 : 110);
        if (light <= 0) continue;
        // It hangs, grows, and gets long as it falls.
        final big = (1.4 + 2.2 * _part(turn, 0, .62)) * z / Stamps.side * 2;
        final kind = fallen == 0 ? 0 : 1;
        places.addAll([
          big,
          0,
          x - Stamps.side / 2 * big,
          foot + down - (kind == 0 ? .2 : .5) * Stamps.side * big,
        ]);
        cells.addAll([
          kind * Stamps.side,
          0,
          (kind + 1) * Stamps.side,
          Stamps.side,
        ]);
        tints.add(fgBright.withValues(alpha: .9 * wet * light).toARGB32());
      }
    }
    canvas.drawRawPoints(
      ui.PointMode.lines,
      Float32List.fromList(edges),
      Paint()
        ..strokeWidth = 1.1
        ..color = SkyColors.rain.withValues(alpha: .42 * wet),
    );
    for (var age = 0; age < 3; age++) {
      final light = (1 - (age + .5) / 3) * wet;
      canvas
        ..drawPath(
          rings[age],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.05 * z
            ..color = SkyColors.splash.withValues(alpha: .85 * light),
        )
        ..drawRawPoints(
          ui.PointMode.points,
          Float32List.fromList(sprays[age]),
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = (2.2 - age * .3) * z
            ..color = SkyColors.splash.withValues(alpha: .95 * light),
        );
    }
    canvas.drawRawAtlas(
      _drops.sheet,
      Float32List.fromList(places),
      Float32List.fromList(cells),
      Int32List.fromList(tints),
      BlendMode.modulate,
      null,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  /// Where fog lies and how high it is, on a phone and on a wide page.
  static const _phoneMist = [
        (86, 30), (190, 24), (350, 34), (470, 26), //
        (560, 30), (655, 34), (748, 30), (838, 30),
      ],
      _wideMist = [
        (70, 40), (190, 34), (330, 44), (470, 36), //
        (566, 46), (660, 40), (760, 44), (850, 44),
      ];

  void _mist(Canvas canvas, LookPage page, double seconds, double strength) {
    final width = page.width, random = math.Random(5);
    canvas.drawRect(
      Offset.zero & page.size,
      Paint()..color = SkyColors.mistVeil.withValues(alpha: .035 * strength),
    );
    final z = page.wide ? page.width / 1440 : page.scale;
    for (final (i, (down, high))
        in (page.wide ? _wideMist : _phoneMist).indexed) {
      final long = width * (.95 + random.nextDouble() * .35);
      final aside = random.nextDouble() * .2;
      if (down * z > page.height) continue;
      final back = i.isEven, sway = math.sin(seconds * .22 + i * 1.7);
      final x = back ? width * (.16 + aside) : -width * (.3 + aside);
      drawHaze(
        canvas,
        Rect.fromLTWH(
          x + sway * width * .06,
          (down - high * .5) * z,
          long,
          high * 1.9 * z,
        ),
        seed: i + 21,
        back: back,
        color: SkyColors.mist.withValues(alpha: .42 * strength),
      );
    }
  }

  @override
  bool get lies => kind == SkyKind.snow;

  @override
  void lie(Canvas canvas, TopEdge edge, double deep, int seed) =>
      const WinterScene().lie(
        canvas,
        edge,
        deep * (.55 + .45 * weather.much),
        seed,
      );
}

/// The town at the foot of a sky and the dark [ground] below it, which the
/// words of the page stand on. [among] goes between the far roofs and the
/// near ones.
void drawTown(
  Canvas canvas,
  LookPage page, {
  required Color haze,
  required Color edge,
  required double edges,
  double snow = 0,
  double lit = 1,
  Color? tint,
  Color ground = SkyColors.ground,
  VoidCallback? among,
}) {
  final low = page.ground, width = page.width, z = page.scale;
  final wide = page.wide, bottom = page.height + LookPage.slide;
  final town = _Town.of(width, wide: wide, scale: z);
  final air = tint == null ? null : ColorFilter.mode(tint, BlendMode.srcATop);
  final band = Rect.fromLTWH(0, low - 60 * z, width, 60 * z);
  town.draw(canvas, _Print.far, low, filter: air);
  canvas.drawRect(
    band,
    Paint()
      ..shader = ui.Gradient.linear(
        band.topCenter,
        band.bottomCenter,
        [
          haze.withValues(alpha: 0),
          haze.withValues(alpha: .37),
          haze.withValues(alpha: 0),
        ],
        const [.2, .75, 1],
      ),
  );
  among?.call();
  town
    ..draw(canvas, _Print.near, low, filter: air)
    ..draw(canvas, _Print.snow, low, strength: snow, filter: air)
    ..draw(
      canvas,
      _Print.edge,
      low,
      filter: ColorFilter.mode(edge, BlendMode.srcIn),
      strength: edges,
    )
    ..draw(canvas, _Print.lit, low, strength: .95 * lit);
  final fade = (wide ? 40 : 26) * z;
  canvas
    ..drawRect(
      Rect.fromLTWH(0, low - 8, width, fade + 8),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, low - 8),
          Offset(0, low + fade),
          [ground.withValues(alpha: 0), ground],
        ),
    )
    ..drawRect(
      Rect.fromLTRB(0, low + fade, width, bottom),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, low + fade),
          Offset(0, page.height),
          [ground, bg],
        ),
    );
}

/// The heading of the first row stands before the roofs, so they are darker
/// there.
void shadeTown(Canvas canvas, LookPage page, Color color, double strength) {
  final low = page.ground, z = page.scale;
  _shade(
    canvas,
    color,
    Rect.fromLTRB(0, low - 84 * z, page.width * (page.wide ? .45 : .8), low),
    strength: strength,
    rise: 26 * z,
    fade: 4,
  );
}

/// Darkens [area] for the words in it. It runs out to the right, over the
/// first [rise] and over the last [fade].
void _shade(
  Canvas canvas,
  Color color,
  Rect area, {
  required double strength,
  required double fade,
  double rise = 0,
}) {
  final spots = <Offset>[], colors = <Color>[], corners = <int>[];
  for (final (y, down) in [
    (area.top, rise == 0 ? 1.0 : 0.0),
    (area.top + rise, 1.0),
    (area.bottom - fade, 1.0),
    (area.bottom, 0.0),
  ]) {
    for (final (x, across) in const [(0.0, 1.0), (.7, .8), (1.0, 0.0)]) {
      spots.add(Offset(x * area.width, y));
      colors.add(color.withValues(alpha: strength * down * across));
    }
  }
  for (final i in const [0, 1, 3, 4, 6, 7]) {
    corners.addAll([i, i + 1, i + 3, i + 1, i + 3, i + 4]);
  }
  canvas.drawVertices(
    ui.Vertices(
      ui.VertexMode.triangles,
      spots,
      colors: colors,
      indices: corners,
    ),
    BlendMode.dst,
    Paint(),
  );
}

/// A drop as it hangs and as it falls: dark at its neck and bright at its
/// foot, as light goes through it.
final _drops = Stamps(2, 1, (canvas, kind, _) {
  canvas.scale(kind == 0 ? .42 : .3, kind == 0 ? .42 : .55);
  canvas.drawPath(
    Path()
      ..moveTo(0, -1.7)
      ..cubicTo(.35, -.7, 1, -.35, 1, .12)
      ..arcTo(
        Rect.fromCircle(center: const Offset(0, .12), radius: 1),
        0,
        math.pi,
        false,
      )
      ..cubicTo(-1, -.35, -.35, -.7, 0, -1.7)
      ..close(),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, -1.6),
        const Offset(0, 1),
        SkyColors.drop,
        const [0, .5, 1],
      ),
  );
});

/// Flat round dots of paper.
final _flakes = Drift(
  count: 95,
  size: (1.8, 7),
  speed: (22, 72),
  alpha: (.45, .95),
  wind: -16,
  sway: 10,
  stamps: Stamps(2, 1, (canvas, kind, _) {
    canvas.drawCircle(
      Offset.zero,
      1,
      Paint()..color = kind == 0 ? SkyColors.farFlake : SkyColors.flake,
    );
  }),
  kind: (near) => near > .6 ? 1 : 0,
);

/// Haze as it is printed: long fingers with round tips, which run out to
/// nothing at their other end. [back] turns them around.
void drawHaze(
  Canvas canvas,
  Rect box, {
  required int seed,
  required bool back,
  required Color color,
}) {
  final random = math.Random(seed * 131 + 7), count = 3 + seed % 2;
  final high = box.height / count;
  final tips = <Rect>[];
  var y = 2.0;
  for (var i = 0; i < count; i++) {
    final long =
        box.width *
        (.52 +
            .46 *
                math.sin((i + .6) / count * math.pi) *
                (.75 + random.nextDouble() * .25));
    final thick = high * (.85 + random.nextDouble() * .4);
    tips.add(Rect.fromLTWH(-40, y, long + 40, thick));
    y += thick * .93;
  }
  final path = Path();
  for (final (i, tip) in tips.indexed) {
    path.addRRect(
      RRect.fromRectAndRadius(tip, Radius.circular(tip.height / 2)),
    );
    if (i + 1 < tips.length) {
      final next = tips[i + 1];
      path.addRect(
        Rect.fromLTRB(
          -40,
          tip.center.dy,
          math.min(tip.right, next.right) - tip.height * .84,
          next.center.dy,
        ),
      );
    }
  }
  canvas
    ..save()
    ..translate(back ? box.right : box.left, box.top);
  if (back) canvas.scale(-1, 1);
  canvas
    ..drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(box.width, 0),
          [
            color.withValues(alpha: 0),
            color.withValues(alpha: color.a * .55),
            color,
          ],
          const [0, .5, 1],
        ),
    )
    ..restore();
}

/// The parts of the town that get their light on their own.
enum _Print { far, near, snow, edge, lit }

/// The town below: tiled roofs, a pagoda, lamps. Each part is drawn once and
/// stamped from then on, because hundreds of tiles are too much for a frame.
class _Town {
  _Town._(this.width, {required this.wide, required this.scale})
    : z = scale * (wide ? 1.2 : 1),
      sharp =
          (WidgetsBinding
                      .instance
                      .platformDispatcher
                      .implicitView
                      ?.devicePixelRatio ??
                  1)
              .clamp(1, 2);
  final double width, scale, z, sharp;
  final bool wide;

  static _Town? _last;

  /// The one of the last page: another size needs another town.
  static _Town of(double width, {required bool wide, required double scale}) {
    final last = _last;
    if (last != null && last.width == width && last.wide == wide) return last;
    last?._forget();
    return _last = _Town._(width, wide: wide, scale: scale);
  }

  void _forget() {
    for (final sheet in _sheets.values) {
      sheet.dispose();
    }
  }

  /// How far the town reaches over the ground and below it.
  double get above => 110 * z;
  double get below => 44 * z;

  final _sheets = <_Print, ui.Image>{};

  void draw(
    Canvas canvas,
    _Print part,
    double low, {
    double strength = 1,
    ColorFilter? filter,
  }) {
    if (strength <= .01) return;
    final sheet = _sheets[part] ??= _drawn(part);
    canvas.drawImageRect(
      sheet,
      Offset.zero & Size(sheet.width * 1.0, sheet.height * 1.0),
      Rect.fromLTWH(0, low - above, width, above + below),
      Paint()
        ..filterQuality = FilterQuality.low
        ..color = fgBright.withValues(alpha: strength)
        ..colorFilter = filter,
    );
  }

  ui.Image _drawn(_Print part) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(sharp)
      ..translate(0, above);
    _paint(canvas, part);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (width * sharp).ceil(),
      ((above + below) * sharp).ceil(),
    );
    picture.dispose();
    return image;
  }

  /// Draws one part with the ground at zero. The dice fall the same way for
  /// every part.
  void _paint(Canvas canvas, _Print part) {
    final random = math.Random(77);
    double some(double least, double more) =>
        least + random.nextDouble() * more;
    void window(Rect box, Color color, {bool frame = false}) {
      if (part != _Print.lit) return;
      canvas.drawRect(box, Paint()..color = color);
      if (!frame) return;
      final wood = Paint()
        ..color = SkyColors.windowFrame
        ..strokeWidth = 1;
      canvas
        ..drawLine(box.topCenter, box.bottomCenter, wood)
        ..drawLine(box.centerLeft, box.centerRight, wood);
    }

    void house(
      double x,
      double y,
      double w,
      double h,
      List<Color> colors, {
      required double walls,
      required double share,
      bool far = false,
    }) {
      if (part == (far ? _Print.far : _Print.near)) {
        canvas.drawRect(
          Rect.fromLTWH(x - w * share, y, w * share * 2, walls),
          Paint()..color = colors[0],
        );
      }
      _roof(canvas, part, x, y, w, h, colors[1], far: far);
    }

    // No sky between the walls of two houses.
    if (part == _Print.far || part == _Print.near) {
      final far = part == _Print.far;
      canvas.drawRect(
        Rect.fromLTWH(0, (far ? -26 : -5) * z, width, below + 26 * z),
        Paint()..color = (far ? SkyColors.farTown : SkyColors.nearTown)[0],
      );
    }
    for (var x = -20.0; x < width + 60;) {
      final w = some(46, 50) * z, h = some(14, 9) * z;
      final y = -some(30, 16) * z;
      house(x, y, w, h, SkyColors.farTown, walls: 100, share: .42, far: true);
      if (random.nextDouble() < .6) {
        for (final side in const [-.16, .04]) {
          window(
            Rect.fromLTWH(x + w * side, y + h * .45, w * .09, h * .3),
            SkyColors.farWindow,
          );
        }
      }
      x += w * some(.86, .3);
    }
    // The pagoda.
    final x = wide ? width * .565 : width * .835;
    final s = z * (wide ? .86 : .62), low = -(wide ? 35 : 34) * z;
    for (var i = 0; i < 3; i++) {
      final w = (74 - i * 13) * s, y = low - i * 21 * s;
      house(x, y, w, 11 * s, SkyColors.pagoda, walls: 20 * s, share: .3);
      for (final side in const [-1, 0, 1]) {
        window(
          Rect.fromLTWH(
            x + side * w * .16 - 1.7 * s,
            y + 5 * s,
            3.4 * s,
            6.5 * s,
          ),
          SkyColors.windows[1],
        );
      }
    }
    if (part == _Print.near) {
      canvas.drawLine(
        Offset(x, low - 50 * s),
        Offset(x, low - 76 * s),
        Paint()
          ..strokeWidth = 2 * s
          ..color = SkyColors.pagoda[1],
      );
    }
    for (var x = -30.0; x < width + 60;) {
      final w = some(70, 56) * z, h = some(19, 10) * z;
      final y = -some(6, 14) * z;
      house(x, y, w, h, SkyColors.nearTown, walls: 140, share: .44);
      final many = random.nextBool() ? 2 : 3;
      for (var i = 0; i < many; i++) {
        final on = random.nextDouble() < .72, bright = random.nextDouble() < .3;
        if (!on) continue;
        window(
          Rect.fromLTWH(
            x - w * .3 + i * w * .6 / (many - .3),
            y + h * .42,
            w * .13,
            h * .42,
          ),
          SkyColors.windows[bright ? 2 : 0],
          frame: true,
        );
      }
      x += w * some(.92, .3);
    }
  }

  void _roof(
    Canvas canvas,
    _Print part,
    double x,
    double y,
    double w,
    double h,
    Color color, {
    required bool far,
  }) {
    final out = w * .12;
    // From one end of the eaves over the ridge to the other.
    Path over() => Path()
      ..moveTo(x - w / 2 - out, y + h * .08)
      ..quadraticBezierTo(x - w * .36, y - h * .12, x - w * .27, y - h)
      ..lineTo(x + w * .27, y - h)
      ..quadraticBezierTo(
        x + w * .36,
        y - h * .12,
        x + w / 2 + out,
        y + h * .08,
      );
    switch (part) {
      case _Print.far || _Print.near:
        if (far != (part == _Print.far)) return;
        final roof = over()
          ..lineTo(x + w / 2 + out * .5, y + h * .2)
          ..lineTo(x - w / 2 - out * .5, y + h * .2)
          ..close();
        canvas.drawPath(roof, Paint()..color = color);
        if (far) return;
        canvas
          ..save()
          ..clipPath(roof);
        final tiles = Path();
        for (var i = -9; i <= 9; i++) {
          tiles
            ..moveTo(x + i * w * .029, y - h)
            ..quadraticBezierTo(
              x + i * w * .04,
              y - h * .2,
              x + i * w * .068,
              y + h * .2,
            );
        }
        canvas
          ..drawPath(
            tiles,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = SkyColors.tiles,
          )
          ..restore()
          ..drawRect(
            Rect.fromLTWH(x - w * .29, y - h - 2.4 * z, w * .58, 3.4 * z),
            Paint()..color = SkyColors.ridge,
          );
      case _Print.edge:
        canvas.drawPath(
          over(),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = fgBright,
        );
      case _Print.snow:
        final snow = Path()
          ..moveTo(x - w / 2 - out, y + h * .06)
          ..quadraticBezierTo(
            x - w * .38,
            y - h * .2,
            x - w * .29,
            y - h - 2 * z,
          )
          ..quadraticBezierTo(x, y - h - 5 * z, x + w * .29, y - h - 2 * z)
          ..quadraticBezierTo(
            x + w * .38,
            y - h * .2,
            x + w / 2 + out,
            y + h * .06,
          );
        const humps = 7;
        final wide = w + 2 * out, right = x + w / 2 + out;
        for (var i = 0; i <= humps; i++) {
          snow.quadraticBezierTo(
            right - (i - .5) / humps * wide,
            y + h * (i.isOdd ? -.02 : .14),
            right - i / humps * wide,
            y + h * .02,
          );
        }
        canvas.drawPath(
          snow..close(),
          Paint()..color = far ? SkyColors.farSnow : SkyColors.nearSnow,
        );
      case _Print.lit:
        break;
    }
  }
}

/// Lightning over a page: how bright it is now, and which bolt of many.
typedef Strike = ({double light, int seed});

/// The light of a bolt that is [t] of its time old. It flickers once, and not
/// at all where it has to stay [still].
double boltLight(double t, {required bool still}) {
  if (still) return (1 - t) * .8;
  if (t < .1) return 1 - t * 7.5;
  if (t < .2) return .25 + (t - .1) * 7;
  return math.pow(1 - (t - .2) / .8, 1.6) * .95;
}

/// The bolt itself, down to a roof of the town. [light] goes from 1 to 0.
void drawBolt(Canvas canvas, LookPage page, Strike strike) {
  final (:light, :seed) = strike;
  if (light <= 0) return;
  final wide = page.wide, z = page.scale;
  final low = page.ground;
  final random = math.Random(seed * 17 + 5);
  final foot = page.width * (.12 + random.nextDouble() * .76);
  final from = Offset(foot + (random.nextDouble() - .5) * page.width * .4, -14);
  final to = Offset(foot, low - 34 * z);
  final sky = Rect.fromLTWH(0, 0, page.width, low + 20);
  final middle = Offset.lerp(from, to, .4)!, reach = (wide ? 580 : 330) * z;
  canvas.drawRect(
    sky,
    Paint()
      ..shader = ui.Gradient.radial(
        middle,
        reach,
        [
          SkyColors.boltLight.withValues(alpha: .3 * light),
          SkyColors.boltGlow.withValues(alpha: .09 * light),
          SkyColors.boltGlow.withValues(alpha: 0),
        ],
        const [0, .5, 1],
      ),
  );
  _bolt(canvas, from, to, (wide ? 16 : 11) * z, light, random);
  // The roofs catch it.
  _Town.of(page.width, wide: wide, scale: z).draw(
    canvas,
    _Print.edge,
    low,
    filter: const ColorFilter.mode(SkyColors.boltEdge, BlendMode.srcIn),
    strength: light,
  );
}

/// A jagged blade of light, [thick] where it starts.
void _bolt(
  Canvas canvas,
  Offset from,
  Offset to,
  double thick,
  double light,
  math.Random random,
) {
  const steps = 9;
  final high = to.dy - from.dy;
  final line = [
    for (var i = 0; i <= steps; i++)
      Offset.lerp(from, to, i / steps)! +
          (i == 0 || i == steps
              ? Offset.zero
              : Offset(
                  (i.isOdd ? 1 : -1) *
                      (.5 + random.nextDouble() * .8) *
                      high *
                      .075,
                  (random.nextDouble() - .5) * .04 * high,
                )),
  ];
  Path blade(double share) => Path()
    ..addPolygon([
      for (final (i, point) in line.indexed)
        point.translate(thick * share * (1 - i / steps * .9) / 2, 0),
      for (final (i, point) in line.indexed.toList().reversed)
        point.translate(
          -thick * share * (1 - i / steps * .9) / 2,
          thick * share * (1 - i / steps * .9) * .35,
        ),
    ], true);
  final shown = math.min(1.0, light * 1.4);
  final whole = blade(1);
  canvas
    ..drawPath(
      whole,
      Paint()
        ..color = SkyColors.boltGlow.withValues(alpha: .8 * shown)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, thick * 1.6),
    )
    ..drawPath(whole, Paint()..color = SkyColors.bolt.withValues(alpha: shown))
    ..drawPath(
      blade(.42),
      Paint()..color = SkyColors.boltHeart.withValues(alpha: shown),
    );
  final twigs = Path();
  for (final (at, side) in const [(3, 1), (5, -1), (6, 1)]) {
    var point = line[at];
    twigs.moveTo(point.dx, point.dy);
    for (var i = 0; i < 4; i++) {
      point += Offset(
        side * (8 + random.nextDouble() * 18) * thick / 7 * (i.isOdd ? .35 : 1),
        (8 + random.nextDouble() * 18) * thick / 7,
      );
      twigs.lineTo(point.dx, point.dy);
    }
  }
  canvas.drawPath(
    twigs,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thick * .22
      ..color = SkyColors.bolt.withValues(alpha: shown),
  );
}

/// A bolt out of nothing but its two ends.
void drawBoltTo(
  Canvas canvas,
  Offset from,
  Offset to, {
  required double thick,
  required Strike strike,
}) {
  if (strike.light <= 0) return;
  _bolt(canvas, from, to, thick, strike.light, math.Random(strike.seed + 3));
}

/// What a strike does to the page itself: its cards get edges of gold.
void drawStruck(Canvas canvas, LookPage page, double light) {
  if (light <= 0) return;
  canvas.drawRect(
    Offset.zero & page.size,
    Paint()..color = SkyColors.boltLight.withValues(alpha: .04 * light),
  );
  Path edges(List<LookCard> cards) {
    final path = Path();
    for (final card in cards) {
      path.addRRect(card.edge.deflate(.5));
    }
    return path;
  }

  void gild(Path edges) => canvas
    ..drawPath(
      edges,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = SkyColors.boltGlow.withValues(alpha: .35 * light)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    )
    ..drawPath(
      edges,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = page.wide ? 2.2 : 1.8
        ..color = SkyColors.boltEdge.withValues(alpha: light),
    );
  final bar = page.bar;
  if (bar == null) return gild(edges(page.cards));
  canvas
    ..save()
    ..clipRect(Rect.fromLTRB(0, 0, page.width, bar.edge.top));
  gild(edges(page.cards));
  canvas.restore();
  gild(edges([bar]));
}
