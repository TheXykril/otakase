// The world of Otakase as its ruler sees it: an island in the night, inside a
// ring of molten gold, with a light for every open app.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'components.dart';
import 'gold.dart';
import 'gold_fire.dart';
import 'isle_sky.dart';
import 'look_sky.dart' show Strike, boltLight;
import 'world_windows.dart';

double _part(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// The sky behind the whole page.
class NightSky extends StatelessWidget {
  const NightSky({super.key});

  @override
  Widget build(BuildContext context) => Burning(
    lasting: true,
    builder: (clock) => CustomPaint(size: Size.infinite, painter: _Sky(clock)),
  );
}

class _Sky extends CustomPainter {
  _Sky(this.clock) : super(repaint: clock);
  final FireClock clock;

  /// Three layers of stars in shares of the page, which twinkle in turn.
  static final _stars = [
    for (var layer = 0; layer < 3; layer++)
      [
        for (final chance in [math.Random(layer + 5)])
          for (var i = 0; i < 60; i++)
            Offset(chance.nextDouble(), chance.nextDouble() * .66),
      ],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    canvas.drawRect(
      page,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [nightHigh, nightDeep, nightLow, bgDeep],
          stops: [0, .5, .74, 1],
        ).createShader(page),
    );
    for (final (i, stars) in _stars.indexed) {
      final twinkle = .5 + .5 * math.sin(clock.seconds * 1.3 + i * 2.1);
      canvas.drawPoints(
        ui.PointMode.points,
        [
          for (final star in stars)
            Offset(star.dx * size.width, star.dy * size.height),
        ],
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.2 + i * .5
          ..color = fgBright.withValues(alpha: .25 + .4 * twinkle),
      );
    }
  }

  @override
  bool shouldRepaint(_Sky old) => old.clock != clock;
}

/// Draws on the [ring] around the island: what is behind the island, or what
/// is in [front] of it.
typedef RingMarks = void Function(
  Canvas canvas,
  Rect ring,
  double seconds, {
  bool front,
});

/// The island in the middle of its box. Its light and ring reach beyond.
class FloatingWorld extends StatefulWidget {
  const FloatingWorld({
    super.key,
    required this.lights,
    required this.hour,
    required this.rise,
    required this.strike,
    required this.windows,
    this.weather = const IsleWeather(),
    this.lightning = kAlwaysCompleteAnimation,
    this.bolt = 0,
    this.marks,
  });

  /// How many apps are open. The sky has room for [mostLights] of them.
  final int lights;

  /// The time of day, for the sun and the moon.
  final double hour;

  /// The island coming near as the page opens.
  final Animation<double> rise;

  /// The big seal coming down, and everything after it.
  final Animation<double> strike;

  /// Everybody's windows around it. The world steps back for them.
  final Animation<double> windows;

  /// What is over the island.
  final IsleWeather weather;

  /// How far the last lightning has gone, and which [bolt] it is.
  final Animation<double> lightning;
  final int bolt;

  /// What stands on the ring instead of the world's own mark, behind the
  /// island and then in front of it.
  final RingMarks? marks;

  /// Where the middle of the island is in a box of [size].
  static Offset middleOf(Size size) => _Place(size).center;

  /// The ring around it there.
  static Rect ringOf(Size size) => _Place(size).ring;

  /// Where the sun or the moon is at an [hour] there.
  static Offset bodyAt(Size size, double hour) => _Place(size).body(hour);

  /// The hour with the sun, or with the moon at [night], next to a [finger].
  static double hourUnder(Size size, Offset finger, {required bool night}) =>
      _Place(size).hour(finger, night: night);

  static const mostLights = 240;

  /// When in [strike] the seal hits the island.
  static const hit = .38;

  @override
  State<FloatingWorld> createState() => _FloatingWorldState();
}

