import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/wall_pictures.dart';
import '../data/wall_plan.dart';
import 'gold_fire.dart';
import 'tokens.dart';

/// Everything that decides what one wallpaper looks like.
class WallScene {
  WallScene({
    required this.look,
    required this.home,
    required this.turn,
    List<WallShow> done = const [],
  }) : needed = switch (look) {
         _ when turn.shows.isEmpty => const [],
         WallLook.none => const [],
         WallLook.poster || WallLook.kanji => [turn.shows.first],
         WallLook.shelf => [turn.shows.first, ...done.take(2)],
         // Fewer than four are filled up with what was finished last.
         WallLook.gold => [...turn.shows, ...done].take(4).toList(),
       };
  final WallLook look;

  /// The home screen's is darker and has no words, as the apps lie on it.
  final bool home;
  final WallTurn turn;

  /// The shows in the picture, the leading one first.
  final List<WallShow> needed;

  /// Whether the wide pictures of the shows are in it too.
  bool get wide =>
      look == WallLook.gold && needed.length > 1 && needed.length < 4;
}

/// Paints [scene] and gives its pixels, four bytes each.
Future<Uint8List> paintWallpaper(
  WallScene scene,
  Map<String, WallImages> images,
  Size size,
) async {
  final recorder = ui.PictureRecorder();
  drawWallpaper(Canvas(recorder), size, scene, images);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  picture.dispose();
  final data = await image.toByteData();
  image.dispose();
  return data!.buffer.asUint8List();
}

/// A wallpaper in the app, as small as it is asked to be.
class WallpaperPainter extends CustomPainter {
  const WallpaperPainter(this.scene, this.images);
  final WallScene scene;
  final Map<String, WallImages> images;
  @override
  void paint(Canvas canvas, Size size) =>
      drawWallpaper(canvas, size, scene, images);
  @override
  bool shouldRepaint(WallpaperPainter old) =>
      old.scene != scene || old.images != images;
}

/// Draws [scene] over the whole of [size].
void drawWallpaper(
  Canvas canvas,
  Size size,
  WallScene scene,
  Map<String, WallImages> images,
) {
  // Drawn for a phone of 412 by 915. Taller ones get more room, wider ones
  // more on both sides.
  final unit = math.min(size.width / 412, size.height / 915);
  canvas
    ..save()
    ..clipRect(Offset.zero & size)
    ..scale(unit);
  _Wall(canvas, size / unit, scene, images).draw();
  canvas.restore();
}

class _Wall {
  _Wall(this.canvas, this.size, this.scene, this.images);
  final Canvas canvas;
  final Size size;
  final WallScene scene;
  final Map<String, WallImages> images;

  double get w => size.width;
  double get h => size.height;
  bool get home => scene.home;
  Rect get all => Offset.zero & size;

  /// Where a height of the drawing lies on this screen.
  double y(double of915) => of915 * h / 915;

  WallShow get lead => scene.needed.first;
  WallImages of(WallShow show) => images[show.key] ?? const WallImages();

  static Color _dark(Color? tone, double value) {
    if (tone == null) return WallColors.room;
    final c = HSVColor.fromColor(tone);
    return c
        .withSaturation(c.saturation.clamp(.35, .75))
        .withValue(value)
        .toColor();
  }

  void draw() {
    canvas.drawRect(all, Paint()..color = WallColors.night);
    if (scene.needed.isEmpty) return _empty();
    switch (scene.look) {
      case WallLook.poster:
        _poster();
      case WallLook.kanji:
        _kanji();
      case WallLook.shelf:
        _shelf();
      case WallLook.gold:
        _gold();
      case WallLook.none:
        break;
    }
  }

  // Tools.

