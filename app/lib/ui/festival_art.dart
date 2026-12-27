// What the night market is drawn with: its lanterns, stalls, fish, slips of
// paper and masks.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../data/festival.dart';
import '../data/picture_cache.dart';
import 'components.dart';
import 'look_scenes.dart' show drawKanji;

/// A shape written like an SVG path out of M, L, Q, C and Z.
Path _shape(String data) {
  final path = Path();
  for (final step in RegExp('([MLQCZ])([^MLQCZ]*)').allMatches(data)) {
    final n = [
      for (final number in RegExp(r'-?\d+(\.\d+)?').allMatches(step[2]!))
        double.parse(number[0]!),
    ];
    switch (step[1]) {
      case 'M':
        path.moveTo(n[0], n[1]);
      case 'L':
        for (var i = 0; i < n.length; i += 2) {
          path.lineTo(n[i], n[i + 1]);
        }
      case 'Q':
        for (var i = 0; i < n.length; i += 4) {
          path.quadraticBezierTo(n[i], n[i + 1], n[i + 2], n[i + 3]);
        }
      case 'C':
        for (var i = 0; i < n.length; i += 6) {
          path.cubicTo(n[i], n[i + 1], n[i + 2], n[i + 3], n[i + 4], n[i + 5]);
        }
      case 'Z':
        path.close();
    }
  }
  return path;
}

/// Covers as pictures to draw with. It tells when another one is there.
class Covers extends ChangeNotifier {
  final _pictures = <String, ImageInfo>{};
  final _streams = <String, (ImageStream, ImageStreamListener)>{};

  ui.Image? operator [](String url) => _pictures[url]?.image;

  void load(BuildContext context, Iterable<String> urls) {
    for (final url in urls) {
      if (url.isEmpty || _streams.containsKey(url)) continue;
      final listener = ImageStreamListener((image, _) {
        _pictures.remove(url)?.dispose();
        _pictures[url] = image;
        notifyListeners();
      }, onError: (_, _) {});
      final stream = ResizeImage.resizeIfNeeded(
        320,
        null,
        ImageSources.of(context, url) ??
            CachedNetworkImageProvider(url, cacheManager: pictures),
      ).resolve(createLocalImageConfiguration(context));
      _streams[url] = (stream, listener);
      stream.addListener(listener);
    }
  }

  @override
  void dispose() {
    for (final (stream, listener) in _streams.values) {
      stream.removeListener(listener);
    }
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    super.dispose();
  }
}

final _lantern = _shape(
  'M28 9 C4 22 0 44 0 61 C0 78 4 100 28 113 L72 113 '
  'C96 100 100 78 100 61 C100 44 96 22 72 9 Z',
);

/// A red paper lantern that hangs from [top] and is [width] wide.
void paintLantern(Canvas canvas, Offset top, double width, String kanji) {
  canvas
    ..save()
    ..translate(top.dx - width / 2, top.dy)
    ..scale(width / 100);
  const middle = Offset(50, 63);
  canvas
    ..drawCircle(
      middle,
      118,
      Paint()
        ..shader = ui.Gradient.radial(
          middle,
          118,
          [
            MarketColors.lanternLight.withValues(alpha: .5),
            MarketColors.lanternLight.withValues(alpha: .16),
            MarketColors.lanternLight.withValues(alpha: 0),
          ],
          const [.3, .6, 1],
        ),
    )
    ..drawPath(
      _lantern,
      Paint()
        ..shader = ui.Gradient.radial(middle, 68, MarketColors.lantern, const [
          0,
          .55,
          1,
        ]),
    );
  final rib = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4
    ..color = MarketColors.lanternRib.withValues(alpha: .55);
  for (final (i, y) in const [
    20.0,
    34.0,
    48.0,
    62.0,
    76.0,
    90.0,
    103.0,
  ].indexed) {
    final side = const [14.0, 5.0, 1.0, 0.0, 1.0, 6.0, 15.0][i];
    canvas.drawPath(
      Path()
        ..moveTo(side, y)
        ..quadraticBezierTo(50, y + 5, 100 - side, y),
      rib,
    );
  }
  final cap = Paint()..color = MarketColors.lacquer;
  for (final y in const [0.0, 113.0]) {
    canvas.drawRRect(RRect.fromRectXY(Rect.fromLTWH(30, y, 40, 9), 2, 2), cap);
  }
  if (kanji.isNotEmpty) {
    drawKanji(canvas, kanji, middle, 50, MarketColors.ink);
  }
  canvas.restore();
}

