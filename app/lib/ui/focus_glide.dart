import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// The frame around the control a remote is on.
@immutable
class FocusFrame {
  const FocusFrame._({
    required this.outset,
    required this.radius,
    required this.colour,
    required this.art,
    required this.shadow,
  });

  /// Around cover art, with a gap that keeps it apart from the picture.
  const FocusFrame.art(double radius, Color colour, {required bool shadow})
    : this._(
        outset: 6,
        radius: radius + 5,
        colour: colour,
        art: 1,
        shadow: shadow ? 1 : 0,
      );

  /// Around a control: 2 px of bright text colour on the edge of its box.
  const FocusFrame.control(double radius)
    : this._(
        outset: -1,
        radius: radius - 1,
        colour: fgBright,
        art: 0,
        shadow: 0,
      );

  /// How far outside the control's box the line runs, and its corner.
  final double outset, radius;
  final Color colour;

  /// How much of the art frame's gap and shadow shows, from 0 to 1.
  final double art, shadow;

  static FocusFrame lerp(FocusFrame a, FocusFrame b, double t) => FocusFrame._(
    outset: lerpDouble(a.outset, b.outset, t)!,
    radius: lerpDouble(a.radius, b.radius, t)!,
    colour: Color.lerp(a.colour, b.colour, t)!,
    art: lerpDouble(a.art, b.art, t)!,
    shadow: lerpDouble(a.shadow, b.shadow, t)!,
  );

  void paint(Canvas canvas, Rect box) {
    RRect at(double outset) =>
        RRect.fromRectAndRadius(box.inflate(outset), Radius.circular(radius));
    Paint line(Color colour, double width) => Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    if (shadow > 0) {
      canvas.drawRRect(
        at(outset).shift(const Offset(4, 3)),
        line(colour.withValues(alpha: .145 * shadow), 2),
      );
    }
    if (art > 0) {
      canvas.drawRRect(at(outset - 3), line(bg.withValues(alpha: art), 8));
    }
    canvas.drawRRect(at(outset), line(colour, 2));
  }

  @override
  bool operator ==(Object other) =>
      other is FocusFrame &&
      other.outset == outset &&
      other.radius == radius &&
      other.colour == colour &&
      other.art == art &&
      other.shadow == shadow;

  @override
  int get hashCode => Object.hash(outset, radius, colour, art, shadow);
}

/// Draws a control's [frame] while it is at rest there.
class FocusFramePainter extends CustomPainter {
  const FocusFramePainter(this.frame);
  final FocusFrame frame;
  @override
  void paint(Canvas canvas, Size size) =>
      frame.paint(canvas, Offset.zero & size);
  @override
  bool shouldRepaint(FocusFramePainter old) => old.frame != frame;
}

/// A control that [FocusGlide] takes the frame to and from.
abstract interface class FocusStop {
  /// Null while the control is not laid out.
  RenderBox? get frameBox;
  FocusFrame get frame;

  /// The frame has arrived, and the control draws it from here on.
  void frameLanded();
}

/// Slides the focus frame from one control to the next, so the eye can follow
/// where the remote went. Focus itself never waits for it, and nothing is
/// drawn or ticks once the frame has arrived.
class FocusGlide extends StatefulWidget {
  const FocusGlide({super.key, required this.child});
  final Widget child;
  @override
  State<FocusGlide> createState() => FocusGlideState();
}

