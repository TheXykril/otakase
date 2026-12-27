// The ruler watches the answers come in: every one is a light that leaves the
// ring of the world and pushes a gate further open.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/question.dart';
import 'components.dart';
import 'floating_world.dart';
import 'gate.dart';
import 'gold.dart';
import 'gold_fire.dart';
import 'ruler_parts.dart';
import 'vote_page.dart' show GateName, GateStand;
import 'wishes_page.dart';
import '../words/words.dart';

class VoteWatch extends StatefulWidget {
  const VoteWatch(this.reign, {super.key});
  final Reign reign;
  @override
  State<VoteWatch> createState() => _VoteWatchState();
}

class _VoteWatchState extends State<VoteWatch>
    with SingleTickerProviderStateMixin {
  Reign get reign => widget.reign;
  late Question question = reign.question!;
  late final clock = FireClock(this, burns: null);
  bool lit = false;

  final sky = GlobalKey(), island = GlobalKey();
  final gates = [for (var i = 0; i < mostAnswers; i++) GlobalKey()];
  final lights = <_Light>[];
  final chance = math.Random();

  @override
  void initState() {
    super.initState();
    reign.addListener(changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (lit) return;
    lit = true;
    clock.light(still: MediaQuery.disableAnimationsOf(context));
  }

  @override
  void dispose() {
    reign.removeListener(changed);
    clock.dispose();
    super.dispose();
  }

  void changed() {
    if (!mounted) return;
    final now = reign.question;
    if (now?.id != question.id) {
      // It was taken back.
      final route = ModalRoute.of(context);
      if (route?.isActive ?? false) Navigator.of(context).removeRoute(route!);
      return;
    }
    if (!MediaQuery.disableAnimationsOf(context)) {
      lights.removeWhere((light) => light.at + _Light.lasts < clock.seconds);
      for (final (i, votes) in now!.votes.indexed) {
        for (var n = votes - question.votes[i]; n > 0; n--) {
          if (lights.length > 40) break;
          lights.add(
            _Light(
              gate: i,
              at: clock.seconds + chance.nextDouble() * .9,
              from: chance.nextDouble() * 2 * math.pi,
              bend: chance.nextDouble() - .5,
            ),
          );
        }
      }
    }
    setState(() => question = now!);
  }

  Future<void> open(int i) => reign.ask(() => reign.throne.openGate(i));

  Future<void> takeBack() async {
    final back = tr('Take it back');
    final voters = question.voters;
    final choice = await chooseValue(
      context,
      tr('Take the question back?'),
      [back, tr('Keep it')],
      selected: tr('Keep it'),
      note: voters == 0
          ? tr('It leaves every app.')
          : tr('It leaves every app and all answers are deleted.'),
    );
    if (choice == back && mounted) await reign.ask(reign.throne.unask);
  }

  Widget count({required bool wide}) {
    final gate = question.opened, voters = question.voters;
    final over = question.until <= DateTime.now().millisecondsSinceEpoch;
    return Semantics(
      liveRegion: true,
      child: gate != null
          ? Column(
              children: [
                Text(
                  tr('Next up: {name}', {'name': question.answers[gate].name}),
                  textAlign: TextAlign.center,
                  style: display.copyWith(
                    fontSize: wide ? 36 : 28,
                    color: sealGold,
                  ),
                ),
                const SizedBox(height: KageSpace.s1),
                Text(
                  tr('Everybody sees this gate open.'),
                  textAlign: TextAlign.center,
                  style: uiStyle(context, color: fgBright),
                ),
              ],
            )
          : Column(
              children: [
                MoltenMark(
                  '$voters',
                  lasting: true,
                  style: display.copyWith(fontSize: wide ? 64 : 48, height: 1),
                ),
                const SizedBox(height: KageSpace.s1),
                Text(
                  voters == 1 ? tr('person answered') : tr('people answered'),
                  style: uiStyle(
                    context,
                    weight: FontWeight.w600,
                    color: fgBright,
                  ),
                ),
                Text(
                  over
                      ? tr('The vote is over')
                      : tr('Until {time}', {
                          'time': untilLabel(question.until),
                        }),
                  style: uiStyle(context, size: 14, color: muted),
                ),
              ],
            ),
    );
  }

  /// The gate at [i], and its votes and name for a place this wide.
  (Widget, Widget) gate(int i, double width) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final answer = question.answers[i], votes = question.votes[i];
    final opened = question.opened, won = opened == i;
    final lost = opened != null && !won;
    final waits = opened == null && !reign.busy;
    Widget dims(Widget child) => AnimatedOpacity(
      opacity: lost ? .4 : 1,
      duration: KageMotion.slow,
      child: child,
    );
    return (
      dims(
        Semantics(
          button: true,
          enabled: waits,
          label: '${answer.name}, ${trn(votes, '1 vote', '{n} votes')}',
          hint: waits ? tr('Hold to open it for everybody') : null,
          onLongPress: waits ? () => unawaited(open(i)) : null,
          child: HoldToFill(
            key: Key('watch-gate-$i'),
            focusable: waits,
            canHold: () => waits,
            onHeld: () => unawaited(open(i)),
            builder: (context, filled, focused) => CustomPaint(
              foregroundPainter: _HoldEdge(filled, focused: focused),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: Gate(
                  key: gates[i],
                  answer.kanji,
                  open: won
                      ? 1
                      : lost
                      ? 0
                      : question.wide(i),
                  lit: votes > 0 && !lost ? 1 : 0,
                  hot: won || votes > 0 && !lost && votes == question.most,
                  // The first of the lights gets there.
                  wait: opened == null ? KageMotion.slow : Duration.zero,
                ),
              ),
            ),
          ),
        ),
      ),
      dims(
        ExcludeSemantics(
          child: Column(
            children: [
              if (!wide) const SizedBox(height: KageSpace.s1),
              Text(
                '$votes',
                style: display.copyWith(
                  fontSize: wide ? 30 : 24,
                  color: votes > 0 && votes == question.most ? gateGlare : warn,
                ),
              ),
              GateName(
                answer.name,
                width: width,
                style: uiStyle(
                  context,
                  weight: FontWeight.w600,
                  color: fgBright,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget get world {
    final now = DateTime.now();
    return FloatingWorld(
      key: island,
      lights: reign.world?.apps ?? 0,
      hour: now.hour + now.minute / 60,
      rise: kAlwaysCompleteAnimation,
      strike: kAlwaysDismissedAnimation,
      windows: kAlwaysDismissedAnimation,
    );
  }

  /// The gates on rocks of their own at both sides of the island.
  Widget around(Size page) {
    final count = question.answers.length, left = (count + 1) ~/ 2;
    final middle = math.max(280.0, page.width * (count > 4 ? .27 : .34));
    final width = math.min(290.0, (page.width - 64 - middle) / count);
    Widget side(Iterable<int> places) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final i in places)
          () {
            final (gate, words) = this.gate(i, width);
            final away = i < left ? left - 1 - i : i - left;
            return Padding(
              padding: EdgeInsets.only(top: 72.0 * away),
              child: SizedBox(
                width: width,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AspectRatio(aspectRatio: .8, child: gate),
                    CustomPaint(
                      size: Size(width - 20, width * .26),
                      painter: _Rock(i),
                    ),
                    words,
                  ],
                ),
              ),
            );
          }(),
      ],
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        side([for (var i = 0; i < left; i++) i]),
        SizedBox(
          width: middle,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: math.min(440, page.height * .48), child: world),
              const SizedBox(height: KageSpace.s5),
              this.count(wide: true),
            ],
          ),
        ),
        side([for (var i = left; i < count; i++) i]),
      ],
    );
  }

  Widget foot(BuildContext context) {
    final isTV = AppLayout.tvOf(context);
    final own = question.answers.indexWhere((answer) => answer.own);
    final wishes = own < 0 ? 0 : question.votes[own];
    return Column(
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            reign.failure ??
                (question.opened != null
                    ? tr('Once it is in the app, say so under Ask.')
                    : question.voters == 0
                    ? tr('Answers show here as they come in.')
                    : tr('Hold a gate to open it for everybody')),
            textAlign: TextAlign.center,
            style: uiStyle(
              context,
              color: reign.failure == null ? muted : danger,
            ),
          ),
        ),
        const SizedBox(height: KageSpace.s3),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: KageSpace.s2,
          runSpacing: KageSpace.s2,
          children: [
            if (wishes > 0)
              AppButton(
                key: const Key('read-wishes'),
                label: trn(wishes, 'Read 1 wish', 'Read {n} wishes'),
                isTV: isTV,
                onPressed: () => unawaited(
                  Navigator.push(
                    context,
                    OtakaseRoute<void>(
                      builder: (_) => WishesPage(reign.throne.wishes),
                    ),
                  ),
                ),
              ),
            question.opened == null
                ? AppButton(
                    key: const Key('take-back-question'),
                    label: tr('Take it back'),
                    variant: ButtonVariant.text,
                    isTV: isTV,
                    onPressed: reign.busy ? null : () => unawaited(takeBack()),
                  )
                : AppButton(
                    key: const Key('watch-done'),
                    label: tr('Done'),
                    filled: true,
                    isTV: isTV,
                    onPressed: () => Navigator.pop(context),
                  ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final page = MediaQuery.sizeOf(context), wide = page.width >= 900;
    return Scaffold(
      backgroundColor: bgDeep,
      body: Stack(
        key: sky,
        fit: StackFit.expand,
        children: [
          const NightSky(),
          CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  children: [
                    const RulerHeader(),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: wide ? 120 : 20,
                      ),
                      child: Heading(
                        child: Text(
                          question.text,
                          textAlign: TextAlign.center,
                          style: roleStyle(
                            context,
                            TextRole.heading,
                            color: sealGold,
                          ),
                        ),
                      ),
                    ),
                    if (wide)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: KageSpace.s3,
                          ),
                          child: around(page),
                        ),
                      )
                    else ...[
                      SizedBox(
                        height: 190,
                        width: double.infinity,
                        child: world,
                      ),
                      count(wide: false),
                      const SizedBox(height: KageSpace.s4),
                      GateStand(
                        count: question.answers.length,
                        gate: (i) => gate(
                          i,
                          GateStand.widthOf(context, question.answers.length),
                        ),
                      ),
                      const Spacer(),
                      const SizedBox(height: KageSpace.s4),
                    ],
                    SafeArea(
                      top: false,
                      minimum: EdgeInsets.fromLTRB(20, 0, 20, wide ? 32 : 16),
                      child: foot(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
          IgnorePointer(child: CustomPaint(painter: _Lights(this))),
        ],
      ),
    );
  }

  /// A place in the box of [key] on this page, or null while it is not there.
  Offset? placeOf(GlobalKey key, Offset Function(Size size) place) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize
        ? null
        : box.localToGlobal(
            place(box.size),
            ancestor: sky.currentContext!.findRenderObject(),
          );
  }
}

