import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'tokens.dart';

// What a look is drawn with. Every drawing takes a seed, so it comes out the
// same each time it is painted.

/// A card on the page as it stands now. Its [seed] keeps two of them from
/// looking the same.
typedef LookCard = ({RRect edge, int seed});

/// The page a scene is drawn on.
class LookPage {
  const LookPage(
    this.size, {
    required this.wide,
    required this.header,
    this._ground,
    this.cards = const [],
    this.bar,
  });
  final Size size;

  /// Where the cards of the page are now, for what comes down on them.
  final List<LookCard> cards;

  /// The phone's bar at the foot of the page. It stands before the cards.
  final LookCard? bar;

  /// How far down the first row of cards stands, where the land begins.
  double get ground =>
      _ground ?? (wide ? height * .6 + 80 : header + 403 * scale);
  final double? _ground;

  /// A TV or a computer, whose top bar floats over the picture.
  final bool wide;

  /// Where the top bar ends.
  final double header;

  /// How far the picture behind the app moves up as the page scrolls. It
  /// reaches this much below the screen.
  static const slide = 90.0;

  double get width => size.width;
  double get height => size.height;

  /// How big things are drawn. It is 1 on a page 412 or 1200 wide.
  double get scale => wide ? width / 1200 : (width / 412).clamp(.85, 1.6);
}

/// The top of a card, whose corners fall away as round as they are.
class TopEdge {
  const TopEdge(this.width, this.radius);
  final double width, radius;

  double get _round => math.min(radius, width / 2);

  /// Where the corners get too steep for anything to stay on them.
  double get from => _round * .24;
  double get to => width - from;

  /// How far [x] is into a corner, from 0 on the flat to 1 at the side.
  double _into(double x) =>
      _round == 0 ? 0 : (1 - math.min(x, width - x) / _round).clamp(0.0, 1.0);

  /// How far below the flat of it the edge is at [x].
  double down(double x) {
    final into = _into(x);
    return _round * (1 - math.sqrt(1 - into * into));
  }

  /// How the edge leans at [x], as an angle to turn by.
  double lean(double x) => math.asin(_into(x)) * (x < width / 2 ? -1 : 1);
}

/// What one look puts around the app.
abstract class LookScene {
  const LookScene();

  /// Behind the whole app.
  void back(Canvas canvas, LookPage page) {}

  /// What moves over the page. [strength] sinks from 1 to 0 once nobody has
  /// touched the app for a while, and is more than 1 for more than usual.
  void move(Canvas canvas, LookPage page, double seconds, double strength) {}

  /// Whether anything lies on the cards.
  bool get lies => false;

  /// What lies along the top [edge] of a card. [deep] is how much of it.
  void lie(Canvas canvas, TopEdge edge, double deep, int seed) {}
}

/// Stars over the upper part of the page.
void drawStars(
  Canvas canvas,
  Size area,
  int count,
  Color color, {
  required int seed,
  double strength = 1,
}) {
  final random = math.Random(seed);
  for (var i = 0; i < count; i++) {
    final at = Offset(
      random.nextDouble() * area.width,
      random.nextDouble() * area.height,
    );
    final near = random.nextDouble();
    canvas.drawCircle(
      at,
      .5 + near * near * 1.3,
      Paint()..color = color.withValues(alpha: (.12 + near * .6) * strength),
    );
  }
}

/// Small pictures for [Drift]: [kinds] beside each other, each in [turns]
/// steps of turning over. They are drawn once, a unit wide.
class Stamps {
  Stamps(this.kinds, this.turns, this.draw);
  final int kinds, turns;
  final void Function(Canvas canvas, int kind, double turn) draw;

  static const side = 48.0;

  late final ui.Image sheet = () {
    final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
    for (var kind = 0; kind < kinds; kind++) {
      for (var turn = 0; turn < turns; turn++) {
        canvas
          ..save()
          ..translate((kind + .5) * side, (turn + .5) * side)
          ..scale(side / 2 - 1);
        draw(canvas, kind, turns == 1 ? 0 : turn / (turns - 1));
        canvas.restore();
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (kinds * side).toInt(),
      (turns * side).toInt(),
    );
    picture.dispose();
    return image;
  }();
}

/// Things that come down over a page, all stamped in one call.
class Drift {
  Drift({
    required this.count,
    required this.size,
    required this.speed,
    required this.stamps,
    required this.kind,
    required this.alpha,
    this.wind = 0,
    this.sway = 0,
    this.spin = 0,
  });

  /// How many a phone shows.
  final int count;

  /// For the far ones and the near ones.
  final (double, double) size, speed, alpha;

  /// How fast they are blown sideways, how far they swing and how fast they
  /// turn.
  final double wind, sway, spin;
  final Stamps stamps;

  /// Which picture one uses, by how near it is.
  final int Function(double near) kind;

  static double _between((double, double) range, double near) =>
      range.$1 + (range.$2 - range.$1) * near;

