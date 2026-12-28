import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'components.dart';
import 'gold_fire.dart';
import '../words/words.dart';

/// Gives [builder] the time of a fire that burns while this is on the page.
/// Without animations it stands still.
class Burning extends StatefulWidget {
  const Burning({
    super.key,
    required this.builder,
    this.burns = KageMotion.fireBurn,
  });
  final Widget Function(FireClock clock) builder;

  /// How long until it sinks to a glow. Null burns on.
  final Duration? burns;

  @override
  State<Burning> createState() => _BurningState();
}

class _BurningState extends State<Burning> with SingleTickerProviderStateMixin {
  late final clock = FireClock(this, burns: widget.burns);
  bool? still;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = MediaQuery.disableAnimationsOf(context);
    if (now != still) clock.light(still: still = now);
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: widget.builder(clock));
}

/// Molten gold behind [child].
class GoldCloth extends StatelessWidget {
  const GoldCloth({super.key, this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) => Burning(
    builder: (clock) => CustomPaint(
      painter: _Cloth(clock),
      child: child == null ? null : RepaintBoundary(child: child),
    ),
  );
}

class _Cloth extends CustomPainter {
  _Cloth(this.clock) : super(repaint: clock);
  final FireClock clock;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.drawRect(
      box,
      Paint()
        ..shader = MoltenGold.shader(
          box,
          seconds: clock.seconds,
          grain: 110,
          heat: clock.heat,
        ),
    );
  }

  @override
  bool shouldRepaint(_Cloth old) => old.clock != clock;
}

/// An edge of molten gold around [child], with its light on the page.
class GoldFrame extends StatelessWidget {
  const GoldFrame({
    super.key,
    required this.corners,
    this.lit = true,
    required this.child,
  });
  final BorderRadius corners;

  /// Without it there is only [child], and the gold comes in once it is set.
  final bool lit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget gold(Widget Function() build) => Positioned.fill(
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: lit ? 1 : 0,
          duration: KageMotion.slow,
          curve: KageMotion.enter,
          child: lit ? build() : null,
        ),
      ),
    );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        gold(
          () => DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: corners,
              boxShadow: [
                BoxShadow(
                  color: sealGold.withValues(alpha: .45),
                  blurRadius: 18,
                  // Nothing under a picture that is still fading in.
                  blurStyle: BlurStyle.outer,
                ),
              ],
            ),
          ),
        ),
        child,
        gold(
          () => Burning(
            builder: (clock) => CustomPaint(painter: _Edge(corners, clock)),
          ),
        ),
      ],
    );
  }
}

class _Edge extends CustomPainter {
  _Edge(this.corners, this.clock) : super(repaint: clock);
  final BorderRadius corners;
  final FireClock clock;
  static const _width = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.drawRRect(
      corners.toRRect(box).deflate(_width / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _width
        ..shader = MoltenGold.shader(
          box,
          seconds: clock.seconds,
          grain: 90,
          heat: clock.heat,
        ),
    );
  }

  @override
  bool shouldRepaint(_Edge old) => old.corners != corners || old.clock != clock;
}

Duration _burns(bool lasting) =>
    lasting ? KageMotion.fireLast : KageMotion.fireBurn;

/// How far something got, in gold.
class GoldBar extends StatelessWidget {
  const GoldBar(
    this.value, {
    super.key,
    this.height = 3,
    this._track,
    this.burning = false,
    this.lasting = false,
    this.round = 0,
  });

  /// From 0 to 1.
  final double value;
  final double height;
  final Color? _track;
  Color get track => _track ?? line;

  /// The gold is molten: this is the one that is going on now.
  final bool burning;

  /// It flows for long before it sinks to a glow.
  final bool lasting;

  /// How round its ends are.
  final double round;

  @override
  Widget build(BuildContext context) =>
      burning ? Burning(burns: _burns(lasting), builder: bar) : bar(null);

  Widget bar(FireClock? clock) => SizedBox(
    width: double.infinity,
    height: height,
    child: CustomPaint(painter: _Bar(value.clamp(0, 1), track, round, clock)),
  );
}

