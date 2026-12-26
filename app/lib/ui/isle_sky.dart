// The weather over the ruler's island: the one that is chosen while the ring
// turns, and the one that is over every app.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../data/sky.dart';
import 'look_sky.dart';
import 'tokens.dart';

double _mix(double a, double b, double t) => a + (b - a) * t;

/// How much there is of everything, from 0 to 1.
@immutable
class IsleWeather {
  const IsleWeather({
    this.cloud = 0,
    this.rain = 0,
    this.storm = 0,
    this.snow = 0,
    this.fog = 0,
  });

  /// Null is the sky that every app has by itself.
  static IsleWeather of(SkyKind? kind) => switch (kind) {
    null || SkyKind.clear => const IsleWeather(),
    SkyKind.clouds => const IsleWeather(cloud: 1),
    SkyKind.rain => const IsleWeather(cloud: 1, rain: 1),
    SkyKind.thunder => const IsleWeather(cloud: 1, rain: 1, storm: 1),
    SkyKind.snow => const IsleWeather(cloud: .75, snow: 1),
    SkyKind.fog => const IsleWeather(cloud: .6, fog: 1),
  };

  static IsleWeather lerp(IsleWeather a, IsleWeather b, double t) =>
      IsleWeather(
        cloud: _mix(a.cloud, b.cloud, t),
        rain: _mix(a.rain, b.rain, t),
        storm: _mix(a.storm, b.storm, t),
        snow: _mix(a.snow, b.snow, t),
        fog: _mix(a.fog, b.fog, t),
      );

  final double cloud, rain, storm, snow, fog;

  @override
  bool operator ==(Object other) =>
      other is IsleWeather &&
      other.cloud == cloud &&
      other.rain == rain &&
      other.storm == storm &&
      other.snow == snow &&
      other.fog == fog;

  @override
  int get hashCode => Object.hash(cloud, rain, storm, snow, fog);

  /// The light on the island, brighter with the [flash] of a bolt.
  ColorFilter light(double flash) {
    final bright = 1 - .3 * storm - .12 * cloud + .6 * flash;
    final grey = .35 * storm + .15 * cloud * (1 - storm);
    // Each colour keeps the rest of itself and takes some of the grey.
    double part(int color, int from) =>
        bright *
        (grey * const [.213, .715, .072][from] +
            (color == from ? 1 - grey : 0));
    return ColorFilter.matrix([
      for (var color = 0; color < 3; color++) ...[
        for (var from = 0; from < 3; from++) part(color, from),
        0, 0, //
      ],
      0, 0, 0, 1, 0, //
    ]);
  }
}

/// Draws the [weather] over an island whose ground has its middle at [ground]
/// and which is 800 of [scale] wide.
void paintIsleWeather(
  Canvas canvas,
  IsleWeather weather, {
  required Offset ground,
  required double scale,
  required double seconds,
  required Strike bolt,
}) {
  // The clouds hang over the top of the castle.
  final top = ground.dy - 440 * scale;
  if (weather.rain > 0) _rain(canvas, weather, ground, scale, top, seconds);
  if (weather.snow > 0) _snow(canvas, weather, ground, scale, top, seconds);
  if (weather.cloud > .02) {
    _clouds(canvas, weather, ground, scale, top, seconds);
  }
  if (bolt.light > 0) {
    final aside = (bolt.seed.isOdd ? 34 : -46) * scale * 2;
    drawBoltTo(
      canvas,
      Offset(ground.dx + aside * 2, top + 60 * scale),
      Offset(ground.dx + aside * .8, ground.dy - 40 * scale),
      thick: 15 * scale,
      strike: bolt,
    );
  }
  if (weather.fog > 0) {
    for (var i = 0; i < 4; i++) {
      drawHaze(
        canvas,
        Rect.fromLTWH(
          ground.dx -
              430 * scale +
              math.sin(seconds * .3 + i * 1.7) * 24 * scale,
          ground.dy + (-270 + i * 112) * scale,
          820 * scale,
          96 * scale,
        ),
        seed: 30 + i,
        back: i.isEven,
        color: Color.lerp(
          SkyColors.mist,
          fgBright,
          .4,
        )!.withValues(alpha: .62 * weather.fog),
      );
    }
  }
}

