// Everybody's windows. They rise around the ruler's world once the big seal
// is down, and what was sent goes through them like a wave.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../data/festival.dart';
import '../data/picture_cache.dart';
import '../data/question.dart';
import '../data/sky.dart';
import '../data/world.dart';
import 'components.dart';
import 'festival_art.dart';
import 'fireworks.dart';
import 'ruler_ring.dart';
import 'gate.dart';
import 'gold_fire.dart';
import 'gold_ink.dart';
import 'look_scenes.dart';
import 'look_sky.dart';
import 'ruler_parts.dart';

double _part(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// Starts and stops gently.
double _ease(double v) => v * v * (3 - 2 * v);

/// When everything happens, in seconds since the ruler sent it.
abstract final class WindowTimes {
  static const rise = .15, cover = .7, sweep = 1.3, fall = 5.8;
  static final end = KageMotion.windows.inMilliseconds / 1000;

  static double at(Animation<double> way) => way.value * end;

  /// How far the windows are in front of the night, from 0 to 1.
  static double up(double t) =>
      _ease(_part(t, 0, 1.2)) * (1 - _ease(_part(t, fall, fall + .9)));

  /// How dark it is behind the words of the page, until the last one is gone.
  static double night(double t) =>
      _ease(_part(t, 0, 1.2)) * (1 - _ease(_part(t, fall + .5, end)));

  /// How many of them have it, from 0 to 1.
  static double reached(double t) =>
      KageMotion.enter.transform(_part(t, sweep, sweep + 1.9));
}

/// Fills the page behind the world, which stands in the box of [around].
class WorldWindows extends StatefulWidget {
  const WorldWindows({
    super.key,
    required this.way,
    required this.decree,
    required this.wearing,
    required this.around,
  });
  final Animation<double> way;
  final Decree? decree;

  /// What every app wore before it.
  final AppLook? wearing;
  final GlobalKey around;

  @override
  State<WorldWindows> createState() => _WorldWindowsState();
}

class _WorldWindowsState extends State<WorldWindows> {
  final faces = <(_Device, bool), ui.Image>{};
  ImageStream? stream;
  ImageInfo? picture;
  late final listener = ImageStreamListener((image, _) {
    picture?.dispose();
    picture = image;
    forget(only: true);
    setState(() {});
  }, onError: (_, _) {});

  @override
  void didUpdateWidget(WorldWindows old) {
    super.didUpdateWidget(old);
    if (old.decree == widget.decree) return;
    forget();
    stream?.removeListener(listener);
    stream = null;
    picture?.dispose();
    picture = null;
    final art = widget.decree?.summoned?.art ?? '';
    if (art.isEmpty) return;
    stream = ResizeImage.resizeIfNeeded(
      900,
      null,
      ImageSources.of(context, art) ??
          CachedNetworkImageProvider(art, cacheManager: pictures),
    ).resolve(createLocalImageConfiguration(context))..addListener(listener);
  }

  /// Drops the drawn windows, or [only] those that were changed.
  void forget({bool only = false}) => faces.removeWhere((face, image) {
    if (only && !face.$2) return false;
    image.dispose();
    return true;
  });

  @override
  void dispose() {
    forget();
    stream?.removeListener(listener);
    picture?.dispose();
    super.dispose();
  }

  ui.Image face(_Device device, {required bool changed}) => faces.putIfAbsent(
    (device, changed),
    () => device.draw(
      look(changed),
      changed ? widget.decree : null,
      picture?.image,
      sky: widget.decree?.sky == null
          ? null
          : changed
          ? device.under(widget.decree!.sky!)
          : device.own,
    ),
  );

  AppLook? look(bool changed) => switch (widget.decree?.dressed) {
    final dressed? when changed => AppLook.named(dressed.name),
    _ => widget.wearing,
  };

  /// The middle of the ring on this page.
  Offset get middle => _middle(widget.around, context);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox.expand(
        child: CustomPaint(painter: widget.decree == null ? null : _Wall(this)),
      ),
    ),
  );
}