  void _down(Rect box, List<Color> colors, List<double> stops) =>
      canvas.drawRect(
        box,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
            stops: stops,
          ).createShader(box),
      );

  /// Darkens the top for the clock and the bottom for the words.
  void _shade(double top, double bottom) {
    const c = WallColors.shade;
    _down(
      all,
      [
        c.withValues(alpha: top),
        c.withValues(alpha: top * .55),
        c.withValues(alpha: 0),
        c.withValues(alpha: 0),
        c.withValues(alpha: bottom),
        c.withValues(alpha: bottom),
      ],
      const [0, .22, .38, .62, .88, 1],
    );
  }

  /// [image] over all of [box]. What doesn't fit is cut off on both sides, and
  /// [top] of it above. [zoom] cuts off more all around.
  void _cover(ui.Image image, Rect box, {double top = .5, double zoom = 1}) {
    final iw = image.width.toDouble(), ih = image.height.toDouble();
    final scale = math.max(box.width / iw, box.height / ih) * zoom;
    final sw = box.width / scale, sh = box.height / scale;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH((iw - sw) / 2, (ih - sh) * top, sw, sh),
      box,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  static ColorFilter _brightness(double by) => ColorFilter.matrix([
    by, 0, 0, 0, 0, //
    0, by, 0, 0, 0, //
    0, 0, by, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  /// Draws [paint]ed things that fade by [mask] from the top down.
  void _faded(List<Color> mask, List<double> stops, VoidCallback draw) {
    canvas.saveLayer(all, Paint());
    draw();
    canvas.drawRect(
      all,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: mask,
          stops: stops,
        ).createShader(all),
    );
    canvas.restore();
  }

  static TextPainter _text(
    InlineSpan text, {
    required double width,
    int lines = 1,
  }) => TextPainter(
    text: text,
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
    maxLines: lines,
    ellipsis: '…',
  )..layout(minWidth: width, maxWidth: width);

  /// The title, and what comes next with its time. A long title grows up, so
  /// that the line under it always starts at [top] + 27.
  void _words(double top) {
    final (what, time) = scene.turn.words();
    const shadow = [
      Shadow(offset: Offset(0, 1), blurRadius: 8, color: WallColors.shade),
    ];
    final width = math.min(w - 56, 420.0), left = (w - width) / 2;
    final title = _text(
      TextSpan(
        text: lead.title,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontFamilyFallback: ['NotoSansJP'],
          fontSize: 19,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: WallColors.title,
          shadows: shadow,
        ),
      ),
      width: width,
      lines: 2,
    );
    title.paint(canvas, Offset(left, top + 25 - title.height));
    title.dispose();
    if (what.isEmpty) return;
    const style = TextStyle(
      fontFamily: 'Inter',
      fontFamilyFallback: ['NotoSansJP'],
      fontSize: 15.5,
      height: 1.4,
      fontWeight: FontWeight.w500,
      color: WallColors.words,
      shadows: shadow,
    );
    final line = _text(
      TextSpan(
        text: what,
        style: style,
        children: [
          if (time.isNotEmpty)
            TextSpan(
              text: '   $time',
              style: style.copyWith(color: WallColors.time),
            ),
        ],
      ),
      width: width,
    );
    line.paint(canvas, Offset(left, top + 27));
    line.dispose();
  }

  Shader _molten(Rect box, double grain) =>
      MoltenGold.shader(box, seconds: 7, grain: grain);

  /// A kanji [side] wide around [middle], standing where its square is and
  /// not where the font's lines are.
  void _letter(
    String kanji,
    Offset middle,
    double side,
    Paint paint, {
    String font = 'NotoSerifJPTitles',
  }) {
    final text = TextPainter(
      text: TextSpan(
        text: kanji,
        style: TextStyle(
          fontFamily: font,
          fontFamilyFallback: const ['NotoSerifJP', 'NotoSansJP'],
          fontWeight: FontWeight.w900,
          fontSize: side,
          foreground: paint,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final base = text.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    text.paint(canvas, middle + Offset(-text.width / 2, side * .38 - base));
    text.dispose();
  }

  // The looks.

  /// Nothing is being watched: our own kanji in gold.
  void _empty() {
    final middle = Offset(w / 2, y(505));
    final box = Rect.fromCenter(center: middle, width: 220, height: 220);
    _letter(
      '任',
      middle,
      200,
      Paint()
        ..shader = _molten(box, 60)
        ..colorFilter = home ? _brightness(.7) : null,
    );
  }

  void _poster() {
    final image = of(lead).poster ?? of(lead).wide;
    if (image == null) return _empty();
    final box = Rect.fromLTRB(0, y(70), w, h);
    canvas.saveLayer(
      all,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 26,
          sigmaY: 26,
          tileMode: TileMode.clamp,
        )
        ..colorFilter = _brightness(.75),
    );
    _cover(image, all.inflate(50));
    canvas.restore();
    final from = box.top / h;
    _faded(
      const [Colors.transparent, WallColors.black, WallColors.black],
      [from, from + 130 / h, 1],
      () => _cover(image, box),
    );
    _shade(home ? .45 : .6, home ? .55 : .86);
    if (home) return;
    _words(y(750));
    final bar = Rect.fromLTWH((w - 160) / 2, y(750) + 68, 160, 3);
    const round = Radius.circular(KageRadius.full);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bar, round),
      Paint()..color = WallColors.title.withValues(alpha: .25),
    );
    if (lead.progress <= 0) return;
    final full = Rect.fromLTWH(
      bar.left,
      bar.top,
      math.max(bar.height, bar.width * lead.progress),
      bar.height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(full, round),
      Paint()..shader = _molten(full, 24),
    );
  }

  void _kanji() {
    const reach = 1.2;
    final pictures = of(lead);
    canvas.drawRect(
      all,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, .2),
          radius: reach,
          colors: [
            Color.lerp(WallColors.night, _dark(pictures.tone, .3), .5)!,
            WallColors.night,
          ],
          stops: const [0, .75],
        ).createShader(all),
    );
    final image = pictures.poster ?? pictures.wide;
    if (image == null) return _empty();
    final middle = Offset(w / 2, y(470)), side = home ? 350.0 : 382.0;
    final box = Rect.fromCenter(center: middle, width: side, height: side);
    canvas.saveLayer(
      box.inflate(20),
      Paint()..colorFilter = _brightness(home ? .62 : 1.12),
    );
    _letter(lead.kanji, middle, side, Paint());
    canvas.saveLayer(null, Paint()..blendMode = BlendMode.srcIn);
    _cover(image, box.inflate(side * .06), top: .35);
    canvas
      ..restore()
      ..restore();
    if (!home) _words(y(752));
  }

  void _shelf() {
    final floor = y(home ? 640 : 700), tall = home ? 310.0 : 352.0;
    final cover = tall * .68 - (home ? 14 : 0), spine = home ? 34.0 : 42.0;
    final tone = of(lead).tone;
    canvas.drawRect(
      all,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(.16, floor / h * 2 - 1 - .28),
          radius: .9,
          colors: [
            Color.lerp(WallColors.room, _dark(tone, .85), .26)!,
            WallColors.roomDeep,
          ],
          stops: const [0, .85],
        ).createShader(all),
    );
    final thin = [
      for (final (i, show) in scene.needed.skip(1).indexed)
        (show, (home ? 35.0 : 39.0) + i * 5, tall * const [.86, .94][i]),
    ];
    final wide =
        thin.fold(.0, (sum, b) => sum + b.$2 + 3) +
        (thin.isEmpty ? 0 : 14) +
        spine +
        cover;
    var x = (w - wide) / 2;
    for (final (show, width, height) in thin) {
      _thinBook(show, Rect.fromLTWH(x, floor - height, width, height));
      x += width + 3;
    }
    if (thin.isNotEmpty) x += 14;
    final book = Rect.fromLTWH(x, floor - tall, spine + cover, tall);
    canvas.drawRect(
      book.shift(const Offset(12, 0)),
      Paint()
        ..color = WallColors.black.withValues(alpha: .7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndCorners(
          book,
          topLeft: const Radius.circular(KageRadius.spine),
          topRight: const Radius.circular(KageRadius.xs),
        ),
      );
    final back = Rect.fromLTWH(x, book.top, spine, tall);
    canvas.drawRect(
      back,
      Paint()
        ..shader = const LinearGradient(
          colors: WallColors.spine,
          stops: [0, .45, 1],
        ).createShader(back),
    );
    _letter(
      '任',
      Offset(back.center.dx, back.top + 14 + spine * .3),
      spine * .56,
      Paint()..color = shu,
      font: 'NotoSerifJP',
    );
    final front = Rect.fromLTWH(back.right, book.top, cover, tall);
    final image = of(lead).poster ?? of(lead).wide;
    if (image != null) _cover(image, front, top: .2);
    canvas
      ..drawRect(
        front,
        Paint()
          ..shader = LinearGradient(
            colors: [
              WallColors.black.withValues(alpha: .53),
              WallColors.black.withValues(alpha: 0),
            ],
            stops: const [0, .07],
          ).createShader(front),
      )
      ..restore();
    _down(
      Rect.fromLTWH(0, floor + 15, w, 80),
      [WallColors.black.withValues(alpha: .67), Colors.transparent],
      const [0, 1],
    );
    _down(Rect.fromLTWH(0, floor, w, 15), WallColors.shelf, const [0, .25, 1]);
    if (home) {
      canvas.drawRect(
        all,
        Paint()..color = WallColors.roomDeep.withValues(alpha: .25),
      );
    } else {
      _words(y(757));
    }
  }

  /// A finished show, only its spine to be seen.
  void _thinBook(WallShow show, Rect box) {
    final tone = of(show).tone;
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndCorners(
          box,
          topLeft: const Radius.circular(KageRadius.spine),
          topRight: const Radius.circular(KageRadius.spine),
        ),
      )
      ..drawRect(box, Paint()..color = _dark(tone, .34))
      ..drawRect(
        box,
        Paint()
          ..shader = LinearGradient(
            colors: [
              WallColors.black.withValues(alpha: .45),
              WallColors.black.withValues(alpha: 0),
              WallColors.black.withValues(alpha: 0),
              WallColors.black.withValues(alpha: .53),
            ],
            stops: const [0, .25, .75, 1],
          ).createShader(box),
      );
    final step = home ? 14.5 : 17.0;
    final letters = spineWords(show.title, (box.height - 32) ~/ step);
    for (final (i, letter) in letters.characters.indexed) {
      final text = TextPainter(
        text: TextSpan(
          text: letter,
          style: TextStyle(
            fontFamily: 'RedHatMono',
            fontFamilyFallback: const ['Inter', 'NotoSansJP'],
            fontWeight: FontWeight.w700,
            fontSize: step / 1.25,
            height: 1,
            color: Color.lerp(WallColors.title, tone, .25),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        Offset(box.center.dx - text.width / 2, box.top + 16 + i * step),
      );
      text.dispose();
    }
    canvas.restore();
  }

  void _gold() {
    final four = scene.needed;
    final seed =
        scene.turn.seed * 7 +
        four.expand((s) => s.key.codeUnits).fold<int>(11, (a, b) => a + b);
    final random = math.Random(seed);
    final sx = w / 412, sy = h / 915;
    final centre = Offset(
      (214 + (random.nextDouble() - .5) * 26) * sx,
      (505 + (random.nextDouble() - .5) * 56) * sy,
    );
    final ends = [
      Offset(250 * sx, 0),
      Offset(w, 420 * sy),
      Offset(180 * sx, h),
      Offset(0, 575 * sy),
    ];
    final cracks = [for (final e in ends) _jag(random, centre, e, 9, 17)];
    final corners = [Offset(w, 0), Offset(w, h), Offset(0, h), Offset.zero];
    for (var i = 0; i < 4; i++) {
      final a = cracks[i], b = cracks[(i + 1) % 4];
      final shard = Path()..addPolygon([...a, corners[i], ...b.reversed], true);
      final show = four[i % four.length], pictures = of(show);
      final again = i >= four.length && four.length > 1;
      // Its wide picture where a show comes a second time.
      final image = again
          ? pictures.wide ?? pictures.poster
          : pictures.poster ?? pictures.wide;
      if (image == null) continue;
      // One show alone is one picture that broke.
      var box = four.length == 1
          ? all
          : shard.getBounds().inflate(4).intersect(all);
      // Under the clock it is black, so what is above needs no picture.
      if (box.top < y(80)) {
        box = Rect.fromLTRB(box.left, y(80), box.right, box.bottom);
      }
      canvas
        ..save()
        ..clipPath(shard);
      // Closer in, as names stand at the edges of posters.
      _cover(image, box, top: .35, zoom: again ? 1 : 1.2);
      canvas.restore();
    }
    const night = WallColors.night;
    _down(
      all,
      [night, night, night.withValues(alpha: .69), night.withValues(alpha: 0)],
      const [0, .094, .186, .36],
    );
    _shade(.1, home ? .6 : .5);
    if (home) {
      canvas.drawRect(all, Paint()..color = night.withValues(alpha: .31));
    } else {
      _down(
        Rect.fromLTRB(0, h - y(290), w, h),
        [night.withValues(alpha: 0), night.withValues(alpha: .91), night],
        const [0, .48, 1],
      );
    }
    // Each by itself: laid over each other in one path they leave holes.
    final gold = <Path>[];
    for (final crack in cracks) {
      gold.add(_vein(random, crack, 4.6));
    }
    for (final (i, crack) in cracks.indexed) {
      for (final (z, k) in const [3, 6].indexed) {
        final way = crack[k + 1] - crack[k - 1];
        final angle = way.direction + (z == 0 ? 1 : -1) * (.8 + .1 * i);
        final length = 38.0 + 17 * ((i + z) % 3);
        gold.add(
          _vein(
            random,
            _jag(
              random,
              crack[k],
              crack[k] + Offset.fromDirection(angle, length),
              4,
              5,
            ),
            1.5,
          ),
        );
      }
    }
    // Where they meet, a drop.
    gold.add(
      Path()..addPolygon([
        for (final (dx, dy) in const [
          (-8.0, -3.0), (-1.0, -11.0), (9.0, -7.0), (13.0, 2.0), //
          (5.0, 10.0), (-6.0, 7.0),
        ])
          centre + Offset(dx, dy),
      ], true),
    );
    final dim = WallColors.black.withValues(alpha: .33);
    _faded(
      [
        Colors.transparent,
        dim,
        dim,
        WallColors.black,
        WallColors.black,
        home ? WallColors.black : Colors.transparent,
      ],
      const [.033, .131, .219, .317, .716, .803],
      () {
        for (final paint in [
          Paint()
            ..color = WallColors.glow.withValues(alpha: .55)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
          Paint()
            ..color = WallColors.crack
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4,
          Paint()
            ..shader = _molten(all, 46)
            ..colorFilter = home ? _brightness(.85) : null,
        ]) {
          for (final path in gold) {
            canvas.drawPath(path, paint);
          }
        }
      },
    );
    if (!home) _words(y(770));
  }

  /// The way of a crack from [a] to [b], in [steps] uneven bits.
  static List<Offset> _jag(
    math.Random random,
    Offset a,
    Offset b,
    int steps,
    double wild,
  ) {
    final way = b - a;
    final across = Offset(-way.dy, way.dx) / way.distance;
    return [
      a,
      for (var i = 1; i < steps; i++)
        a +
            way * ((i + (random.nextDouble() - .5) * .5) / steps) +
            across * ((random.nextDouble() - .5) * 2 * wild),
      b,
    ];
  }

  /// Gold along [line], here thicker and there thinner.
  static Path _vein(math.Random random, List<Offset> line, double width) {
    final left = <Offset>[], right = <Offset>[];
    for (final (i, point) in line.indexed) {
      final way =
          line[math.min(line.length - 1, i + 1)] - line[math.max(0, i - 1)];
      final across = Offset(-way.dy, way.dx) / math.max(way.distance, 1);
      final k = width * (.45 + random.nextDouble() * .75);
      left.add(point + across * k);
      right.add(point - across * (k * .9));
    }
    return Path()..addPolygon([...left, ...right.reversed], true);
  }
}

/// As many words of [title] as [room] letters hold, for the spine of a book.
String spineWords(String title, int room) {
  final words = title.toUpperCase().split(RegExp(r'\s+'));
  var out = '';
  for (final word in words) {
    final next = out.isEmpty ? word : '$out $word';
    if (next.characters.length > room) break;
    out = next;
  }
  out = out.replaceFirst(RegExp(r'[\s:;,–-]+$'), '');
  return out.isEmpty
      ? title.toUpperCase().characters.take(room).toString()
      : out;
}