class _FloatingWorldState extends State<FloatingWorld> {
  late final isle = _Picture('isle', () => setState(() {}));
  late final snowy = _Picture('isle-snow', () => setState(() {}));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    isle.load(context);
    if (widget.weather.snow > 0) snowy.load(context);
  }

  @override
  void didUpdateWidget(FloatingWorld old) {
    super.didUpdateWidget(old);
    if (widget.weather.snow > 0) snowy.load(context);
  }

  @override
  void dispose() {
    isle.dispose();
    snowy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Burning(
      lasting: true,
      builder: (clock) => CustomPaint(
        size: Size.infinite,
        painter: _World(
          widget,
          isle.image,
          snowy.image,
          clock,
          still: MediaQuery.disableAnimationsOf(context),
        ),
      ),
    ),
  );
}

/// A picture of the world, once it is there.
class _Picture {
  _Picture(this.name, VoidCallback onChange) {
    _listener = ImageStreamListener((image, _) {
      _info?.dispose();
      _info = image;
      onChange();
    });
  }
  final String name;
  late final ImageStreamListener _listener;
  ImageStream? _stream;
  ImageInfo? _info;

  ui.Image? get image => _info?.image;

  void load(BuildContext context) {
    final now = AssetImage('assets/world/$name.webp')
        .resolve(createLocalImageConfiguration(context));
    if (now.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = now..addListener(_listener);
  }

  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
  }
}

/// Where everything stands. The island was drawn on a sheet 1000 wide with
/// the middle of its ground at 500, 470; [scale] is what that became.
class _Place {
  _Place(Size size)
    : scale = math.min(size.width / 915, size.height / 960),
      middle = size.width / 2 {
    ground = size.height / 2 - 29 * scale;
    reach = math.min(size.width * .47, 671 * scale);
    depth = 129 * scale + (reach - 431 * scale) * .1;
  }
  final double scale, middle;

  /// The height of the ground, and half the ring's width and height.
  late final double ground, reach, depth;

  Offset get center => Offset(middle, ground);
  Rect get ring => Rect.fromCenter(
    center: Offset(middle, ground + 36 * scale),
    width: reach * 2,
    height: depth * 2,
  );

  /// Where the sun or the moon is, from 0 as it rises to 1 as it sets.
  Offset sky(double way) => Offset(
    middle - math.cos(math.pi * way) * reach * .92,
    ground + 20 - math.sin(math.pi * way) * 530 * scale,
  );

  /// The hours that the sun and the moon are up.
  static const rises = 6.0, sets = 20.0;
  static bool isDay(double hour) => hour > rises && hour < sets;

  Offset body(double hour) => sky(
    isDay(hour)
        ? (hour - rises) / (sets - rises)
        : (hour - sets) % 24 / (24 - sets + rises),
  );

  double hour(Offset finger, {required bool night}) {
    final up = (ground + 20 - finger.dy) / (530 * scale);
    final along = (middle - finger.dx) / (reach * .92);
    final way = up <= 0
        ? (along > 0 ? 0.0 : 1.0)
        : math.atan2(up, along) / math.pi;
    // Never quite down, or it would be the other one.
    final near = way.clamp(.02, .98);
    return night
        ? (sets + near * (24 - sets + rises)) % 24
        : rises + near * (sets - rises);
  }
}

class _World extends CustomPainter {
  _World(this.world, this.isle, this.snowy, this.clock, {required this.still})
    : super(
        repaint: Listenable.merge([
          clock,
          world.rise,
          world.strike,
          world.windows,
          world.lightning,
        ]),
      );
  final FloatingWorld world;

  /// The island, and the same under snow.
  final ui.Image? isle, snowy;

  /// Whether less motion is asked for.
  final bool still;
  final FireClock clock;

  double get seconds => clock.seconds;
  double get strike => world.strike.value;

  /// How long ago the seal hit, from 0 to 1.
  double get since => _part(strike, FloatingWorld.hit, 1);

  Strike get bolt =>
      (light: boltLight(world.lightning.value, still: still), seed: world.bolt);

