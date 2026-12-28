import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/effects.dart';
import '../data/festival.dart' show festivalName;
import '../data/house.dart';
import '../data/sky.dart';
import '../data/world.dart' show LookDays, World;
import 'components.dart' show CoverImage;
import 'effects.dart';
import 'look_market.dart';
import 'look_scenes.dart';
import 'look_seasons.dart';
import 'look_sky.dart';
import 'look_stage.dart';
import 'look_town.dart';
import 'look_winter.dart';
import 'slow_ticker.dart';
import 'tokens.dart';
import '../words/words.dart';

/// How the whole app looks on some days of the year. The ruler sets the days,
/// and may mix one of their own from what comes with the app.
class AppLook extends ThemeExtension<AppLook> {
  const AppLook(
    this.name, {
    required this._label,
    required this.kanji,
    required this.accent,
    required this.accentText,
    required this.accentDeep,
    required this.sky,
    required this.scene,
    this.season,
    this.recipe,
  });

  /// What the server calls it.
  final String name;
  final String kanji, _label;
  String get label => switch (recipe) {
    final recipe? when !recipe.label.empty => recipe.label.now,
    final recipe? when _label.isEmpty =>
      named(recipe.name)?.label ?? recipe.name,
    _ => tr(_label),
  };

  /// These stand in for the app's red.
  final Color accent, accentText, accentDeep;

  /// The page's ground from the top down.
  final List<Color> sky;

  /// Null for one that only brings its colours.
  final LookScene? scene;

  /// What the ruler mixed it from, or null for one of the app's own.
  final LookRecipe? recipe;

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

  /// The one of [recipe]. It is the same one every time, so the page is not
  /// built again for nothing.
  factory AppLook.mixed(LookRecipe recipe) =>
      _mixed[recipe] ??= AppLook._mix(recipe);
  static final _mixed = Expando<AppLook>();

  factory AppLook._mix(LookRecipe recipe) {
    LookScene? of(String? name) => name == null ? null : named(name)?.scene;
    TownScene? town(String? name) => switch (of(name)) {
      final TownScene town => town,
      _ => null,
    };
    final own = named(recipe.name), everyday = recipe.name == everydayName;
    final above = town(recipe.above),
        among = town(recipe.among),
        before = town(recipe.before);
    final palette = paletteOf(recipe);
    final sky = switch (recipe.back) {
      Backdrop.town => _evening(
        recipe.sky.isEmpty
            ? (above ?? among ?? before ?? const WinterScene()).evening
            : recipe.sky,
      ),
      Backdrop.fade || Backdrop.kanji when recipe.sky.isNotEmpty => recipe.sky,
      _ => [palette.bg],
    };
    final accent = recipe.colors['accent'] ?? own?.accent ?? _red;
    final kanji = recipe.kanji.isEmpty ? own?.kanji ?? '彩' : recipe.kanji;
    return AppLook(
      recipe.name,
      label: '',
      kanji: kanji,
      accent: accent,
      accentText: readableOn(palette.bg, accent, palette.fgBright, 5.5),
      accentDeep: readableOn(palette.fgBright, accent, palette.bgDeep, 5),
      sky: recipe.back == Backdrop.town
          ? sky.take(3).toList()
          : sky.length == 1
          ? [sky.first, sky.first]
          : sky,
      // Colours alone leave the sky outside as it is.
      scene: everyday && recipe.back == Backdrop.plain
          ? null
          : MixedScene(
              evening: sky,
              backdrop: recipe.back,
              kanji: kanji,
              ink: recipe.colors['gold'],
              snow: recipe.snow,
              sky: above,
              trees: among,
              ropes: before,
              rests: of(recipe.lies),
            ),
      season: own?.season,
      recipe: recipe,
    );
  }

  static const everydayName = LookRecipe.everyday;

  /// The town takes its sky in three and the light on its roofs, however many
  /// colours were picked.
  static List<Color> _evening(List<Color> colors) => colors.length == 4
      ? colors
      : [
          for (var i = 0; i < 4; i++)
            if (i * (colors.length - 1) / 3 case final at)
              Color.lerp(colors[at.floor()], colors[at.ceil()], at % 1)!,
        ];

  /// What everything is drawn in while [recipe] is on.
  static Palette paletteOf(LookRecipe? recipe) => switch (recipe?.colors) {
    final colors? when colors.keys.any((part) => part != 'accent') =>
      Palette.mixed(
        page: colors['page'],
        card: colors['card'],
        words: colors['text'],
        quiet: colors['quiet'],
        gold: colors['gold'],
      ),
    _ => const Palette(),
  };

