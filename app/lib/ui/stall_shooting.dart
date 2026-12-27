import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/festival.dart';
import '../data/models.dart';
import '../data/sounds.dart';
import 'components.dart';
import 'festival_art.dart';
import 'stalls.dart';
import '../words/words.dart';

/// Shows on two shelves that slide past each other, a sight that sways and
/// five corks a night.
class ShootingPage extends StatefulWidget {
  const ShootingPage(this.visit, {super.key});
  final Visit visit;
  @override
  State<ShootingPage> createState() => _ShootingPageState();
}

class _ShootingPageState extends AimState<ShootingPage> {
  @override
  Visit get visit => widget.visit;
  @override
  Stall get stall => Stall.shooting;

  late final shows = visit.shows.take(8).toList();

  /// The cork on its way, from 0 to 1, or null, and where it goes.
  double? cork;
  Offset target = Offset.zero;

  /// The show that was hit, where it stood, and how far it has come to the
  /// front.
  Anime? hit;
  Rect from = Rect.zero;
  double front = 0;

  /// How far a miss has faded, from 1 to 0.
  double puff = 0;
  bool missed = false;

  @override
  bool get ready => left > 0 && cork == null && hit == null;
  @override
  bool get busy => cork != null || puff > 0 || hit != null && front < 1;

  /// How big a show on the shelf is.
  Size get card {
    final high = math.min(room.height * .34, room.width * .42);
    return Size(high * .7, high);
  }

  /// The board a row of shows stands on.
  double shelf(int row) => room.top + room.height * (row == 0 ? .44 : .9);

  /// Where the shows are now.
  Iterable<(Anime, Rect)> get standing sync* {
    final size = card, half = (shows.length / 2).ceil();
    for (final (i, show) in shows.indexed) {
      final row = i < half ? 0 : 1,
          count = row == 0 ? half : shows.length - half;
      // A loop that is longer than the shelf, so that they come and go.
      final gap = math.max(
        size.width * 1.45,
        (room.width + size.width) / count,
      );
      final loop = gap * count;
      final slides = time * size.width * .42 * (row == 0 ? 1 : -1);
      final x = ((i - row * half + .5) * gap + slides) % loop;
      yield (
        show,
        Rect.fromLTWH(
          room.left - size.width + x,
          shelf(row) - size.height,
          size.width,
          size.height,
        ),
      );
    }
  }

  /// Where the sight is: it never stands quite still in a hand.
  Offset get sight => still
      ? aim
      : aim +
            Offset(math.sin(time * 2.3), math.sin(time * 1.7 + 1)) *
                (card.width * .16);

  @override
  void advance(double by) {
    if (puff > 0) puff = math.max(0, puff - by * 2.4);
    if (hit != null && front < 1) {
      front = math.min(1, front + by * 1000 / KageMotion.scoop.inMilliseconds);
    }
    if (cork case final now?) {
      final next = now + by * 1000 / KageMotion.cork.inMilliseconds;
      cork = next;
      if (next >= 1) _land();
    }
  }

  void _land() {
    final struck = standing.where((one) => one.$2.contains(target)).lastOrNull;
    unawaited(
      struck == null
          ? HapticFeedback.selectionClick()
          : HapticFeedback.heavyImpact(),
    );
    Sounds.instance.play(struck == null ? Sound.tick : Sound.hit);
    settle(() {
      cork = null;
      puff = 1;
      missed = struck == null;
      if (struck != null) {
        hit = struck.$1;
        from = struck.$2;
        front = still ? 1 : 0;
      }
    });
  }

  @override
  void fire() {
    target = sight;
    cork = 0;
    missed = false;
  }

  @override
  void lucky() {
    final seen = standing.where((one) => room.contains(one.$2.center)).toList();
    aim = seen[math.Random().nextInt(seen.length)].$2.center;
    shoot();
  }

  void putBack() {
    settle(() {
      hit = null;
      missed = false;
    });
    go();
  }

  StallWords get words {
    if (hit case final show?) {
      return StallWords(
        tr('You hit {title}', {'title': show.title}),
        triesLeft(stall, left),
        buttons: won(show, back: putBack),
      );
    }
    if (left == 0 && cork == null) {
      return StallWords(
        missed ? tr('Just missed') : tr('No corks left'),
        tr('You have used all five tonight. {later}', {'later': visit.later}),
        buttons: leave,
      );
    }
    if (missed) {
      return StallWords(tr('Just missed'), triesLeft(stall, left));
    }
    return StallWords(
      tr('Hit it, watch it'),
      AppLayout.screenOf(context) == TypeScreen.tv
          ? tr('Aim with the arrows and press OK. {corks}', {'corks': _corks()})
          : tr('Aim at a show and let go. {corks}', {'corks': _corks()}),
    );
  }

