import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/festival.dart';
import '../data/models.dart';
import '../data/sounds.dart';
import 'components.dart';
import 'festival_art.dart';
import 'look_scenes.dart' show drawKanji;
import 'ruler_parts.dart' show HoldToFill;
import 'stalls.dart';
import '../words/words.dart';

/// A box of slips. One is shaken out of it, with a show for the year on it,
/// and it is kept until the street is gone.
class FortunePage extends StatefulWidget {
  const FortunePage(this.visit, {super.key});
  final Visit visit;
  @override
  State<FortunePage> createState() => _FortunePageState();
}

class _FortunePageState extends State<FortunePage>
    with SingleTickerProviderStateMixin {
  Visit get visit => widget.visit;
  late Slip? slip = visit.purse.slip;

  /// Whether bad luck was drawn, and tied to the rope.
  bool tied = false;
  final goods = Covers();
  final button = FocusNode();

  /// The slip on its way out of the box.
  late final out = AnimationController(
    vsync: this,
    duration: KageMotion.slip,
    value: slip == null ? 0 : 1,
  )..addStatusListener(arrived);

  /// The box shakes from the first touch on.
  final shaking = Stopwatch()..start();

  Anime? get show => slip == null ? null : visit.cardOf(slip!.show);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    goods.load(context, [
      for (final show in visit.shows) coverOf(show),
      if (show case final show?) coverOf(show),
    ]);
  }

  @override
  void dispose() {
    out.dispose();
    goods.dispose();
    button.dispose();
    super.dispose();
  }

  void arrived(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) button.requestFocus();
    });
  }

  void draw() {
    final chance = math.Random();
    // Nobody draws bad luck twice.
    final slips = [
      ...[Luck.great, Luck.great, Luck.good, Luck.good, Luck.good],
      ...[Luck.small, Luck.small],
      if (!tied) Luck.bad,
    ];
    final luck = slips[chance.nextInt(slips.length)];
    final show = visit.shows[chance.nextInt(visit.shows.length)];
    final drawn = (luck: luck, show: visit.hitOf(show));
    setState(() => slip = drawn);
    Sounds.instance.play(Sound.slip);
    if (luck != Luck.bad) unawaited(visit.purse.keep(drawn));
    if (MediaQuery.disableAnimationsOf(context)) {
      out.value = 1;
    } else {
      unawaited(out.forward(from: 0));
    }
  }

  void tie() {
    setState(() {
      slip = null;
      tied = true;
      out.value = 0;
    });
  }

  StallWords get words {
    final wide = AppLayout.tvOf(context), year = fortuneYear(visit.purse.now());
    final slip = this.slip;
    if (slip == null || !out.isCompleted) {
      final hold = AppLayout.screenOf(context) == TypeScreen.tv
          ? tr('Hold OK until the box gives one.')
          : tr('Hold the box until it gives one.');
      return slip != null
          ? StallWords(tr('A slip comes out'), tr('Let it unfold.'))
          : StallWords(
              tied ? tr('Draw again') : tr('Draw your show'),
              tied
                  ? tr('The bad luck stays here with the wind. {hold}', {
                      'hold': hold,
                    })
                  : tr('One of these slips has your show for {year}. {hold}', {
                      'year': year,
                      'hold': hold,
                    }),
            );
    }
    if (slip.luck == Luck.bad) {
      return StallWords(
        slip.luck.label,
        tr('Nobody takes this one home. Tie it to the rope and draw another.'),
        buttons: [
          AppButton(
            key: const Key('stall-tie'),
            label: tr('Tie it up'),
            filled: true,
            isTV: wide,
            focusNode: button,
            onPressed: tie,
          ),
        ],
      );
    }
    return StallWords(
      slip.luck.label,
      tr(
        'Your show for {year} is {title}. The slip is yours until the street is gone.',
        {'year': year, 'title': show!.title},
      ),
      buttons: [
        AppButton(
          key: const Key('stall-watch'),
          label: tr('Watch'),
          icon: LucideIcons.play,
          filled: true,
          isTV: wide,
          focusNode: button,
          onPressed: () => visit.watch(show!),
        ),
        AppButton(
          key: const Key('stall-leave'),
          label: tr('Back to the street'),
          isTV: wide,
          onPressed: () => Navigator.maybePop(context),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => StallPage(
    stall: Stall.fortune,
    words: words,
    board: (context, room) {
      Widget box(double filled, {bool focused = false}) => CustomPaint(
        size: Size.infinite,
        painter: _Box(
          room: room,
          filled: filled,
          focused: focused,
          seconds: shaking.elapsedMilliseconds / 1000,
          out: out,
          slip: slip,
          tied: tied,
          cover: show == null ? null : coverOf(show!),
          goods: goods,
        ),
      );
      if (slip != null) return box(0);
      return Semantics(
        container: true,
        button: true,
        label: tr('A box of paper slips. Draw one'),
        onTap: draw,
        child: HoldToFill(
          key: const Key('fortune-box'),
          focusable: true,
          autofocus: true,
          onHeld: draw,
          builder: (context, filled, focused) => box(filled, focused: focused),
        ),
      );
    },
  );
}

class _Box extends CustomPainter {
  _Box({
    required this.room,
    required this.filled,
    required this.focused,
    required this.seconds,
    required this.out,
    required this.slip,
    required this.tied,
    required this.cover,
    required this.goods,
  }) : super(repaint: Listenable.merge([out, goods]));
  final Rect room;
  final double filled, seconds;
  final bool focused, tied;
  final Animation<double> out;
  final Slip? slip;
  final String? cover;
  final Covers goods;

  static double _part(double v, double from, double to) =>
      ((v - from) / (to - from)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final glow = Offset(room.center.dx, room.center.dy);
    canvas.drawCircle(
      glow,
      room.longestSide * .7,
      Paint()
        ..shader = ui.Gradient.radial(glow, room.longestSide * .7, [
          MarketColors.stallLight.withValues(alpha: .8),
          MarketColors.stallLight.withValues(alpha: 0),
        ]),
    );
    _rope(canvas, size);
    // The box sinks away as the slip unfolds in its place.
    final away = KageMotion.enter.transform(_part(out.value, .35, .7));
    final high = math.min(room.height * .62, room.width * .8);
    if (away < 1) {
      final shake = filled == 0 ? 0.0 : math.sin(seconds * 34) * filled;
      canvas
        ..saveLayer(null, Paint()..color = bgDeep.withValues(alpha: 1 - away))
        ..translate(
          room.center.dx + shake * 9,
          room.center.dy + high * .06 + away * high * .4,
        )
        ..rotate(shake * .1)
        ..scale(high / 200);
      _lid(canvas);
      _stick(canvas, math.max(filled * .3, _part(out.value, 0, .35)));
      _wood(canvas);
      canvas.restore();
    }
    if (slip case final slip?) _reveal(canvas, slip, high);
  }

  void _rope(Canvas canvas, Size size) {
    final y = room.top + 18;
    canvas.drawPath(
      Path()
        ..moveTo(room.left - 60, y - 10)
        ..quadraticBezierTo(room.center.dx, y + 24, room.right + 60, y - 10),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = MarketColors.handle.withValues(alpha: .5),
    );
    // Other people's bad luck.
    for (final (x, lean) in const [
      (.12, .1),
      (.24, -.16),
      (.8, .14),
      (.93, -.05),
    ]) {
      _knot(canvas, Offset(room.left + room.width * x, y + 4), lean, .55);
    }
    if (tied) {
      _knot(canvas, Offset(room.left + room.width * .5, y + 8), -.08, 1);
    }
  }

  void _knot(Canvas canvas, Offset at, double lean, double light) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(lean);
    final paper = Paint()..color = MarketColors.paper.withValues(alpha: light);
    canvas
      ..drawPath(
        Path()..addPolygon(const [
          Offset(-7, 0),
          Offset(7, 0),
          Offset(9, 40),
          Offset(1, 36),
          Offset(-6, 42),
        ], true),
        paper,
      )
      ..drawRRect(
        RRect.fromRectXY(const Rect.fromLTWH(-9, -5, 18, 10), 3, 3),
        paper,
      );
    canvas.restore();
  }

  /// The stick that every slip hangs on, [way] of its length out of the box.
  void _stick(Canvas canvas, double way) => canvas.drawRRect(
    RRect.fromRectXY(Rect.fromLTRB(-5, _top - way * 90, 5, _top + 4), 3, 3),
    Paint()..color = MarketColors.handle,
  );

  static const _left = -62.0,
      _right = 62.0,
      _inner = 31.0,
      _top = -80.0,
      _foot = 86.0;

  static void _face(Canvas canvas, List<Offset> points, Color color) =>
      canvas.drawPath(Path()..addPolygon(points, true), Paint()..color = color);

  /// The lid with the hole that the stick comes out of.
  static void _lid(Canvas canvas) {
    _face(canvas, const [
      Offset(_left, _top),
      Offset(-_inner, _top - 15),
      Offset(_inner, _top - 15),
      Offset(_right, _top),
      Offset(_inner, _top + 15),
      Offset(-_inner, _top + 15),
    ], Color.lerp(MarketColors.maskRed, fgBright, .12)!);
    canvas.drawOval(
      const Rect.fromLTRB(-11, _top - 5, 11, _top + 5),
      Paint()..color = MarketColors.ink,
    );
  }

  /// A six-sided box, 124 wide and 200 high around its middle.
  void _wood(Canvas canvas) {
    if (focused) {
      canvas.drawRRect(
        RRect.fromRectXY(const Rect.fromLTRB(-76, -106, 76, 112), 14, 14),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = fgBright,
      );
    }
    _face(canvas, const [
      Offset(_left, _top),
      Offset(-_inner, _top + 15),
      Offset(-_inner, _foot + 15),
      Offset(_left, _foot),
    ], Color.lerp(MarketColors.maskDeep, bgDeep, .35)!);
    _face(canvas, const [
      Offset(_right, _top),
      Offset(_inner, _top + 15),
      Offset(_inner, _foot + 15),
      Offset(_right, _foot),
    ], Color.lerp(MarketColors.maskDeep, bgDeep, .5)!);
    _face(canvas, const [
      Offset(-_inner, _top + 15),
      Offset(_inner, _top + 15),
      Offset(_inner, _foot + 15),
      Offset(-_inner, _foot + 15),
    ], MarketColors.maskRed);
    final band = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = MarketColors.maskGold;
    for (final y in const [_top + 14.0, _foot - 12.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(_left, y)
          ..lineTo(-_inner, y + 15)
          ..lineTo(_inner, y + 15)
          ..lineTo(_right, y),
        band,
      );
    }
    drawKanji(canvas, '吉', const Offset(0, 24), 46, MarketColors.mask);
  }

  /// The slip unfolds beside the show that is on it.
  void _reveal(Canvas canvas, Slip slip, double high) {
    final open = KageMotion.enter.transform(_part(out.value, .3, .75));
    if (open == 0) return;
    final bad = slip.luck == Luck.bad;
    final come = KageMotion.enter.transform(_part(out.value, .7, 1));
    final wide = high * .33, tall = high * 1.12;
    final picture = Size(tall * .68, tall);
    const gap = 18.0;
    final both = wide + gap + picture.width;
    final left = bad
        ? room.center.dx - wide / 2
        : room.center.dx - wide / 2 + (wide - both) / 2 * come;
    final top = room.center.dy - tall / 2 + 14;
    final paper = Rect.fromLTWH(left, top, wide, tall);
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTWH(
          paper.left - 20,
          paper.top - 20,
          paper.width + 40,
          paper.height * open + 20,
        ),
      );
    paintSlip(canvas, paper, slip.luck.kanji);
    canvas.restore();
    if (bad || come == 0) return;
    final cover = Rect.fromLTWH(
      paper.right + gap,
      top,
      picture.width,
      picture.height,
    );
    canvas
      ..save()
      ..translate(cover.left, cover.center.dy)
      // It turns out from behind the slip.
      ..scale(come, 1)
      ..translate(-cover.left, -cover.center.dy);
    paintCover(canvas, goods[this.cover ?? ''], cover, 8);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Box old) =>
      old.filled != filled ||
      old.slip != slip ||
      old.tied != tied ||
      old.focused != focused ||
      old.room != room;
}