  void paint(Canvas canvas, LookPage page, double seconds, double strength) {
    final shown = count * (page.wide ? 2 : 1) * strength;
    final many = shown.ceil();
    final random = math.Random(9), z = page.scale;
    final places = Float32List(many * 4), cells = Float32List(many * 4);
    final tints = Int32List(many);
    final width = page.width + 60, height = page.height + 40;
    for (var i = 0; i < many; i++) {
      final left = random.nextDouble(), top = random.nextDouble();
      final near = math.pow(random.nextDouble(), 1.6).toDouble();
      final fade = (shown - i).clamp(0.0, 1.0);
      if (fade == 0) continue;
      final y =
          (top * height + _between(speed, near) * z * seconds) % height - 20;
      final x =
          (left * width +
                  wind * z * seconds * (.5 + near) +
                  math.sin(seconds * .9 + i) * sway * z) %
              width -
          30;
      final big = _between(size, near) * z / Stamps.side;
      final turn = spin == 0
          ? 0.0
          : i * 1.7 + seconds * spin * (.5 + near) * (i.isOdd ? 1 : -1);
      final scos = math.cos(turn) * big, ssin = math.sin(turn) * big;
      const half = Stamps.side / 2;
      places
        ..[i * 4] = scos
        ..[i * 4 + 1] = ssin
        ..[i * 4 + 2] = x - scos * half + ssin * half
        ..[i * 4 + 3] = y - ssin * half - scos * half;
      final row = stamps.turns == 1
          ? 0
          : ((math.sin(seconds * 1.4 + i * 1.3) + 1) / 2 * (stamps.turns - 1))
                .round();
      final column = kind(near);
      cells
        ..[i * 4] = column * Stamps.side
        ..[i * 4 + 1] = row * Stamps.side
        ..[i * 4 + 2] = (column + 1) * Stamps.side
        ..[i * 4 + 3] = (row + 1) * Stamps.side;
      tints[i] = Colors.white
          .withValues(alpha: _between(alpha, near) * fade)
          .toARGB32();
    }
    canvas.drawRawAtlas(
      stamps.sheet,
      places,
      cells,
      tints,
      BlendMode.modulate,
      null,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }
}

/// The moon with its light around it.
void drawMoon(
  Canvas canvas,
  Offset middle,
  double radius, {
  required Color face,
  required Color light,
}) {
  final far = radius * 3.1;
  canvas.drawCircle(
    middle,
    far,
    Paint()
      ..shader = ui.Gradient.radial(
        middle,
        far,
        [
          light.withValues(alpha: .38),
          light.withValues(alpha: .12),
          light.withValues(alpha: 0),
        ],
        const [.26, .52, 1],
      ),
  );
  final disc = Path()..addOval(Rect.fromCircle(center: middle, radius: radius));
  canvas
    ..drawPath(disc, Paint()..color = face)
    ..save()
    ..clipPath(disc);
  final random = math.Random(6);
  for (var i = 0; i < 9; i++) {
    canvas.drawOval(
      Rect.fromCenter(
        center:
            middle +
            Offset(random.nextDouble() - .5, random.nextDouble() - .5) *
                radius *
                1.6,
        width: radius * (.2 + random.nextDouble() * .56),
        height: radius * (.16 + random.nextDouble() * .4),
      ),
      Paint()
        ..color = moonSea.withValues(alpha: .05 + random.nextDouble() * .07),
    );
  }
  canvas.restore();
}

/// A bough that grows from [from] towards [turn] and stays in its [room].
/// Gives back where its twigs end, for blossoms and leaves.
List<Offset> drawBough(
  Canvas canvas,
  Offset from, {
  required double turn,
  required double long,
  required double thick,
  required Color color,
  required int seed,
  Rect? room,
}) {
  const deepest = 4;
  final random = math.Random(seed), ends = <Offset>[];
  final wood = Paint()..strokeCap = StrokeCap.round;
  void grow(Offset at, double turn, double long, double thick, int depth) {
    const steps = 7;
    for (var i = 0; i < steps; i++) {
      turn += (random.nextDouble() - .5) * .42;
      final next = at + Offset(math.cos(turn), math.sin(turn)) * long / 7;
      if (room != null && !room.contains(next)) break;
      final girth = thick * (1 - i / steps * .5);
      canvas.drawLine(
        at,
        next,
        wood
          ..color = color
          ..strokeWidth = girth,
      );
      if (girth > 3) {
        final up = Offset(0, -girth * .28);
        canvas.drawLine(
          at + up,
          next + up,
          wood
            ..color = fgBright.withValues(alpha: .08)
            ..strokeWidth = girth * .25,
        );
      }
      at = next;
      if (depth < deepest &&
          i > 0 &&
          random.nextDouble() < (depth < 3 ? .42 : .62)) {
        grow(
          at,
          turn +
              (random.nextBool() ? -1 : 1) * (.45 + random.nextDouble() * .6),
          long * (.42 + random.nextDouble() * .26),
          girth * .62,
          depth + 1,
        );
      }
      if (depth > 0 && random.nextDouble() < .75) ends.add(at);
    }
    ends.add(at);
  }

  grow(from, turn, long, thick, 0);
  return ends;
}

/// One brush-heavy kanji around [middle].
void drawKanji(
  Canvas canvas,
  String kanji,
  Offset middle,
  double size,
  Color color,
) {
  final words = TextPainter(
    text: TextSpan(
      text: kanji,
      style: TextStyle(
        fontFamily: 'NotoSerifJP',
        fontWeight: FontWeight.w900,
        fontSize: size,
        height: 1,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  words
    ..paint(canvas, middle - words.size.center(Offset.zero))
    ..dispose();
}