  String _corks() => switch (left) {
    1 => tr('One cork left tonight.'),
    2 => tr('Two corks tonight.'),
    3 => tr('Three corks tonight.'),
    4 => tr('Four corks tonight.'),
    5 => tr('Five corks tonight.'),
    _ => trn(left, '{n} cork tonight.', '{n} corks tonight.'),
  };

  @override
  Widget build(BuildContext context) => StallPage(
    stall: stall,
    words: words,
    board: (context, room) {
      place(room);
      return aimed(
        _Shelves(this),
        label: tr('Two shelves with {shows}. Shoot at one', {
          'shows': shows.map((show) => show.title).join(', '),
        }),
      );
    },
  );
}

class _Shelves extends CustomPainter {
  _Shelves(this.page)
    : super(repaint: Listenable.merge([page.moment, page.goods]));
  final _ShootingPageState page;

  @override
  void paint(Canvas canvas, Size size) {
    final room = page.room, hit = page.hit, card = page.card;
    final light = Offset.zero & size;
    canvas.drawRect(
      light,
      Paint()
        ..shader = RadialGradient(
          radius: .9,
          center: const Alignment(0, -.35),
          colors: [
            MarketColors.stallLight,
            MarketColors.stallLight.withValues(alpha: 0),
          ],
        ).createShader(light),
    );
    // Those that were won away leave their place on the shelf.
    for (final (show, box) in page.standing) {
      if (show == hit) continue;
      canvas.drawRRect(
        RRect.fromRectXY(box.shift(const Offset(5, 4)), 5, 5),
        Paint()..color = bgDeep.withValues(alpha: .45),
      );
      paintCover(canvas, page.goods[coverOf(show)], box, 5);
    }
    for (final row in const [0, 1]) {
      final y = page.shelf(row);
      canvas
        ..drawRect(
          Rect.fromLTWH(0, y, size.width, 12),
          Paint()..color = MarketColors.lacquer,
        )
        ..drawRect(
          Rect.fromLTWH(0, y, size.width, 1.5),
          Paint()..color = MarketColors.stallLight,
        );
    }
    if (hit != null) {
      final way = KageMotion.enter.transform(page.front);
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = bgDeep.withValues(alpha: .62 * way),
      );
      final high = math.min(room.height * .78, room.width * .9 / .7);
      final place = Rect.fromCenter(
        center: room.center,
        width: high * .7,
        height: high,
      );
      // It tips back from the cork and comes to the front.
      final tip = math.sin(way * math.pi);
      final box = Rect.lerp(page.from, place, way)!;
      canvas
        ..save()
        ..translate(box.center.dx, box.center.dy)
        ..rotate(-.35 * tip);
      final placed = Rect.fromCenter(
        center: Offset.zero,
        width: box.width,
        height: box.height * (1 - .35 * tip),
      );
      canvas.drawRRect(
        RRect.fromRectXY(placed.inflate(10), 14, 14),
        Paint()
          ..color = MarketColors.spark.withValues(alpha: .35 * way)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
      );
      paintCover(canvas, page.goods[coverOf(hit)], placed, 8);
      canvas.restore();
      return;
    }
    if (page.puff > 0) {
      canvas.drawCircle(
        page.target,
        card.width * .5 * (1 - page.puff * .7),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = MarketColors.cork.withValues(alpha: page.puff * .7),
      );
    }
    if (page.cork case final cork?) {
      final foot = Offset(room.center.dx, size.height * .98);
      final at = Offset.lerp(foot, page.target, cork.clamp(0, 1))!;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate((page.target - foot).direction + math.pi / 2)
        ..drawRRect(
          RRect.fromRectXY(
            Rect.fromCenter(
              center: Offset.zero,
              width: 26 - 16 * cork.clamp(0, 1),
              height: 34 - 21 * cork.clamp(0, 1),
            ),
            5,
            5,
          ),
          Paint()..color = MarketColors.cork,
        )
        ..restore();
    } else if (page.ready) {
      paintSight(canvas, page.sight, card.width * .24);
    }
  }

  @override
  bool shouldRepaint(_Shelves old) => true;
}