/// An answer on its way.
class _Light {
  const _Light({
    required this.gate,
    required this.at,
    required this.from,
    required this.bend,
  });
  final int gate;

  /// When it leaves the ring, where on it, and how far aside it flies.
  final double at, from, bend;

  static const lasts = 1.2;
}

class _Lights extends CustomPainter {
  _Lights(this.state) : super(repaint: state.clock);
  final _VoteWatchState state;

  @override
  void paint(Canvas canvas, Size size) {
    final now = state.clock.seconds;
    for (final light in state.lights) {
      final gone = (now - light.at) / _Light.lasts;
      if (gone <= 0 || gone >= 1.25) continue;
      final from = state.placeOf(state.island, (box) {
        final ring = FloatingWorld.ringOf(box);
        return ring.center +
            Offset(
              math.cos(light.from) * ring.width / 2,
              math.sin(light.from) * ring.height / 2,
            );
      });
      final to = state.placeOf(
        state.gates[light.gate],
        (box) => box.center(Offset(0, box.height * .06)),
      );
      if (from == null || to == null) continue;
      final way = to - from;
      final aside = from + way * .4 + Offset(-way.dy, way.dx) * light.bend * .8;
      Offset at(double t) =>
          from * ((1 - t) * (1 - t)) + aside * (2 * t * (1 - t)) + to * (t * t);
      // Its tail gets there after it.
      for (var i = 0; i < 9; i++) {
        final share = gone - i * .028;
        if (share <= 0 || share >= 1) continue;
        final place = at(share * share * (3 - 2 * share)), left = 1 - i / 9;
        canvas
          ..drawCircle(
            place,
            7 * left,
            Paint()
              ..blendMode = BlendMode.plus
              ..color = gateFire.withValues(alpha: .22 * left),
          )
          ..drawCircle(
            place,
            2.6 * left,
            Paint()..color = gateGlare.withValues(alpha: left),
          );
      }
    }
  }

