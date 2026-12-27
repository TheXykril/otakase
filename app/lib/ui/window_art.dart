// What Lit windows is drawn with: the night over the street, a house, a
// window with its bars, and the curtain of the own one.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/lit_windows.dart';
import 'components.dart';
import 'profiles_page.dart' show ProfileKanji;
import '../words/words.dart';

/// The sky with its moon and the hills under it, down to the street.
class NightSky extends CustomPainter {
  const NightSky({this.hills = true});

  /// A phone shows the house from too near for hills and a moon.
  final bool hills;

  static const _ridge = [
    (0.0, 1.0),
    (.07, 0.0),
    (.15, 1.0),
    (.26, .35),
    (.36, 1.0),
    (.5, -.1),
    (.63, 1.0),
    (.77, .15),
    (.88, 1.0),
    (1.0, .3),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: StreetColors.sky,
        ).createShader(all),
    );
    if (!hills) return;
    final top = size.height * .4, rise = size.height * .1;
    final path = Path()..moveTo(0, size.height);
    for (final (x, down) in _ridge) {
      path.lineTo(size.width * x, top + rise * down);
    }
    canvas.drawPath(
      path
        ..lineTo(size.width, size.height)
        ..close(),
      Paint()..color = StreetColors.hills,
    );
    // Left of whatever stands at the end of the heading.
    final r = math.min(size.height * .075, 40.0);
    final at = Offset(size.width * .66, size.height * .25);
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: at, radius: r)),
        Path()..addOval(
          Rect.fromCircle(
            center: at + Offset(r * .56, -r * .34),
            radius: r * .86,
          ),
        ),
      ),
      Paint()..color = StreetColors.light,
    );
    // The ground, where the page ends a little above the screen's edge.
    canvas.drawRect(
      Rect.fromLTRB(0, size.height * .9, size.width, size.height),
      Paint()..color = bgDeep,
    );
  }

  @override
  bool shouldRepaint(NightSky old) => old.hills != hills;
}

/// A house of the street: how wide it is, how low its roof starts, and its
/// window in it, all in the 1280 the street is drawn in.
class HouseShape {
  const HouseShape(
    this.width,
    this.top,
    this.window, {
    required this.panes,
    this.parted = false,
  });
  final double width, top;
  final Rect window;

  /// How many panes lie beside each other, over two rows.
  final int panes;

  /// Two windows with a piece of wall between them.
  final bool parted;

  /// How high the street is, and how far a roof reaches over the wall.
  static const height = 350.0, eaves = 24.0, roof = 34.0;

  static const all = [
    HouseShape(240, 48, Rect.fromLTWH(34, 140, 170, 110), panes: 3),
    HouseShape(330, 0, Rect.fromLTWH(38, 90, 254, 160), panes: 4),
    HouseShape(250, 36, Rect.fromLTWH(34, 126, 182, 122), panes: 3),
    HouseShape(
      300,
      62,
      Rect.fromLTWH(36, 152, 228, 98),
      panes: 4,
      parted: true,
    ),
  ];

  /// Where the wall of the house at [i] starts, and how wide the street is
  /// with [count] houses.
  static double left(int i) {
    var x = 40.0;
    for (var n = 0; n < i; n++) {
      x += all[n % all.length].width + _gaps[n % all.length];
    }
    return x;
  }

  static const _gaps = [26.0, 28.0, 26.0, 40.0];

  static double street(int count) =>
      left(count) - _gaps[(count - 1) % all.length] + 40;
}

/// The wall and roof of a house. The wall goes down to the end of the box.
class HouseFront extends CustomPainter {
  const HouseFront(this.shape, this.scale);
  final HouseShape shape;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    final top = shape.top, width = shape.width;
    canvas
      ..drawRect(
        Rect.fromLTRB(0, top + HouseShape.roof - 1, width, size.height / scale),
        Paint()..color = StreetColors.wall,
      )
      ..drawPath(
        Path()
          ..moveTo(-HouseShape.eaves, top + HouseShape.roof)
          ..lineTo(18, top)
          ..lineTo(width - 18, top)
          ..lineTo(width + HouseShape.eaves, top + HouseShape.roof)
          ..close(),
        Paint()..color = StreetColors.roof,
      );
  }

  @override
  bool shouldRepaint(HouseFront old) =>
      old.shape != shape || old.scale != scale;
}