class _Bar extends CustomPainter {
  _Bar(this.value, this.track, this.round, this.clock) : super(repaint: clock);
  final double value, round;
  final Color track;
  final FireClock? clock;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(round);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      Paint()..color = track,
    );
    if (value == 0) return;
    final box = Rect.fromLTWH(0, 0, size.width * value, size.height);
    final gold = RRect.fromRectAndRadius(box, radius);
    if (clock case final clock?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(math.max(0, box.right - 14), 0, box.right, box.bottom),
          radius,
        ),
        Paint()
          ..color = sealGold.withValues(alpha: .4 + .3 * clock.heat)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    canvas.drawRRect(
      gold,
      Paint()
        ..shader = clock == null
            ? LinearGradient(
                colors: [sealGold, sealGold, sealGlint],
                stops: [0, .6, 1],
              ).createShader(box)
            : MoltenGold.shader(
                box,
                seconds: clock!.seconds,
                grain: 11,
                heat: clock!.heat,
                along: true,
              ),
    );
  }

  @override
  bool shouldRepaint(_Bar old) =>
      old.value != value ||
      old.track != track ||
      old.round != round ||
      old.clock != clock;
}

/// A big number or kanji with molten gold flowing in it.
class MoltenMark extends StatelessWidget {
  const MoltenMark(
    this.mark, {
    super.key,
    required this.style,
    this.lasting = false,
  });

  /// In the face of the red kanji.
  MoltenMark.kanji(
    this.mark, {
    super.key,
    required double size,
    this.lasting = false,
  }) : style = TextStyle(
         fontFamily: 'NotoSerifJP',
         fontFamilyFallback: const ['NotoSansJP'],
         fontWeight: FontWeight.w900,
         fontSize: size,
         height: 1,
       );
  final String mark;
  final TextStyle style;
  final bool lasting;

  @override
  Widget build(BuildContext context) {
    // The gold lies on the text only if both are set the same way.
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    return Stack(
      children: [
        // It never moves, so its soft light is drawn once.
        Text(
          mark,
          textScaler: TextScaler.noScaling,
          style: style.copyWith(
            color: sealGold,
            shadows: [
              Shadow(
                color: sealGold.withValues(alpha: .5),
                blurRadius: style.fontSize! * .11,
              ),
            ],
          ),
        ),
        Positioned.fill(
          child: Burning(
            burns: _burns(lasting),
            builder: (clock) =>
                CustomPaint(painter: _Molten(mark, style, clock)),
          ),
        ),
      ],
    );
  }
}

class _Molten extends CustomPainter {
  _Molten(this.mark, this.style, this.clock) : super(repaint: clock);
  final String mark;
  final TextStyle style;
  final FireClock clock;
  late final TextPainter text = TextPainter(
    text: TextSpan(
      text: mark,
      style: style.copyWith(color: sealGold),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    // Some faces reach out of their line.
    final all = box.inflate(size.height * .1);
    canvas.saveLayer(all, Paint());
    text.paint(canvas, Offset.zero);
    canvas
      ..drawRect(
        all,
        Paint()
          ..blendMode = BlendMode.srcIn
          ..shader = MoltenGold.shader(
            box,
            seconds: clock.seconds,
            grain: size.height * .36,
            heat: clock.heat,
          ),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Molten old) =>
      old.mark != mark || old.style != style || old.clock != clock;
}

/// What a screen shows while an episode or film gets ready.
class LoadingMark extends StatelessWidget {
  const LoadingMark({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Loading'),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: MoltenMark.kanji('任', size: size, lasting: true),
        ),
        // The gold stands still, and a slow source must not look frozen.
        if (MediaQuery.disableAnimationsOf(context)) ...[
          const SizedBox(height: 24),
          const ExcludeSemantics(
            child: SizedBox(width: 160, child: WorkingLine()),
          ),
        ],
      ],
    ),
  );
}

/// A mark in its frame, both of molten gold: 完 on a finished show.
class GoldStamp extends StatelessWidget {
  const GoldStamp(this.mark, {super.key, required this.size});
  final String mark;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: bgDeep90,
        borderRadius: BorderRadius.circular(size * _Stamp.round),
      ),
      child: Burning(
        burns: KageMotion.fireLast,
        builder: (clock) => CustomPaint(painter: _Stamp(mark, clock)),
      ),
    ),
  );
}

