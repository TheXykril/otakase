// The ruler's fireworks: every app that is open shows the same ones on the
// same second, because all of them follow the clock.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/festival.dart';
import '../data/finish.dart';
import '../data/sounds.dart';
import '../data/world.dart';
import 'components.dart';
import 'gold_ink.dart' show RulerSeal;
import 'ruler_message.dart' show overEverything;
import 'slow_ticker.dart';
import '../words/words.dart';

double _part(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// A shell on its way up and then open, by where it opens on the sky, how
/// far it reaches in shares of the sky's shorter side, and its seed.
class Shell {
  const Shell(this.at, this.place, this.reach, this.seed, {this.fire = 0});

  /// The second it leaves the ground.
  final double at;
  final Offset place;
  final double reach;
  final int seed, fire;

  static const climbs = 1.1, burns = 3.2;
  double get over => at + climbs + burns;
}

/// The fireworks of one seed: a big one, a while of all kinds, and then all
/// of them at once.
List<Shell> fireworkShow(int seed) {
  final chance = math.Random(seed);
  double some(double from, double to) =>
      from + chance.nextDouble() * (to - from);
  var last = .5;
  Shell shell(double at, {double least = .2, double most = .42}) {
    // Not over the one before it.
    var x = some(.14, .86);
    while ((x - last).abs() < .2) {
      x = some(.14, .86);
    }
    last = x;
    return Shell(
      at,
      Offset(x, some(.16, .5)),
      some(least, most),
      chance.nextInt(1 << 20),
      fire: chance.nextInt(MarketColors.fires.length),
    );
  }

  return [
    Shell(0, const Offset(.5, .36), .56, chance.nextInt(1 << 20)),
    for (var at = 2.6; at < 27; at += some(.8, 1.9)) shell(at),
    for (final at in const [28.0, 28.4, 28.8, 29.6, 30.0]) shell(at),
    for (var i = 0; i < 14; i++) shell(31.4 + i * .32, least: .26, most: .5),
    Shell(36.6, const Offset(.5, .38), .7, chance.nextInt(1 << 20)),
  ];
}

/// The three rings of light of fireworks in [colors], or of the usual ones.
List<List<Color>> firesOf(List<Color> colors) => colors.isEmpty
    ? MarketColors.fires
    : [
        for (final color in colors)
          [
            Color.lerp(color, MarketColors.fireHead, .55)!,
            color,
            Color.lerp(color, MarketColors.spark, .3)!,
          ],
      ];

/// Draws the shells that are in the air at [seconds].
void paintFireworks(
  Canvas canvas,
  Size size,
  List<Shell> shells,
  double seconds, {
  List<List<Color>> fires = MarketColors.fires,
}) {
  final short = size.shortestSide;
  // A tall sky is seen from nearer.
  final near = short * (size.width < size.height ? 1.15 : 1);
  for (final shell in shells) {
    final t = seconds - shell.at;
    if (t < 0 || seconds > shell.over) continue;
    final at = Offset(
      shell.place.dx * size.width,
      shell.place.dy * size.height,
    );
    if (t < Shell.climbs) {
      _climb(canvas, size, at, t / Shell.climbs);
    } else {
      _burst(
        canvas,
        at,
        shell.reach * near,
        shell.seed,
        fires[shell.fire % fires.length],
        (t - Shell.climbs) / Shell.burns,
      );
    }
  }
}

/// The light that climbs before it opens.
void _climb(Canvas canvas, Size size, Offset to, double way) {
  final up = 1 - math.pow(1 - way, 2).toDouble();
  final y = size.height + (to.dy - size.height) * up;
  final long = size.shortestSide * .16 * (1 - up * .6);
  final foot = Offset(to.dx - 3, y + long), head = Offset(to.dx, y);
  canvas.drawLine(
    foot,
    head,
    Paint()
      ..blendMode = BlendMode.plus
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(foot, head, [
        MarketColors.spark.withValues(alpha: 0),
        MarketColors.fireHead.withValues(alpha: 1 - _part(way, .85, 1)),
      ]),
  );
}

/// How many rays each ring has, how far it goes, and how thick they are.
const _rings = [(88, 1.0, 1.0), (60, .74, .85), (38, .44, .8)];

/// One firework, [p] of the way from opening to gone.
void _burst(
  Canvas canvas,
  Offset middle,
  double reach,
  int seed,
  List<Color> fire,
  double p,
) {
  final chance = math.Random(seed);
  final open = 1 - math.pow(1 - math.min(1, p * 1.25), 3).toDouble();
  final light = 1 - _part(p, .5, 1);
  final flash = math.pow(1 - p, 1.6) * .6 + .05;
  canvas.drawCircle(
    middle,
    reach * 1.3,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(
        middle,
        reach * 1.3,
        [
          fire[1].withValues(alpha: flash * light),
          fire[2].withValues(alpha: (.22 * (1 - p) + .03) * light),
          fire[2].withValues(alpha: 0),
        ],
        const [0, .4, 1],
      ),
  );
  // Every ray is a blade in two halves, all of them in one call: there are
  // hundreds in the air at once.
  final rays = _rings.fold(0, (sum, ring) => sum + ring.$1);
  final places = Float32List(rays * 6 * 2), colors = Int32List(rays * 6);
  final corners = Uint16List(rays * 12);
  final heads = Float32List(rays * 2);
  var ray = 0;
  for (final (ring, (count, far, thick)) in _rings.indexed) {
    final clear = fire[ring].withValues(alpha: 0).toARGB32();
    for (var i = 0; i < count; i++, ray++) {
      final turn = (i + chance.nextDouble() * .7) / count * 2 * math.pi;
      final along = Offset(math.cos(turn), math.sin(turn));
      final long = reach * open * far * (.88 + chance.nextDouble() * .2);
      final falls = reach * .34 * p * p;
      final strength = light * (.6 + chance.nextDouble() * .4);
      final from = .16 + p * .5;
      final half =
          math.max(.7, reach * .0052) * thick * (1 - _part(p, .6, 1) * .5);
      final across = Offset(-along.dy, along.dx) * half;
      Offset on(double share) =>
          middle + along * long * share + Offset(0, falls * share * share);
      final points = [on(from), on((1 + from) / 2), on(1)];
      final glow = fire[ring];
      final shades = [
        clear,
        glow.withValues(alpha: strength * .55).toARGB32(),
        glow.withValues(alpha: strength).toARGB32(),
      ];
      final first = ray * 6;
      for (var j = 0; j < 3; j++) {
        final wide = across * const [.3, .8, 1.0][j];
        for (final (k, point) in [points[j] - wide, points[j] + wide].indexed) {
          final n = first + j * 2 + k;
          places
            ..[n * 2] = point.dx
            ..[n * 2 + 1] = point.dy;
          colors[n] = shades[j];
        }
      }
      for (var j = 0; j < 2; j++) {
        final n = first + j * 2;
        corners.setAll(ray * 12 + j * 6, [
          n,
          n + 1,
          n + 2,
          n + 1,
          n + 3,
          n + 2,
        ]);
      }
      // Some of the heads go out before the others.
      final gone = p > .45 && chance.nextDouble() < (p - .45) * 1.6;
      heads
        ..[ray * 2] = gone ? -100 : points[2].dx
        ..[ray * 2 + 1] = gone ? -100 : points[2].dy;
    }
  }
  final blades = ui.Vertices.raw(
    VertexMode.triangles,
    places,
    colors: colors,
    indices: corners,
  );
  canvas
    ..drawVertices(blades, BlendMode.dst, Paint()..blendMode = BlendMode.plus)
    ..drawRawPoints(
      ui.PointMode.points,
      heads,
      Paint()
        ..blendMode = BlendMode.plus
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(2, reach * .017)
        ..color = MarketColors.fireHead.withValues(alpha: light),
    );
  blades.dispose();
}

/// The fireworks that began at [from], on a clear ground. Every app is at
/// the same place in them.
class FireworkSky extends StatefulWidget {
  const FireworkSky({super.key, required this.from, this.colors = const []});

  /// The ruler's own, or none for those they come in.
  final List<Color> colors;

  /// In milliseconds.
  final int from;

  /// What the time is. Only a test turns it.
  static DateTime Function() clock = DateTime.now;

  static double secondsSince(int from) =>
      (clock().millisecondsSinceEpoch - from) / 1000;

  @override
  State<FireworkSky> createState() => _FireworkSkyState();
}

class _FireworkSkyState extends State<FireworkSky>
    with SingleTickerProviderStateMixin {
  late final ticker = SlowTicker(this, tick);
  late List<Shell> shells = fireworkShow(widget.from ~/ 1000);
  final seconds = ValueNotifier(-1.0);

  void tick(Duration _) {
    final now = FireworkSky.secondsSince(widget.from);
    seconds.value = now;
    if (now > fireworksLast.inSeconds) ticker.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A TV draws half as many pictures.
    ticker.rate = AppLayout.screenOf(context) == TypeScreen.tv
        ? SlowTicker.calm
        : 60;
    if (MediaQuery.disableAnimationsOf(context)) {
      ticker.stop();
      // The moment when most of the sky is lit.
      seconds.value = 34.4;
    } else if (!ticker.isActive) {
      ticker.start();
    }
  }

  @override
  void didUpdateWidget(FireworkSky old) {
    super.didUpdateWidget(old);
    if (old.from == widget.from) return;
    shells = fireworkShow(widget.from ~/ 1000);
    if (!ticker.isActive && !MediaQuery.disableAnimationsOf(context)) {
      ticker.start();
    }
  }

  @override
  void dispose() {
    ticker.dispose();
    seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: SizedBox.expand(
        child: CustomPaint(
          painter: _SkyPainter(shells, seconds, firesOf(widget.colors)),
          willChange: true,
        ),
      ),
    ),
  );
}

