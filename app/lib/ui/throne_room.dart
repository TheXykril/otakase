// The ruler's room: the world of Otakase floats in it, and every power
// starts here. Only the owner's account finds the way in.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/account.dart' show AccountSession;
import '../data/question.dart';
import '../data/sky.dart';
import '../data/sounds.dart';
import '../data/world.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import 'ask_side.dart';
import 'components.dart';
import 'fireworks.dart';
import 'fireworks_side.dart';
import 'floating_world.dart';
import 'gold.dart';
import 'gold_fire.dart';
import 'isle_sky.dart';
import 'market_side.dart';
import 'ruler_page.dart';
import 'ruler_parts.dart';
import 'sky_side.dart';
import 'summon_side.dart';
import 'vote_watch.dart';
import 'world_windows.dart';
import 'year_page.dart';
import '../words/words.dart';

double _part(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// The logo in the top bar. Held on the owner's account it fills with gold,
/// the page breaks, and behind it is the room; for everybody else it is just
/// the logo.
class RulerDoor extends StatelessWidget {
  const RulerDoor({
    super.key,
    required this.session,
    required this.world,
    required this.find,
    required this.hear,
    required this.onTry,
    required this.child,
  });

  /// The account signed in here, asked as the logo is pressed.
  final AccountSession? Function() session;
  final World world;
  final TitleFinder find;
  final CommandListener hear;
  final LookTrier onTry;
  final Widget child;

  /// Breaks the page open [from] a point on it. Without one it just fades
  /// into the room, back to the [look] that was tried.
  void enter(
    BuildContext context,
    AccountSession owner, {
    Offset? from,
    AppLook? look,
  }) => unawaited(
    Navigator.push(
      context,
      _BreakIn(
        ThroneRoom(
          Throne(owner),
          world: world,
          find: find,
          hear: hear,
          onTry: onTry,
          look: look,
        ),
        from: MediaQuery.disableAnimationsOf(context) ? null : from,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => HoldToFill(
    canHold: () => session()?.owner ?? false,
    onHeld: () {
      final owner = session();
      if (owner == null) return;
      final logo = context.findRenderObject()! as RenderBox;
      enter(
        context,
        owner,
        // The kanji is at its left end.
        from: logo.localToGlobal(
          Offset(logo.size.height / 2, logo.size.height / 2),
          ancestor: Navigator.of(context).context.findRenderObject(),
        ),
      );
    },
    builder: (context, filled, _) => filled == 0
        ? child
        : ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (box) => LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: const [sealGold, sealGold, sealGlint, shadeClear],
              stops: [0, filled * .8, filled, filled],
            ).createShader(box),
            child: child,
          ),
  );
}

/// Takes down what is said, or null.
typedef CommandListener = Future<String?> Function();

/// What the ruler can do from the room.
enum Power {
  message('告', 'Message', 'Write to everybody'),
  summon('召', 'Summon', 'Title on every Home'),
  ask('問', 'Ask', 'Everybody votes'),
  theme('季', 'Theme', 'Dress every app'),
  sky('天', 'Sky', 'Weather over every app'),
  festival('祭', 'Festival', 'Open a night market'),
  fireworks('花', 'Fireworks', 'Light every sky');

  const Power(this.kanji, this._label, this._what);
  final String kanji, _label, _what;
  String get label => tr(_label);
  String get what => tr(_what);
}

class ThroneRoom extends StatefulWidget {
  const ThroneRoom(
    this.throne, {
    super.key,
    this.world,
    required this.find,
    required this.hear,
    required this.onTry,
    this.look,
  });
  final Throne throne;

  /// This app's own, which hears of votes first.
  final World? world;
  final TitleFinder find;
  final CommandListener hear;
  final LookTrier onTry;

  /// The look that was tried, to go on with.
  final AppLook? look;

  /// Whether its ruler is in. Their own message waits for them outside.
  static bool taken = false;

  @override
  State<ThroneRoom> createState() => _ThroneRoomState();
}

/// The words that call a weather.
const _weathers = {
  'clear': SkyKind.clear,
  'cloud': SkyKind.clouds,
  'clouds': SkyKind.clouds,
  'rain': SkyKind.rain,
  'storm': SkyKind.thunder,
  'thunder': SkyKind.thunder,
  'lightning': SkyKind.thunder,
  'snow': SkyKind.snow,
  'fog': SkyKind.fog,
};

class _ThroneRoomState extends State<ThroneRoom> with TickerProviderStateMixin {
  late final reign = Reign(widget.throne, live: widget.world);
  late final strike = AnimationController(
    vsync: this,
    duration: KageMotion.strike,
  )..addListener(land);
  late final windows = AnimationController(
    vsync: this,
    duration: KageMotion.windows,
  );
  final island = GlobalKey();
  final command = TextEditingController();
  Animation<double> rise = kAlwaysCompleteAnimation;

  /// What every open app has just been given, and the look it wore before.
  Decree? decree;
  AppLook? wearing;
  bool landed = false, misheard = false, hears = false;

  @override
  void initState() {
    super.initState();
    ThroneRoom.taken = true;
    unawaited(
      const MethodChannel('otakase/device')
          .invokeMapMethod<dynamic, dynamic>('status')
          .then((status) {
            if (mounted) {
              setState(() => hears = status?['voiceAvailable'] == true);
            }
          })
          .catchError((Object _) {}),
    );
    if (widget.look case final look?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(use(Power.theme, look: look));
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context) case final _BreakIn route) {
      rise = route.animation!.drive(
        CurveTween(curve: const Interval(.5, 1, curve: KageMotion.enter)),
      );
    }
  }

  @override
  void dispose() {
    ThroneRoom.taken = false;
    strike.dispose();
    windows.dispose();
    reign.dispose();
    command.dispose();
    super.dispose();
  }

  void land() {
    if (landed || strike.value < FloatingWorld.hit) return;
    landed = true;
    unawaited(HapticFeedback.heavyImpact());
    Sounds.instance.play(Sound.seal);
    if (strike.isAnimating) unawaited(windows.forward(from: 0));
  }

  /// The question whose gates are all still closed to everybody.
  Question? get asking => switch (reign.question) {
    final question? when question.opened == null => question,
    _ => null,
  };

  /// Opens a power. Once the world has felt it, the seal comes down.
  Future<void> use(
    Power power, {
    String words = '',
    bool draw = false,
    AppLook? look,
    SkyKind? weather,
  }) async {
    // A phone's keyboard would come back with the room.
    if (!isDesktop) FocusManager.instance.primaryFocus?.unfocus();
    command.clear();
    reign.clear();
    setState(() {
      decree = null;
      misheard = false;
    });
    final wore = AppLook.of(context);
    final sent = await Navigator.push(
      context,
      OtakaseRoute<Decree>(
        builder: (_) => switch (power) {
          Power.message => RulerPage.message(reign, words: words, draw: draw),
          Power.summon => RulerPage.summon(
            reign,
            find: widget.find,
            words: words,
          ),
          // Until one of its gates is open, the last question is watched.
          Power.ask =>
            asking == null ? AskPage(reign, words: words) : VoteWatch(reign),
          Power.theme => YearPage(reign, look: look, onTry: widget.onTry),
          Power.sky => SkyPage(reign, kind: weather),
          Power.festival => MarketPage(reign),
          Power.fireworks => LightPage(reign),
        },
      ),
    );
    if (sent == null || !mounted) return;
    landed = false;
    setState(() {
      decree = sent;
      wearing = wore;
    });
    windows.value = 0;
    if (MediaQuery.disableAnimationsOf(context)) {
      strike.value = 1;
    } else {
      unawaited(strike.forward(from: 0));
    }
  }

  void obey(String line) {
    final said = line.trim(), end = said.indexOf(' ');
    final verb = end < 0 ? said : said.substring(0, end);
    final words = end < 0 ? '' : said.substring(end).trim();
    switch (verb.toLowerCase()) {
      case '':
        return;
      case 'say' || 'write' || 'message':
        unawaited(use(Power.message, words: words));
      case 'draw':
        unawaited(use(Power.message, draw: true));
      case 'summon':
        unawaited(use(Power.summon, words: words));
      case 'ask' || 'vote':
        unawaited(use(Power.ask, words: words));
      case 'festival' || 'market' || 'open':
        unawaited(use(Power.festival));
      case 'fireworks' || 'light':
        unawaited(use(Power.fireworks));
      case 'theme' || 'set':
        unawaited(use(Power.theme, look: AppLook.called(words)));
      case 'sky' || 'weather' || 'sun':
        unawaited(use(Power.sky));
      default:
        // A look or a weather answers to its own name too.
        final weather = _weathers[verb.toLowerCase()];
        final look = AppLook.called(said);
        if (look != null) {
          unawaited(use(Power.theme, look: look));
        } else if (weather != null) {
          unawaited(use(Power.sky, weather: weather));
        } else {
          setState(() => misheard = true);
        }
    }
  }

  Future<void> listen() async {
    final said = await widget.hear();
    if (said == null || !mounted) return;
    command.text = said;
    obey(said);
  }

  Widget count({required bool wide}) => ListenableBuilder(
    listenable: reign,
    builder: (context, _) => switch (reign.sky) {
      null => open(wide: wide),
      final sky => SkyCount(
        from: sky.from,
        // Every ray is brighter than the words.
        builder: (context, left) => WindowShade(
          way: const AlwaysStoppedAnimation(.5),
          child: left > 0
              ? number('$left', tr('until every sky lights up'), wide: wide)
              : open(wide: wide),
        ),
      ),
    },
  );

  Widget number(String number, String words, {required bool wide}) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      MoltenMark(
        number,
        lasting: true,
        style: display.copyWith(fontSize: wide ? 76 : 56, height: 1),
      ),
      const SizedBox(height: KageSpace.s1),
      Text(
        words,
        textAlign: TextAlign.center,
        style: uiStyle(context, weight: FontWeight.w600, color: fgBright),
      ),
    ],
  );

  Widget open({required bool wide}) => AnimatedBuilder(
    animation: Listenable.merge([reign, strike, windows]),
    builder: (context, _) {
      final apps = reign.world?.apps;
      if (apps == null) {
        return Semantics(
          liveRegion: true,
          child: Text(
            reign.failure ?? tr('Counting open apps…'),
            textAlign: TextAlign.center,
            style: uiStyle(
              context,
              color: reign.failure == null ? muted : danger,
            ),
          ),
        );
      }
      final words =
          decree?.onApps(apps) ??
          (apps == 1 ? tr('app is open') : tr('apps are open'));
      // Nothing moves where animations are off.
      final reached =
          decree == null || (strike.value == 1 && windows.value == 0)
          ? 1.0
          : WindowTimes.reached(WindowTimes.at(windows));
      return Semantics(
        liveRegion: true,
        label: '$apps $words',
        child: ExcludeSemantics(
          child: Opacity(
            opacity: _part(reached, 0, .1),
            child: number('${(apps * reached).round()}', words, wide: wide),
          ),
        ),
      );
    },
  );

  Widget line({required bool wide}) {
    OutlineInputBorder edge(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(KageRadius.tile),
      borderSide: BorderSide(color: color, width: width),
    );
    final hint = hears ? tr('Say or type a command') : tr('Type a command');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: command,
          builder: (context, _) => FieldName(
            hint,
            controller: command,
            child: TextField(
              key: const Key('throne-command'),
              controller: command,
              autofocus: isDesktop,
              textInputAction: TextInputAction.go,
              cursorColor: sealGold,
              style: display.copyWith(
                fontSize: wide ? 24 : 18,
                color: sealGold,
              ),
              decoration: InputDecoration(
                hintText: hint,
                fillColor: bgDeep80,
                contentPadding: const EdgeInsets.all(18),
                enabledBorder: edge(sealGold.withValues(alpha: .5), 1),
                focusedBorder: edge(sealGold, 2),
                suffixIcon: command.text.isNotEmpty
                    ? IconButton(
                        key: const Key('throne-go'),
                        tooltip: tr('Do it'),
                        icon: const Icon(LucideIcons.arrowRight),
                        color: sealGold,
                        onPressed: () => obey(command.text),
                      )
                    : hears
                    ? IconButton(
                        key: const Key('throne-listen'),
                        tooltip: tr('Say a command'),
                        icon: const Icon(LucideIcons.mic),
                        onPressed: () => unawaited(listen()),
                      )
                    : null,
              ),
              onChanged: (_) {
                if (misheard) setState(() => misheard = false);
              },
              // The words stay when they were not understood.
              onEditingComplete: () {},
              onSubmitted: obey,
            ),
          ),
        ),
        if (misheard) ...[
          const SizedBox(height: KageSpace.s2),
          Semantics(
            liveRegion: true,
            child: Text(
              tr('No such power. Try "summon Frieren" or "say Hello".'),
              textAlign: TextAlign.center,
              style: uiStyle(context, color: warn),
            ),
          ),
        ],
      ],
    );
  }

  Widget power(Power power, {required bool wide}) => ListenableBuilder(
    listenable: reign,
    builder: (context, _) {
      final world = reign.world, now = DateTime.now();
      String? until(int? time) =>
          time == null ? null : tr('Until {time}', {'time': untilLabel(time)});
      final stands = switch (power) {
        Power.message => until(world?.message?.until),
        Power.summon => until(world?.summoned?.until),
        Power.ask => switch (asking) {
          null => null,
          final question =>
            question.until > now.millisecondsSinceEpoch
                ? until(question.until)
                : tr('The vote is over'),
        },
        // The next of the year, or the one that is on.
        Power.theme => AppLook.named(world?.looks.firstOrNull?.name)?.label,
        Power.sky => switch (reign.ruled) {
          null => null,
          final sky => until(sky.until) ?? tr('Until you let go'),
        },
        Power.festival => until(
          world?.market.streetAt(now.millisecondsSinceEpoch)?.until,
        ),
        Power.fireworks => switch (world?.market.fireworksAt(
          now.millisecondsSinceEpoch,
        )) {
          null => null,
          final fireworks => skyLabel(fireworks.from),
        },
      };
      final kanji = ExcludeSemantics(
        child: MoltenMark.kanji(power.kanji, size: wide ? 52 : 38),
      );
      final words = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: wide
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Text(
            power.label,
            style: uiStyle(context, weight: FontWeight.w600, color: fgBright),
          ),
          Text(
            stands ?? power.what,
            textAlign: wide ? TextAlign.center : TextAlign.start,
            style: uiStyle(
              context,
              size: 14,
              color: stands == null ? muted : sealGold,
            ),
          ),
        ],
      );
      return FocusBox(
        key: Key('power-${power.name}'),
        isTV: wide,
        padding: const EdgeInsets.all(8),
        hoverColor: fgBright.withValues(alpha: .06),
        onPressed: () => unawaited(use(power)),
        child: wide
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  kanji,
                  const SizedBox(height: KageSpace.s2),
                  words,
                ],
              )
            : Row(
                children: [
                  kanji,
                  const SizedBox(width: KageSpace.s2),
                  Expanded(child: words),
                ],
              ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final now = DateTime.now();
    // Beside each other, large words have no room.
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final row = wide
        ? Power.values.length
        : large
        ? 1
        : 2;
    final powers = [
      for (var i = 0; i < Power.values.length; i += row)
        Power.values.sublist(i, math.min(i + row, Power.values.length)),
    ];
    final world = ListenableBuilder(
      listenable: reign,
      builder: (context, _) => FloatingWorld(
        key: island,
        lights: reign.world?.apps ?? 0,
        hour: reign.ruled?.hour ?? now.hour + now.minute / 60,
        weather: IsleWeather.of(reign.ruled?.kind),
        rise: rise,
        strike: strike,
        windows: windows,
      ),
    );
    return Scaffold(
      backgroundColor: bgDeep,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const NightSky(),
          ListenableBuilder(
            listenable: reign,
            builder: (context, _) => switch (reign.sky) {
              null => const SizedBox(),
              final sky => _RoomSky(sky.from),
            },
          ),
          WorldWindows(
            way: windows,
            decree: decree,
            wearing: wearing,
            around: island,
          ),
          CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const RulerHeader(),
                    if (wide) ...[
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 180),
                          child: Stack(
                            children: [
                              Positioned.fill(
                                left: 240,
                                right: 240,
                                child: world,
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: SizedBox(
                                  width: 240,
                                  child: WindowShade(
                                    way: windows,
                                    child: count(wide: true),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Center(
                        child: SizedBox(width: 460, child: line(wide: true)),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(40, 12, 40, 24),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final it in powers.single)
                              Expanded(
                                child: Center(child: power(it, wide: true)),
                              ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 200),
                          child: world,
                        ),
                      ),
                      SafeArea(
                        top: false,
                        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            WindowShade(
                              way: windows,
                              child: count(wide: false),
                            ),
                            const SizedBox(height: KageSpace.s4),
                            line(wide: false),
                            const SizedBox(height: KageSpace.s3),
                            // The odd one stands under the middle.
                            for (final pair in powers)
                              FractionallySizedBox(
                                widthFactor: pair.length / row,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final it in pair)
                                      Expanded(child: power(it, wide: false)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          SummonedCover(way: windows, decree: decree, around: island),
        ],
      ),
    );
  }
}

/// The fireworks of every app behind the world, and night behind the name of
/// the room and its powers.
class _RoomSky extends StatelessWidget {
  const _RoomSky(this.from);
  final int from;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Stack(
      fit: StackFit.expand,
      children: [
        FractionallySizedBox(
          alignment: Alignment.topCenter,
          heightFactor: wide ? .9 : .7,
          child: FireworkSky(from: from),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [bgDeep90, bgDeepClear, bgDeepClear, bgDeep90],
              stops: wide ? const [0, .16, .55, .85] : const [0, .16, .42, .6],
            ),
          ),
        ),
      ],
    );
  }
}