Offset _middle(GlobalKey around, BuildContext page) {
  final world = around.currentContext!.findRenderObject()! as RenderBox;
  return (page.findRenderObject()! as RenderBox).globalToLocal(
    world.localToGlobal(RulerRing.middleOf(world.size)),
  );
}

/// The devices Otakase runs on. A window is a page of it without any title:
/// nobody's own Home is ever shown here.
enum _Device {
  phone(Size(412, 892), .5, SkyNow(Weather(SkyKind.clouds, cloud: .6), 18.4)),
  tv(Size(1280, 720), .4, SkyNow(Weather(SkyKind.clear, cloud: .1), 22)),
  computer(Size(1440, 900), .36, SkyNow(Weather(SkyKind.clear, cloud: .3), 12));

  const _Device(this.size, this.sharp, this.own);
  final Size size;

  /// The sky it has before the ruler sends one.
  final SkyNow own;

  SkyNow under(RuledSky ruled) => SkyNow(
    ruled.kind == null ? own.weather : Weather.ruled(ruled.kind!),
    ruled.hour ?? own.hour,
    ruled: ruled.kind != null,
  );

  /// How large it is drawn.
  final double sharp;

  /// Which devices follow each other around the world.
  static const inTurn = [
    phone, tv, phone, computer, phone, phone, tv, computer, //
    phone, tv, computer, phone, phone,
  ];

  bool get wide => this != phone;
  Rect get page => Offset.zero & size;
  double get round => wide ? 26 : 40;

  Rect get hero => wide
      ? Rect.fromLTWH(0, 0, size.width, 580)
      : const Rect.fromLTWH(20, 88, 372, 290);

  /// The buttons and kanji in the colour of the app.
  List<Rect> get marks => wide
      ? const [Rect.fromLTWH(38, 497, 205, 45), Rect.fromLTWH(38, 588, 36, 36)]
      : const [
          Rect.fromLTWH(38, 312, 124, 46),
          Rect.fromLTWH(20, 428, 34, 34),
          Rect.fromLTWH(20, 706, 34, 34),
        ];

  /// The words, with how bright they are.
  List<(Rect, double)> get words => wide
      ? const [
          (Rect.fromLTWH(38, 320, 300, 44), .4),
          (Rect.fromLTWH(38, 390, 560, 20), .2),
          (Rect.fromLTWH(38, 424, 480, 20), .2),
          (Rect.fromLTWH(88, 592, 210, 26), .32),
        ]
      : const [
          (Rect.fromLTWH(66, 434, 170, 22), .32),
          (Rect.fromLTWH(66, 712, 130, 22), .32),
        ];

  List<Rect> get cards => switch (this) {
    phone => const [
      Rect.fromLTWH(20, 484, 218, 122),
      Rect.fromLTWH(250, 484, 200, 122),
      Rect.fromLTWH(20, 759, 372, 133),
    ],
    tv => const [
      Rect.fromLTWH(38, 637, 257, 174),
      Rect.fromLTWH(313, 637, 257, 174),
      Rect.fromLTWH(588, 637, 257, 174),
      Rect.fromLTWH(874, 637, 368, 174),
    ],
    computer => const [
      Rect.fromLTWH(38, 637, 311, 174),
      Rect.fromLTWH(366, 637, 311, 174),
      Rect.fromLTWH(694, 637, 311, 174),
      Rect.fromLTWH(1034, 637, 368, 174),
    ],
  };

