// What the player shows over a picture that has stood still for too long.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../player/still_picture.dart';
import 'components.dart';
import 'gold.dart';
import 'gold_things.dart';
import 'liquid_gold.dart';
import '../words/words.dart';

/// Lies on top of the player: black while [picture] is covered, which takes
/// every key and touch away from what is under it.
class StillCover extends StatefulWidget {
  const StillCover({
    super.key,
    required this.picture,
    required this.words,
    required this.isTV,
    required this.onWake,
    required this.focus,
  });
  final StillPicture picture;

  /// What stands still and where it was paused, asked once it is covered.
  final PauseWords Function() words;
  final bool isTV;

  /// A touch on the black.
  final VoidCallback onWake;

  /// Takes the keys afterwards when what had them is gone.
  final FocusNode focus;

  @override
  State<StillCover> createState() => _StillCoverState();
}

class _StillCoverState extends State<StillCover> {
  final dark = FocusNode(debugLabel: 'Covered picture');
  FocusNode? before;

  @override
  void initState() {
    super.initState();
    widget.picture.addListener(changed);
  }

  @override
  void dispose() {
    widget.picture.removeListener(changed);
    dark.dispose();
    super.dispose();
  }

  void changed() {
    final covered = widget.picture.covered;
    if (covered) before = FocusManager.instance.primaryFocus;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.picture.covered != covered) return;
      if (covered) return dark.requestFocus();
      final node = before;
      (node?.context?.mounted == true ? node! : widget.focus).requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final covered = widget.picture.covered;
    final jumps = MediaQuery.disableAnimationsOf(context);
    return BlockSemantics(
      blocking: covered,
      child: AnimatedSwitcher(
        duration: jumps ? Duration.zero : KageMotion.arrive,
        reverseDuration: jumps ? Duration.zero : KageMotion.base,
        layoutBuilder: (child, leaving) =>
            Stack(fit: StackFit.expand, children: [...leaving, ?child]),
        child: covered
            ? Focus(
                focusNode: dark,
                child: Semantics(
                  container: true,
                  button: true,
                  label: tr('Show the picture again'),
                  onTap: widget.onWake,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerUp: (_) => widget.onWake(),
                    onPointerSignal: (_) => widget.onWake(),
                    onPointerHover: (event) {
                      if (event.delta != Offset.zero) widget.onWake();
                    },
                    child: MouseRegion(
                      cursor: SystemMouseCursors.none,
                      child: ColoredBox(
                        color: Colors.black,
                        child: jumps || FireflyPause.tallest == 0
                            ? GoldenPause(
                                words: widget.words(),
                                isTV: widget.isTV,
                              )
                            : FireflyPause(
                                words: widget.words(),
                                isTV: widget.isTV,
                                onSlow: () => setState(() {}),
                              ),
                      ),
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

typedef PauseWords = ({String title, String line});

/// Fireflies that draw Otakase's own things in liquid gold, one after another,
/// each in another place and gone after some seconds.
class FireflyPause extends StatefulWidget {
  const FireflyPause({
    super.key,
    required this.words,
    required this.isTV,
    required this.onSlow,
  });
  final PauseWords words;
  final bool isTV;

  /// This device does not keep up even when the gold is drawn small.
  final VoidCallback onSlow;

  /// How many pixels tall the gold is drawn, 0 on a device too slow for it.
  static double tallest = 720;

  @override
  State<FireflyPause> createState() => _FireflyPauseState();
}

class _FireflyPauseState extends State<FireflyPause> {
  // Not a ticker, which would ask for a picture 60 times a second.
  static const beat = Duration(milliseconds: 42);
  final seconds = ValueNotifier(0.0);
  final luck = math.Random().nextInt(1 << 20);
  late final Timer timer;
  int round = 0;
  bool lit = false;
  final spans = <int>[];

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(beat, (timer) {
      seconds.value = timer.tick * beat.inMilliseconds / 1000;
      final now = seconds.value ~/ GoldDrawing.every;
      final u = seconds.value - now * GoldDrawing.every;
      final shown = u > GoldDrawing.wordsFrom && u < GoldDrawing.wordsTo;
      if (now == round && shown == lit) return;
      setState(() {
        round = now;
        lit = shown;
      });
    });
    SchedulerBinding.instance.addTimingsCallback(measure);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(measure);
    timer.cancel();
    seconds.dispose();
    super.dispose();
  }

  /// Draws the gold smaller where that keeps the device busy for most of the
  /// time, and gives up where even that does.
  void measure(List<FrameTiming> frames) {
    if (seconds.value < 3) return;
    spans.addAll([for (final frame in frames) frame.totalSpan.inMilliseconds]);
    if (spans.length < 72) return;
    spans.sort();
    final busy = spans[spans.length ~/ 2] > beat.inMilliseconds * 2 / 3;
    spans.clear();
    if (!busy) return;
    setState(() => FireflyPause.tallest = FireflyPause.tallest > 400 ? 400 : 0);
    if (FireflyPause.tallest == 0) widget.onSlow();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final screen = box.biggest, hidden = MediaQuery.paddingOf(context);
      final margin = [
        widget.isTV ? 40.0 : KageSpace.s5,
        hidden.left,
        hidden.top,
        hidden.right,
        hidden.bottom,
      ].reduce(math.max);
      final words = Size(
        math.min(widget.isTV ? 440 : 280, screen.width - margin * 2),
        math.min(
          MediaQuery.textScalerOf(context).scale(widget.isTV ? 120 : 84),
          screen.height * .4,
        ),
      );
      GoldPlace place(int round) => goldPlace(
        goldThing(round, luck),
        round,
        screen,
        words: words,
        margin: margin,
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: LiquidGold(
                seconds,
                drawing: (round) => goldThing(round, luck),
                place: place,
                sharp: MediaQuery.devicePixelRatioOf(context),
                tallest: FireflyPause.tallest,
              ),
            ),
          ),
          Positioned.fromRect(
            key: ValueKey(round),
            rect: place(round).words,
            child: AnimatedOpacity(
              opacity: lit ? 1 : 0,
              duration: KageMotion.arrive,
              alwaysIncludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: words.width,
                  child: _Words(widget.words),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Words extends StatelessWidget {
  const _Words(this.words);
  final PauseWords words;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        words.title,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: roleStyle(context, TextRole.heading, color: disabled),
      ),
      if (words.line.isNotEmpty) ...[
        const SizedBox(height: KageSpace.s1),
        Text(
          words.line,
          textAlign: TextAlign.center,
          style: roleStyle(context, TextRole.meta, color: trackRest),
        ),
      ],
    ],
  );
}

/// 間, the pause between two things, in gold, where nothing should move much.
/// It changes place every minute, so nothing stays lit in one spot.
class GoldenPause extends StatefulWidget {
  const GoldenPause({super.key, required this.words, required this.isTV});
  final PauseWords words;
  final bool isTV;

  static const stay = Duration(minutes: 1);

  /// The [n]th place. They spread evenly, each well away from the last.
  static Alignment place(int n) =>
      Alignment(n * .5698 % 1 * 2 - 1, n * .7549 % 1 * 2 - 1);

  @override
  State<GoldenPause> createState() => _GoldenPauseState();
}

class _GoldenPauseState extends State<GoldenPause> {
  late final Timer timer;
  int spot = 1;
  bool lit = true;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(GoldenPause.stay, (_) {
      if (MediaQuery.disableAnimationsOf(context)) return move();
      setState(() => lit = false);
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  void move() => setState(() {
    spot++;
    lit = true;
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    minimum: EdgeInsets.all(widget.isTV ? 40 : KageSpace.s5),
    child: Align(
      alignment: GoldenPause.place(spot),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedOpacity(
          opacity: lit ? 1 : 0,
          duration: KageMotion.arrive,
          onEnd: () {
            if (!lit) move();
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.isTV ? 560 : 340),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Opacity(
                    opacity: .85,
                    child: MoltenMark.kanji(
                      '間',
                      // The gold flows again in every new place.
                      key: ValueKey(spot),
                      size: widget.isTV ? 150 : 96,
                    ),
                  ),
                ),
                SizedBox(height: widget.isTV ? KageSpace.s5 : KageSpace.s3),
                _Words(widget.words),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