  /// How the ruler would have mixed it, to go on from there. One of the
  /// app's own keeps its moon, trees and lanterns.
  LookRecipe get asRecipe {
    final TownScene? town = switch (scene) {
      final TownScene town => town,
      _ => null,
    };
    return recipe ??
        LookRecipe(
          name: name,
          kanji: kanji,
          colors: {'accent': accent},
          sky: town?.evening ?? sky,
          back: town == null ? Backdrop.fade : Backdrop.town,
          above: name,
          among: name,
          before: name,
          lies: name,
          snow: town?.snow ?? 0,
          effects: [?_falls[name]],
        );
  }

  static final _falls = {
    'winter': readyEffects['Soft snow']!,
    'christmas': readyEffects['Soft snow']!,
    'newyear': readyEffects['Gold dust']!,
    'spring': readyEffects['Blossom petals']!,
    'summer': readyEffects['Fireflies']!,
    'autumn': readyEffects['Maple leaves']!,
  };

  /// What the app wears now: a look on its days, or else the ruler's own
  /// colours for every day.
  static AppLook? worn(World world) =>
      from(world.house, world.look) ??
      switch (world.house.look(LookRecipe.everyday)) {
        final recipe? => AppLook.mixed(recipe),
        _ => null,
      };

  /// The look the ruler calls [name] in [house], or else the app's own.
  static AppLook? from(House house, String? name) => switch (house.look(name)) {
    final recipe? => AppLook.mixed(recipe),
    _ => named(name),
  };

  /// The looks of the year with what the ruler made of them, and then those
  /// they made themselves.
  static List<AppLook> within(House house) => [
    for (final look in all) from(house, look.name)!,
    for (final recipe in house.looks)
      if (recipe.name != LookRecipe.everyday &&
          all.every((look) => look.name != recipe.name))
        AppLook.mixed(recipe),
  ];

  /// Null for a look that only a newer app or the ruler has.
  static AppLook? named(String? name) {
    for (final look in [...all, market]) {
      if (look.name == name) return look;
    }
    return null;
  }

  /// The days it suggests that end next. One the ruler made has none of its
  /// own, and starts with a week.
  LookDays get usual {
    final now = clock();
    if (season == null) {
      return LookDays(
        name,
        from: DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch,
        until: DateTime(
          now.year,
          now.month,
          now.day + 8,
        ).millisecondsSinceEpoch,
      );
    }
    final ((month, day, hour), (lastMonth, lastDay)) = season!;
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

/// The app's red, and what stands in for it while a look is on or in a part
/// of Home with colours of its own.
extension Accent on BuildContext {
  /// Instead of [shu].
  Color get accent => Inks.of(this)?.accent ?? AppLook.of(this)?.accent ?? _red;

  /// Instead of the plain [accentText].
  Color get accentText => switch (Inks.of(this)?.accent) {
    final accent? => readableOn(bg, accent, fgBright, 5.5),
    _ => AppLook.of(this)?.accentText ?? _redText,
  };

  /// Instead of the plain [accentDeep].
  Color get accentDeep => switch (Inks.of(this)?.accent) {
    final accent? => readableOn(fgBright, accent, bgDeep, 5),
    _ => AppLook.of(this)?.accentDeep ?? _redDeep,
  };

  /// [color], or what stands in for it in this part of Home.
  Color ink(Color color) => switch (Inks.of(this)) {
    null => color,
    final inks when color == fgBright || color == fg => inks.words ?? color,
    final inks when color == muted => inks.quiet ?? color,
    final inks when color == sealGold => inks.gold ?? color,
    final inks when color == panel => inks.sheet ?? color,
    _ => color,
  };
}

/// The colours of its own that the ruler gave a part of Home.
class Inks extends InheritedWidget {
  const Inks({
    super.key,
    this.accent,
    this.words,
    this.quiet,
    this.gold,
    this.sheet,
    required super.child,
  });
  final Color? accent, words, quiet, gold, sheet;

  static Inks? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Inks>();

  @override
  bool updateShouldNotify(Inks old) =>
      old.accent != accent ||
      old.words != words ||
      old.quiet != quiet ||
      old.gold != gold ||
      old.sheet != sheet;
}

/// What is around the tabs now: a look, the sky outside, or the weather over
/// a look.
class Scenery {
  const Scenery._(this.look, this.sky);
  final AppLook? look;
  final SkyNow? sky;

  static Scenery of(BuildContext context) =>
      Scenery.under(context, LookStage.of(context)?.sky);

  /// The same for what is not on the [LookStage] itself, under [sky].
  static Scenery under(BuildContext context, SkyNow? sky) =>
      Scenery._(switch (AppLook.of(context)) {
        // Colours alone leave the sky outside as it is.
        final look? when look.scene != null => look,
        _ => null,
      }, sky);

  PrintScene? get _print => sky == null ? null : PrintScene(sky!);

  /// What is behind the page, or null for the plain one.
  LookScene? get back => look?.scene ?? _print;

  /// What comes down over it. Real rain and snow go before a look's own
  /// leaves and petals, and so does any weather the ruler sent.
  LookScene? get falling {
    final sky = this.sky, look = this.look;
    if (sky == null) return look?.scene;
    if (look != null && !sky.ruled && !sky.weather.kind.falls) {
      return look.scene;
    }
    return _print!.moves ? _print : null;
  }

  /// What lies on the cards.
  LookScene? get lying => switch ((_print, look?.scene)) {
    (final print?, _) when print.lies => print,
    (_, final scene?) when scene.lies => scene,
    _ => null,
  };
}

/// The sky behind the app. It moves up a little with the page.
class LookSky extends StatelessWidget {
  const LookSky({super.key, required this.scrolled});

  /// How far Home has scrolled.
  final ValueListenable<double> scrolled;

  /// From here on it has stepped back all the way.
  static const far = 420.0;

  @override
  Widget build(BuildContext context) {
    final scenery = Scenery.of(context), look = scenery.look;
    final scene = scenery.back, sky = scenery.sky;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : KageMotion.hero,
      child: scene == null
          ? const SizedBox.expand()
          : DecoratedBox(
              // The sun moves on a little at a time, which needs no fading.
              key: ValueKey(
                look == null
                    ? (sky!.weather.kind, sky.hour ~/ 1)
                    : (look.name, look.recipe?.back),
              ),
              decoration: BoxDecoration(
                gradient: look == null
                    ? null
                    : LinearGradient(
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
                    child: switch (look?.recipe) {
                      LookRecipe(
                        back: Backdrop.picture,
                        :final picture,
                        :final dim,
                      )
                          when picture.isNotEmpty =>
                        _Picture(picture, dim),
                      _ => SizedBox.expand(
                        child: CustomPaint(
                          painter: _Behind(scene, LookStage.of(context)!),
                        ),
                      ),
                    },
                  ),
                ),
              ),
            ),
    );
  }
}