class _SkyPainter extends CustomPainter {
  _SkyPainter(this.shells, this.seconds, this.fires) : super(repaint: seconds);
  final List<Shell> shells;
  final ValueNotifier<double> seconds;
  final List<List<Color>> fires;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    paintFireworks(canvas, size, shells, seconds.value, fires: fires);
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.shells != shells || !listEquals(old.fires, fires);
}

/// Builds again every second until the fireworks begin, with how many are
/// left.
class SkyCount extends StatefulWidget {
  const SkyCount({super.key, required this.from, required this.builder});
  final int from;
  final Widget Function(BuildContext context, int left) builder;
  @override
  State<SkyCount> createState() => _SkyCountState();
}

class _SkyCountState extends State<SkyCount> {
  int get left => math.max(0, (-FireworkSky.secondsSince(widget.from)).ceil());
  late int shown = left;
  late final Timer beat = Timer.periodic(KageMotion.fast, (_) {
    if (left != shown) setState(() => shown = left);
  });

  @override
  void initState() {
    super.initState();
    beat;
  }

  @override
  void dispose() {
    beat.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, left);
}

/// Shows the fireworks that stand in [world] over whatever is open. They
/// leave by themselves, or with a press.
Future<void> showFireworks(BuildContext context, World world, LookDays days) =>
    overEverything(
      context,
      FireworksPage(days.from, world: world, finish: days.finish),
    );