  /// One window, drawn once: dozens of whole pages are too much for a frame.
  ui.Image draw(
    AppLook? look,
    Decree? decree,
    ui.Image? picture, {
    SkyNow? sky,
  }) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(sharp)
      ..clipRRect(RRect.fromRectXY(page, round, round));
    // They are small and far away, so they shine more than the app does.
    canvas.saveLayer(
      page,
      Paint()
        ..colorFilter = const ColorFilter.matrix([
          1.7, 0, 0, 0, 0, //
          0, 1.7, 0, 0, 0, //
          0, 0, 1.7, 0, 0, //
          0, 0, 0, 1, 0, //
        ]),
    );
    _app(canvas, look, sky: sky, market: decree?.stalls != null);
    canvas.restore();
    if (decree?.message case final message?) _message(canvas, message);
    if (decree?.summoned != null) _summoned(canvas, picture);
    if (decree?.asked case final answers?) _asked(canvas, answers);
    if (decree?.stalls case final stalls?) _market(canvas, stalls);
    if (decree?.fireworks != null) _fireworks(canvas);
    return recorder.endRecording().toImageSync(
      (size.width * sharp).round(),
      (size.height * sharp).round(),
    );
  }

  /// What a [market] stands on is left out.
  void _app(Canvas canvas, AppLook? look, {SkyNow? sky, bool market = false}) {
    final weather = sky == null ? null : PrintScene(sky);
    // As on Home: a look keeps its page, and the weather comes down on it.
    final scene = look?.scene ?? weather;
    final falling =
        weather != null && (weather.kind.falls || sky!.ruled || look == null)
        ? weather
        : look?.scene;
    final lying = weather?.kind == SkyKind.snow ? weather : look?.scene;
    final sheet = LookPage(
      size,
      wide: wide,
      header: 72,
      cards: [
        for (final (i, card) in [if (!wide) hero, ...cards].indexed)
          (edge: RRect.fromRectXY(card, 12, 12), seed: i),
      ],
    );
    canvas.drawRect(
      page,
      look == null
          ? (Paint()..color = panel)
          : (Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: look.sky,
              ).createShader(page)),
    );
    scene?.back(canvas, sheet);
    void box(Rect box, double round, Color color) => canvas.drawRRect(
      RRect.fromRectXY(box, round, round),
      Paint()..color = color,
    );
    if (!wide && !market) box(hero, 20, fgBright.withValues(alpha: .09));
    for (final (line, light) in words) {
      box(line, 6, fgBright.withValues(alpha: light));
    }
    for (final card in cards) {
      box(card, 12, fgBright.withValues(alpha: .17));
    }
    for (final mark in marks) {
      if (market && hero.overlaps(mark)) continue;
      box(mark, 8, look?.accent ?? shu);
    }
    if (!wide) box(const Rect.fromLTWH(40, 802, 332, 64), 16, bg);
    if (lying != null && lying.lies) {
      for (final (i, card) in [if (!wide) hero, ...cards].indexed) {
        final round = !wide && i == 0 ? 20.0 : 12.0;
        canvas
          ..save()
          ..translate(card.left, card.top);
        lying.lie(canvas, TopEdge(card.width, round), 16, i);
        canvas.restore();
      }
    }
    falling?.move(canvas, sheet, 3, 1);
  }

  void _message(Canvas canvas, RulerMessage message) {
    canvas
      ..drawRect(page, Paint()..color = bgDeep.withValues(alpha: .88))
      ..drawRRect(
        RRect.fromRectXY(page, round, round),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..color = sealGold.withValues(alpha: .5),
      );
    final box = Rect.fromCenter(
      center: page.center,
      width: size.width * .8,
      height: size.height * .6,
    );
    if (message.drawing case final drawing?) {
      paintGoldInk(
        canvas,
        inkIn(box, drawing, thickest: box.shortestSide * .15),
        seconds: FireClock.calm,
      );
    } else {
      GoldWords(
          message.text,
          box,
          style: display,
          smallest: 14,
          largest: box.shortestSide * .3,
        )
        ..paint(canvas, seconds: FireClock.calm)
        ..dispose();
    }
  }

  void _asked(Canvas canvas, List<Answer> answers) {
    canvas.drawRRect(_frame, Paint()..color = gateDeep);
    final room = hero.deflate(hero.width * .04);
    final across = room.width / answers.length;
    final width = math.min(across * .92, room.height * .68);
    for (final (i, answer) in answers.indexed) {
      paintGate(
        canvas,
        Rect.fromCenter(
          center: Offset(room.left + across * (i + .5), room.center.dy),
          width: width,
          height: width / .75,
        ),
        answer.kanji,
        lit: 1,
      );
    }
    _gold(canvas);
  }

  /// The street at the top of Home. A phone's has two of the stalls on it.
  void _market(Canvas canvas, Set<Stall> stalls) {
    final rope = LanternRope.heightOf(size.width);
    canvas
      ..save()
      ..translate(0, 72);
    LanternRope.paint(canvas, Size(size.width, rope));
    canvas.restore();
    final shown = [
      for (final stall in Stall.values)
        if (stalls.contains(stall)) stall,
    ].take(wide ? 4 : 2).toList();
    final front = wide ? size.width * .16 : 176.0;
    final left = wide
        ? hero.right - 38 - front * shown.length
        : hero.center.dx - front * shown.length / 2;
    final goods = Covers();
    for (final (i, stall) in shown.indexed) {
      canvas
        ..save()
        ..translate(left + front * i, 72 + rope + 8);
      canvas
        ..save()
        ..translate(8, 20);
      final box = Size(front - 16, (front - 16) * 142 / 166);
      StallGoods(stall, goods, const []).paint(canvas, box);
      canvas
        ..translate(0, box.height)
        ..drawRect(
          Offset.zero & Size(box.width, front * .28),
          Paint()..color = MarketColors.wood,
        )
        ..drawRect(
          Rect.fromLTWH(12, front * .08, box.width * .5, 14),
          Paint()..color = MarketColors.words.withValues(alpha: .6),
        )
        ..restore();
      const Awning().paint(canvas, Size(front, front * 54 / 182));
      canvas.restore();
    }
    goods.dispose();
  }

  /// Every sky while most of it is lit.
  void _fireworks(Canvas canvas) {
    canvas.drawRect(
      page,
      Paint()..color = MarketColors.fireSky.withValues(alpha: .94),
    );
    paintFireworks(canvas, size, fireworkShow(index), 34.2);
    canvas.drawRRect(
      RRect.fromRectXY(page, round, round),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..color = sealGold.withValues(alpha: .5),
    );
  }

  RRect get _frame => RRect.fromRectXY(hero, wide ? 0 : 20, wide ? 0 : 20);

  void _gold(Canvas canvas) => canvas.drawRRect(
    _frame.deflate(3),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..color = sealGold,
  );

  void _summoned(Canvas canvas, ui.Image? picture) {
    if (picture != null) {
      canvas
        ..save()
        ..clipRRect(_frame);
      paintImage(
        canvas: canvas,
        rect: hero,
        image: picture,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
      canvas.restore();
    }
    _gold(canvas);
  }
}