  @override
  bool shouldRepaint(_Lights old) => true;
}

/// Gold that runs around a gate while it is held.
class _HoldEdge extends CustomPainter {
  const _HoldEdge(this.filled, {required this.focused});
  final double filled;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(2);
    if (focused) {
      canvas.drawRRect(
        RRect.fromRectXY(box, KageRadius.xs, KageRadius.xs),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = fgBright,
      );
    }
    if (filled == 0) return;
    final around = (Path()..addRect(box)).computeMetrics().first;
    canvas.drawPath(
      around.extractPath(0, around.length * filled),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.square
        ..shader = MoltenGold.shader(box, seconds: filled * 1.5, grain: 90),
    );
  }

  @override
  bool shouldRepaint(_HoldEdge old) =>
      old.filled != filled || old.focused != focused;
}

/// The bit of ground a gate floats on.
class _Rock extends CustomPainter {
  const _Rock(this.seed);
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final chance = math.Random(seed + 3);
    final box = Offset.zero & size;
    const teeth = 9;
    final rock = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width * .97, size.height * .16);
    for (var i = teeth * 2 - 1; i > 0; i--) {
      final x = i / (teeth * 2);
      // Longest in the middle, up and down in turn.
      final deep = math.sin(x * math.pi);
      rock.lineTo(
        size.width * x,
        size.height *
            (i.isEven
                ? .3 + .2 * deep
                : .4 + (.35 + .25 * chance.nextDouble()) * deep),
      );
    }
    rock
      ..lineTo(size.width * .03, size.height * .16)
      ..close();
    canvas
      ..drawPath(
        rock,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [gateIron, gateGrain, gateDark],
          ).createShader(box),
      )
      ..drawLine(
        Offset.zero,
        box.topRight,
        Paint()
          ..strokeWidth = 1.5
          ..color = gateBrass,
      );
  }

  @override
  bool shouldRepaint(_Rock old) => old.seed != seed;
}
