// A look coming into an open app: red tiles with the ruler's name turn over
// the page, gold says who it is from, and they turn away from an app that is
// dressed.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/sounds.dart';
import '../data/world.dart' show rulerName;
import 'components.dart';
import 'gold_fire.dart';
import '../words/words.dart';

double _part(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// Calls [onCovered] once while nothing of the page is seen, or as it is
/// closed before that. Without animations nothing comes in between.
Future<void> showLookArrival(
  NavigatorState navigator,
  AppLook look, {
  required VoidCallback onCovered,
}) async {
  if (MediaQuery.disableAnimationsOf(navigator.context)) return onCovered();
  await navigator.push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: KageMotion.slow,
      pageBuilder: (_, _, _) => LookArrival(look, onCovered: onCovered),
      transitionsBuilder: (_, way, _, child) =>
          FadeTransition(opacity: way, child: child),
    ),
  );
}

class LookArrival extends StatefulWidget {
  const LookArrival(this.look, {super.key, required this.onCovered});
  final AppLook look;
  final VoidCallback onCovered;

  @override
  State<LookArrival> createState() => _LookArrivalState();
}

class _LookArrivalState extends State<LookArrival>
    with SingleTickerProviderStateMixin {
  late final way = AnimationController(
    vsync: this,
    duration: KageMotion.arrival,
  )..addListener(pass);

  /// How far the tiles are in and out. They stand still in between, and are
  /// not drawn again then.
  final turned = ValueNotifier((0.0, 0.0));
  bool covered = false;

  double get t => way.value * way.duration!.inMilliseconds / 1000;

  /// A press meant for the page under it must not close it unseen.
  bool get ready => t > .8;

  @override
  void initState() {
    super.initState();
    unawaited(way.forward().whenComplete(leave));
    Sounds.instance.play(Sound.season);
  }

  void pass() {
    turned.value = (_part(t, 0, 1.5), _part(t, 3.6, 4.8));
    if (t > 3) cover();
  }

  void cover() {
    if (covered) return;
    covered = true;
    widget.onCovered();
  }

  void leave() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route?.isActive ?? false) Navigator.of(context).removeRoute(route!);
  }

  void close() {
    if (!ready || ModalRoute.of(context)?.isCurrent != true) return;
    cover();
    Navigator.pop(context);
  }

  KeyEventResult press(FocusNode node, KeyEvent event) {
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

  @override
  void dispose() {
    way.dispose();
    turned.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context), wide = AppLayout.tvOf(context);
    // The three kanji are as high as they need to be to fill the page.
    final kanji = wide
        ? size.height * .2
        : math.min(size.width * .364, size.height * .168);
    final words = tr('{label} is here.', {'label': widget.look.label});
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
          label: tr('{words} From the {ruler}. Close', {
            'words': words,
            'ruler': rulerName,
          }),
          excludeSemantics: true,
          onTap: close,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: close,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _Tiles(turned: turned, size: 52 * (wide ? 1.5 : 1)),
                RepaintBoundary(
                  child: Material(
                    type: MaterialType.transparency,
                    child: AnimatedBuilder(
                      animation: way,
                      builder: (context, _) => Opacity(
                        opacity: 1 - _part(t, 3.4, 3.8),
                        child: SafeArea(
                          minimum: const EdgeInsets.all(20),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CustomPaint(
                                    size: Size(kanji * 1.5, kanji * 3.4),
                                    painter: _Poured(
                                      kanji,
                                      poured: _part(t, 1.1, 2.5),
                                      seconds: t,
                                    ),
                                  ),
                                  Opacity(
                                    opacity: _part(t, 2.1, 2.6),
                                    child: Text(
                                      words,
                                      style: display.copyWith(
                                        fontSize: wide ? 56 : 38,
                                        shadows: const [
                                          Shadow(
                                            color: bgDeep80,
                                            blurRadius: 18,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A sky of red tiles that turn in from one place, and out again.
class _Tiles extends StatefulWidget {
  const _Tiles({required this.turned, required this.size});
  final ValueNotifier<(double, double)> turned;

  /// From the middle of a tile to its corner.
  final double size;

  @override
  State<_Tiles> createState() => _TilesState();
}

class _TilesState extends State<_Tiles> {
  /// Every tile there is, drawn once: five reds, each with one big kanji,
  /// all three or none.
  final faces = <ui.Image>[];
  double sharp = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = math.min(2.0, MediaQuery.devicePixelRatioOf(context));
    if (now == sharp) return;
    sharp = now;
    forget();
    for (var red = 0; red < 5; red++) {
      for (final (kanji, size, light) in const [
        ('支', .86, .33),
        ('支配者', .36, .18),
        ('', .0, .0),
      ]) {
        faces.add(draw(red / 4, kanji, size, light));
      }
    }
  }

  ui.Image draw(double red, String kanji, double size, double light) {
    final r = widget.size, middle = Offset(r, r);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(sharp)
      ..drawPath(
        _TilesPainter.hexagon(middle, r - 1.5),
        Paint()
          ..shader = ui.Gradient.radial(middle, r, [
            Color.lerp(tileHeart.first, tileHeart.last, red)!,
            Color.lerp(tileRim.first, tileRim.last, red)!,
          ]),
      );
    if (kanji.isNotEmpty) {
      final letters = TextPainter(
        text: TextSpan(
          text: kanji,
          style: TextStyle(
            fontFamily: 'NotoSerifJP',
            fontFamilyFallback: const ['NotoSansJP'],
            fontWeight: FontWeight.w900,
            fontSize: r * size,
            height: 1,
            color: tileInk.withValues(alpha: light),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      letters
        ..paint(canvas, middle - letters.size.center(Offset.zero))
        ..dispose();
    }
    final side = (r * 2 * sharp).ceil();
    return recorder.endRecording().toImageSync(side, side);
  }

  void forget() {
    for (final face in faces) {
      face.dispose();
    }
    faces.clear();
  }

  @override
  void dispose() {
    forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _TilesPainter(widget.turned, faces, widget.size, sharp),
    ),
  );
}

class _TilesPainter extends CustomPainter {
  _TilesPainter(this.turned, this.faces, this.r, this.sharp)
    : super(repaint: turned);
  final ValueNotifier<(double, double)> turned;
  final List<ui.Image> faces;
  final double r, sharp;

  static Path hexagon(Offset middle, double r) => Path()
    ..addPolygon([
      for (var i = 0; i < 6; i++)
        middle + Offset.fromDirection(i * math.pi / 3, r),
    ], true);

  @override
  void paint(Canvas canvas, Size size) {
    final (into, out) = turned.value;
    final page = Offset.zero & size;
    canvas.drawRect(
      page,
      Paint()..color = tileGround.withValues(alpha: into * (1 - out)),
    );
    final wide = r * 1.5, high = r * math.sqrt(3);
    final from = Offset(size.width / 2, size.height * .3);
    final far = size.bottomRight(Offset.zero).distance * .72;
    final edge = hexagon(Offset.zero, r - 1.5);
    final gold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Color.lerp(sealGold, sealGlint, .5)!;
    final seam = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = tileSeam.withValues(alpha: .56);
    for (var i = -1; i < size.width / wide + 2; i++) {
      for (var j = -1; j < size.height / high + 2; j++) {
        final place = Offset(i * wide, j * high + (i.isOdd ? high / 2 : 0));
        final late = (place - from).distance / far * 1.2;
        final came = _part(into * 1.7 - late, 0, .4);
        final went = _part(out * 1.7 - late, 0, .45);
        final open =
            math.sin(came * math.pi / 2) * math.cos(went * math.pi / 2);
        if (open < .01) continue;
        final image =
            faces[(i * 7 + j * 13).abs() % 5 * 3 + (i + j * 2 + 3) % 3];
        canvas
          ..save()
          ..translate(place.dx, place.dy)
          ..scale(1, open)
          ..drawImageRect(
            image,
            Offset.zero & Size.square(image.width * 1.0),
            Rect.fromLTWH(-r, -r, image.width / sharp, image.height / sharp),
            Paint()..filterQuality = FilterQuality.medium,
          )
          ..drawPath(edge, came < 1 || went > 0 ? gold : seam)
          ..restore();
      }
    }
  }

  @override
  bool shouldRepaint(_TilesPainter old) =>
      old.r != r || old.sharp != sharp || old.turned != turned;
}

/// The ruler's three kanji poured in gold from above, with drops hanging off
/// them.
class _Poured extends CustomPainter {
  _Poured(this.size, {required this.poured, required this.seconds});

  /// How big one kanji is.
  final double size, poured, seconds;

  /// Across the column, down it, how long it hangs and how thick it is.
  static final _drops = [
    for (final chance in [math.Random(12)])
      for (var i = 0; i < 13; i++)
        (
          (chance.nextDouble() - .5) * .82,
          .3 + chance.nextInt(3) + chance.nextDouble() * .55,
          chance.nextDouble(),
          1.6 + chance.nextDouble() * 2.6,
        ),
  ];

  @override
  void paint(Canvas canvas, Size box) {
    final middle = box.width / 2;
    if (poured == 0) return;
    // The tiles step back behind them.
    canvas
      ..save()
      ..translate(middle, box.height / 2)
      ..scale(1, 1.25)
      ..drawCircle(
        Offset.zero,
        size * 2.2,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            size * 2.2,
            [
              for (final strength in const [.8, .5, 0.0])
                tileGround.withValues(alpha: strength * poured),
            ],
            const [0, .5, 1],
          ),
      )
      ..restore();
    final all = (Offset.zero & box).inflate(size * .2);
    final ink = Paint()..color = fgBright;
    canvas.saveLayer(all, Paint());
    for (final (i, kanji) in const ['支', '配', '者'].indexed) {
      final letter = TextPainter(
        text: TextSpan(
          text: kanji,
          style: TextStyle(
            fontFamily: 'NotoSerifJP',
            fontFamilyFallback: const ['NotoSansJP'],
            fontWeight: FontWeight.w900,
            fontSize: size,
            height: 1,
            color: fgBright,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      letter
        ..paint(
          canvas,
          Offset(middle, size * (.56 + i)) - letter.size.center(Offset.zero),
        )
        ..dispose();
    }
    final unit = size / 150;
    for (final (across, down, hangs, thick) in _drops) {
      final long =
          (8 * unit + hangs * size * .42) * _part(poured * 1.4 - .35, 0, 1);
      final x = middle + across * size, y = down * size, w = thick * unit;
      canvas
        ..drawPath(
          Path()
            ..moveTo(x - w, y)
            ..lineTo(x - w * .6, y + long)
            ..lineTo(x + w * .6, y + long)
            ..lineTo(x + w, y)
            ..close(),
          ink,
        )
        ..drawCircle(Offset(x, y + long), w * .95, ink);
    }
    canvas.drawRect(
      all,
      Paint()
        ..blendMode = BlendMode.srcIn
        ..shader = MoltenGold.shader(
          Offset.zero & box,
          seconds: seconds,
          grain: size * .8,
        ),
    );
    if (poured < 1) {
      final line = all.top + poured * (all.height + 60);
      canvas.drawRect(
        all,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset(0, line - 60),
            Offset(0, line),
            const [fgBright, shadeClear],
          ),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Poured old) =>
      old.size != size || old.poured != poured || old.seconds != seconds;
}
