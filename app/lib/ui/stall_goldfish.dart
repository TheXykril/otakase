import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/festival.dart';
import '../data/models.dart';
import '../data/sounds.dart';
import 'components.dart';
import 'festival_art.dart';
import 'stalls.dart';
import '../words/words.dart';

/// A show that swims.
class _Fish {
  _Fish(this.show, this.seed);
  final Anime show;
  final double seed;

  /// Where it is and where it swims to.
  Offset at = Offset.zero;
  double way = 0;

  /// How hard it flees, from 0 to 1.
  double fright = 0;
  double beat = 0;
  double get bend => .16 * math.sin(beat);
}

/// A pond of shows and a scoop of paper that tears a little more with every
/// dip.
class GoldfishPage extends StatefulWidget {
  const GoldfishPage(this.visit, {super.key});
  final Visit visit;
  @override
  State<GoldfishPage> createState() => _GoldfishPageState();
}

class _GoldfishPageState extends AimState<GoldfishPage> {
  @override
  Visit get visit => widget.visit;
  @override
  Stall get stall => Stall.goldfish;

  late final fish = [
    for (final (i, show) in visit.shows.take(6).indexed) _Fish(show, i * 1.7),
  ];
  _Fish? caught;

  /// How far the scoop is through its dip, or null.
  double? dip;
  bool slipped = false;

  double get long => (room.shortestSide * .3).clamp(96, 180);
  double get radius => long * .74;

  @override
  bool get ready => left > 0 && dip == null && caught == null;
  @override
  bool get busy => dip != null;

  @override
  void placed(Rect before, Rect now) {
    if (before == Rect.zero) {
      final chance = math.Random();
      for (final (i, one) in fish.indexed) {
        // Around the pond, clear of the scoop in its middle.
        final turn = (i + .5) / fish.length * 2 * math.pi;
        one
          ..at =
              now.center +
              Offset(
                math.cos(turn) * now.width * .36,
                math.sin(turn) * now.height * .37,
              )
          ..way = turn + math.pi / 2 + (chance.nextDouble() - .5)
          ..beat = one.seed;
      }
      return;
    }
    for (final one in fish) {
      one.at = Offset(
        now.left + (one.at.dx - before.left) / before.width * now.width,
        now.top + (one.at.dy - before.top) / before.height * now.height,
      );
    }
  }

  /// The way from [way] to [to], the short way round.
  static double _turn(double way, double to) =>
      math.atan2(math.sin(to - way), math.cos(to - way));

  @override
  void advance(double by) {
    if (!still) {
      for (final one in fish) {
        if (one != caught) _swim(one, by);
      }
      if (caught case final caught?) {
        caught.beat += by * 9;
      }
    }
    if (dip case final now?) {
      final next = now + by * 1000 / KageMotion.scoop.inMilliseconds;
      dip = next;
      if (now < .4 && next >= .4) _lift();
      if (next >= 1) {
        settle(() {
          dip = null;
          slipped = caught == null;
        });
      }
    }
  }

  void _swim(_Fish one, double by) {
    final inner = room.deflate(long * .35);
    one.way += math.sin(time * .8 + one.seed * 3) * .5 * by;
    if (!inner.contains(one.at)) {
      one.way +=
          _turn(one.way, (room.center - one.at).direction) *
          math.min(1, 2.6 * by);
    }
    for (final other in fish) {
      final gap = one.at - other.at;
      if (other != one && gap.distance < long) {
        one.way += _turn(one.way, gap.direction) * math.min(1, 1.2 * by);
      }
    }
    // They are shy of a scoop that moves fast.
    final from = one.at - aim;
    if (ready && from.distance < radius * 2 && pace.distance > long * 1.6) {
      one.fright = 1;
      one.way += _turn(one.way, from.direction) * math.min(1, 6 * by);
    }
    one.fright = math.max(0, one.fright - by * 1.1);
    one.at +=
        Offset.fromDirection(one.way) * (long * (.28 + one.fright * 1.5) * by);
    one.at = Offset(
      one.at.dx.clamp(room.left, room.right),
      one.at.dy.clamp(room.top, room.bottom),
    );
    one.beat += by * (4 + one.fright * 12);
  }

  void _lift() {
    final near = fish
        .map((one) => (one, (one.at - aim).distance))
        .reduce((a, b) => a.$2 <= b.$2 ? a : b);
    if (near.$2 > radius * .8) return;
    caught = near.$1..at = aim;
    unawaited(HapticFeedback.heavyImpact());
    Sounds.instance.play(Sound.water);
  }

  @override
  void fire() {
    dip = 0;
    slipped = false;
  }

  @override
  void lucky() {
    aim = fish[math.Random().nextInt(fish.length)].at;
    shoot();
  }

  void putBack() {
    final one = caught!;
    settle(() {
      caught = null;
      slipped = false;
      one.fright = 1;
    });
    go();
  }

