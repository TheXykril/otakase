// Where the ruler takes the sky over every app. The weathers stand on the
// ring around the island: turned to the front one comes over it, held it goes
// out to everybody. From then on every turn is felt at once.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/sky.dart';
import '../data/sounds.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import 'components.dart';
import 'floating_world.dart';
import 'gold_fire.dart';
import 'isle_sky.dart';
import 'look_scenes.dart' show drawStars;
import 'look_sky.dart';
import 'ruler_parts.dart';
import 'world_windows.dart';
import '../words/words.dart';

/// What stands on the ring, from the front to the right. The first gives every
/// app its own sky.
const _ring = <SkyKind?>[null, ...SkyKind.values];

String _kanji(SkyKind? kind) => kind?.kanji ?? '空';
String _label(SkyKind? kind) => kind?.label ?? tr('Real sky');

/// How long it stays.
enum _Stay {
  hour('1 hour'),
  tonight('Tonight'),
  mine('Until I let go');

  const _Stay(this._label);
  final String _label;
  String get label => tr(_label);

  /// In milliseconds. The night is over at six.
  int? until(DateTime now) => switch (this) {
    hour => now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
    tonight => DateTime(
      now.year,
      now.month,
      now.day + (now.hour < 5 ? 0 : 1),
      6,
    ).millisecondsSinceEpoch,
    mine => null,
  };
}

/// The hours that have a button. The sun can be dragged to any other.
List<(double?, String)> get _hours => [
  (null, tr('Real')),
  (12.4, tr('Noon')),
  (18.3, tr('Sunset')),
  (_night, tr('Night')),
];
const _night = 23.0;

class SkyPage extends StatefulWidget {
  const SkyPage(this.reign, {super.key, this.kind});
  final Reign reign;

  /// The one to begin with, unless a sky stands already.
  final SkyKind? kind;
  @override
  State<SkyPage> createState() => _SkyPageState();
}

class _SkyPageState extends State<SkyPage> with TickerProviderStateMixin {
  Reign get reign => widget.reign;
  RuledSky? get standing => reign.ruled;

  late SkyKind? kind = widget.kind ?? standing?.kind;
  late double? hour = standing?.hour;
  late _Stay? stay = switch (standing) {
    null => _Stay.hour,
    RuledSky(until: null) => _Stay.mine,
    _ => null,
  };

  /// Which place of the ring is in front. It counts on after a whole turn.
  late final ring = AnimationController.unbounded(
    vsync: this,
    value: _ring.indexOf(kind) * 1.0,
  )..addListener(passed);
  late int front = ring.value.round();

  late final lightning = AnimationController(
    vsync: this,
    duration: KageMotion.lightning,
    value: 1,
    // Shortened to a moment it would be a hard flash.
    animationBehavior: AnimationBehavior.preserve,
  );
  int bolt = 0;

  /// The big seal, and everybody's windows after it.
  late final strike = AnimationController(
    vsync: this,
    duration: KageMotion.strike,
  )..addListener(land);
  late final windows = AnimationController(
    vsync: this,
    duration: KageMotion.windows,
  );
  final island = GlobalKey();
  Decree? decree;
  bool landed = false;