class FocusGlideState extends State<FocusGlide>
    with SingleTickerProviderStateMixin {
  late final Ticker ticker = createTicker(_tick);
  final _moved = ValueNotifier(0);

  /// The control the frame is on or going to.
  FocusStop? _stop;
  FocusScopeNode? _scope;

  /// How far each edge still is from where it goes, and how fast it gets
  /// there. Measured from the control, so the frame rides along when the
  /// page scrolls.
  List<double> _left = const [0, 0, 0, 0], _speed = const [0, 0, 0, 0];
  FocusFrame? _from;
  Duration _now = Duration.zero, _start = Duration.zero;

  bool get _flying => ticker.isActive;

  /// Takes the frame to [stop]. False when it has to appear there by itself:
  /// it comes from another page, or from nowhere.
  bool fly(FocusStop stop, FocusScopeNode? scope) {
    final before = _stop, from = _place(before), to = _place(stop);
    final near = before != stop && scope != null && scope == _scope;
    final shape = before == null ? null : _shape;
    final edges = from == null ? null : _edges(from, _flying ? _t : null);
    final speed = _flying ? _speeds(_t) : const [0.0, 0.0, 0.0, 0.0];
    _stop = stop;
    _scope = scope;
    if (!near ||
        to == null ||
        edges == null ||
        shape == null ||
        !(Offset.zero & context.size!).overlaps(
          Rect.fromLTRB(edges[0], edges[1], edges[2], edges[3]),
        ) ||
        MediaQuery.disableAnimationsOf(context)) {
      _rest();
      return false;
    }
    final goal = [to.left, to.top, to.right, to.bottom];
    _left = [for (var i = 0; i < 4; i++) edges[i] - goal[i]];
    _speed = speed;
    _from = shape;
    _start = _now;
    if (!ticker.isActive) {
      _start = _now = Duration.zero;
      ticker.start();
    }
    _moved.value++;
    return true;
  }

  /// [stop] lost the remote. A control that takes it in the same moment
  /// still gets the frame from here.
  void leave(FocusStop stop) {
    if (_stop != stop) return;
    scheduleMicrotask(() => forget(stop));
  }

  void forget(FocusStop stop) {
    if (_stop != stop) return;
    _stop = null;
    _scope = null;
    _rest();
  }

  void _rest() {
    if (!ticker.isActive) return;
    ticker.stop();
    _moved.value++;
  }

  double get _t => (_now - _start).inMicroseconds / 1e6;

  /// Critically damped, so the frame never swings past the control.
  static const _pull = KageMotion.frame;
  double _x(int i, double t) =>
      (_left[i] + (_speed[i] + _pull * _left[i]) * t) * math.exp(-_pull * t);
  List<double> _speeds(double t) => [
    for (var i = 0; i < 4; i++)
      (_speed[i] - _pull * (_speed[i] + _pull * _left[i]) * t) *
          math.exp(-_pull * t),
  ];

  List<double> _edges(Rect box, double? t) => [
    for (final (i, at) in [box.left, box.top, box.right, box.bottom].indexed)
      t == null ? at : at + _x(i, t),
  ];

  FocusFrame get _shape => switch (_from) {
    final from? when _flying => FocusFrame.lerp(
      from,
      _stop!.frame,
      1 - (1 + _pull * _t) * math.exp(-_pull * _t),
    ),
    _ => _stop!.frame,
  };

  Rect? _place(FocusStop? stop) {
    final box = stop?.frameBox, canvas = context.findRenderObject();
    if (box == null || !box.attached || !box.hasSize || canvas == null) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(canvas),
      Offset.zero & box.size,
    );
    return rect.isFinite && !rect.isEmpty ? rect : null;
  }

  void _tick(Duration elapsed) {
    _now = elapsed;
    final t = _t;
    if (t > 0 && [for (var i = 0; i < 4; i++) _x(i, t).abs()].every(_close)) {
      ticker.stop();
      _stop?.frameLanded();
    }
    _moved.value++;
  }

  static bool _close(double left) => left < 1;

  @override
  void dispose() {
    ticker.dispose();
    _moved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.topLeft,
    fit: StackFit.passthrough,
    children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(child: CustomPaint(painter: _Flight(this))),
        ),
      ),
    ],
  );
}

class _Flight extends CustomPainter {
  _Flight(this.glide) : super(repaint: glide._moved);
  final FocusGlideState glide;

  // The pages have been laid out by now, so the frame stands exactly where
  // the control does in this very frame, however fast the page scrolls.
  @override
  void paint(Canvas canvas, Size size) {
    if (!glide._flying) return;
    final box = glide._place(glide._stop);
    if (box == null) return;
    final edges = glide._edges(box, glide._t);
    glide._shape.paint(
      canvas,
      Rect.fromLTRB(edges[0], edges[1], edges[2], edges[3]),
    );
  }

  @override
  bool shouldRepaint(_Flight old) => old.glide != glide;
}