  StallWords get words {
    if (caught case final one? when dip == null) {
      return StallWords(
        tr('You caught {title}', {'title': one.show.title}),
        tr('The paper is torn. {tries}', {'tries': triesLeft(stall, left)}),
        buttons: won(one.show, back: putBack),
      );
    }
    if (left == 0 && dip == null) {
      return StallWords(
        slipped ? tr('It slipped away') : tr('The paper is gone'),
        tr('No scoops left tonight. {later}', {'later': visit.later}),
        buttons: leave,
      );
    }
    if (slipped) {
      return StallWords(tr('It slipped away'), triesLeft(stall, left));
    }
    return StallWords(
      tr('Scoop a show'),
      AppLayout.screenOf(context) == TypeScreen.tv
          ? tr('Move with the arrows and press OK. They are shy, so go slowly.')
          : tr(
              'Bring the paper over a fish and let go. They are shy, so go '
              'slowly.',
            ),
    );
  }

  @override
  Widget build(BuildContext context) => StallPage(
    stall: stall,
    ground: MarketColors.water,
    words: words,
    board: (context, room) {
      place(room);
      return aimed(
        _Pond(this),
        label: tr('A pond with {shows}. Scoop one', {
          'shows': fish.map((one) => one.show.title).join(', '),
        }),
      );
    },
  );
}

class _Pond extends CustomPainter {
  _Pond(this.page)
    : left = page.left,
      super(repaint: Listenable.merge([page.moment, page.goods]));
  final _GoldfishPageState page;
  final int left;

  /// The hole in the paper after the first dip, for a scoop of 100.
  static const _hole = [
    (30, 54),
    (46, 24),
    (54, 40),
    (70, 32),
    (64, 52),
    (86, 60),
    (62, 74),
    (48, 88),
    (44, 68),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final long = page.long, radius = page.radius, time = page.time;
    _ripples(canvas, size, time);
    void draw(_Fish one, {double grown = 1}) => paintFish(
      canvas,
      page.goods[coverOf(one.show)],
      at: one.at,
      long: long * grown,
      turn: one.way,
      bend: one.bend,
      color: MarketColors.fins[page.fish.indexOf(one) % 3],
    );
    final caught = page.caught, dip = page.dip;
    for (final one in page.fish) {
      if (one != caught) draw(one);
    }
    // Down into the water and up again.
    final sink = dip == null ? 0.0 : math.sin(dip.clamp(0, 1) * math.pi);
    final at = page.aim, ring = radius * (1 - sink * .1);
    final gone = page.left == 0 && caught == null && dip == null;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(ring / 100);
    // The handle first, which lies under the edge of the ring.
    canvas
      ..save()
      ..rotate(-.5)
      ..drawRect(
        const Rect.fromLTWH(90, -10, 280, 20),
        Paint()..color = MarketColors.handle.withValues(alpha: gone ? .5 : 1),
      )
      ..restore();
    if (!gone) {
      final used = 3 - page.left;
      var paper = Path()
        ..addOval(Rect.fromCircle(center: Offset.zero, radius: 100));
      if (used > 0) {
        final wide = const [0.0, 1.0, 1.35, 1.8][used];
        paper = Path.combine(
          PathOperation.difference,
          paper,
          Path()..addPolygon([
            for (final (x, y) in _hole)
              Offset(58 + (x - 58) * wide, 56 + (y - 56) * wide),
          ], true),
        );
      }
      canvas.drawPath(
        paper,
        Paint()
          ..color = MarketColors.gauze.withValues(alpha: .3 * (1 - sink * .5)),
      );
    }
    canvas.restore();
    if (caught != null) draw(caught, grown: 1 + .12 * (dip == null ? 1 : sink));
    canvas.drawCircle(
      at,
      ring,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ring * .1
        ..color = MarketColors.maskRed.withValues(alpha: gone ? .5 : 1),
    );
    if (dip != null) _splash(canvas, at, ring, dip);
  }

  void _ripples(Canvas canvas, Size size, double time) {
    final chance = math.Random(8);
    for (var i = 0; i < 26; i++) {
      final at = Offset(
        chance.nextDouble() * size.width,
        chance.nextDouble() * size.height,
      );
      final wide = 14 + chance.nextDouble() * 44,
          lean = chance.nextDouble() * .5;
      final life =
          (time * (.05 + chance.nextDouble() * .07) + chance.nextDouble()) % 1;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(lean)
        ..drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: wide * (1 + life),
            height: wide * (1 + life) * .36,
          ),
          Paint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = MarketColors.ripple.withValues(
              alpha: .13 * math.sin(life * math.pi),
            ),
        )
        ..restore();
    }
  }

  void _splash(Canvas canvas, Offset at, double ring, double dip) {
    final chance = math.Random(3),
        out = 1 - math.pow(1 - dip.clamp(0, 1), 2).toDouble();
    for (var i = 0; i < 18; i++) {
      final way = Offset.fromDirection(chance.nextDouble() * 2 * math.pi);
      canvas.drawCircle(
        at + way * ring * (1 + out * (.15 + chance.nextDouble() * .5)),
        1.5 + chance.nextDouble() * 4,
        Paint()
          ..color = MarketColors.gauze.withValues(
            alpha: (.7 * (1 - dip)).clamp(0, 1),
          ),
      );
    }
    canvas.drawCircle(
      at,
      ring * (1 + out * .7),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = ui.Gradient.radial(at, ring * 2, [
          MarketColors.ripple.withValues(alpha: .4 * (1 - dip.clamp(0, 1))),
          MarketColors.ripple.withValues(alpha: 0),
        ]),
    );
  }

  @override
  bool shouldRepaint(_Pond old) => true;
}