/// Lanterns on two ropes across the street, five from pole to pole.
class LanternRope extends StatelessWidget {
  const LanternRope({super.key});

  /// Where they hang, how wide they are and what they say, on a street 412
  /// wide.
  static const _lanterns = [
    (41.0, 16.0, 58.0, '祭'),
    (114.0, 36.0, 44.0, ''),
    (191.0, 46.0, 62.0, '夜'),
    (270.0, 40.0, 44.0, ''),
    (355.0, 18.0, 58.0, '市'),
  ];

  static double _spans(double width) =>
      math.max(1, (width / (412 * 1.15)).roundToDouble());

  /// How high it is over a street of this [width].
  static double heightOf(double width) =>
      132 * (width / _spans(width) / 412).clamp(.8, 1.5);

  static void paint(Canvas canvas, Size size) =>
      const _RopePainter().paint(canvas, size);

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox.expand(child: CustomPaint(painter: _RopePainter())),
    ),
  );
}

class _RopePainter extends CustomPainter {
  const _RopePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final spans = LanternRope._spans(size.width);
    final span = size.width / spans, unit = span / 412;
    final rope = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = MarketColors.rope;
    for (var i = 0; i < spans; i++) {
      final left = i * span;
      for (final (y, sag) in const [(12.0, 34.0), (56.0, 26.0)]) {
        canvas.drawPath(
          Path()
            ..moveTo(left, y * unit)
            ..quadraticBezierTo(
              left + span / 2,
              (y + sag * 2) * unit,
              left + span,
              y * unit,
            ),
          rope,
        );
      }
      for (final (x, y, width, kanji) in LanternRope._lanterns) {
        paintLantern(
          canvas,
          Offset(left + x * unit, y * unit),
          width * unit,
          kanji,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_RopePainter old) => false;
}

final _tail = _shape(
      'M-42 0 C-66 -8 -80 -40 -105 -34 C-88 -10 -90 4 -110 23 '
      'C-82 32 -66 10 -42 0 Z',
    ),
    _fins = _shape(
      'M16 -17 Q2 -44 -16 -41 Q-6 -25 -5 -17 Z '
      'M16 17 Q2 44 -16 41 Q-6 25 -5 17 Z',
    ),
    _body = _shape(
      'M52 0 C44 -26 -12 -30 -46 -4 Q-50 0 -46 4 C-12 30 44 26 52 0 Z',
    );

/// A cover that swims: the picture is its body, tail and fins are glass in
/// its [color]. It is [long] from its nose to where the tail begins, looks
/// towards [turn], and its tail swings by [bend].
void paintFish(
  Canvas canvas,
  ui.Image? cover, {
  required Offset at,
  required double long,
  required double turn,
  required Color color,
  double bend = 0,
}) {
  canvas
    ..save()
    ..translate(at.dx, at.dy);
  // Its shadow on the ground of the pond.
  final shade = Offset(0, long * .12);
  canvas
    ..drawCircle(
      shade,
      long * .62,
      Paint()
        ..shader = ui.Gradient.radial(shade, long * .62, [
          bgDeep.withValues(alpha: .6),
          bgDeep.withValues(alpha: 0),
        ]),
    )
    ..rotate(turn)
    ..scale(long / 100)
    ..save()
    ..transform(
      // The tail leans over more the further out it is.
      Matrix4.skewY(-bend).storage,
    )
    ..drawPath(
      _tail,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(-45, 0),
          const Offset(-102, 0),
          [color, color.withValues(alpha: .14)],
        ),
    )
    ..restore()
    ..drawPath(_fins, Paint()..color = color.withValues(alpha: .67))
    ..save()
    ..clipPath(_body)
    ..drawRect(
      const Rect.fromLTRB(-60, -40, 60, 40),
      Paint()..color = Color.lerp(MarketColors.stallDark, color, .35)!,
    );
  if (cover != null) {
    canvas.rotate(math.pi / 2);
    final high = 61 * cover.height / cover.width;
    paintImage(
      canvas: canvas,
      rect: Rect.fromCenter(
        center: Offset.zero,
        width: 61,
        height: math.max(high, 102),
      ),
      image: cover,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
    );
    canvas.rotate(-math.pi / 2);
  }
  canvas
    ..drawRect(
      const Rect.fromLTRB(-60, -40, 60, 40),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, -25),
          const Offset(0, 25),
          [
            bgDeep.withValues(alpha: .6),
            bgDeepClear,
            bgDeepClear,
            bgDeep.withValues(alpha: .66),
          ],
          const [0, .3, .7, 1],
        ),
    )
    ..restore()
    ..drawPath(
      _body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = fgBright.withValues(alpha: .18),
    );
  for (final side in const [-1.0, 1.0]) {
    canvas
      ..drawCircle(
        Offset(36, side * 11.3),
        3.4,
        Paint()..color = MarketColors.lacquer,
      )
      ..drawCircle(
        Offset(37, side * 11.3 - .8),
        1.2,
        Paint()..color = fgBright,
      );
  }
  canvas.restore();
}