/// A window's place in its row around the world, and [luck] to be like no
/// other.
typedef _Window = ({double at, _Device device, double width, double luck});

/// The inside of a round wall of windows: far and small behind the ring,
/// near and big at the sides.
class _Wall extends CustomPainter {
  _Wall(this.state) : super(repaint: state.widget.way);
  final _WorldWindowsState state;

  static const _high = .42, _gap = .075, _behind = .55, _rows = 4;

  static final _around = [
    for (var row = -_rows; row <= _rows; row++)
      () {
        var length = 0.0;
        final windows = <_Window>[];
        for (var i = 0; i < 30; i++) {
          final device = _Device.inTurn[(i * 5 + row * 7 + 91) % 13];
          final width = _high * device.size.aspectRatio;
          windows.add((
            at: length + width / 2,
            device: device,
            width: width,
            luck: (i + row * 31) * 37 % 17 / 17,
          ));
          length += width + _gap;
        }
        return (row: row, windows: windows, length: length);
      }(),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = WindowTimes.at(state.widget.way);
    if (t == 0 || t >= WindowTimes.end) return;
    final page = Offset.zero & size;
    final wide = size.width >= 900;
    final middle = state.middle;
    final near = wide
        ? 620.0 * math.max(size.width / 1280, size.height / 800)
        : 255.0 * math.max(size.width / 412, size.height / 892);
    final far = size.bottomRight(Offset.zero).distance / 2;

    final seen = <(double, VoidCallback)>[];
    for (final (:row, :windows, :length) in _around) {
      final high = row * (_high + _gap);
      final drift = t * (row.isOdd ? .02 : -.02) + row * 1.37 + 7;
      for (final window in windows) {
        final way = (window.at + drift) % length - length / 2;
        if (way.abs() > 1.75) continue;
        final deep = _behind + math.cos(way), scale = near / deep;
        final box = Rect.fromCenter(
          center: Offset.zero,
          width: window.width * scale,
          height: _high * scale,
        );
        final place = middle + Offset(math.sin(way), high) * scale;
        if (!page.overlaps(
          Rect.fromCircle(center: place, radius: box.longestSide),
        )) {
          continue;
        }
        seen.add((
          deep,
          () => _window(
            canvas,
            window,
            box,
            place,
            t: t,
            // The way a flat window leans in the round wall.
            lean: high * math.sin(way) / (1 + _behind * math.cos(way)),
            late: way.abs() * .28 + window.luck * .35,
            far: (place - middle).distance / far,
            height: size.height,
          ),
        ));
      }
    }
    seen.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, draw) in seen) {
      draw();
    }
    _wave(canvas, middle, far, t);
    _shades(canvas, page, middle, near, t);
  }

  void _window(
    Canvas canvas,
    _Window window,
    Rect box,
    Offset place, {
    required double t,
    required double lean,
    required double late,
    required double far,
    required double height,
  }) {
    final risen = _part(
      t,
      WindowTimes.rise + late,
      WindowTimes.rise + late + .7,
    );
    final fell = _ease(
      _part(
        t,
        WindowTimes.fall + window.luck * .3,
        WindowTimes.fall + .6 + window.luck * .3,
      ),
    );
    if (risen == 0 || fell == 1) return;
    final hit = WindowTimes.sweep + far * 1.25;
    final turned = _part(t, hit, hit + .42), changed = turned > .5;
    final turning = turned > 0 && turned < 1;
    final glow = math.max(
      1 - risen,
      turning ? 1.0 : (turned == 1 ? 1 - _part(t, hit + .42, hit + 1.1) : 0.0),
    );
    final light = math.min(1.0, risen * 1.6) * (1 - fell);
    final wide = turning
        ? math.max(.03, math.cos(turned * math.pi).abs())
        : 1.0;
    final down =
        (1 - KageMotion.enter.transform(risen)) * height * .55 +
        fell * height * .5;
    canvas
      ..save()
      ..transform(
        Float64List.fromList([
          wide, lean * wide, 0, 0, //
          0, 1, 0, 0, //
          0, 0, 1, 0, //
          place.dx, place.dy + down, 0, 1, //
        ]),
      );
    final face = state.face(window.device, changed: changed);
    canvas.drawImageRect(
      face,
      Offset.zero & Size(face.width * 1.0, face.height * 1.0),
      box,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = fgBright.withValues(alpha: light * (changed ? 1 : .72)),
    );
    if (glow > .02) {
      final round = window.device.round / window.device.size.width * box.width;
      final edge = RRect.fromRectXY(box, round, round);
      for (final (width, color, strength) in [
        (11.0, sealEmber, .16),
        (6.0, sealEmber, .3),
        (2.4, sealGold, 1.0),
      ]) {
        canvas.drawRRect(
          edge,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..color = color.withValues(alpha: strength * glow * light),
        );
      }
    }
    canvas.restore();
  }

  /// The ring of gold that changes what it touches.
  void _wave(Canvas canvas, Offset middle, double far, double t) {
    final way = _part(t, WindowTimes.sweep, WindowTimes.sweep + 1.5);
    if (way == 0 || way == 1) return;
    final box = Rect.fromCircle(
      center: middle,
      radius: (t - WindowTimes.sweep) / 1.25 * far,
    );
    final width = (1 - way) * 14 + 1.5, light = (1 - way) * .9;
    canvas
      ..drawOval(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * 2.5
          ..color = sealEmber.withValues(alpha: .4 * light)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      )
      ..drawOval(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = fgBright.withValues(alpha: light)
          ..shader = MoltenGold.shader(box, seconds: t, grain: 90),
      );
  }

  /// Night around the ring and behind the words of the page.
  void _shades(Canvas canvas, Rect page, Offset middle, double near, double t) {
    var dark = WindowTimes.up(t);
    Color night(double strength) => bgDeep.withValues(alpha: strength * dark);
    void shade(Rect box, Gradient gradient) =>
        canvas.drawRect(box, Paint()..shader = gradient.createShader(box));
    shade(
      Rect.fromCircle(center: middle, radius: near * .76),
      RadialGradient(
        colors: [night(.8), night(.58), night(0)],
        stops: const [0, .5, 1],
      ),
    );
    dark = WindowTimes.night(t);
    shade(
      Rect.fromLTWH(0, 0, page.width, 150),
      LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [night(.95), night(.7), night(0)],
        stops: const [0, .6, 1],
      ),
    );
    shade(
      Rect.fromLTRB(0, page.height * .57, page.width, page.height),
      LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [night(0), night(.88), night(1)],
        stops: [0, page.width >= 900 ? .6 : .42, 1],
      ),
    );
  }

  @override
  bool shouldRepaint(_Wall old) => true;
}

