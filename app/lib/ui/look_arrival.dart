// A look coming into an open app: the page goes dark, its kanji is poured in
// gold like in a mould, and one falls through it into the app that is dressed.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/house.dart' show Change;
import '../data/sounds.dart';
import '../data/world.dart' show rulerName;
import 'components.dart';
import 'gold_fire.dart';
import '../words/words.dart';

final _whole = KageMotion.arrival.inMilliseconds / 1000;

double _part(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// Around the whole app, so that its last look can be kept while the next one
/// is put on under it.
final appPicture = GlobalKey();

/// The app as it is on screen now, or the page inside [of], also while
/// something lies over it. Null when it can't be had.
ui.Image? pageNow(double sharp, {GlobalKey? of}) {
  final page = (of ?? appPicture).currentContext?.findRenderObject();
  if (page is! RenderRepaintBoundary || !page.hasSize) return null;
  try {
    return page.toImageSync(pixelRatio: math.min(2, sharp));
  } catch (caught) {
    logCaught('look', caught);
    return null;
  }
}

/// Brings [look] in, unless its ruler wants it to come quietly.
Future<void> showLookArrival(
  NavigatorState navigator,
  AppLook look, {
  required VoidCallback onCovered,
}) async {
  final recipe = look.recipe;
  if (recipe?.change == Change.none) return onCovered();
  final words = switch (recipe?.words) {
    final words? when !words.empty => words.now,
    _ => tr('{label} is here.', {'label': look.label}),
  };
  await showArrival(
    navigator,
    kanji: look.kanji,
    words: words,
    spoken: tr('{words} From the {ruler}. Close', {
      'words': words,
      'ruler': rulerName,
    }),
    seconds: recipe?.seconds,
    onCovered: onCovered,
  );
}

/// Calls [onCovered] once while the page under it can't be seen, or as it is
/// closed before that. Without animations nothing comes in between.
///
/// Around the kanji stands the page as it is now, or in its place the picture
/// that [older] brings. The page under it can't be seen while that is taken.
Future<void> showArrival(
  NavigatorState navigator, {
  required String kanji,
  required String words,
  required String spoken,
  double? seconds,
  Future<ui.Image?> Function()? older,
  required VoidCallback onCovered,
}) async {
  if (MediaQuery.disableAnimationsOf(navigator.context)) return onCovered();
  final before = pageNow(MediaQuery.devicePixelRatioOf(navigator.context));
  await navigator.push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: KageMotion.slow,
      pageBuilder: (_, _, _) => LookArrival(
        kanji: kanji,
        words: words,
        spoken: spoken,
        pace: (seconds ?? _whole) / _whole,
        before: before,
        older: older,
        onCovered: onCovered,
      ),
      transitionsBuilder: (_, way, _, child) =>
          FadeTransition(opacity: way, child: child),
    ),
  );
}

/// A kanji as a picture, and the thickest place in its strokes, which is
/// where one falls through it.
class KanjiHole {
  KanjiHole(this.kanji) : shape = _draw(kanji, 1024);

  /// Looks for that place, which is long done when it is needed.
  Future<void> measure() async {
    // Small enough to look at every point of it.
    const small = 96;
    final little = _draw(kanji, small);
    final points = await little.toByteData();
    little.dispose();
    if (points == null) return;
    final (at, far) = thickest(
      (x, y) => points.getUint8((y * small + x) * 4 + 3) > 128,
      small,
    );
    if (far == 0) return;
    through = Offset((at.$1 + .5) / small, (at.$2 + .5) / small);
    room = far / small;
  }