/// A slip of paper as wide as [box] with what it promises down its middle.
void paintSlip(Canvas canvas, Rect box, String kanji) {
  canvas
    ..drawRect(
      box.shift(Offset(0, box.width * .08)),
      Paint()
        ..color = bgDeep.withValues(alpha: .5)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, box.width * .1),
    )
    ..drawRect(box, Paint()..color = MarketColors.paper);
  final size = box.width * .72;
  for (final (i, sign) in kanji.split('').indexed) {
    drawKanji(
      canvas,
      sign,
      Offset(box.center.dx, box.top + box.width * (.62 + i * .82)),
      size,
      MarketColors.paperInk,
    );
  }
}

/// A piece of a mask: its shape in a box of 100, its colour, and how thick
/// its line is, or 0 for one that is filled.
typedef _Piece = (String shape, Color color, double line);

const Color _bone = MarketColors.mask,
    _red = MarketColors.maskRed,
    _deep = MarketColors.maskDeep,
    _gold = MarketColors.maskGold,
    _ink = MarketColors.ink;

/// The first piece is the face, with an edge around it.
const _masks = <Mask, List<_Piece>>{
  Mask.fox: [
    (
      'M8 4 L30 26 Q50 18 70 26 L92 4 L90 52 Q84 80 50 96 Q16 80 10 52 Z',
      _bone,
      0,
    ),
    ('M12 10 L27 27 L14 38 Z M88 10 L73 27 L86 38 Z', _red, 0),
    (
      'M22 52 Q32 44 42 55 Q30 60 22 52 Z M78 52 Q68 44 58 55 Q70 60 78 52 Z',
      _ink,
      0,
    ),
    ('M50 40 L50 24 M42 38 L38 26 M58 38 L62 26', _red, 4),
    ('M45 80 Q50 86 55 80 L50 75 Z', _ink, 0),
    ('M14 66 L32 70 M14 76 L32 75 M86 66 L68 70 M86 76 L68 75', _red, 2.6),
  ],
  Mask.cat: [
    (
      'M14 8 L36 23 Q50 19 64 23 L86 8 Q94 30 91 54 Q86 88 50 93 '
          'Q14 88 9 54 Q6 30 14 8 Z',
      _bone,
      0,
    ),
    ('M64 23 L86 8 Q94 30 91 48 Q72 46 64 23 Z', _gold, 0),
    ('M18 16 L31 25 L17 34 Z', _red, 0),
    ('M23 54 Q33 42 43 54 M57 54 Q67 42 77 54', _ink, 4.6),
    ('M44 63 L56 63 L50 70 Z', _red, 0),
    ('M50 70 Q44 79 36 74 M50 70 Q56 79 64 74', _ink, 3),
    ('M12 64 L28 66 M14 74 L28 73 M88 64 L72 66 M86 74 L72 73', _red, 2.6),
  ],
  Mask.rabbit: [
    (
      'M43 41 Q38 6 25 2 Q14 8 21 28 Q26 40 31 46 Q14 54 15 70 '
          'Q18 95 50 96 Q82 95 85 70 Q86 54 69 46 Q74 40 79 28 '
          'Q86 8 75 2 Q62 6 57 41 Q50 39 43 41 Z',
      _bone,
      0,
    ),
    (
      'M37 38 Q33 14 26 10 Q21 18 27 32 Q31 38 37 38 Z '
          'M63 38 Q67 14 74 10 Q79 18 73 32 Q69 38 63 38 Z',
      _red,
      0,
    ),
    (
      'M34 58 Q40 58 40 65 Q40 72 34 72 Q28 72 28 65 Q28 58 34 58 Z '
          'M66 58 Q72 58 72 65 Q72 72 66 72 Q60 72 60 65 Q60 58 66 58 Z',
      _ink,
      0,
    ),
    ('M46 76 L54 76 L50 81 Z', _red, 0),
    ('M50 81 L50 87 M50 87 Q45 91 41 88 M50 87 Q55 91 59 88', _ink, 2.8),
    ('M16 76 L28 78 M84 76 L72 78', _red, 2.6),
  ],
  Mask.oni: [
    (
      'M20 30 Q12 12 20 1 Q35 8 40 21 Q50 19 60 21 Q65 8 80 1 '
          'Q88 12 80 30 Q94 54 82 78 Q68 97 50 97 Q32 97 18 78 '
          'Q6 54 20 30 Z',
      _red,
      0,
    ),
    (
      'M20 30 Q12 12 20 1 Q35 8 40 21 Q28 23 20 30 Z '
          'M80 30 Q88 12 80 1 Q65 8 60 21 Q72 23 80 30 Z',
      _bone,
      0,
    ),
    ('M22 42 L44 52 M78 42 L56 52', _ink, 6.5),
    (
      'M24 53 Q34 50 43 58 Q32 64 24 53 Z M76 53 Q66 50 57 58 Q68 64 76 53 Z',
      _gold,
      0,
    ),
    ('M43 62 Q50 55 57 62 Q58 69 50 69 Q42 69 43 62 Z', _deep, 0),
    ('M26 74 Q50 68 74 74 Q70 89 50 90 Q30 89 26 74 Z', _ink, 0),
    ('M31 73 L36 85 L41 72 Z M69 73 L64 85 L59 72 Z', _bone, 0),
  ],
  Mask.tengu: [
    (
      'M20 26 Q50 12 80 26 Q92 50 81 76 Q67 96 50 96 Q33 96 19 76 '
          'Q8 50 20 26 Z',
      _red,
      0,
    ),
    ('M35 19 L50 1 L65 19 Q50 25 35 19 Z', _ink, 0),
    (
      'M16 44 Q28 28 45 42 Q30 40 16 52 Z M84 44 Q72 28 55 42 '
          'Q70 40 84 52 Z',
      _bone,
      0,
    ),
    ('M24 53 L42 53 M76 53 L58 53', _ink, 5),
    ('M22 76 Q36 66 50 77 Q64 66 78 76 Q64 90 50 85 Q36 90 22 76 Z', _bone, 0),
    ('M43 50 Q50 44 57 50 L64 84 Q60 94 51 90 Q46 87 46 80 Z', _deep, 0),
    ('M50 54 L56 82', _red, 4),
  ],
};