/// The page breaks open along gold cracks that start [from] the logo, and
/// the room rises out of the dark behind it. Without a place to start it
/// fades in.
class _BreakIn extends PageRouteBuilder<void> {
  _BreakIn(Widget room, {required Offset? from})
    : super(
        pageBuilder: (_, _, _) => room,
        transitionDuration: from == null ? KageMotion.slow : KageMotion.throne,
        reverseTransitionDuration: KageMotion.slow,
        transitionsBuilder: (_, way, _, child) => from == null
            ? FadeTransition(opacity: way, child: child)
            : _Breaking(way, from: from, child: child),
      );
}

class _Breaking extends StatefulWidget {
  const _Breaking(this.way, {required this.from, required this.child});
  final Animation<double> way;
  final Offset from;
  final Widget child;
  @override
  State<_Breaking> createState() => _BreakingState();
}

class _BreakingState extends State<_Breaking> {
  Size size = Size.zero;
  List<_Crack> cracks = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = MediaQuery.sizeOf(context);
    if (now == size) return;
    size = now;
    cracks = _Crack.over(size, widget.from);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.way,
    child: widget.child,
    builder: (context, room) {
      final way = widget.way.value;
      final leaving = widget.way.status == AnimationStatus.reverse;
      return Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(
            painter: leaving || way == 1 ? null : _Cracks(cracks, way),
          ),
          Opacity(opacity: leaving ? way : _part(way, .5, .75), child: room),
        ],
      );
    },
  );
}

