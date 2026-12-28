import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// Scrolling that follows a remote or the arrow keys. A new goal bends the
/// motion under way instead of stopping it, so a held arrow runs through a
/// page in one sweep.
class Glide extends ScrollActivity {
  Glide._(this._position, this._wanted, this._goal) : super(_position) {
    _bend(_goal, 0);
    _ticker = _position.context.vsync.createTicker(_tick)..start();
  }

  ScrollPositionWithSingleContext _position;

  /// Where the page should stop, and the nearest place it can reach.
  double _wanted, _goal;
  late SpringSimulation _spring;
  late final Ticker _ticker;

  /// The last frame, and the one the spring started from.
  Duration _now = Duration.zero, _since = Duration.zero;

  static final _running = <ScrollPosition, Glide>{};
  static bool get any => _running.isNotEmpty;
  static bool moves(ScrollPosition position) => _running.containsKey(position);

  /// Where [position] stands once it has stopped.
  static double restOf(ScrollPosition position) =>
      _running[position]?._goal ?? position.pixels;

  static double _reach(ScrollPosition position, double target) => target.clamp(
    position.minScrollExtent,
    math.max(position.minScrollExtent, position.maxScrollExtent),
  );

  /// Brings [position] to [target], at once when [still].
  static void to(ScrollPosition position, double target, {bool still = false}) {
    final goal = _reach(position, target), glide = _running[position];
    glide?._wanted = target;
    if ((goal - restOf(position)).abs() < .5) return;
    if (still || position is! ScrollPositionWithSingleContext) {
      position.jumpTo(goal);
    } else if (glide != null) {
      glide._bend(goal, glide._speed);
    } else {
      final started = Glide._(position, target, goal);
      position.beginActivity(started);
      _running[position] = started;
    }
  }

  void _bend(double goal, double velocity) {
    _goal = goal;
    _since = _now;
    _spring = SpringSimulation(
      KageMotion.glide,
      _position.pixels,
      goal,
      velocity,
      tolerance: const Tolerance(distance: .3, velocity: 8),
      snapToEnd: true,
    );
  }

  double get _t => (_now - _since).inMicroseconds / 1e6;
  double get _speed => _spring.dx(_t);

  void _tick(Duration elapsed) {
    _now = elapsed;
    final over = _position.setPixels(_spring.x(_t));
    // Moving the page can have started another activity.
    if (_running[_position] != this) return;
    if (over != 0 || _spring.isDone(_t)) _position.goBallistic(0);
  }

  // A list that gets a new position, as when its window changes, hands the
  // motion on to it.
  @override
  void updateDelegate(ScrollActivityDelegate value) {
    super.updateDelegate(value);
    if (value is! ScrollPositionWithSingleContext) return;
    if (_running[_position] == this) _running.remove(_position);
    _running[_position = value] = this;
  }

  // A lazy list learns its real length on the way, so a goal past the end
  // known so far moves on with it.
  @override
  void applyNewDimensions() {
    final goal = _reach(_position, _wanted);
    if ((goal - _goal).abs() > .5) _bend(goal, _speed);
  }

  @override
  bool get isScrolling => true;
  @override
  bool get shouldIgnorePointer => true;

  // Pictures wait while a list moves fast. On a page that keeps the movement
  // light, but along a shelf the viewer is looking for one of them.
  @override
  double get velocity => _position.axis == Axis.horizontal ? 0 : _speed;

  @override
  void dispose() {
    _ticker.dispose();
    if (_running[_position] == this) _running.remove(_position);
    super.dispose();
  }
}