class FireworksPage extends StatefulWidget {
  const FireworksPage(
    this.from, {
    super.key,
    required this.world,
    this.finish = Finish.plain,
  });
  final Finish finish;

  /// The second they begin on.
  final int from;
  final World world;
  @override
  State<FireworksPage> createState() => _FireworksPageState();
}

class _FireworksPageState extends State<FireworksPage> {
  late final Timer beat;

  /// Seconds since they began, less than none while the apps count down.
  late double seconds = FireworkSky.secondsSince(widget.from);
  late final double came = seconds;

  @override
  void initState() {
    super.initState();
    came;
    widget.world.addListener(changed);
    beat = Timer.periodic(KageMotion.fast, (_) {
      final now = FireworkSky.secondsSince(widget.from), was = seconds;
      seconds = now;
      if (now > fireworksLast.inSeconds) return leave();
      if (now.ceil() == was.ceil() && (now < 0) == (was < 0)) return;
      if (now < 0 || was < 0) {
        unawaited(
          now < 0
              ? HapticFeedback.selectionClick()
              : HapticFeedback.heavyImpact(),
        );
        Sounds.instance.play(now < 0 ? Sound.tick : Sound.boom);
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    beat.cancel();
    widget.world.removeListener(changed);
    super.dispose();
  }

  /// The ruler took them back.
  void changed() {
    if (widget.world.fireworks?.from != widget.from) leave();
  }

  void leave() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route?.isActive ?? false) Navigator.of(context).removeRoute(route!);
  }

  void close() {
    // A press meant for the page under it must not close it unseen.
    if (seconds - came < .8 || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    Navigator.pop(context);
  }

  KeyEventResult press(FocusNode _, KeyEvent event) {
    if (event is KeyDownEvent &&
        [
          LogicalKeyboardKey.select,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
          LogicalKeyboardKey.escape,
        ].contains(event.logicalKey)) {
      close();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// What the clock says as they begin. The first second of a year is worth
  /// more than its time.
  String get moment {
    final at = DateTime.fromMillisecondsSinceEpoch(widget.from);
    String two(int n) => '$n'.padLeft(2, '0');
    return at.month == 1 && at.day == 1 && at.hour == 0 && at.minute == 0
        ? '${at.year}'
        : '${two(at.hour)}:${two(at.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context), size = MediaQuery.sizeOf(context);
    final counts = seconds < 0;
    final count = display.copyWith(
      fontSize: size.shortestSide * (wide ? .42 : .5),
      height: 1,
      color: fgBright,
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) close();
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: press,
        child: Semantics(
          liveRegion: true,
          button: true,
          label: counts
              ? tr('Fireworks in every app in a few seconds. Close')
              : tr('Fireworks in every app, lit by the {ruler}. Close', {
                  'ruler': rulerName,
                }),
          excludeSemantics: true,
          onTap: close,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: close,
            child: Material(
              color: (widget.finish.ground ?? MarketColors.fireSky).withValues(
                alpha: .9,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (counts)
                    Center(
                      child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : KageMotion.base,
                        child: Text(
                          '${(-seconds).ceil()}',
                          key: ValueKey(seconds.ceil()),
                          textScaler: TextScaler.noScaling,
                          style: count,
                        ),
                      ),
                    )
                  else
                    FireworkSky(
                      from: widget.from,
                      colors: widget.finish.colors,
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomLeft,
                        end: Alignment(.1, -.3),
                        colors: [bgDeep90, bgDeepClear],
                      ),
                    ),
                  ),
                  SafeArea(
                    minimum: EdgeInsets.symmetric(
                      horizontal: wide ? 58 : 24,
                      vertical: wide ? 56 : 32,
                    ),
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                RulerSeal(size: wide ? 34 : 26),
                                const SizedBox(width: KageSpace.s3),
                                Flexible(
                                  child: Text(
                                    tr('Lit by the {ruler}', {
                                      'ruler': rulerName,
                                    }),
                                    style: uiStyle(
                                      context,
                                      size: wide ? 20 : 16,
                                      weight: FontWeight.w600,
                                      color: sealGlint,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: KageSpace.s3),
                            Text(
                              moment,
                              style: display.copyWith(
                                fontSize: wide ? 72 : 52,
                                height: 1.1,
                              ),
                            ),
                            const SizedBox(height: KageSpace.s2),
                            if (!widget.finish.words.empty) ...[
                              Text(
                                widget.finish.words.now,
                                style: roleStyle(
                                  context,
                                  wide ? TextRole.title : TextRole.heading,
                                  color: fgBright,
                                ),
                              ),
                              const SizedBox(height: KageSpace.s2),
                            ],
                            Text(
                              counts
                                  ? tr(
                                      'Look up. Every open Otakase counts '
                                      'with you.',
                                    )
                                  : tr(
                                      'Everyone with Otakase open sees these '
                                      'right now.',
                                    ),
                              style: uiStyle(
                                context,
                                size: wide ? 22 : 17,
                                color: fg,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