  /// The point of a square of [side] that lies deepest [inside], and how far
  /// it is from the outside, which counts as such beyond the square too.
  static ((int, int), double) thickest(
    bool Function(int x, int y) inside,
    int side,
  ) {
    final far = List.generate(side, (_) => List.filled(side, 0.0));
    const cross = math.sqrt2;
    double at(int x, int y) =>
        x < 0 || y < 0 || x >= side || y >= side ? 0 : far[y][x];
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        if (!inside(x, y)) continue;
        far[y][x] = [
          at(x - 1, y) + 1,
          at(x, y - 1) + 1,
          at(x - 1, y - 1) + cross,
          at(x + 1, y - 1) + cross,
        ].reduce(math.min);
      }
    }
    var best = (0, 0), most = 0.0;
    for (var y = side - 1; y >= 0; y--) {
      for (var x = side - 1; x >= 0; x--) {
        if (far[y][x] == 0) continue;
        far[y][x] = [
          far[y][x],
          at(x + 1, y) + 1,
          at(x, y + 1) + 1,
          at(x + 1, y + 1) + cross,
          at(x - 1, y + 1) + cross,
        ].reduce(math.min);
        if (far[y][x] > most) (best, most) = ((x, y), far[y][x]);
      }
    }
    return (best, most);
  }

  static ui.Image _draw(String kanji, int side) {
    final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
    final letter = TextPainter(
      text: TextSpan(
        text: kanji,
        style: TextStyle(
          fontFamily: 'NotoSerifJP',
          fontFamilyFallback: const ['NotoSansJP'],
          fontWeight: FontWeight.w900,
          fontSize: side * .92 / math.max(1, kanji.characters.length),
          height: 1,
          color: fgBright,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    letter
      ..paint(
        canvas,
        Offset(side / 2, side / 2) - letter.size.center(Offset.zero),
      )
      ..dispose();
    final picture = recorder.endRecording();
    final image = picture.toImageSync(side, side);
    picture.dispose();
    return image;
  }

  final String kanji;
  final ui.Image shape;

  /// Where it is and how far its edge is, in parts of the picture's side.
  Offset through = const Offset(.5, .5);
  double room = .02;

  void dispose() => shape.dispose();
}

class LookArrival extends StatefulWidget {
  const LookArrival({
    super.key,
    required this.kanji,
    required this.words,
    required this.spoken,
    this.pace = 1,
    required this.before,
    this.older,
    required this.onCovered,
  });
  final String kanji, words;

  /// What a screen reader says of it.
  final String spoken;

  /// How long it takes, against the usual.
  final double pace;

  /// The page as it was, or null for a dark one. It is let go with this.
  final ui.Image? before;

  /// Brings a page from further back, which is let go with this too.
  final Future<ui.Image?> Function()? older;
  final VoidCallback onCovered;

  @override
  State<LookArrival> createState() => _LookArrivalState();
}

class _LookArrivalState extends State<LookArrival>
    with SingleTickerProviderStateMixin {
  late final way = AnimationController(
    vsync: this,
    duration: KageMotion.arrival * widget.pace,
  )..addListener(pass);

  late final kanji = KanjiHole(widget.kanji);
  bool covered = false;

  /// What [LookArrival.older] brought, and when.
  (ui.Image, double)? old;

  /// Its own colours, which stay while [LookArrival.older] changes the app's.
  late final Palette? colors = widget.older == null ? null : Palette.now;

  /// Seconds into it, as if it took as long as usual.
  double get t => way.value * _whole;

  /// A press meant for the page under it must not close it unseen.
  bool get ready => t > .8;

  @override
  void initState() {
    super.initState();
    colors;
    unawaited(kanji.measure());
    unawaited(way.forward().whenComplete(leave));
    Sounds.instance.play(Sound.season);
    if (widget.older case final older?) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(turnBack(older)),
      );
    }
  }

  Future<void> turnBack(Future<ui.Image?> Function() older) async {
    final page = await older();
    if (page == null) return;
    if (!mounted) return page.dispose();
    setState(() => old = (page, t));
  }

  void pass() {
    if (t > 1.8) cover();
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
    kanji.dispose();
    widget.before?.dispose();
    old?.$1.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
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
          label: widget.spoken,
          excludeSemantics: true,
          onTap: close,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: close,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _Falls(way, widget.before, old, kanji, colors),
                    willChange: true,
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: SafeArea(
                    minimum: const EdgeInsets.all(20),
                    child: Align(
                      alignment: const Alignment(0, .62),
                      child: AnimatedBuilder(
                        animation: way,
                        builder: (context, child) => Opacity(
                          opacity:
                              _part(t, 1.3, 1.8) * (1 - _part(t, 2.9, 3.2)),
                          child: child,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.words,
                            style: display.copyWith(
                              fontSize: wide ? 56 : 38,
                              shadows: [
                                Shadow(color: bgDeep80, blurRadius: 18),
                              ],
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

/// The page as it was, with the kanji in it: first dark, then full of gold,
/// then a hole that comes nearer until nothing is left around it.
class _Falls extends CustomPainter {
  _Falls(this.way, this.before, this.old, this.kanji, this.colors)
    : super(repaint: way);
  final AnimationController way;
  final ui.Image? before;
  final (ui.Image, double)? old;
  final KanjiHole kanji;
  final Palette? colors;

  /// Which way each spark goes, how far and for how long.
  static final _sparks = [
    for (final chance in [math.Random(12)])
      for (var i = 0; i < 90; i++)
        (
          chance.nextDouble() * 2 * math.pi,
          .25 + chance.nextDouble() * .75,
          .5 + chance.nextDouble() * .5,
        ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final now = Palette.now;
    Palette.now = colors ?? now;
    _fall(canvas, size);
    Palette.now = now;
  }

  void _fall(Canvas canvas, Size size) {
    final t = way.value * _whole;
    final page = Offset.zero & size;
    final side = math.min(size.width * .86, size.height * .56);
    final poured = _part(t, .4, 1.7), open = _part(t, 2.3, 2.9);
    final fall = math.pow(_part(t, 2.7, 4.1), 2.6).toDouble();
    // So near that the thickest stroke covers the page from corner to corner.
    final near =
        page.size.bottomRight(Offset.zero).distance * .54 / (kanji.room * side);
    final scale = 1 + (near - 1) * fall;
    final shaken = t > 1.7 && t < 2.1
        ? math.sin(t * 120) * side * .016 * (2.1 - t) / .4
        : 0.0;
    final middle = Offset(size.width / 2 + shaken, size.height * .43);
    // The point one falls through moves to the middle of the page.
    final point = middle + (kanji.through - const Offset(.5, .5)) * side;
    final to = Offset.lerp(point, page.center, math.min(1, fall * 3))!;
    final place = Rect.fromLTWH(
      to.dx - kanji.through.dx * side * scale,
      to.dy - kanji.through.dy * side * scale,
      side * scale,
      side * scale,
    );
    final whole =
        Offset.zero &
        Size(kanji.shape.width.toDouble(), kanji.shape.height.toDouble());
    final smooth = Paint()..filterQuality = FilterQuality.medium;

    if (open > 0) canvas.saveLayer(page, Paint());
    void lay(ui.Image picture, Paint paint) => canvas.drawImageRect(
      picture,
      Offset.zero & Size(picture.width * 1.0, picture.height * 1.0),
      page,
      paint,
    );
    if (before case final before?) {
      lay(before, smooth);
    } else {
      canvas.drawRect(page, Paint()..color = bg);
    }
    if (old case (final older, final since)?) {
      lay(
        older,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = fgBright.withValues(alpha: _part(t, since, since + .4)),
      );
    }
    // It clears again around the hole, to be told from the page in it.
    final dark = .74 * _part(t, 0, .5) - .34 * _part(t, 2.1, 2.8);
    canvas.drawRect(page, Paint()..color = bgDeep.withValues(alpha: dark));
    if (open > 0) {
      // Its edge stays gold, and glows as one comes near.
      final rim = Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(
          Color.lerp(sealGold, sealGlint, .3)!,
          BlendMode.srcIn,
        )
        ..color = fgBright.withValues(alpha: open);
      final thick = side * .008 * (1 + 2 * fall);
      for (var i = 0; i < 8; i++) {
        canvas.drawImageRect(
          kanji.shape,
          whole,
          place.shift(Offset.fromDirection(i * math.pi / 4, thick)),
          rim,
        );
      }
      canvas
        ..drawImageRect(
          kanji.shape,
          whole,
          place,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..blendMode = BlendMode.dstOut
            ..color = fgBright.withValues(alpha: open),
        )
        ..restore();
    }
    if (open < 1) _pour(canvas, page, place, whole, t, poured, 1 - open);
    _shed(canvas, middle, side, t - 1.7);
  }

  void _pour(
    Canvas canvas,
    Rect page,
    Rect place,
    Rect whole,
    double t,
    double poured,
    double left,
  ) {
    canvas.drawImageRect(
      kanji.shape,
      whole,
      place,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(sealGold, BlendMode.srcIn)
        ..color = fgBright.withValues(alpha: .12 * _part(t, .1, .5) * left),
    );
    if (poured == 0) return;
    final glow = place.center;
    canvas.drawCircle(
      glow,
      place.width * .75,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(glow, place.width * .75, [
          sealGold.withValues(alpha: .26 * poured * left),
          sealGold.withValues(alpha: 0),
        ]),
    );
    final level = place.bottom - place.height * poured * 1.04;
    final gold = Path()..moveTo(place.left, place.bottom);
    for (var x = place.left; x <= place.right; x += 8) {
      gold.lineTo(
        x,
        level + math.sin(x * .03 + t * 7) * place.width * .024 * (1 - poured),
      );
    }
    gold
      ..lineTo(place.right, place.bottom)
      ..close();
    canvas
      ..saveLayer(
        place.intersect(page),
        Paint()..color = fgBright.withValues(alpha: left),
      )
      ..drawImageRect(
        kanji.shape,
        whole,
        place,
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..drawRect(
        place,
        Paint()
          ..blendMode = BlendMode.srcIn
          ..shader = MoltenGold.shader(
            place,
            seconds: t,
            grain: place.width * .5,
          ),
      );
    if (poured < 1) {
      canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(place), gold),
        Paint()..blendMode = BlendMode.clear,
      );
    }
    canvas.restore();
  }

  /// Sparks fly off as the mould is full.
  void _shed(Canvas canvas, Offset middle, double side, double age) {
    if (age <= 0 || age >= 1.2) return;
    final line = Paint()
      ..blendMode = BlendMode.plus
      ..strokeCap = StrokeCap.round
      ..strokeWidth = side * .006;
    for (final (way, far, lasts) in _sparks) {
      final gone = age / (lasts * 1.2);
      if (gone >= 1) continue;
      final step = Offset.fromDirection(way);
      final at =
          middle +
          step * side * (.2 + far * .8 * (1 - math.pow(1 - gone, 2.5))) +
          Offset(0, side * .35 * gone * gone);
      canvas.drawLine(
        at,
        at - step * side * .05 * (1 - gone),
        line..color = sealGlint.withValues(alpha: 1 - gone),
      );
    }
  }

  @override
  bool shouldRepaint(_Falls old) =>
      old.before != before ||
      old.old != this.old ||
      old.kanji != kanji ||
      old.way != way;
}