void _rain(
  Canvas canvas,
  IsleWeather weather,
  Offset ground,
  double scale,
  double top,
  double seconds,
) {
  final random = math.Random(12);
  final high = ground.dy + 100 * scale - top;
  final lean = .16 + .1 * weather.storm;
  final lines = [<double>[], <double>[]];
  final count = (130 + 70 * weather.storm) * weather.rain;
  for (var i = 0; i < 200; i++) {
    final across = random.nextDouble(), late = random.nextDouble();
    final fast = 1 + random.nextDouble() * .5, far = random.nextDouble();
    if (i >= count) break;
    final long = (76 + far * 74) * scale;
    final down = (late * high + seconds * fast * 1150 * scale) % high;
    final x =
        ground.dx + (across * 860 - 400) * scale - (down - high * .5) * lean;
    // The rim of the island is round.
    final round = (x - ground.dx) / (410 * scale);
    if (round.abs() > 1) continue;
    final floor = high - (1 - math.sqrt(1 - round * round)) * 100 * scale;
    if (down + long > floor) continue;
    lines[far > .5 ? 0 : 1].addAll([
      x,
      top + down,
      x - long * lean,
      top + down + long,
    ]);
  }
  for (final (i, of) in lines.indexed) {
    canvas.drawRawPoints(
      ui.PointMode.lines,
      Float32List.fromList(of),
      Paint()
        ..strokeWidth = .9 + i * .4
        ..color = SkyColors.rain.withValues(alpha: .24 + i * .16),
    );
  }
}

void _snow(
  Canvas canvas,
  IsleWeather weather,
  Offset ground,
  double scale,
  double top,
  double seconds,
) {
  final random = math.Random(14);
  final high = ground.dy + 40 * scale - top;
  final sizes = [for (var i = 0; i < 3; i++) <double>[]];
  for (var i = 0; i < 90; i++) {
    final across = random.nextDouble(), late = random.nextDouble();
    final fast = 48 + random.nextDouble() * 58;
    if (i >= 90 * weather.snow) break;
    final down = (late * high + seconds * fast * scale) % high;
    sizes[i % 3].addAll([
      ground.dx + (across * 760 - 380 + math.sin(seconds + i) * 16) * scale,
      top + down,
    ]);
  }
  for (final (i, of) in sizes.indexed) {
    canvas.drawRawPoints(
      ui.PointMode.points,
      Float32List.fromList(of),
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (4 + i * 3) * scale + 1
        ..color = SkyColors.flake.withValues(alpha: .6 + i * .15),
    );
  }
}

/// Where each cloud is, how long and high it is, and the side it comes from.
const _overIsle = [
  (Offset(-390, 14), Size(560, 92), false),
  (Offset(-130, 38), Size(530, 98), true),
  (Offset(-330, 78), Size(470, 80), false),
  (Offset(-66, 104), Size(490, 76), true),
  (Offset(-222, -4), Size(510, 76), true),
];

void _clouds(
  Canvas canvas,
  IsleWeather weather,
  Offset ground,
  double scale,
  double top,
  double seconds,
) {
  final here = math.min(1.0, weather.cloud * 1.2);
  final color = Color.lerp(
    SkyColors.cloud[1],
    SkyColors.thickCloud[1],
    math.max(weather.storm, weather.cloud * .35),
  )!;
  for (final (i, (place, size, right)) in _overIsle.indexed) {
    final far = (1 - here) * (right ? 560 : -560);
    drawHaze(
      canvas,
      Offset(
            ground.dx +
                (place.dx + far + math.sin(seconds * .4 + i) * 13) * scale,
            top + place.dy * scale,
          ) &
          size * scale,
      seed: 3 + i,
      back: right,
      color: Color.lerp(
        color,
        SkyColors.cloudShade,
        i.isOdd ? .25 : 0,
      )!.withValues(alpha: .95 * here),
    );
  }
}
