// The red thread between two people, their books at its ends and the bow it is
// tied with.
import 'package:flutter/material.dart';

import '../data/profiles.dart' show Profile, profileMarks;
import '../data/red_thread.dart' show ThreadPerson;
import 'components.dart';
import 'gold.dart';
import 'gold_fire.dart';
import 'profile_books.dart' show bookCorners;
import 'profiles_page.dart' show ProfileMark;

/// Curves joined end to end, as the points and handles of each.
typedef ThreadShape = List<Offset>;

/// From one book to the other on a wide screen, 1280 wide: loose, and drawn
/// together by the knot.
const wideLoose = [
  Offset(150, 236),
  Offset(260, 330),
  Offset(400, 352),
  Offset(520, 361),
  Offset(560, 365),
  Offset(600, 366),
  Offset(640, 366),
  Offset(680, 366),
  Offset(720, 365),
  Offset(760, 361),
  Offset(880, 352),
  Offset(1020, 330),
  Offset(1130, 236),
];
const wideTied = [
  Offset(150, 236),
  Offset(260, 330),
  Offset(400, 330),
  Offset(520, 262),
  Offset(580, 228),
  Offset(610, 214),
  Offset(640, 214),
  Offset(670, 214),
  Offset(700, 228),
  Offset(760, 262),
  Offset(880, 330),
  Offset(1020, 330),
  Offset(1130, 236),
];

/// From edge to edge of a phone, 412 wide.
const narrowLoose = [
  Offset(0, 18),
  Offset(80, 78),
  Offset(150, 96),
  Offset(206, 96),
  Offset(262, 96),
  Offset(332, 78),
  Offset(412, 18),
];
const narrowTied = [
  Offset(0, 18),
  Offset(80, 78),
  Offset(150, 28),
  Offset(206, 58),
  Offset(262, 88),
  Offset(330, 78),
  Offset(412, 18),
];

ThreadShape shapeBetween(ThreadShape loose, ThreadShape tied, double tie) => [
  for (final (i, from) in loose.indexed) Offset.lerp(from, tied[i], tie)!,
];

/// How far down [shape] is at [x].
double threadAt(ThreadShape shape, double x) {
  for (var i = 0; i + 3 < shape.length; i += 3) {
    if (x > shape[i + 3].dx && i + 6 < shape.length) continue;
    var from = 0.0, to = 1.0;
    Offset at(double t) {
      final u = 1 - t;
      return shape[i] * (u * u * u) +
          shape[i + 1] * (3 * u * u * t) +
          shape[i + 2] * (3 * u * t * t) +
          shape[i + 3] * (t * t * t);
    }

    for (var step = 0; step < 24; step++) {
      final middle = (from + to) / 2;
      at(middle).dx < x ? from = middle : to = middle;
    }
    return at(from).dy;
  }
  return shape.last.dy;
}

/// The thread, laid from [loose] to [tied] as [tie] goes from 0 to 1.
class RedLine extends CustomPainter {
  RedLine({
    required this.loose,
    required this.tied,
    required this.tie,
    required this.color,
    this.hanging = const [],
    this.cord = 22,
  }) : super(repaint: tie);
  final ThreadShape loose, tied;
  final Animation<double> tie;
  final Color color;