class _Stamp extends CustomPainter {
  _Stamp(this.mark, this.clock) : super(repaint: clock);
  final String mark;
  final FireClock clock;
  static const round = .13, _frame = .035;
  TextPainter? _text;

  /// The mark at this size, set once and not for every picture.
  TextPainter _set(double tall) {
    final size = tall * .72;
    if (_text case final text? when text.text!.style!.fontSize == size) {
      return text;
    }
    _text?.dispose();
    return _text = TextPainter(
      text: TextSpan(
        text: mark,
        style: TextStyle(
          fontFamily: 'NotoSerifJPStamp',
          fontFamilyFallback: const ['NotoSansJP'],
          fontWeight: FontWeight.w700,
          fontSize: size,
          height: 1,
          color: sealGold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final tall = size.height, frame = tall * _frame;
    final text = _set(tall);
    canvas
      ..saveLayer(box, Paint())
      ..drawRRect(
        RRect.fromRectAndRadius(
          box,
          Radius.circular(tall * round),
        ).deflate(frame / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = frame
          ..color = sealGold,
      );
    text.paint(canvas, box.center - Offset(text.width / 2, text.height / 2));
    canvas
      ..drawRect(
        box,
        Paint()
          ..blendMode = BlendMode.srcIn
          ..shader = MoltenGold.shader(
            box,
            seconds: clock.seconds,
            grain: tall * .36,
            heat: clock.heat,
          ),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Stamp old) => old.mark != mark || old.clock != clock;
}

/// The cover of a finished show: it was broken, and gold holds it together.
/// The gold runs through as [mend] goes from 0 to 1, and stays molten.
class MendedCover extends StatelessWidget {
  const MendedCover(
    this.cover, {
    super.key,
    required this.height,
    required this.mend,
  });
  final String cover;
  final double height;
  final Animation<double> mend;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(KageRadius.poster),
    child: Stack(
      children: [
        CoverImage(cover, width: height * 2 / 3, height: height),
        Positioned.fill(
          child: Burning(
            burns: KageMotion.fireLast,
            builder: (clock) => CustomPaint(painter: _Seams(mend, clock)),
          ),
        ),
      ],
    ),
  );
}

class _Seams extends CustomPainter {
  _Seams(this.mend, this.clock)
    : super(repaint: Listenable.merge([mend, clock]));
  final Animation<double> mend;
  final FireClock clock;

  /// From where to where on the cover, when the gold is there and how wide
  /// it lies.
  static const _cracks = [
    (Offset(1, .12), Offset(0, .62), 0.0, .6, 1.0),
    (Offset(.52, .37), Offset(.7, 1), .3, .85, .75),
    (Offset(.24, .5), Offset(.3, 0), .45, 1.0, .55),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(Offset place) =>
        Offset(place.dx * size.width, place.dy * size.height);
    final wide = size.height * .013;
    Paint line(double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width;
    final lines = [
      for (final (i, (from, to, start, end, share)) in _cracks.indexed)
        (jaggedPath(at(from), at(to), seed: i * 7 + 3), start, end, share),
    ];
    for (final (path, _, _, share) in lines) {
      canvas.drawPath(path, line(wide * share + 1.5)..color = sealChar);
    }
    final gold = MoltenGold.shader(
      Offset.zero & size,
      seconds: clock.seconds,
      grain: size.height * .12,
      heat: clock.heat,
    );
    for (final (path, start, end, share) in lines) {
      final ran = ((mend.value - start) / (end - start)).clamp(0.0, 1.0);
      if (ran == 0) continue;
      final metric = path.computeMetrics().first;
      canvas.drawPath(
        metric.extractPath(0, metric.length * ran),
        line(wide * share)..shader = gold,
      );
      if (ran == 1) continue;
      final head = metric.getTangentForOffset(metric.length * ran)!.position;
      canvas.drawCircle(
        head,
        wide * 2.4,
        Paint()
          ..color = sealGlint
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, wide),
      );
    }
  }

  @override
  bool shouldRepaint(_Seams old) => old.mend != mend || old.clock != clock;
}
