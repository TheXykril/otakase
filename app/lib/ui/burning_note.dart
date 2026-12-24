import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../desktop/desktop_core.dart';
import 'components.dart';
import 'gold_fire.dart';

/// Says what something on the page is: the page goes dark but for that
/// thing, a big kanji cracks, and the fire in the crack runs to the thing
/// and sets it alight.
class BurningNote extends StatefulWidget {
  const BurningNote({
    super.key,
    required this.kanji,
    required this.title,
    required this.text,
    required this.go,
    required this.onGo,
    this.goKey,
    this.stopKey,
    this.onStop,
    this.count,
    this.spot,
    this.round = KageRadius.tile,
    this.overVideo = false,
  });
  final String kanji, title, text;

  /// The button or key that goes on, and the one that ends all notes.
  final String go;
  final VoidCallback onGo;
  final VoidCallback? onStop;
  final Key? goKey, stopKey;

  /// Which note this is, such as "1 of 4".
  final String? count;

  /// What it is about, where it is in here and how round its corners are.
  final Rect? spot;
  final double round;

  /// Lets more of the page through, and without a [spot] lies at its foot.
  final bool overVideo;

  @override
  State<BurningNote> createState() => _BurningNoteState();
}

class _BurningNoteState extends State<BurningNote>
    with SingleTickerProviderStateMixin {
  late final clock = FireClock(this);
  bool? still;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = MediaQuery.disableAnimationsOf(context);
    if (now != still) clock.light(still: still = now);
  }

  @override
  void didUpdateWidget(BurningNote old) {
    super.didUpdateWidget(old);
    if (old.kanji != widget.kanji) clock.light(still: still!);
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Stage(
    clock: clock,
    kanji: widget.kanji,
    spot: widget.spot,
    round: widget.round,
    overVideo: widget.overVideo,
    screen: AppLayout.screenOf(context),
    safe: MediaQuery.viewPaddingOf(context),
    child: RepaintBoundary(
      child: Semantics(
        container: true,
        liveRegion: true,
        child: SingleChildScrollView(child: words(context)),
      ),
    ),
  );

  Widget words(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Heading(
        child: Text(widget.title, style: roleStyle(context, TextRole.display)),
      ),
      const SizedBox(height: KageSpace.s2),
      Text(widget.text, style: roleStyle(context, TextRole.body)),
      const SizedBox(height: KageSpace.s4),
      Wrap(
        spacing: AppLayout.tvOf(context) ? KageSpace.s5 : KageSpace.s4,
        runSpacing: KageSpace.s2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...buttons(context),
          if (widget.count case final count?)
            Text(count, style: roleStyle(context, TextRole.kicker)),
        ],
      ),
    ],
  );

  List<Widget> buttons(BuildContext context) {
    final wide = AppLayout.tvOf(context), onStop = widget.onStop;
    if (wide && !isDesktop) {
      return [
        if (onStop != null) KeyHint('Back', 'Stop', onTap: onStop),
        KeyHint('OK', widget.go, onTap: widget.onGo),
      ];
    }
    return [
      FrameOutdent(
        child: AppButton(
          key: widget.goKey,
          label: widget.go,
          filled: true,
          isTV: wide,
          autofocus: isDesktop,
          onPressed: widget.onGo,
        ),
      ),
      if (onStop != null)
        AppButton(
          key: widget.stopKey,
          label: 'Stop',
          variant: ButtonVariant.text,
          isTV: wide,
          onPressed: onStop,
        ),
    ];
  }
}

/// Where the kanji and the words of a note go round what it is about.
class NotePlan {
  const NotePlan(this.words, {this.kanji, this.lit = true});
  final Rect words;

  /// Left out where there is no room for a big one.
  final Rect? kanji;

  /// Whether the thing stays in sight. Where the words fill the screen it
  /// goes dark behind them.
  final bool lit;

