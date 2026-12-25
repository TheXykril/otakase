import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../data/festival.dart' show festivalName;
import '../data/world.dart' show LookDays;
import 'look_market.dart';
import 'look_scenes.dart';
import 'look_seasons.dart';
import 'look_winter.dart';
import 'tokens.dart';

/// How the whole app looks on some days of the year. The ruler sets the days;
/// what a look is made of comes with the app.
class AppLook extends ThemeExtension<AppLook> {
  const AppLook(
    this.name, {
    required this.label,
    required this.kanji,
    required this.accent,
    required this.accentText,
    required this.accentDeep,
    required this.sky,
    required this.scene,
    this.season,
  });

  /// What the server calls it.
  final String name;
  final String label, kanji;

  /// These stand in for the app's red.
  final Color accent, accentText, accentDeep;

  /// The page's ground from the top down.
  final List<Color> sky;
  final LookScene scene;

  /// The days it suggests: the month, day and hour it starts, and the month
  /// and day it ends with.
  final ((int, int, int), (int, int))? season;

  /// What the app wears while the night market is on Home. It has no days of
  /// its own in the year.
  static const market = AppLook(
    festivalName,
    label: 'The night market',
    kanji: '祭',
    accent: _red,
    accentText: _redText,
    accentDeep: _redDeep,
    sky: MarketColors.sky,
    scene: MarketScene(),
  );

  /// The looks of the year.
  static const all = [
    AppLook(
      'winter',
      label: 'Winter',
      kanji: '冬',
      accent: WinterColors.accent,
      accentText: WinterColors.accentText,
      accentDeep: WinterColors.accentDeep,
      sky: WinterColors.sky,
      scene: WinterScene(),
      season: ((1, 8, 0), (2, 28)),
    ),
    AppLook(
      'newyear',
      label: 'New Year',
      kanji: '初',
      accent: NewYearColors.accent,
      accentText: NewYearColors.accentText,
      accentDeep: NewYearColors.accentDeep,
      sky: NewYearColors.sky,
      scene: NewYearScene(),
      season: ((12, 31, 18), (1, 7)),
    ),
    AppLook(
      'spring',
      label: 'Spring',
      kanji: '春',
      accent: SpringColors.accent,
      accentText: SpringColors.accentText,
      accentDeep: SpringColors.accentDeep,
      sky: SpringColors.sky,
      scene: SpringScene(),
      season: ((3, 20, 0), (5, 31)),
    ),
    AppLook(
      'summer',
      label: 'Summer',
      kanji: '夏',
      accent: SummerColors.accent,
      accentText: SummerColors.accentText,
      accentDeep: SummerColors.accentDeep,
      sky: SummerColors.sky,
      scene: SummerScene(),
      season: ((6, 10, 0), (8, 31)),
    ),
    AppLook(
      'autumn',
      label: 'Autumn',
      kanji: '秋',
      accent: AutumnColors.accent,
      accentText: AutumnColors.accentText,
      accentDeep: AutumnColors.accentDeep,
      sky: AutumnColors.sky,
      scene: AutumnScene(),
      season: ((9, 10, 0), (10, 20)),
    ),
    AppLook(
      'halloween',
      label: 'Halloween',
      kanji: '怪',
      accent: HalloweenColors.accent,
      accentText: HalloweenColors.accentText,
      accentDeep: HalloweenColors.accentDeep,
      sky: HalloweenColors.sky,
      scene: HalloweenScene(),
      season: ((10, 24, 0), (10, 31)),
    ),
    AppLook(
      'christmas',
      label: 'Christmas',
      kanji: '聖',
      accent: ChristmasColors.accent,
      accentText: ChristmasColors.accentText,
      accentDeep: ChristmasColors.accentDeep,
      sky: ChristmasColors.sky,
      scene: ChristmasScene(),
      season: ((12, 1, 0), (12, 26)),
    ),
  ];

  /// Null for a look that only a newer app has.
  static AppLook? named(String? name) {
    for (final look in [...all, market]) {
      if (look.name == name) return look;
    }
    return null;
  }

  /// The one of the year the ruler calls by its name, as in "new year".
  static AppLook? called(String words) {
    final name = words.toLowerCase().replaceAll(' ', '');
    return all.where((look) => look.name == name).firstOrNull;
  }

  /// The days it suggests that end next.
  LookDays get usual {
    final ((month, day, hour), (lastMonth, lastDay)) = season!;
    final now = clock();
    for (var year = now.year - 1; ; year++) {
      final until = DateTime(
        lastMonth < month ? year + 1 : year,
        lastMonth,
        lastDay + 1,
      );
      if (until.isAfter(now)) {
        return LookDays(
          name,
          from: DateTime(year, month, day, hour).millisecondsSinceEpoch,
          until: until.millisecondsSinceEpoch,
        );
      }
    }
  }