  /// How far everybody's windows are up.
  double get up => WindowTimes.up(WindowTimes.at(world.windows));

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final at = _Place(size);
    final up = this.up, small = 1 - (size.width >= 600 ? .2 : .26) * up;
    // What goes out as the windows come.
    void fading(VoidCallback draw) {
      if (up == 1) return;
      if (up > 0) {
        canvas.saveLayer(
          null,
          Paint()..color = bgDeep.withValues(alpha: 1 - up),
        );
      }
      draw();
      if (up > 0) canvas.restore();
    }

    canvas
      ..save()
      ..translate(at.middle, at.ground)
      ..scale(small)
      ..translate(-at.middle, -at.ground);
    fading(() {
      _warmth(canvas, at);
      _heavens(canvas, at);
    });
    _ring(canvas, at, front: false);
    world.marks?.call(canvas, at.ring, seconds, front: false);
    _island(canvas, at);
    fading(() => _clouds(canvas, at));
    _ring(canvas, at, front: true);
    world.marks?.call(canvas, at.ring, seconds, front: true);
    canvas.restore();
    _wave(canvas, at);
    fading(() {
      if (world.marks == null) _bead(canvas, at);
      _lights(canvas, at);
    });
    _seal(canvas, at);
  }

  void _glow(Canvas canvas, Offset at, double radius, Color color) =>
      canvas.drawCircle(
        at,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(at, radius, [
            color,
            color.withValues(alpha: 0),
          ]),
      );

  void _warmth(Canvas canvas, _Place at) =>
      _glow(canvas, at.center, at.reach * 1.5, sealGold.withValues(alpha: .2));

  void _heavens(Canvas canvas, _Place at) {
    canvas.drawPoints(
      ui.PointMode.points,
      [for (var i = 0; i <= 60; i++) at.sky(i / 60)],
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.6
        ..color = sealGold.withValues(alpha: .35),
    );
    final size = 24 + 14 * at.scale;
    final body = at.body(world.hour), seen = 1 - .7 * world.weather.cloud;
    if (_Place.isDay(world.hour)) {
      _glow(canvas, body, size * 2.4, sunFace.withValues(alpha: .5 * seen));
      canvas.drawCircle(
        body,
        size / 2,
        Paint()..color = sunFace.withValues(alpha: seen),
      );
    } else {
      final moon = body;
      _glow(canvas, moon, size * 2.4, moonLight.withValues(alpha: .38 * seen));
      canvas.drawCircle(
        moon,
        size / 2,
        Paint()..color = moonFace.withValues(alpha: seen),
      );
      for (final (place, wide) in const [
        (Offset(-.14, -.12), .11),
        (Offset(.16, .04), .08),
        (Offset(-.02, .22), .13),
      ]) {
        canvas.drawCircle(
          moon + place * size,
          wide * size,
          Paint()..color = muted.withValues(alpha: .3 * seen),
        );
      }
    }
  }

  /// An oval of molten gold, or the half of it that is [from] an angle on.
  void _hoop(
    Canvas canvas,
    Rect box, {
    required double width,
    double strength = 1,
    double? from,
  }) {
    final start = from ?? 0, sweep = from == null ? 2 * math.pi : math.pi;
    canvas
      ..drawArc(
        box,
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * 2
          ..color = sealEmber.withValues(alpha: .4 * strength)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawArc(
        box,
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = fgBright.withValues(alpha: strength)
          ..shader = MoltenGold.shader(box, seconds: seconds, grain: 90),
      );
  }

  void _ring(Canvas canvas, _Place at, {required bool front}) => _hoop(
    canvas,
    at.ring,
    width: 1.5 + 3.4 * at.scale,
    strength: 1 - .55 * up,
    from: front ? 0 : math.pi,
  );

  void _island(Canvas canvas, _Place at) {
    final isle = this.isle;
    if (isle == null) return;
    final k = since;
    final shake = math.sin(k * 42) * math.max(0, 1 - k * 2.2) * 20;
    final dip = math.sin(math.min(1, k * 2.5) * math.pi) * 34;
    final near = at.scale * (.35 + .65 * world.rise.value);
    final weather = world.weather, bolt = this.bolt;
    final place = Offset(
      at.middle + shake * at.scale,
      at.ground + (math.sin(seconds * .9) * 9 + dip) * at.scale,
    );
    void draw(ui.Image isle, double strength) => canvas.drawImageRect(
      isle,
      Offset.zero & Size(isle.width * 1.0, isle.height * 1.0),
      const Rect.fromLTRB(-400, -436.7, 400, 495.3),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = fgBright.withValues(alpha: strength)
        ..colorFilter = weather == const IsleWeather() && bolt.light == 0
            ? null
            : weather.light(bolt.light),
    );
    canvas
      ..save()
      ..translate(place.dx, place.dy)
      ..scale(near);
    draw(isle, 1);
    if (snowy case final snowy? when weather.snow > 0) {
      draw(snowy, weather.snow);
    }
    canvas.restore();
    paintIsleWeather(
      canvas,
      weather,
      ground: place,
      scale: near,
      seconds: seconds,
      bolt: bolt,
    );
  }

  void _clouds(Canvas canvas, _Place at) {
    for (var i = 0; i < 7; i++) {
      final way = (i * .173 + seconds * .012) % 1;
      final wide = (130 + 60 * math.sin(i * 1.0)) * at.scale;
      canvas
        ..save()
        ..translate(
          at.middle + at.reach * 2.6 * (way - .5),
          at.ground + (225 + 100 * math.sin(i * 2.1)) * at.scale,
        )
        ..scale(1, .2);
      _glow(
        canvas,
        Offset.zero,
        wide,
        moonLight.withValues(alpha: .2 * math.sin(math.pi * way)),
      );
      canvas.restore();
    }
  }

  static TextPainter _letter(String kanji, double size, Color color) =>
      TextPainter(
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
  static final _mark = _letter('任', 64, sealGold);
  static final _cut = [
    for (final kanji in ['支', '配', '者', '印']) _letter(kanji, 37, sealChar),
  ];

  /// The world's own mark on the ring.
  void _bead(Canvas canvas, _Place at) {
    final place = at.ring.bottomCenter, radius = 14 + 34 * at.scale;
    final box = Rect.fromCircle(center: place, radius: radius);
    canvas
      ..drawCircle(
        place,
        radius + 3,
        Paint()
          ..color = sealEmber.withValues(alpha: .45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      )
      ..drawCircle(place, radius, Paint()..color = bgDeep)
      ..drawCircle(
        place,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..shader = MoltenGold.shader(box, seconds: seconds, grain: radius),
      )
      ..save()
      ..translate(place.dx, place.dy)
      ..scale(radius / 56);
    _mark.paint(canvas, _mark.size.center(Offset.zero) * -1);
    canvas.restore();
  }

  /// Where each light is, how big it is and when it twinkles.
  static final _places = [
    for (final chance in [math.Random(77)])
      for (var i = 0; i < FloatingWorld.mostLights; i++)
        (
          Offset.fromDirection(
            chance.nextDouble() * 2 * math.pi,
            .22 + chance.nextDouble() * .85,
          ),
          .5 + chance.nextDouble() * .7,
          chance.nextDouble() * 6,
        ),
  ];

  /// One light, drawn once: hundreds of gradients are too much for a frame.
  static final ui.Image _light = () {
    final recorder = ui.PictureRecorder();
    const middle = Offset(32, 32);
    Canvas(recorder).drawCircle(
      middle,
      32,
      Paint()
        ..shader = ui.Gradient.radial(
          middle,
          32,
          [
            sealGlint,
            sealGold.withValues(alpha: .4),
            sealEmber.withValues(alpha: 0),
          ],
          [0, .25, 1],
        ),
    );
    return recorder.endRecording().toImageSync(64, 64);
  }();

  void _lights(Canvas canvas, _Place at) {
    final count = math.min(world.lights, FloatingWorld.mostLights);
    if (count == 0) return;
    final places = Float32List(count * 4), parts = Float32List(count * 4);
    final colors = Int32List(count);
    for (var i = 0; i < count; i++) {
      final (place, size, phase) = _places[i];
      // The wave makes each one flare as it gets there.
      final since = _part(this.since, place.distance * .4, 1);
      final flare = since > 0 ? math.max(0.0, 1 - since * 3) : 0.0;
      final scale = size * (.22 + .3 * at.scale) * (1 + 1.6 * flare);
      final glow =
          .35 + .3 * math.sin(seconds * (1 + size) + phase) + .4 * flare;
      places.setAll(i * 4, [
        scale,
        0,
        at.middle + place.dx * at.reach * 1.2 - 32 * scale,
        at.ground -
            90 * at.scale +
            (place.dy * 600 + math.sin(seconds * .5 + phase) * 12) * at.scale -
            32 * scale,
      ]);
      parts.setAll(i * 4, const [0, 0, 64, 64]);
      colors[i] = fgBright
          .withValues(alpha: glow.clamp(0, 1).toDouble())
          .toARGB32();
    }
    canvas.drawRawAtlas(
      _light,
      places,
      parts,
      colors,
      BlendMode.modulate,
      null,
      Paint()..blendMode = BlendMode.plus,
    );
  }

  /// Rings of gold that run out over the page.
  void _wave(Canvas canvas, _Place at) {
    for (final late in const [0.0, .12]) {
      final way = _part(since, late, .75 + late);
      if (way == 0 || way == 1) continue;
      final out = 1 - .9 * math.pow(1 - way, 3);
      final box = Rect.fromCenter(
        center: at.center,
        width: out * at.reach * 4.6,
        height: out * at.depth * 5.8,
      );
      _hoop(
        canvas,
        box,
        width: (2 + 7 * (1 - way)) * (.6 + at.scale),
        strength: math.min(1, (1 - way) * 1.6),
      );
    }
  }

  void _seal(Canvas canvas, _Place at) {
    const hit = FloatingWorld.hit;
    final shown = _part(strike, 0, .12) * (1 - _part(strike, .5, .8));
    if (shown == 0) return;
    final fall = math.pow(_part(strike, hit - .08, hit), 2).toDouble();
    final side = 250 * at.scale * (1.5 - .5 * fall);
    final tremble = fall == 0
        ? math.sin(strike * 170) * 3 * _part(strike, .12, .3)
        : 0.0;
    const box = Rect.fromLTRB(-50, -50, 50, 50);
    // It waits over the castle, or as high as the window goes.
    final high = math.max(at.ground - 470 * at.scale, side / 2 - 64);
    final low = at.ground - 170 * at.scale;
    canvas
      ..save()
      ..translate(
        at.middle,
        high +
            (low - high) * fall +
            (tremble - 90 * (1 - _part(strike, 0, .12))) * at.scale,
      )
      ..rotate(-.05 * (1 - fall))
      ..scale(side / 100)
      ..saveLayer(
        box.inflate(30),
        Paint()..color = fgBright.withValues(alpha: shown),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(KageRadius.sm)),
        Paint()
          ..color = sealEmber.withValues(alpha: .7)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(KageRadius.sm)),
        Paint()..shader = MoltenGold.shader(box, seconds: seconds, grain: 60),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          box.deflate(7),
          const Radius.circular(KageRadius.mark),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = sealChar,
      );
    // Read from the top right down, as a seal is.
    for (final (i, kanji) in _cut.indexed) {
      final place = Offset(i < 2 ? 20 : -20, i.isEven ? -20 : 20);
      kanji.paint(canvas, place - kanji.size.center(Offset.zero));
    }
    canvas
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(_World old) =>
      old.isle != isle ||
      old.snowy != snowy ||
      old.world.weather != world.weather ||
      old.world.bolt != world.bolt ||
      old.world.lightning != world.lightning ||
      old.world.marks != world.marks ||
      old.clock != clock ||
      old.world.lights != world.lights ||
      old.world.hour != world.hour ||
      old.world.rise != world.rise ||
      old.world.strike != world.strike ||
      old.world.windows != world.windows;
}