final _cut = <Mask, List<(Path, Color, double)>>{};

/// A mask that fills [box], which is about square.
void paintMask(Canvas canvas, Mask mask, Rect box) {
  final pieces = _cut[mask] ??= [
    for (final (shape, color, line) in _masks[mask]!)
      (_shape(shape), color, line),
  ];
  final size = box.shortestSide;
  canvas
    ..save()
    ..translate(box.center.dx - size / 2, box.center.dy - size / 2)
    ..scale(size / 100);
  // An edge, so that a red one is seen on a red book.
  canvas.drawPath(
    pieces.first.$1,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeJoin = StrokeJoin.round
      ..color = _ink,
  );
  for (final (path, color, line) in pieces) {
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = line == 0 ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = line
        ..strokeCap = StrokeCap.round,
    );
  }
  canvas.restore();
}

/// A mask on its own, for people to wear.
class MaskFace extends StatelessWidget {
  const MaskFace(this.mask, {super.key, required this.size});
  final Mask mask;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _MaskPainter(mask));
}

class _MaskPainter extends CustomPainter {
  const _MaskPainter(this.mask);
  final Mask mask;
  @override
  void paint(Canvas canvas, Size size) =>
      paintMask(canvas, mask, (Offset.zero & size).deflate(size.width * .03));
  @override
  bool shouldRepaint(_MaskPainter old) => old.mask != mask;
}