/// A crack and the smaller ones that leave it, each from its share of the
/// way on.
class _Crack {
  const _Crack(this.line, this.forks);
  final List<Offset> line;
  final List<(double, List<Offset>)> forks;

  /// From [from] past every edge of a page of this [size].
  static List<_Crack> over(Size size, Offset from) {
    const count = 11;
    final chance = math.Random(11);
    double some(double most) => (chance.nextDouble() - .5) * most;
    final far = size.bottomRight(Offset.zero).distance;
    List<Offset> run(Offset at, double way, int steps, double step) => [
      at,
      for (var i = 0; i < steps; i++)
        at += Offset.fromDirection(
          way + some(.85),
          step * (.6 + chance.nextDouble()),
        ),
    ];
    return [
      for (var i = 0; i < count; i++)
        () {
          final way = (i + .5 + some(.55)) / count * 2 * math.pi;
          final line = run(from, way, far ~/ 44, 46);
          return _Crack(line, [
            for (var j = 2; j < line.length - 1; j++)
              if (chance.nextDouble() < .34)
                (
                  j / line.length,
                  run(
                    line[j],
                    way + (chance.nextBool() ? 1 : -1) * (.8 + some(.6)),
                    2 + chance.nextInt(3),
                    28,
                  ),
                ),
          ]);
        }(),
    ];
  }
}