  /// The look that is on, or null.
  static AppLook? of(BuildContext context) =>
      Theme.of(context).extension<AppLook>();

  /// The time by which things gather on the cards and the year goes round.
  /// Only a test turns it.
  static DateTime Function() clock = DateTime.now;

  /// How much has gathered on the cards by now: half in the morning, all of
  /// it by ten in the evening.
  static double get gathered {
    final hours = (clock().hour + 18) % 24;
    return .5 + .5 * math.min(1, hours / 16);
  }

  @override
  AppLook copyWith() => this;

  @override
  AppLook lerp(AppLook? other, double t) =>
      other == null || t < .5 ? this : other;
}

const _red = shu, _redText = accentText, _redDeep = accentDeep;

/// The app's red, and what stands in for it while a look is on.
extension Accent on BuildContext {
  /// Instead of [shu].
  Color get accent => AppLook.of(this)?.accent ?? _red;

  /// Instead of the plain [accentText].
  Color get accentText => AppLook.of(this)?.accentText ?? _redText;

  /// Instead of the plain [accentDeep].
  Color get accentDeep => AppLook.of(this)?.accentDeep ?? _redDeep;
}

/// The sky of the look behind the app. It moves up a little with the page.
class LookSky extends StatelessWidget {
  const LookSky({
    super.key,
    required this.wide,
    required this.header,
    required this.scrolled,
  });
  final bool wide;
  final double header;

  /// How far Home has scrolled.
  final ValueListenable<double> scrolled;

  /// From here on it has stepped back all the way.
  static const far = 420.0;