/// The ring that shows where a cork goes.
void paintSight(Canvas canvas, Offset at, double radius) => canvas
  ..drawCircle(
    at,
    radius,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * .5
      ..color = MarketColors.spark.withValues(alpha: .35)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * .35),
  )
  ..drawCircle(
    at,
    radius,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * .28
      ..color = MarketColors.sight,
  );

/// A cover in [box], or its plain back until it is there.
void paintCover(Canvas canvas, ui.Image? cover, Rect box, double round) {
  final shape = RRect.fromRectXY(box, round, round);
  canvas.drawRRect(shape, Paint()..color = MarketColors.lanternRib);
  if (cover == null) return;
  canvas
    ..save()
    ..clipRRect(shape);
  paintImage(
    canvas: canvas,
    rect: box,
    image: cover,
    fit: BoxFit.cover,
    filterQuality: FilterQuality.medium,
  );
  canvas.restore();
}

/// What lies in a stall, seen from the street.
class StallGoods extends CustomPainter {
  StallGoods(this.stall, this.covers, this.shows, {this.open = true})
    : super(repaint: covers);
  final Stall stall;
  final Covers covers;

  /// The covers it shows.
  final List<String> shows;

  /// Whether its shutter is up.
  final bool open;

  ui.Image? _cover(int i) =>
      shows.isEmpty ? null : covers[shows[i % shows.length]];

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size, middle = Offset(size.width / 2, 0);
    canvas
      ..save()
      ..clipRect(box)
      ..drawRect(
        box,
        Paint()
          ..shader = ui.Gradient.radial(
            size.center(Offset(0, -size.height * .1)),
            size.width * .62,
            [
              open
                  ? MarketColors.stallLight
                  : Color.lerp(
                      MarketColors.stallDark,
                      MarketColors.stallLight,
                      .15,
                    )!,
              MarketColors.stallDark,
            ],
          ),
      );
    if (!open) {
      _shutter(canvas, size);
      canvas.restore();
      return;
    }
    // Drawn for a stall 142 high.
    final unit = size.height / 142;
    canvas
      ..translate(middle.dx, 0)
      ..scale(unit);
    switch (stall) {
      case Stall.goldfish:
        const pond = Rect.fromLTWH(-76, 46, 152, 88);
        canvas
          ..drawOval(
            pond,
            Paint()
              ..shader = ui.Gradient.radial(
                pond.center,
                80,
                MarketColors.water,
                const [0, .6, 1],
              ),
          )
          ..drawOval(
            pond,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5
              ..color = MarketColors.maskDeep,
          );
        for (final (i, (x, y, turn)) in const [
          (-24.0, 78.0, .5),
          (24.0, 76.0, 2.7),
          (12.0, 109.0, 3.4),
        ].indexed) {
          paintFish(
            canvas,
            _cover(i),
            at: Offset(x, y),
            long: 42,
            turn: turn,
            color: MarketColors.fins[i % 2],
            bend: .1,
          );
        }
      case Stall.fortune:
        for (final (x, lean, luck) in const [
          (-33.0, -.157, Luck.great),
          (1.0, .05, Luck.good),
          (35.0, .19, Luck.bad),
        ]) {
          canvas
            ..save()
            ..translate(x, 90)
            ..rotate(lean);
          paintSlip(canvas, const Rect.fromLTWH(-16, -46, 32, 92), luck.kanji);
          canvas.restore();
        }
      case Stall.masks:
        paintMask(canvas, Mask.fox, const Rect.fromLTWH(-49, 42, 98, 96));
      case Stall.shooting:
        for (final (i, x) in const [-53.0, 0.0, 53.0].indexed) {
          canvas
            ..save()
            ..translate(x, i == 1 ? 74 : 83);
          if (i == 1) canvas.rotate(-.157);
          paintCover(
            canvas,
            _cover(i),
            const Rect.fromLTWH(-21, -29, 42, 58),
            3,
          );
          canvas.restore();
        }
        canvas.drawRect(
          Rect.fromLTWH(-size.width, 112, size.width * 2, 5),
          Paint()..color = MarketColors.lacquer,
        );
        paintSight(canvas, const Offset(3, 78), 10);
    }
    canvas.restore();
  }

  static void _shutter(Canvas canvas, Size size) {
    const plank = 15.0;
    for (var y = size.height * .3; y < size.height; y += plank) {
      canvas
        ..drawRect(
          Rect.fromLTWH(0, y, size.width, plank - 2),
          Paint()..color = MarketColors.wood,
        )
        ..drawRect(
          Rect.fromLTWH(0, y, size.width, 1),
          Paint()..color = MarketColors.woodGrain,
        );
    }
  }

  @override
  bool shouldRepaint(StallGoods old) =>
      old.stall != stall ||
      old.open != open ||
      old.covers != covers ||
      old.shows != shows;
}