class _Cracks extends CustomPainter {
  _Cracks(this.cracks, this.way);
  final List<_Crack> cracks;
  final double way;

  /// The first [share] of [line] as a blade that is [wide] where it starts
  /// and ends in a point.
  static void _blade(Path path, List<Offset> line, double share, double wide) {
    final reach = (line.length - 1) * share, whole = reach.floor();
    if (reach < .05) return;
    final points = [
      ...line.take(whole + 1),
      if (whole + 1 < line.length)
        Offset.lerp(line[whole], line[whole + 1], reach - whole)!,
    ];
    final left = <Offset>[], right = <Offset>[];
    for (final (i, point) in points.indexed) {
      final along =
          points[math.min(i + 1, points.length - 1)] -
          points[math.max(i - 1, 0)];
      if (along == Offset.zero) continue;
      final across = Offset(-along.dy, along.dx) / along.distance;
      final half = wide / 2 * (1 - .8 * i / line.length);
      left.add(point + across * half);
      right.add(point - across * half);
    }
    path.addPolygon([...left, points.last, ...right.reversed], true);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    final grown = KageMotion.enter.transform(_part(way, 0, .4));
    canvas.drawRect(
      page,
      Paint()
        ..color = bgDeep.withValues(
          alpha: .72 * _part(way, 0, .3) + .28 * _part(way, .4, .55),
        ),
    );
    final light = 1 - _part(way, .5, .7);
    if (light == 0) return;
    final gold = Path();
    final wide = size.shortestSide / 90;
    for (final crack in cracks) {
      _blade(gold, crack.line, grown, wide);
      for (final (from, fork) in crack.forks) {
        _blade(gold, fork, _part(grown, from, from + .15), wide * .45);
      }
    }
    canvas
      ..saveLayer(page, Paint()..color = fgBright.withValues(alpha: light))
      ..drawPath(
        gold,
        Paint()
          ..color = sealEmber.withValues(alpha: .7)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      )
      ..drawPath(
        gold,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = sealChar,
      )
      ..drawPath(
        gold,
        Paint()..shader = MoltenGold.shader(page, seconds: way * 2, grain: 90),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Cracks old) => old.way != way || old.cracks != cracks;
}