/// A window from outside: the picture of what plays behind its bars, with
/// its light on the wall, or nothing but the dark. It fills its box.
class LitWindow extends StatelessWidget {
  const LitWindow({
    super.key,
    this.light,
    this.panes = 3,
    this.parted = false,
    this.ring,
  });
  final Light? light;
  final int panes;
  final bool parted;

  /// The frame around the chosen one.
  final Color? ring;

  /// How far the ring lies outside the window.
  static const ringRoom = 9.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      final art = light?.playing.art ?? '';
      final bars = WindowBars(
        panes: panes,
        parted: parted,
        ring: ring,
        lit: light != null,
      );
      return CustomPaint(
        painter: WindowGlow(lit: light != null),
        foregroundPainter: bars,
        child: ClipPath(
          clipper: _Openings(bars),
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : KageMotion.hero,
            child: light == null
                ? const ColoredBox(
                    key: ValueKey('dark'),
                    color: StreetColors.dark,
                    child: SizedBox.expand(),
                  )
                : ColoredBox(
                    key: ValueKey(art),
                    color: StreetColors.light,
                    child: SizedBox.expand(
                      child: art.isEmpty
                          ? null
                          : Opacity(
                              opacity: .82,
                              child: CoverImage(
                                art,
                                width: size.width,
                                height: size.height,
                                banner: true,
                              ),
                            ),
                    ),
                  ),
          ),
        ),
      );
    },
  );
}

/// The light a window throws on its wall.
class WindowGlow extends CustomPainter {
  const WindowGlow({required this.lit});
  final bool lit;

  @override
  void paint(Canvas canvas, Size size) {
    if (!lit) return;
    canvas.drawRect(
      (Offset.zero & size).inflate(4),
      Paint()
        ..color = StreetColors.glow.withValues(alpha: .42)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.height * .16),
    );
  }

  @override
  bool shouldRepaint(WindowGlow old) => old.lit != lit;
}

/// The frame and the bars of a window.
class WindowBars extends CustomPainter {
  const WindowBars({
    required this.panes,
    this.parted = false,
    this.ring,
    this.lit = false,
  });
  final int panes;
  final bool parted, lit;
  final Color? ring;
  static const _frame = 5.0, _bar = 4.0;

  /// The windows in the box: one, or two with wall between them.
  List<Rect> openings(Size size) {
    final all = Offset.zero & size;
    if (!parted) return [all];
    final wide = (size.width - size.width * .09) / 2;
    return [
      Rect.fromLTWH(0, 0, wide, size.height),
      Rect.fromLTWH(size.width - wide, 0, wide, size.height),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final wood = Paint()..color = StreetColors.frame;
    final frame = Paint()
      ..color = StreetColors.frame
      ..style = PaintingStyle.stroke
      ..strokeWidth = _frame;
    for (final opening in openings(size)) {
      final columns = parted ? panes ~/ 2 : panes;
      for (var i = 1; i < columns; i++) {
        final x = opening.left + opening.width * i / columns;
        canvas.drawRect(
          Rect.fromLTWH(x - _bar / 2, 0, _bar, size.height),
          wood,
        );
      }
      canvas
        ..drawRect(
          Rect.fromLTWH(
            opening.left,
            size.height / 2 - _bar / 2,
            opening.width,
            _bar,
          ),
          wood,
        )
        ..drawRect(opening.deflate(_frame / 2 - .5), frame);
    }
    if (ring case final color?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).inflate(LitWindow.ringRoom - 2.5),
          const Radius.circular(KageRadius.thumb),
        ),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(WindowBars old) =>
      old.panes != panes ||
      old.parted != parted ||
      old.ring != ring ||
      old.lit != lit;
}

class _Openings extends CustomClipper<Path> {
  const _Openings(this.bars);
  final WindowBars bars;
  @override
  Path getClip(Size size) {
    final path = Path();
    for (final opening in bars.openings(size)) {
      path.addRect(opening);
    }
    return path;
  }