  @override
  void initState() {
    super.initState();
    // Asked for by name: it takes the place of the one that stands.
    if (standing != null && dirty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) changed();
      });
    }
  }

  @override
  void dispose() {
    ring.dispose();
    lightning.dispose();
    strike.dispose();
    windows.dispose();
    super.dispose();
  }

  /// What is set on this page, or null for every app's own sky.
  RuledSky? get wanted => kind == null && hour == null
      ? null
      : RuledSky(
          kind: kind,
          hour: hour,
          until: switch ((stay, standing)) {
            (null, final standing?) => standing.until,
            _ => (stay ?? _Stay.hour).until(DateTime.now()),
          },
        );

  /// Whether something else stands than what is set here.
  bool get dirty {
    final standing = this.standing;
    return standing?.kind != kind || standing?.hour != hour;
  }

  bool sending = false, again = false;

  /// Makes every app's sky the one of this page. What changes meanwhile goes
  /// after it.
  Future<bool> push() async {
    again = sending;
    if (sending) return false;
    sending = true;
    var done = false;
    do {
      again = false;
      final wanted = this.wanted;
      done = await reign.ask(
        () => wanted == null ? reign.throne.letGo() : reign.throne.rule(wanted),
      );
    } while (again && mounted);
    sending = false;
    return done;
  }

  /// Once a sky stands, every change of it goes out at once.
  void changed() {
    if (standing != null || sending) unawaited(push());
  }

  Future<void> send() async {
    final sent = wanted;
    if (sent == null) return;
    final fresh = standing == null;
    if (!await push() || !mounted || !fresh) return;
    landed = false;
    setState(() => decree = Decree(sky: sent));
    windows.value = 0;
    if (MediaQuery.disableAnimationsOf(context)) {
      strike.value = 1;
    } else {
      unawaited(strike.forward(from: 0));
    }
  }

  void land() {
    if (landed || strike.value < FloatingWorld.hit) return;
    landed = true;
    unawaited(HapticFeedback.heavyImpact());
    Sounds.instance.play(Sound.seal);
    if (strike.isAnimating) unawaited(windows.forward(from: 0));
  }

  Future<void> letGo() async {
    turnTo(0);
    setState(() => hour = null);
    await push();
  }

  /// Another weather comes to the front.
  void passed() {
    final now = ring.value.round();
    if (now == front) return;
    unawaited(HapticFeedback.selectionClick());
    Sounds.instance.play(Sound.tick);
    setState(() => front = now);
  }

  /// Turns the ring to [place], the short way around.
  void turnTo(int place, {bool send = false}) {
    final from = ring.value;
    final away = (place - from + _ring.length / 2) % _ring.length;
    final to = (from + away - _ring.length / 2).roundToDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      ring.value = to;
    } else {
      unawaited(
        ring.animateTo(to, duration: KageMotion.slow, curve: KageMotion.enter),
      );
    }
    final kind = _ring[place % _ring.length];
    if (kind == this.kind) return;
    setState(() {
      this.kind = kind;
      // The real sky has its own hour.
      if (kind == null) hour = null;
    });
    if (send) changed();
  }

  void setHour(double? hour, {bool send = true}) {
    if (hour == this.hour) return;
    setState(() => this.hour = hour);
    if (send) changed();
  }

  /// Lightning on the island, and in every app once the storm is theirs.
  void thunder() {
    if (kind != SkyKind.thunder || lightning.isAnimating) return;
    unawaited(HapticFeedback.mediumImpact());
    Sounds.instance.play(Sound.thunder);
    setState(() => bolt++);
    unawaited(lightning.forward(from: 0));
    if (standing?.kind == SkyKind.thunder) {
      unawaited(reign.ask(reign.throne.strike, quiet: true));
    }
  }

  IsleWeather get weather {
    final low = ring.value.floor(), part = ring.value - low;
    return IsleWeather.lerp(
      IsleWeather.of(_ring[low % _ring.length]),
      IsleWeather.of(_ring[(low + 1) % _ring.length]),
      part * part * (3 - 2 * part),
    );
  }

  double get shownHour {
    final now = DateTime.now();
    return hour ?? now.hour + now.minute / 60;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reign,
    builder: (context, _) => page(context),
  );

  Widget page(BuildContext context) {
    final isTV = AppLayout.tvOf(context), busy = reign.busy;
    final standing = this.standing, over = standing != null;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final shown = _ring[front % _ring.length];
    final apps = reign.world?.apps ?? 0;
    final storm = kind == SkyKind.thunder;
    final press = isDesktop
        ? tr('Click')
        : isTV
        ? tr('Press OK on')
        : tr('Tap');
    return RulerFrame(
      name: tr('Sky'),
      ground: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: Listenable.merge([ring, lightning]),
            builder: (context, _) => CustomPaint(
              painter: _Ground(
                shownHour,
                weather.cloud,
                boltLight(
                  lightning.value,
                  still: MediaQuery.disableAnimationsOf(context),
                ),
                wide: wide,
              ),
            ),
          ),
          WorldWindows(
            way: windows,
            decree: decree,
            wearing: AppLook.of(context),
            around: island,
          ),
          if (wide) const _Aside(),
        ],
      ),
      // At least so high, or all the room there is.
      stage: SizedBox(
        height: math.min(MediaQuery.sizeOf(context).width * .8, 420),
        child: stage(isTV: isTV),
      ),
      below: [
        Semantics(
          liveRegion: true,
          child: Text(
            _label(shown),
            textAlign: TextAlign.center,
            style: display.copyWith(fontSize: isTV ? 44 : 32),
          ),
        ),
        const SizedBox(height: KageSpace.s1),
        Text(
          over
              ? trn(apps, 'Over {n} app{value}', 'Over {n} apps{value}', {
                  'value': storm
                      ? tr('. {press} the island for lightning.', {
                          'press': press,
                        })
                      : '',
                })
              : wanted == null
              ? tr('Every app has its own sky. Turn the ring.')
              : tr('Only you see it. Hold the island to send it.'),
          textAlign: TextAlign.center,
          style: uiStyle(context, color: over ? sealGold : fg),
        ),
        const SizedBox(height: KageSpace.s4),
        _Named(
          tr('Hour'),
          hour == null ? tr('Each app’s own') : skyHourLabel(hour!),
          child: AppSegmented<double?>(
            options: _hours,
            keyOf: (hour) => Key('sky-hour-$hour'),
            // A dragged one may have no button.
            selected: hour == null
                ? null
                : _hours
                      .map((it) => it.$1)
                      .nonNulls
                      .firstWhere(
                        (it) => skyHourLabel(it) == skyHourLabel(hour!),
                        orElse: () => hour!,
                      ),
            isTV: isTV,
            expand: true,
            onChanged: setHour,
          ),
        ),
        const SizedBox(height: KageSpace.s3),
        _Named(
          tr('Stays'),
          switch (wanted) {
            null => '',
            RuledSky(until: null) => tr('As long as you want'),
            RuledSky(:final until!) => tr('Until {time}', {
              'time': untilLabel(until),
            }),
          },
          child: AppSegmented<_Stay?>(
            options: [for (final stay in _Stay.values) (stay, stay.label)],
            keyOf: (stay) => Key('sky-stay-${stay?.name}'),
            selected: stay ?? (over ? null : _Stay.hour),
            isTV: isTV,
            expand: true,
            byLength: true,
            onChanged: (value) {
              setState(() => stay = value);
              changed();
            },
          ),
        ),
        const SizedBox(height: KageSpace.s4),
        if (reign.failure case final failure?) ...[
          Semantics(
            liveRegion: true,
            child: Text(failure, style: uiStyle(context, color: danger)),
          ),
          const SizedBox(height: KageSpace.s3),
        ],
        if (over)
          StandsNow(
            tr('Your sky is on'),
            detail: tr('Changes go out at once.'),
            isTV: isTV,
            onTakeBack: busy ? null : () => unawaited(letGo()),
          ),
        // Every change goes out by itself, unless one did not get through.
        if (over && reign.failure != null) const SizedBox(height: KageSpace.s2),
        if (!over || reign.failure != null)
          HoldButton(
            key: const Key('sky-hold'),
            label: over
                ? tr('Hold to change it for everybody')
                : tr('Hold to send it to every app'),
            busyLabel: tr('Sending it…'),
            isTV: isTV,
            busy: busy,
            onHeld: busy || wanted == null && !over || !dirty
                ? null
                : () => unawaited(send()),
          ),
      ],
    );
  }

  Widget stage({required bool isTV}) => LayoutBuilder(
    builder: (context, box) {
      // The sun at noon is a little over the box of the world.
      const above = 24.0;
      final size = Size(box.maxWidth, box.maxHeight - above);
      Offset at(Offset finger) => finger.translate(0, -above);
      final middle = FloatingWorld.middleOf(size);
      final around = FloatingWorld.ringOf(size);
      final body = FloatingWorld.bodyAt(size, shownHour);
      final night = skyHourLabel(shownHour) == skyHourLabel(_night);
      // How far a finger goes from one weather to the next.
      final step = around.width / 2 * (2 * math.pi / _ring.length);
      final room = Size(
        math.min(around.width * .56, size.width * .7),
        math.min(around.width * .6, size.height * .6),
      );
      return Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: turned,
        child: RawGestureDetector(
          key: const Key('sky-ring'),
          behavior: HitTestBehavior.opaque,
          gestures: {
            Grab: GestureRecognizerFactoryWithHandlers<Grab>(
              Grab.new,
              (grab) => grab
                ..takes = ((finger) => (at(finger) - body).distance < 34)
                ..dragStartBehavior = DragStartBehavior.down
                ..onUpdate = ((it) => setHour(
                  FloatingWorld.hourUnder(
                    size,
                    at(it.localPosition),
                    night: night,
                  ),
                  send: false,
                ))
                ..onEnd = ((_) => changed()),
            ),
            HorizontalDragGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  HorizontalDragGestureRecognizer
                >(
                  HorizontalDragGestureRecognizer.new,
                  (drag) => drag
                    ..onUpdate = ((it) {
                      ring.stop();
                      ring.value -= it.delta.dx / step;
                    })
                    ..onEnd = ((it) =>
                        settle(-(it.primaryVelocity ?? 0) / step))
                    ..onCancel = (() => settle(0)),
                ),
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (tap) =>
                      tap.onTapUp = ((it) =>
                          touch(at(it.localPosition), around)),
                ),
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                top: above,
                child: AnimatedBuilder(
                  animation: ring,
                  builder: (context, _) => FloatingWorld(
                    key: island,
                    lights: reign.world?.apps ?? 0,
                    hour: shownHour,
                    rise: kAlwaysCompleteAnimation,
                    strike: strike,
                    windows: windows,
                    weather: weather,
                    lightning: lightning,
                    bolt: bolt,
                    marks: _Marks(ring.value).paint,
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: Rect.fromCenter(
                  center: middle.translate(0, above - room.height * .12),
                  width: room.width,
                  height: room.height,
                ),
                child: Semantics(
                  slider: true,
                  label: tr('Weather'),
                  value: _label(_ring[front % _ring.length]),
                  increasedValue: _label(_ring[(front + 1) % _ring.length]),
                  decreasedValue: _label(_ring[(front - 1) % _ring.length]),
                  onIncrease: () => turnTo(front + 1, send: true),
                  onDecrease: () => turnTo(front - 1, send: true),
                  child: HoldToFill(
                    key: const Key('sky-island'),
                    focusable: true,
                    autofocus: isTV && !isDesktop,
                    canHold: () =>
                        dirty &&
                        !reign.busy &&
                        (wanted != null || standing != null),
                    onHeld: () => unawaited(send()),
                    onTap: thunder,
                    builder: (context, filled, focused) => CustomPaint(
                      size: Size.infinite,
                      painter: _Held(filled, focused: focused),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  /// Goes on with the [speed] of the finger and stops at a weather.
  void settle(double speed) {
    final to = (ring.value + (speed * .12).clamp(-2.0, 2.0)).round();
    turnTo(to, send: true);
  }

  /// A weather that is touched comes to the front.
  void touch(Offset finger, Rect around) {
    final marks = _Marks(ring.value);
    for (final (i, place) in marks.places(around).indexed) {
      if ((finger - place).distance < 30) return turnTo(i, send: true);
    }
  }

  /// Left and right turn the ring. What stands beside the island is under it
  /// for a remote.
  KeyEventResult turned(FocusNode _, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      final island = FocusManager.instance.primaryFocus;
      if (event is! KeyUpEvent && island != null) {
        island.focusInDirection(TraversalDirection.down) ||
            island.focusInDirection(TraversalDirection.right);
      }
      return KeyEventResult.handled;
    }
    final way = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowLeft => -1,
      _ => 0,
    };
    if (way == 0) return KeyEventResult.ignored;
    if (event is! KeyUpEvent) {
      turnTo(_ring.indexOf(kind) + way, send: true);
    }
    return KeyEventResult.handled;
  }
}

/// A choice with its name and what it comes to.
class _Named extends StatelessWidget {
  const _Named(this.name, this.value, {required this.child});
  final String name, value;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Text(name, style: uiStyle(context, color: muted)),
          const SizedBox(width: KageSpace.s3),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: uiStyle(context, color: fg),
            ),
          ),
        ],
      ),
      const SizedBox(height: KageSpace.s2),
      child,
    ],
  );
}