  /// Where something hangs from it, on a cord of its own.
  final List<double> hanging;
  final double cord;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = shapeBetween(loose, tied, tie.value);
    final scale = size.width / (loose.first.dx + loose.last.dx);
    final path = Path()..moveTo(shape.first.dx, shape.first.dy);
    for (var i = 1; i + 2 < shape.length; i += 3) {
      path.cubicTo(
        shape[i].dx,
        shape[i].dy,
        shape[i + 1].dx,
        shape[i + 1].dy,
        shape[i + 2].dx,
        shape[i + 2].dy,
      );
    }
    canvas.scale(scale);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = color,
    );
    for (final x in hanging) {
      final y = threadAt(shape, x);
      canvas.drawLine(
        Offset(x, y),
        Offset(x, y + cord),
        Paint()
          ..strokeWidth = 2
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(RedLine old) =>
      old.loose != loose ||
      old.tied != tied ||
      old.tie != tie ||
      old.color != color ||
      old.hanging.length != hanging.length ||
      old.hanging.indexed.any((x) => x.$2 != hanging[x.$1]);
}

/// A bow of molten gold that ties itself as [tie] goes from 0 to 1. Its knot
/// is at [knot], in parts of its size.
class GoldBow extends StatelessWidget {
  const GoldBow(this.tie, {super.key, required this.width});
  final Animation<double> tie;
  final double width;
  static const knot = Offset(.5, 54 / 110);

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: width * 110 / 160,
    child: Burning(
      lasting: true,
      builder: (clock) => CustomPaint(painter: _Bow(tie, clock)),
    ),
  );
}

class _Bow extends CustomPainter {
  _Bow(this.tie, this.clock) : super(repaint: Listenable.merge([tie, clock]));
  final Animation<double> tie;
  final FireClock clock;

  /// Both loops and both ends, each from the knot outwards.
  static final _parts = [
    Path()
      ..moveTo(80, 54)
      ..cubicTo(74, 30, 44, 20, 20, 62)
      ..cubicTo(42, 84, 68, 76, 80, 54),
    Path()
      ..moveTo(80, 54)
      ..cubicTo(86, 30, 116, 20, 140, 62)
      ..cubicTo(118, 84, 92, 76, 80, 54),
    Path()
      ..moveTo(80, 54)
      ..cubicTo(66, 78, 58, 92, 44, 104),
    Path()
      ..moveTo(80, 54)
      ..cubicTo(94, 78, 102, 92, 116, 104),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (tie.value == 0) return;
    canvas.scale(size.width / 160);
    const box = Rect.fromLTWH(0, 0, 160, 110);
    final gold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = MoltenGold.shader(
        box,
        seconds: clock.seconds,
        grain: 60,
        heat: clock.heat,
      );
    for (final part in _parts) {
      final whole = part.computeMetrics().first;
      canvas.drawPath(whole.extractPath(0, whole.length * tie.value), gold);
    }
    canvas.drawCircle(
      const Offset(80, 55),
      9 * tie.value,
      Paint()..color = sealGlint,
    );
  }

  @override
  bool shouldRepaint(_Bow old) => old.tie != tie || old.clock != clock;
}

/// What both want, framed in gold.
class TiedCover extends StatelessWidget {
  const TiedCover(this.cover, {super.key, required this.width});
  final String cover;
  final double width;

  @override
  Widget build(BuildContext context) => GoldFrame(
    corners: BorderRadius.circular(KageRadius.poster),
    child: Container(
      color: bgDeep,
      padding: const EdgeInsets.all(6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KageRadius.poster - 6),
        child: CoverImage(cover, width: width - 12, height: width * 1.42 - 12),
      ),
    ),
  );
}

/// One of the two as a small book, or the gap left for them.
class ThreadBook extends StatelessWidget {
  const ThreadBook(this.person, {super.key, required this.width});
  final ThreadPerson? person;
  final double width;

  @override
  Widget build(BuildContext context) {
    final person = this.person, height = width * 1.34;
    if (person == null) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: bgDeep,
          borderRadius: bookCorners,
          border: Border.all(color: lineStrong, width: 2),
        ),
      );
    }
    return ClipRRect(
      borderRadius: bookCorners,
      child: Container(
        width: width,
        height: height,
        color: Color(person.color),
        alignment: Alignment.center,
        child: ProfileMark(
          Profile(
            id: person.id,
            name: person.name,
            color: person.color,
            mark: profileMarks.containsKey(person.mark)
                ? person.mark
                : profileMarks.keys.first,
          ),
          size: width,
        ),
      ),
    );
  }
}