  @override
  Widget build(BuildContext context) {
    final look = AppLook.of(context);
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : KageMotion.hero,
      child: look == null
          ? const SizedBox.expand()
          : DecoratedBox(
              key: ValueKey(look.name),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: look.sky,
                ),
              ),
              child: ClipRect(
                child: ValueListenableBuilder(
                  valueListenable: scrolled,
                  // Further down the words of the page go over it, so it
                  // steps back.
                  builder: (context, scrolled, child) => Opacity(
                    opacity: 1 - .73 * (scrolled / far).clamp(0, 1),
                    child: Transform.translate(
                      offset: Offset(
                        0,
                        -(scrolled * .22).clamp(0.0, LookPage.slide),
                      ),
                      child: child,
                    ),
                  ),
                  child: RepaintBoundary(
                    child: SizedBox.expand(
                      child: CustomPaint(
                        painter: _Scenery(look.scene, wide, header),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _Scenery extends CustomPainter {
  const _Scenery(this.scene, this.wide, this.header, {this.hangs = false});
  final LookScene scene;
  final bool wide, hangs;
  final double header;

  @override
  void paint(Canvas canvas, Size size) {
    final page = LookPage(size, wide: wide, header: header);
    hangs ? scene.hang(canvas, page) : scene.back(canvas, page);
  }

  @override
  bool shouldRepaint(_Scenery old) =>
      old.scene != scene || old.wide != wide || old.header != header;
}

/// What the look hangs over the top of Home: icicles, a rope. It leaves with
/// the page as that scrolls.
class LookHang extends StatelessWidget {
  const LookHang({
    super.key,
    required this.wide,
    required this.header,
    required this.scrolled,
  });
  final bool wide;
  final double header;
  final ValueListenable<double> scrolled;

  @override
  Widget build(BuildContext context) {
    final look = AppLook.of(context);
    if (look == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ValueListenableBuilder(
        valueListenable: scrolled,
        builder: (context, scrolled, child) => wide
            ? Transform.translate(offset: Offset(0, -scrolled), child: child)
            : Opacity(opacity: (1 - scrolled / 90).clamp(0, 1), child: child),
        child: RepaintBoundary(
          child: SizedBox.expand(
            child: CustomPaint(
              painter: _Scenery(look.scene, wide, header, hangs: true),
            ),
          ),
        ),
      ),
    );
  }
}

/// What comes down over Home. It thins out and stops once nobody has touched
/// the app for a while, so an app left open costs nothing.
class LookFall extends StatefulWidget {
  const LookFall({
    super.key,
    required this.wide,
    required this.header,
    required this.slow,
  });
  final bool wide;
  final double header;

  /// Half the pictures a second, for a TV.
  final bool slow;

  @override
  State<LookFall> createState() => _LookFallState();
}

class _LookFallState extends State<LookFall>
    with SingleTickerProviderStateMixin {
  late final Ticker ticker = createTicker(tick);
  final frame = ValueNotifier(0.0);
  Duration shown = Duration.zero, before = Duration.zero;

  /// Seconds that things have been falling, and since the last touch.
  double seconds = 20, idle = 0;

  static final _lasts = KageMotion.drift.inMilliseconds / 1000,
      _sinks = KageMotion.driftSink.inMilliseconds / 1000;

  double get strength => (1 - (idle - _lasts) / _sinks).clamp(0, 1);

  void tick(Duration elapsed) {
    if (elapsed < before) before = shown = Duration.zero;
    final step = (elapsed - before).inMicroseconds / 1e6;
    before = elapsed;
    idle += step;
    seconds += step;
    if (idle > _lasts + _sinks) ticker.stop();
    if ((elapsed - shown).inMilliseconds >= (widget.slow ? 30 : 14) ||
        !ticker.isActive) {
      shown = elapsed;
      frame.value = seconds;
    }
  }

  void touched() {
    idle = 0;
    if (!ticker.isActive && mounted && !_still) {
      before = shown = Duration.zero;
      unawaited(ticker.start());
    }
  }

  void _pointer(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerSignalEvent) touched();
  }

  bool _key(KeyEvent event) {
    touched();
    return false;
  }

  bool _still = true;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still =
        MediaQuery.disableAnimationsOf(context) || AppLook.of(context) == null;
    _still ? ticker.stop() : touched();
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    HardwareKeyboard.instance.removeHandler(_key);
    ticker.dispose();
    frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = AppLook.of(context);
    return look == null || _still
        ? const SizedBox.shrink()
        : IgnorePointer(
            child: RepaintBoundary(
              child: SizedBox.expand(
                child: CustomPaint(
                  painter: _Falling(look.scene, this),
                  willChange: true,
                ),
              ),
            ),
          );
  }
}

class _Falling extends CustomPainter {
  _Falling(this.scene, this.state) : super(repaint: state.frame);
  final LookScene scene;
  final _LookFallState state;

  @override
  void paint(Canvas canvas, Size size) {
    final strength = state.strength;
    if (strength == 0) return;
    canvas.clipRect(Offset.zero & size);
    scene.move(
      canvas,
      LookPage(size, wide: state.widget.wide, header: state.widget.header),
      state.frame.value,
      strength,
    );
  }

  @override
  bool shouldRepaint(_Falling old) => old.scene != scene || old.state != state;
}

/// Leaves what the look gathers, such as snow, on the top edge of [child].
class LookLies extends StatelessWidget {
  const LookLies({
    super.key,
    required this.child,
    this.deep = 10,
    this.seed = 0,
  });
  final Widget child;

  /// How much of it lies there in the evening.
  final double deep;

  /// Two cards beside each other should not look the same.
  final int seed;

  @override
  Widget build(BuildContext context) {
    final look = AppLook.of(context);
    return CustomPaint(
      foregroundPainter: look == null || !look.scene.lies
          ? null
          : _Lying(look.scene, deep * AppLook.gathered, seed % 997),
      child: child,
    );
  }
}

class _Lying extends CustomPainter {
  const _Lying(this.scene, this.deep, this.seed);
  final LookScene scene;
  final double deep;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) =>
      scene.lie(canvas, size.width, deep, seed);

  @override
  bool shouldRepaint(_Lying old) =>
      old.scene != scene || old.deep != deep || old.seed != seed;
}

/// Lets [child] fade into the look's sky the way art fades into the plain
/// page: to the left and to the bottom.
class LookMelt extends StatelessWidget {
  const LookMelt({super.key, required this.child});
  final Widget child;

  static const _side = 64;

  /// How much of the art is left, small, to be stretched over it.
  static final ui.Image _left = () {
    final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
    final box = Offset.zero & Size.square(_side.toDouble());
    canvas
      ..drawRect(
        box,
        Paint()
          ..shader = const LinearGradient(
            colors: [bgClear, Color.fromRGBO(0, 0, 0, .15), Colors.black],
            stops: [0, .38, 1],
          ).createShader(box),
      )
      ..drawRect(
        box,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black, Color.fromRGBO(0, 0, 0, .69), bgClear],
            stops: [0, .6, 1],
          ).createShader(box),
      );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_side, _side);
    picture.dispose();
    return image;
  }();

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (box) => ui.ImageShader(
      _left,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.diagonal3Values(box.width / _side, box.height / _side, 1).storage,
      filterQuality: FilterQuality.medium,
    ),
    child: child,
  );
}
