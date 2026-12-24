// The paper seal's gold fire for anything else that burns: it runs along
// lines like a fuse, stands on them as flames and throws sparks.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'tokens.dart';

double _span(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// The same scattered number between 0 and 1 for the same [i].
double _scatter(int i) {
  final v = math.sin(i * 127.1 + 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

final _scattered = Float32List.fromList([
  for (var i = 0; i < 512; i++) _scatter(i),
]);

/// Those numbers as a smooth wave.
double _wave(double v) {
  final i = v.floor(), part = v - i;
  final a = _scattered[i & 511], b = _scattered[(i + 1) & 511];
  return a + (b - a) * part * part * (3 - 2 * part);
}

/// The seconds a fire has burned. It moves 24 times a second, burns for
/// [KageMotion.fireBurn] and sinks to a glow, so that a page left open does
/// not draw for ever.
class FireClock extends ChangeNotifier {
  FireClock(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }
  late final Ticker _ticker;

  /// Everything has caught, and the first blaze is over.
  static const calm = 3.0;

  double get seconds => _seconds;
  double _seconds = 0;

  /// 1 while it burns, 0 once it only glows.
  double get flames =>
      1 -
      _span(
        (_seconds - _in(KageMotion.fireBurn)) / _in(KageMotion.fireSink),
        0,
        1,
      );

  static double _in(Duration time) => time.inMilliseconds / 1000;

  /// Lights it from the start, or shows it burning without moving.
  void light({bool still = false}) {
    _ticker.stop();
    _seconds = still ? calm : 0;
    if (!still) _ticker.start();
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    final now = (elapsed.inMicroseconds * 24 ~/ 1000000) / 24;
    if (now == _seconds) return;
    _seconds = now;
    if (flames == 0) _ticker.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// A place on a burning line that feeds the flames.
class _Feed {
  const _Feed(
    this.at, {
    required this.lit,
    required this.tall,
    required this.body,
    required this.lean,
    required this.along,
    this.least = .3,
  });
  final Offset at;

  /// When it catches, how high its flames go, how thick they start and how
  /// far they lean to the side.
  final double lit, tall, body, lean;

  /// How much of that height is left where the flames are lowest.
  final double least;

  /// Where on the line it is: neighbours flicker together.
  final double along;
}

/// A line the fire runs along [from] one second [to] another.
class FireLine {
  /// Along [path], with flames about [tall] high. One that [thins] dies out
  /// towards its end.
  FireLine(
    Path path, {
    required this.from,
    required this.to,
    required double tall,
    this.width = 3,
    bool thins = false,
    int seed = 0,
  }) : _path = path.computeMetrics().first,
       _feeds = [] {
    for (var d = 0.0; d <= _path.length; d += _step) {
      final way = d / _path.length;
      final left = thins ? 1 - .6 * way : 1.0;
      _feeds.add(
        _Feed(
          _path.getTangentForOffset(d)!.position,
          lit: from + (to - from) * way,
          tall: tall * left,
          body: (2.4 + width * 1.8) * left,
          lean: 0,
          along: d * .045 + seed * 31,
        ),
      );
    }
  }

  FireLine._(this._path, this.from, this.to, this.width, this._feeds);

  /// Round [box] both ways from the place nearest to [near], so that the box
  /// itself burns: its whole top is in flames, which die out down the sides
  /// and leave the rest of the edge glowing.
  static List<FireLine> round(
    RRect box, {
    required Offset near,
    required double from,
    required double to,
    required double tall,
  }) {
    final whole = (Path()..addRRect(box)).computeMetrics().first;
    final length = whole.length, half = length / 2;
    Offset at(double d) => whole.getTangentForOffset(d % length)!.position;
    var start = 0.0;
    for (var d = 0.0; d < length; d += 2) {
      if ((at(d) - near).distanceSquared < (at(start) - near).distanceSquared) {
        start = d;
      }
    }
    final inner = box.outerRect.deflate(
      math.min(box.tlRadiusX, box.shortestSide / 2 - .1),
    );
    return [
      for (final way in [1, -1])
        () {
          final feeds = <_Feed>[], line = Path();
          for (var i = 0; i * _step < half * 4; i++) {
            final d = i * _step / 4, here = at(start + way * d);
            i == 0
                ? line.moveTo(here.dx, here.dy)
                : line.lineTo(here.dx, here.dy);
            if (i % 4 != 0) continue;
            final out =
                here -
                Offset(
                  here.dx.clamp(inner.left, inner.right),
                  here.dy.clamp(inner.top, inner.bottom),
                );
            final facing = out / math.max(out.distance, .1);
            final up = math.max(0.0, -facing.dy);
            final down = _span(here.dy - box.top, 0, tall * 1.6);
            feeds.add(
              _Feed(
                here + facing * 2,
                lit: from + (to - from) * d / half,
                tall: tall * (1 - down) * (.6 + .6 * up),
                least: .3 + .25 * up,
                body: 5 + 4 * up,
                lean: facing.dx * tall * .25,
                along: 200 + way * d * .03,
              ),
            );
          }
          final end = at(start + way * half);
          line.lineTo(end.dx, end.dy);
          return FireLine._(line.computeMetrics().first, from, to, 3, feeds);
        }(),
    ];
  }

  static const _step = 6.0;
  final double from, to, width;
  final ui.PathMetric _path;
  final List<_Feed> _feeds;

  double _burnt(double seconds) => _path.length * _span(seconds, from, to);
}

/// Soft white dots in one picture, drawn by the hundred in one go. For
/// flames they are drawn out upwards.
class _Dots {
  _Dots({this.long = 1});
  final double long;
  static final _soft = <double, ui.Image>{};

  ui.Image get _dot => _soft[long] ??= () {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(1, long)
      ..drawCircle(
        const Offset(32, 32),
        32,
        Paint()
          ..shader = ui.Gradient.radial(
            const Offset(32, 32),
            32,
            [
              for (final alpha in [1.0, .44, 0.0])
                fgBright.withValues(alpha: alpha),
            ],
            const [0, .5, 1],
          ),
      );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(64, (64 * long).ceil());
    picture.dispose();
    return image;
  }();

  var _places = Float32List(1024), _colors = Int32List(256);
  var _from = Float32List(1024);
  int _count = 0;

  void add(double x, double y, double radius, Color color, double alpha) {
    if (alpha <= 0 || radius <= 0) return;
    if (_count == _colors.length) {
      _places = Float32List(_count * 8)..setAll(0, _places);
      _colors = Int32List(_count * 2)..setAll(0, _colors);
      _from = Float32List(_count * 8);
    }
    final i = _count * 4;
    _places[i] = radius / 32;
    _places[i + 1] = 0;
    _places[i + 2] = x - radius;
    _places[i + 3] = y - radius * long;
    _colors[_count++] = color.withValues(alpha: math.min(1, alpha)).toARGB32();
  }

  void paint(Canvas canvas, BlendMode mode) {
    if (_count == 0) return;
    final dot = _dot;
    for (var i = 0; i < _count; i++) {
      _from[i * 4 + 2] = 64;
      _from[i * 4 + 3] = dot.height.toDouble();
    }
    canvas.drawRawAtlas(
      dot,
      Float32List.sublistView(_places, 0, _count * 4),
      Float32List.sublistView(_from, 0, _count * 4),
      Int32List.sublistView(_colors, 0, _count),
      BlendMode.modulate,
      null,
      Paint()..blendMode = mode,
    );
  }
}

/// What a flame is like as it rises: bright where it is fed, then the
/// seal's gold and its ember, and dark red as it goes out.
final _rising = [
  for (var i = 0; i < 32; i++)
    () {
      final up = i / 32;
      return up < .3
          ? Color.lerp(sealGlint, sealGold, up / .3)!
          : up < .7
          ? Color.lerp(sealGold, sealEmber, (up - .3) / .4)!
          : Color.lerp(sealEmber, accentDeep, (up - .7) / .3)!;
    }(),
];

/// Keeps what piles up golden instead of white.
const _golden = ColorFilter.matrix([
  1, 0, 0, 0, 0, //
  0, .86, 0, 0, 0, //
  0, 0, .62, 0, 0, //
  0, 0, 0, 1, 0, //
]);

/// The fire on [lines] after [seconds]; [flames] 0 leaves them glowing.
/// [front] stands before the flames, with their light on it.
void paintFire(
  Canvas canvas,
  List<FireLine> lines, {
  required double seconds,
  double flames = 1,
  RRect? front,
}) {
  final glow = _Dots(), fire = _Dots(long: 1.7), heads = _Dots();
  final feeds = [for (final line in lines) ...line._feeds];
  Rect? bounds;
  for (final (i, feed) in feeds.indexed) {
    final age = seconds - feed.lit;
    if (age <= 0) continue;
    // It flares up as it catches and calms down after a second.
    final heat =
        KageMotion.enter.transform(_span(age, 0, .14)) *
        (1.25 - .35 * _span(age, .3, 1.3));
    final Offset(dx: x, dy: y) = feed.at;
    if (i.isEven) {
      glow.add(x, y, 26, sealEmber, heat * (.07 + .09 * flames));
    }
    final reach =
        feed.tall *
        heat *
        flames *
        (feed.least +
            2.7 * math.pow(_wave(feed.along * 1.35 + seconds * 1.1), 2.6));
    if (reach < 1) continue;
    final around = Rect.fromCircle(
      center: feed.at,
      radius: reach + feed.body * 4 + 10,
    );
    bounds = bounds?.expandToInclude(around) ?? around;
    final many = 3 + feed.tall ~/ 4;
    final alpha = .2 * (3 + reach / 5) / many;
    final phase = _scattered[(i * 37 + 11) & 511];
    final sway = math.min(9.0, reach * .22);
    for (var n = 0; n < many; n++) {
      final apart = n + .8 * _scattered[(i * 13 + n * 5) & 511];
      final life = (seconds * 1.7 + phase + apart / many) % 1;
      fire.add(
        x +
            feed.lean * math.sin(life * 2.4) * heat +
            math.sin(seconds * 7 + y * .05 - life * 3.2 + feed.along * 2) *
                sway *
                life,
        y - reach * life,
        feed.body * (1.1 - life * .75) * math.min(1, heat) * 1.8,
        _rising[(life * 32).floor()],
        alpha * (1 - life) * _span(life, 0, .08),
      );
    }
  }
  for (final line in lines) {
    final burnt = line._burnt(seconds);
    if (burnt > 0 && burnt < line._path.length) {
      final Offset(:dx, :dy) = line._path.getTangentForOffset(burnt)!.position;
      heads
        ..add(dx, dy, 22, sealGold, .85)
        ..add(dx, dy, 10, sealGlint, 1);
    }
  }

  glow.paint(canvas, BlendMode.plus);
  for (final line in lines) {
    final burnt = line._burnt(seconds);
    if (burnt == 0) continue;
    final path = line._path.extractPath(0, burnt);
    for (final (width, color) in [
      (line.width, sealEmber),
      (line.width / 2, sealGold),
    ]) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = width
          ..color = color,
      );
    }
  }
  canvas.save();
  // The flames rise behind it.
  if (front != null) {
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(front.outerRect.inflate(4000))
        ..addRRect(front),
    );
  }
  if (bounds != null) {
    canvas.saveLayer(bounds, Paint()..colorFilter = _golden);
    fire.paint(canvas, BlendMode.plus);
    canvas.restore();
  }
  canvas.restore();
  _throwSparks(heads, feeds, seconds, flames);
  heads.paint(canvas, BlendMode.plus);
}

void _throwSparks(
  _Dots dots,
  List<_Feed> feeds,
  double seconds,
  double flames,
) {
  for (var i = 0; i < math.min(40, feeds.length ~/ 6); i++) {
    final feed = feeds[(_scattered[i + 50] * feeds.length).floor()];
    final lasts = .7 + _scattered[i + 20] * .7;
    final age = seconds - feed.lit - _scattered[i + 90] * lasts;
    if (age < 0) continue;
    final life = age % lasts / lasts;
    dots.add(
      feed.at.dx + math.sin(life * 5 + i) * 9,
      feed.at.dy - life * (50 + _scattered[i + 30] * 90),
      (2.2 + _scattered[i + 40] * 2.4) * (1 - life * .4),
      i.isEven ? sealEmber : sealGold,
      (1 - life) * flames,
    );
  }
}

/// From [a] to [b] in [parts] that go up to [off] astray.
List<Offset> _jagged(Offset a, Offset b, int parts, double off, int seed) {
  final way = b - a, across = Offset(-way.dy, way.dx) / way.distance;
  double chance(int i) => _scatter(seed * 2 + i) - .5;
  return [
    a,
    for (var i = 1; i < parts; i++)
      a +
          way * ((i + chance(i) * .5) / parts) +
          across * (chance(i + 40) * 2 * off),
    b,
  ];
}

/// A crack from [a] to [b] for a [FireLine].
Path jaggedPath(Offset a, Offset b, {int seed = 0}) => Path()
  ..addPolygon(
    _jagged(a, b, math.max(3, (b - a).distance ~/ 45), 8, seed),
    false,
  );

/// A kanji or a number that breaks along a burning crack.
class BurningMark {
  /// Fills [box]. The crack runs through it towards [toward], and has
  /// reached [end] by the second [to].
  BurningMark(
    String mark, {
    required this.box,
    required Offset toward,
    this.from = .25,
    this.to = .75,
    this.font = 'NotoSerifJP',
    this.ink = shu,
  }) : _mark = TextPainter(
         text: TextSpan(
           text: mark,
           style: TextStyle(
             fontFamily: font,
             fontFamilyFallback: const ['NotoSansJP'],
             fontWeight: FontWeight.w900,
             fontSize: box.height,
             height: 1,
             color: ink,
           ),
         ),
         textDirection: TextDirection.ltr,
       )..layout() {
    var seed = mark.codeUnitAt(0);
    List<Offset> jagged(Offset a, Offset b, int parts, double off) =>
        _jagged(a, b, parts, off, seed += parts);
    final size = box.shortestSide, middle = box.center;
    final way = (toward - middle).direction;

    /// Where the box ends that way.
    Offset edge(double direction) {
      final to = Offset.fromDirection(direction);
      return middle +
          Offset(to.dx * box.width, to.dy * box.height) *
              (.47 / math.max(to.dx.abs(), to.dy.abs()));
    }

    // A crack that would run straight across or down slants instead, and
    // comes from above.
    final slant = .5 * math.cos(way * 2).abs() * (math.cos(way) < 0 ? -1 : 1);
    end = edge(way);
    _seam = jagged(edge(way + math.pi + slant), end, 9, size * .043);
    FireLine line(List<Offset> points, double lit, double burnt, double tall) =>
        FireLine(
          Path()..addPolygon(points, false),
          from: lit,
          to: burnt,
          tall: size * tall,
          width: size * (tall == _tall ? .01 : .007),
          thins: tall != _tall,
          seed: seed++,
        );
    cracks = [
      line(_seam, from, to, _tall),
      for (final (at, turn, long) in [
        (3, .95, .42),
        (5, -1.0, .42),
        (6, 1.05, .36),
      ])
        () {
          final far = _seam[at] + Offset.fromDirection(way + turn, size * long);
          final lit = from + (to - from) * at / 9;
          return line(
            jagged(
              _seam[at],
              Offset(
                far.dx.clamp(box.left, box.right),
                far.dy.clamp(box.top, box.bottom),
              ),
              4,
              size * .028,
            ),
            lit,
            lit + .28,
            _tall * .62,
          );
        }(),
    ];
  }

  static const _tall = .11;
  final Rect box;
  final double from, to;
  final String font;
  final Color ink;
  final TextPainter _mark;
  late final List<Offset> _seam;

  /// What burns in it, for [paintFire].
  late final List<FireLine> cracks;

  /// Where the crack leaves it.
  late final Offset end;

  void paint(Canvas canvas, double seconds) {
    final size = box.shortestSide;
    canvas.saveLayer(
      box.inflate(size * .05),
      Paint()..color = ink.withValues(alpha: _span(seconds, 0, .2)),
    );
    final apart = KageMotion.enter.transform(_span(seconds, to - .1, to + .35));
    final along = _seam.last - _seam.first;
    final far = along / along.distance * size * 3;
    final across = Offset(-far.dy, far.dx);
    for (final side in [1.0, if (apart > 0) -1.0]) {
      canvas.save();
      if (apart > 0) {
        canvas.clipPath(
          Path()..addPolygon([
            _seam.first - far,
            ..._seam,
            _seam.last + far,
            _seam.last + far + across * side,
            _seam.first - far + across * side,
          ], true),
        );
      }
      if (side < 0) {
        canvas.translate(size * .016 * apart, -size * .012 * apart);
      }
      _mark.paint(
        canvas,
        box.center - Offset(_mark.width / 2, _mark.height / 2),
      );
      canvas.restore();
    }
    // Scorched along the cracks.
    final char = _Dots();
    for (final line in cracks) {
      for (final feed in line._feeds) {
        if (seconds > feed.lit) {
          char.add(feed.at.dx, feed.at.dy, feed.body * 2.6, sealChar, .8);
        }
      }
    }
    char.paint(canvas, BlendMode.srcATop);
    canvas.restore();
  }

  void dispose() => _mark.dispose();
}