/// Night behind words that windows pass.
class WindowShade extends StatelessWidget {
  const WindowShade({super.key, required this.way, required this.child});
  final Animation<double> way;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _Shade(way), child: child);
}

class _Shade extends CustomPainter {
  const _Shade(this.way) : super(repaint: way);
  final Animation<double> way;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = WindowTimes.night(WindowTimes.at(way));
    if (dark == 0) return;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width * .75 / 100, size.height * 1.3 / 100)
      ..drawCircle(
        Offset.zero,
        100,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            100,
            [
              for (final strength in const [.9, .7, 0.0])
                bgDeep.withValues(alpha: strength * dark),
            ],
            const [0, .5, 1],
          ),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Shade old) => old.way != way;
}

/// The cover of what was summoned, on its way from the ruler's hand into the
/// ring.
class SummonedCover extends StatelessWidget {
  const SummonedCover({
    super.key,
    required this.way,
    required this.decree,
    required this.around,
  });
  final Animation<double> way;
  final Decree? decree;
  final GlobalKey around;

  @override
  Widget build(BuildContext context) {
    final poster = decree?.summoned?.poster ?? '';
    if (poster.isEmpty) return const SizedBox.expand();
    final page = MediaQuery.sizeOf(context), wide = page.width >= 900;
    final high = math.min(wide ? 300.0 : 210.0, page.height * .4);
    final size = Size(high * .7, high);
    final cover = Container(
      width: size.width,
      height: size.height,
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: sealGold, width: 4),
      ),
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(color: sealEmber.withValues(alpha: .5), blurRadius: 40),
        ],
      ),
      child: CoverImage(poster, width: size.width, height: size.height),
    );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: way,
          child: cover,
          builder: (context, cover) {
            final t = WindowTimes.at(way);
            final flown = _part(t, WindowTimes.cover, WindowTimes.sweep);
            final gone = _part(t, WindowTimes.sweep, WindowTimes.sweep + .35);
            final flies = flown > 0 && gone < 1;
            final to = flies
                ? _middle(around, context) - const Offset(0, 40)
                : Offset.zero;
            final at = Offset.lerp(
              Offset(page.width / 2, page.height * .82),
              to,
              KageMotion.enter.transform(flown),
            )!;
            return Stack(
              children: [
                Positioned(
                  left: at.dx - size.width / 2,
                  top: at.dy - size.height / 2,
                  child: Opacity(
                    opacity: flies ? 1 - gone : 0,
                    child: Transform.scale(
                      scale: .5 + .5 * math.sin(flown * math.pi / 1.6),
                      child: cover,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