  /// [tall] is how high the words are at a width.
  factory NotePlan.of({
    required Size size,
    required EdgeInsets safe,
    required TypeScreen screen,
    required Rect? spot,
    required double Function(double width) tall,
    bool low = false,
  }) {
    final (margin, most, line) = switch (screen) {
      TypeScreen.phone => (20.0, 300.0, 400.0),
      TypeScreen.desktop => (40.0, 420.0, 640.0),
      TypeScreen.tv => (56.0, 440.0, 640.0),
    };
    final room = Rect.fromLTRB(
      safe.left + margin,
      safe.top + margin * .6,
      size.width - safe.right - margin,
      size.height - safe.bottom - margin * .6,
    );
    final wide = size.width >= 700;
    Rect at(double left, double top, double width) =>
        Rect.fromLTWH(left, top, width, math.min(tall(width), room.height));

    /// A square of kanji, unless it would be small.
    Rect? square(double size, Offset Function(double size) place) {
      final fits = math.min(most, size);
      return fits < 110 ? null : place(fits) & Size.square(fits);
    }

    /// With no thing to stand beside, or no room left beside it.
    NotePlan alone() {
      final width = math.min(line, wide ? room.width * .6 : room.width);
      final high = math.min(tall(width), room.height);
      final kanji = square(
        wide
            ? math.min(room.height * .8, room.width - width - _apart * 1.6)
            : room.height - high - _apart,
        (size) => wide
            ? Offset(
                room.center.dx - (size + _apart * 1.6 + width) / 2,
                room.center.dy - size / 2,
              )
            : Offset(
                room.center.dx - size / 2,
                room.center.dy - (size + _apart + high) / 2,
              ),
      );
      final words = kanji == null
          ? room.center - Offset(width / 2, high / 2)
          : wide
          ? Offset(kanji.right + _apart * 1.6, room.center.dy - high / 2)
          : Offset(room.center.dx - width / 2, kanji.bottom + _apart);
      return NotePlan(at(words.dx, words.dy, width), kanji: kanji, lit: false);
    }

    if (spot == null) {
      if (!low) return alone();
      final width = math.min(line, room.width * .6), high = tall(width);
      final kanji = math.min(most * .6, room.height * .4);
      final left = room.center.dx - (kanji + _apart + width) / 2;
      final middle = room.bottom - math.max(kanji, high) / 2;
      return NotePlan(
        at(left + kanji + _apart, middle - high / 2, width),
        kanji: Offset(left, middle - kanji / 2) & Size.square(kanji),
      );
    }

    // Flames stand on the thing, so there is more room over it than under.
    final over = Rect.fromLTRB(
      room.left,
      room.top,
      room.right,
      spot.top - _above(screen),
    );
    final under = Rect.fromLTRB(
      room.left,
      spot.bottom + _apart,
      room.right,
      room.bottom,
    );
    final main = over.height >= under.height ? over : under;
    final up = main == over;

    if (isTallAndThin(spot) && spot.center.dx < size.width / 2) {
      final left = spot.right + _apart + 4;
      final width = math.min(line, room.right - left);
      final top = spot.top + (wide ? 36 : 4);
      if (width >= 220 && tall(width) <= room.bottom - top) {
        final words = at(left, top, width);
        return NotePlan(
          words,
          kanji: wide
              ? square(
                  room.right - words.right - _apart * 2,
                  (size) => Offset(
                    room.right - size,
                    (spot.top - size * .55).clamp(room.top, room.bottom - size),
                  ),
                )
              : square(
                  over.height + 14,
                  // It runs off the screen a little.
                  (z) => Offset(size.width - z * .89, over.bottom + 14 - z),
                ),
        );
      }
    }

    if (!wide) {
      final high = tall(room.width);
      if (high > main.height) return alone();
      final kanji = square(
        main.height - high - _apart,
        (z) => Offset(
          spot.center.dx > size.width * .62
              ? room.left - z * .04
              : size.width - z * .89,
          up ? main.bottom - z : main.top,
        ),
      );
      return NotePlan(
        at(
          room.left,
          up
              ? (kanji?.top ?? main.bottom + _apart) - _apart - high
              : (kanji?.bottom ?? main.top - _apart) + _apart,
          room.width,
        ),
        kanji: kanji,
      );
    }

    final beside = spot.height < 200 && main.height < room.height * .45;
    if (spot.center.dx > size.width * .58 && beside) {
      final free = spot.left - _apart - room.left;
      var width = math.min(line, free * .5);
      if (tall(width) > room.height) width = free;
      final high = tall(width);
      final words = at(
        room.left,
        room.center.dy - math.min(high, room.height) / 2,
        width,
      );
      return NotePlan(
        words,
        kanji: square(
          math.min(room.height * .8, spot.left - words.right - _apart * 3),
          (size) => Offset(words.right + _apart, room.center.dy - size / 2),
        ),
      );
    }

    if (spot.center.dx < size.width * .4) {
      final width = math.min(line, room.width * .5), high = tall(width);
      final left = spot.left.clamp(room.left, room.right - width);
      if (high <= main.height) {
        final words = at(
          left,
          high <= over.height ? over.bottom - high : under.top,
          width,
        );
        return NotePlan(
          words,
          kanji: square(
            math.min(
              room.height * .8,
              room.right - math.max(words.right, spot.right) - _apart * 2,
            ),
            (size) => Offset(
              room.right - size,
              ((spot.center.dy + room.center.dy - size) / 2).clamp(
                room.top,
                room.bottom - size,
              ),
            ),
          ),
        );
      }
    }

    final width = math.min(line, room.width), high = tall(width);
    if (high > main.height) return alone();
    final lead = math.min(_apart * 1.6, main.height * .1);
    final z = math.min(main.height - lead, room.width - width - _apart * 1.6);
    // The words never lie between the kanji and the thing.
    final after = spot.center.dx > room.right - width;
    final kanji = square(z, (size) {
      final all = size + _apart * 1.6 + width;
      return Offset(
        (spot.center.dx - size * .8).clamp(
          after ? room.left + all - size : room.left,
          after ? room.right - size : room.right - all,
        ),
        up ? main.bottom - lead - size : main.top + lead,
      );
    });
    if (kanji == null) {
      return NotePlan(
        at(
          (spot.center.dx - width / 2).clamp(room.left, room.right - width),
          up ? main.bottom - high : main.top,
          width,
        ),
      );
    }
    return NotePlan(
      at(
        after ? kanji.left - _apart * 1.6 - width : kanji.right + _apart * 1.6,
        (kanji.center.dy - high / 2).clamp(main.top, main.bottom - high),
        width,
      ),
      kanji: kanji,
    );
  }