  @override
  bool shouldReclip(_Openings old) => old.bars.parted != bars.parted;
}

/// Who lives behind a window: their kanji on their colour, and their name.
/// Without [who] it waits for the next friend.
class DoorPlate extends StatelessWidget {
  const DoorPlate(this.who, {super.key, required this.lit, this.size = 24});
  final Neighbour? who;
  final bool lit;

  /// How wide the plate with the kanji is.
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: size,
        height: size * 1.26,
        decoration: BoxDecoration(
          color: switch (who?.color ?? 0) {
            _ when !lit => StreetColors.plate,
            0 => shu,
            final own => Color(own),
          },
          borderRadius: BorderRadius.circular(KageRadius.tag),
        ),
        alignment: Alignment.center,
        child: switch (who) {
          final who? => ProfileKanji(
            who.mark,
            size: size * .68,
            color: lit ? bgDeep : StreetColors.asleep,
          ),
          null => Icon(
            LucideIcons.plus,
            size: size * .8,
            color: StreetColors.asleep,
          ),
        },
      ),
      SizedBox(width: size * .38),
      Flexible(
        child: Text(
          who?.name ?? tr('Add a friend'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: roleStyle(
            context,
            TextRole.label,
            color: lit ? fgBright : StreetColors.asleep,
          ),
        ),
      ),
    ],
  );
}

/// The own window from inside, with its curtain drawn or pulled aside.
class CurtainWindow extends StatelessWidget {
  const CurtainWindow({super.key, required this.open, required this.width});
  final bool open;
  final double width;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: open ? tr('The curtain is open') : tr('The curtain is closed'),
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: open ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : KageMotion.curtain,
      curve: KageMotion.pageSwing,
      builder: (context, aside, _) =>
          CustomPaint(size: Size(width, width * .53), painter: _Curtain(aside)),
    ),
  );
}

class _Curtain extends CustomPainter {
  const _Curtain(this.aside);

  /// How far the curtain is pulled aside, from 0 to 1.
  final double aside;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 308;
    canvas.scale(unit);
    const window = Rect.fromLTWH(19, 12, 270, 148);
    if (aside > 0) {
      canvas.drawRect(
        window.inflate(4),
        Paint()
          ..color = StreetColors.glow.withValues(alpha: .4 * aside)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
      );
    }
    canvas
      ..drawRect(
        window,
        Paint()
          ..color = Color.lerp(StreetColors.dark, StreetColors.light, aside)!,
      )
      ..save()
      ..translate(window.left, window.top);
    const WindowBars(panes: 4).paint(canvas, window.size);
    canvas.restore();
    // A drawn curtain leaves a slit in the middle.
    final wide = 130 - 94 * aside;
    for (final (left, turned) in [
      (window.left - 6, false),
      (window.right + 6 - wide, true),
    ]) {
      _cloth(canvas, Rect.fromLTWH(left, 6, wide, 158), turned: turned);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 308, 8),
        const Radius.circular(KageRadius.tag),
      ),
      Paint()..color = StreetColors.rod,
    );
  }

  void _cloth(Canvas canvas, Rect box, {required bool turned}) {
    final [fold, light] = StreetColors.curtain;
    canvas.drawRect(
      box,
      Paint()
        ..shader = LinearGradient(
          begin: turned ? Alignment.centerRight : Alignment.centerLeft,
          end: turned ? Alignment.centerLeft : Alignment.centerRight,
          colors: [fold, light, fold, light],
          stops: const [0, .4, .7, 1],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(_Curtain old) => old.aside != aside;
}