/// The striped cloth over a stall.
class Awning extends CustomPainter {
  const Awning({this.open = true});
  final bool open;

  @override
  void paint(Canvas canvas, Size size) {
    // An odd number of stripes, so that both ends are red.
    final count = math.max(5, (size.width / 26).round() ~/ 2 * 2 + 1);
    final stripe = size.width / count, high = size.height;
    final round = stripe / 2;
    for (var i = 0; i < count; i++) {
      // The cloth falls towards the street, wider at the foot.
      final lean = (i - (count - 1) / 2) * stripe * .05;
      final left = i * stripe, foot = high - round;
      final color = MarketColors.awning[i % 2];
      canvas.drawPath(
        Path()
          ..moveTo(left + (size.width / 2 - left) * .04, 0)
          ..lineTo(left + stripe + (size.width / 2 - left - stripe) * .04, 0)
          ..lineTo(left + stripe + lean, foot)
          ..arcToPoint(
            Offset(left + lean, foot),
            radius: Radius.circular(round),
          )
          ..close(),
        Paint()
          ..color = open
              ? color
              : Color.lerp(MarketColors.stallDark, color, .32)!,
      );
    }
    canvas.drawLine(
      Offset(size.width * .03, 1),
      Offset(size.width * .97, 1),
      Paint()
        ..strokeWidth = 5
        ..color = MarketColors.ink,
    );
  }

  @override
  bool shouldRepaint(Awning old) => old.open != open;
}

/// The dark boards a stall is made of.
class Boards extends CustomPainter {
  const Boards();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = MarketColors.wood);
    final chance = math.Random(5);
    for (var x = 0.0; x < size.width; x += 3 + chance.nextDouble() * 7) {
      canvas.drawRect(
        Rect.fromLTWH(x, 0, .6 + chance.nextDouble() * 1.4, size.height),
        Paint()
          ..color = MarketColors.woodGrain.withValues(
            alpha: .2 + chance.nextDouble() * .5,
          ),
      );
    }
  }

  @override
  bool shouldRepaint(Boards old) => false;
}