  static const _apart = 28.0;

  /// How much room the flames on top of the thing get.
  static double _above(TypeScreen screen) =>
      screen == TypeScreen.phone ? 54 : 64;

  /// A book spine: the words fit beside it.
  static bool isTallAndThin(Rect spot) =>
      spot.height >= 180 && spot.width < spot.height / 2;
}

/// Lays the words out by the [NotePlan] and paints everything under them.
class _Stage extends SingleChildRenderObjectWidget {
  const _Stage({
    required this.clock,
    required this.kanji,
    required this.spot,
    required this.round,
    required this.overVideo,
    required this.screen,
    required this.safe,
    required super.child,
  });
  final FireClock clock;
  final String kanji;
  final Rect? spot;
  final double round;
  final bool overVideo;
  final TypeScreen screen;
  final EdgeInsets safe;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderStage(this);
  @override
  void updateRenderObject(BuildContext context, _RenderStage stage) =>
      stage.look = this;
}

class _RenderStage extends RenderShiftedBox {
  _RenderStage(this._look) : super(null);

  _Stage _look;
  set look(_Stage look) {
    final old = _look;
    _look = look;
    if (old.kanji != look.kanji ||
        old.spot != look.spot ||
        old.round != look.round ||
        old.overVideo != look.overVideo ||
        old.screen != look.screen ||
        old.safe != look.safe) {
      markNeedsLayout();
    }
  }

  BurningMark? mark;
  RRect? thing;
  List<FireLine> fire = const [];

  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _look.clock.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _look.clock.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    mark?.dispose();
    super.dispose();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    final child = this.child!, look = _look;
    final plan = NotePlan.of(
      size: size,
      safe: look.safe,
      screen: look.screen,
      spot: look.spot,
      tall: child.getMinIntrinsicHeight,
      low: look.overVideo,
    );
    child.layout(BoxConstraints.tight(plan.words.size));
    (child.parentData! as BoxParentData).offset = plan.words.topLeft;
    kindle(plan);
    markNeedsPaint();
  }

  /// Lays the fuse: through the kanji, on to the thing and round it.
  void kindle(NotePlan plan) {
    mark?.dispose();
    mark = null;
    final spot = plan.lit ? _look.spot : null, kanji = plan.kanji;
    thing = spot == null
        ? null
        : RRect.fromRectAndRadius(
            spot,
            Radius.circular(math.min(_look.round, spot.shortestSide / 2)),
          );
    final from = kanji?.center ?? spot?.topCenter;
    final to = spot == null || from == null
        ? null
        : NotePlan.isTallAndThin(spot)
        ? spot.topCenter
        : _nearest(spot, from);
    final big = _look.screen == TypeScreen.phone ? 1.0 : 1.2;
    var lit = .25;
    fire = [];
    if (kanji != null) {
      final broken = mark = BurningMark(
        _look.kanji,
        box: kanji,
        toward: to ?? kanji.bottomLeft,
      );
      fire.addAll(broken.cracks);
      lit = broken.to;
      if (to != null) {
        fire.add(
          FireLine(
            jaggedPath(broken.end, to, seed: _look.kanji.codeUnitAt(0)),
            from: lit,
            to: lit += .3,
            tall: 26 * big,
          ),
        );
      }
    }
    if (thing != null && to != null) {
      fire.addAll(
        FireLine.round(
          thing!,
          near: to,
          from: lit,
          to: lit + .45,
          tall: (spot!.height * .2 + 14).clamp(30, 56) * big,
        ),
      );
    }
  }

  static Offset _nearest(Rect spot, Offset from) {
    final inside = spot.deflate(math.min(20, spot.shortestSide / 3));
    final x = from.dx.clamp(inside.left, inside.right);
    final y = from.dy.clamp(inside.top, inside.bottom);
    if (from.dy < spot.top) return Offset(x, spot.top);
    if (from.dy > spot.bottom) return Offset(x, spot.bottom);
    return Offset(from.dx < spot.center.dx ? spot.left : spot.right, y);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..clipRect(Offset.zero & size);
    final all = Offset.zero & size, clock = _look.clock;
    if (_look.overVideo && _look.spot == null) {
      canvas.drawRect(
        all,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bgDeepClear, bgDeep90],
            stops: [.35, .7],
          ).createShader(all),
      );
    } else {
      final dark = Path()
        ..addRect(all)
        ..fillType = PathFillType.evenOdd;
      if (thing case final thing?) dark.addRRect(thing);
      canvas.drawPath(
        dark,
        Paint()..color = _look.overVideo ? bgDeep70 : bgDeep90,
      );
    }
    mark?.paint(canvas, clock.seconds);
    paintFire(
      canvas,
      fire,
      seconds: clock.seconds,
      flames: clock.flames,
      front: thing,
    );
    canvas.restore();
    super.paint(context, offset);
  }
}