/// A picture behind the app that sinks into the page further down.
class _Picture extends StatelessWidget {
  const _Picture(this.url, this.dim);
  final String url;
  final double dim;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final tall = math.min(box.maxHeight, box.maxWidth * 1.2);
      return Align(
        alignment: Alignment.topCenter,
        child: Stack(
          children: [
            CoverImage(url, width: box.maxWidth, height: tall, banner: true),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      bg.withValues(alpha: dim),
                      bg.withValues(alpha: dim),
                      bg,
                    ],
                    stops: const [0, .3, 1],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Behind extends CustomPainter {
  _Behind(this.scene, this.stage) : place = stage.place;
  final LookScene scene;
  final LookStageState stage;
  final Object place;

  @override
  void paint(Canvas canvas, Size size) => scene.back(canvas, stage.page(size));

  @override
  bool shouldRepaint(_Behind old) => old.scene != scene || old.place != place;
}

/// What comes down over Home, or moves [behind] it. It thins out and stops
/// once nobody has touched the app for a while, so an app left open costs
/// nothing.
class LookFall extends StatefulWidget {
  const LookFall({super.key, required this.slow, this.behind = false});
  final bool behind;

  /// Half the pictures a second, for a TV.
  final bool slow;

  @override
  State<LookFall> createState() => _LookFallState();
}

class _LookFallState extends State<LookFall>
    with SingleTickerProviderStateMixin {
  late final ticker = SlowTicker(this, tick);
  final frame = ValueNotifier(0.0);
  Duration before = Duration.zero;

  /// Seconds that things have been falling, and since the last touch.
  double seconds = 20, idle = 0;

  /// When a storm has its next lightning.
  double _thunder = 24;
  final _random = math.Random();

  static final _lasts = KageMotion.drift.inMilliseconds / 1000,
      _sinks = KageMotion.driftSink.inMilliseconds / 1000;

  double get strength => (1 - (idle - _lasts) / _sinks).clamp(0, 1);

  void tick(Duration elapsed) {
    if (elapsed < before) before = Duration.zero;
    final step = (elapsed - before).inMicroseconds / 1e6;
    before = elapsed;
    idle += step;
    seconds += step;
    if (idle > _lasts + _sinks) ticker.stop();
    if (scene case PrintScene(kind: SkyKind.thunder) when seconds > _thunder) {
      stage.strike();
      _thunder = seconds + 14 + _random.nextDouble() * 26;
    }
    frame.value = seconds;
  }

  void touched() {
    idle = 0;
    if (!ticker.isActive && mounted && !_still) {
      before = Duration.zero;
      ticker.start();
    }
  }

  void _pointer(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerSignalEvent) touched();
    if (_follows &&
        (event is PointerDownEvent || event is PointerMoveEvent) &&
        context.findRenderObject() is RenderBox) {
      final box = context.findRenderObject()! as RenderBox;
      touches.removeWhere((touch) => seconds - touch.seconds > 1.2);
      touches.add((
        at: box.globalToLocal(event.position),
        seconds: seconds,
        id: _touches++,
      ));
      if (touches.length > 40) touches.removeAt(0);
    }
  }

  /// Where fingers went, for an effect that follows them.
  final touches = <Touched>[];
  int _touches = 0;
  bool _follows = false;

  bool _key(KeyEvent event) {
    touched();
    return false;
  }

  bool _still = true;
  LookScene? scene;
  List<Effect> effects = const [];
  late LookStageState stage;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    stage = LookStage.of(context)!;
    scene = widget.behind ? null : Scenery.of(context).falling;
    effects = [
      for (final effect in AppLook.of(context)?.recipe?.effects ?? const [])
        if (!effect.off && effect.front != widget.behind) effect,
    ];
    _follows = effects.any((effect) => effect.motion == 'touch');
    ticker.rate = widget.slow ? SlowTicker.calm : 60;
    _still =
        MediaQuery.disableAnimationsOf(context) ||
        scene == null && effects.isEmpty;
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
  Widget build(BuildContext context) => _still
      ? const SizedBox.shrink()
      : IgnorePointer(
          child: RepaintBoundary(
            child: SizedBox.expand(
              child: CustomPaint(
                painter: _Falling(scene, effects, this),
                willChange: true,
              ),
            ),
          ),
        );
}

class _Falling extends CustomPainter {
  _Falling(this.scene, this.effects, this.state) : super(repaint: state.frame);
  final LookScene? scene;
  final List<Effect> effects;
  final _LookFallState state;

  @override
  void paint(Canvas canvas, Size size) {
    final strength = state.strength;
    if (strength == 0) return;
    canvas.clipRect(Offset.zero & size);
    final page = state.stage.page(size, cards: true);
    scene?.move(canvas, page, state.frame.value, strength);
    if (effects.isEmpty) return;
    final z = page.scale;
    canvas.scale(z);
    for (final effect in effects) {
      EffectArt.of(effect).paint(
        canvas,
        size / z,
        state.frame.value,
        strength: strength,
        crowd: page.wide ? 2 : 1,
        touches: [
          for (final touch in state.touches)
            (at: touch.at / z, seconds: touch.seconds, id: touch.id),
        ],
      );
    }
  }

  @override
  bool shouldRepaint(_Falling old) =>
      old.scene != scene || old.effects != effects || old.state != state;
}

/// A card in the look or the weather: snow gathers on its top edge, rain
/// bursts on it.
class LookLies extends StatelessWidget {
  const LookLies({
    super.key,
    required this.child,
    this.deep = 10,
    this.seed = 0,
    this.radius = KageRadius.poster,
    this.bar = false,
  });
  final Widget child;

  /// How much of it lies there in the evening.
  final double deep;

  /// Two cards beside each other should not look the same.
  final int seed;

  /// How round its corners are.
  final double radius;

  /// The phone's bar, before the cards.
  final bool bar;

  @override
  Widget build(BuildContext context) {
    final lying = Scenery.of(context).lying;
    return CardOnStage(
      radius: radius,
      seed: seed % 997,
      bar: bar,
      child: CustomPaint(
        foregroundPainter: lying == null
            ? null
            : LyingPainter(lying, deep, seed % 997, radius: radius),
        child: child,
      ),
    );
  }
}

/// Draws what lies on the top edge of a card, up to [deep] in the evening.
class LyingPainter extends CustomPainter {
  LyingPainter(this.scene, double deep, this.seed, {required this.radius})
    : deep = scene is PrintScene ? deep : deep * AppLook.gathered;
  final LookScene scene;
  final double deep, radius;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) =>
      scene.lie(canvas, TopEdge(size.width, radius), deep, seed);

  @override
  bool shouldRepaint(LyingPainter old) =>
      old.scene != scene ||
      old.deep != deep ||
      old.radius != radius ||
      old.seed != seed;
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
          ..shader = LinearGradient(
            colors: [bgClear, Color.fromRGBO(0, 0, 0, .15), Colors.black],
            stops: [0, .38, 1],
          ).createShader(box),
      )
      ..drawRect(
        box,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = LinearGradient(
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