/// The kanji of the weathers on their way around the island.
class _Marks {
  const _Marks(this.turned);

  /// See [_SkyPageState.ring].
  final double turned;

  static final _letters = [
    for (final kind in _ring)
      for (final color in const [sealGold, muted])
        TextPainter(
          text: TextSpan(
            text: _kanji(kind),
            style: TextStyle(
              fontFamily: 'NotoSerifJP',
              fontWeight: FontWeight.w900,
              fontSize: 64,
              height: 1,
              color: color,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
  ];

  /// How far around [place] is: a quarter turn at the front.
  double _turn(int place) =>
      math.pi / 2 - (place - turned) * 2 * math.pi / _ring.length;

  Iterable<Offset> places(Rect ring) => [
    for (var i = 0; i < _ring.length; i++)
      ring.center +
          Offset(
            math.cos(_turn(i)) * ring.width / 2,
            math.sin(_turn(i)) * ring.height / 2,
          ),
  ];

  void paint(Canvas canvas, Rect ring, double seconds, {bool front = false}) {
    final all = [
      for (final (i, place) in places(ring).indexed)
        if (place.dy > ring.center.dy == front) (i, place),
    ]..sort((a, b) => a.$2.dy.compareTo(b.$2.dy));
    final whole = 13 + ring.width * .027;
    for (final (i, place) in all) {
      // From 0 at the back to 1 in front.
      final near = (math.sin(_turn(i)) + 1) / 2;
      final hot = ((near - .88) / .12).clamp(0.0, 1.0);
      final radius = whole * (.62 + .38 * near) * (1 + .36 * hot);
      final light = .5 + .5 * near;
      if (hot > 0) {
        canvas.drawCircle(
          place,
          radius + 3,
          Paint()
            ..color = sealEmber.withValues(alpha: .6 * hot)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
        );
      }
      canvas
        ..drawCircle(place, radius, Paint()..color = bgDeep)
        ..drawCircle(
          place,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3 + 1.4 * hot
            ..color = sealGold.withValues(alpha: light * (.55 + .45 * hot)),
        );
      if (hot > .5) {
        canvas.drawCircle(
          place,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.7
            ..shader = MoltenGold.shader(
              Rect.fromCircle(center: place, radius: radius),
              seconds: seconds,
              grain: radius,
            ),
        );
      }
      final letter = _letters[i * 2 + (hot > .5 ? 0 : 1)];
      canvas
        ..save()
        ..translate(place.dx, place.dy)
        ..scale(radius * 1.12 / 64);
      letter.paint(canvas, letter.size.center(Offset.zero) * -1);
      canvas.restore();
    }
  }
}

/// Gold that closes around the island while it is held.
class _Held extends CustomPainter {
  const _Held(this.filled, {required this.focused});
  final double filled;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final box = Rect.fromCircle(
      center: middle,
      radius: size.shortestSide * .46,
    );
    if (focused) {
      canvas.drawCircle(
        middle,
        box.width / 2 + 8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = fgBright,
      );
    }
    if (filled == 0) return;
    void arc(Paint paint) => canvas.drawArc(
      box,
      -math.pi / 2,
      filled * 2 * math.pi,
      false,
      paint
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    arc(
      Paint()
        ..strokeWidth = 12
        ..color = sealEmber.withValues(alpha: .5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    arc(
      Paint()
        ..strokeWidth = 5
        ..shader = MoltenGold.shader(box, seconds: filled * 1.1, grain: 60),
    );
  }

  @override
  bool shouldRepaint(_Held old) =>
      old.filled != filled || old.focused != focused;
}

/// The sky that is over the island, and night below it for the words.
class _Ground extends CustomPainter {
  const _Ground(this.hour, this.cloud, this.flash, {required this.wide});
  final double hour, cloud, flash;
  final bool wide;

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    final [high, middle, low] = PrintScene.colorsAt(hour, cloud);
    canvas.drawRect(
      page,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [high, middle, low, bgDeep],
          stops: wide ? const [0, .34, .72, 1] : const [0, .22, .4, .6],
        ).createShader(page),
    );
    final stars = SkyNow(const Weather(SkyKind.clear), hour).day;
    if (stars < 1 && cloud < 1) {
      drawStars(
        canvas,
        Size(size.width, size.height * (wide ? .7 : .4)),
        wide ? 150 : 70,
        SkyColors.star,
        seed: 5,
        strength: (1 - stars) * (1 - cloud),
      );
    }
    if (flash > 0) {
      canvas.drawRect(
        page,
        Paint()..color = SkyColors.boltLight.withValues(alpha: .1 * flash),
      );
    }
  }

  @override
  bool shouldRepaint(_Ground old) =>
      old.hour != hour ||
      old.cloud != cloud ||
      old.flash != flash ||
      old.wide != wide;
}

/// Night behind the words beside the island, also while windows pass.
class _Aside extends StatelessWidget {
  const _Aside();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [bgDeepClear, bgDeepClear, bgDeep80, bgDeep90],
        stops: [0, .48, .66, 1],
      ),
    ),
  );
}
