// What the ruler of Otakase says to everybody: it is written in molten gold
// over whatever page is open.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/world.dart';
import '../desktop/desktop_core.dart';
import '../desktop/window_frame.dart';
import 'components.dart';
import 'device_status.dart';
import 'finish.dart';
import 'gold_fire.dart';
import 'gold_ink.dart';
import '../words/words.dart';

/// Shows [message] until it is closed, or until [world] has another one or
/// none. Without a world it stays, as when the ruler tries it.
Future<void> showRulerMessage(
  BuildContext context,
  RulerMessage message, {
  World? world,
}) => overEverything(context, _MessagePage(message: message, world: world));

/// Fades [page] in over whatever is open.
Future<void> overEverything(BuildContext context, Widget page) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : KageMotion.hero,
        reverseTransitionDuration: KageMotion.base,
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );

/// A page of the ruler's that nobody asked for. It leaves by its button or
/// Back, or by itself when [world] no longer has what it shows.
class RulerStage extends StatefulWidget {
  const RulerStage({
    super.key,
    required this.label,
    required this.builder,
    this.color,
    this.world,
    this.stands,
  });

  /// Its name for screen readers.
  final String label;

  /// What is on it, around the button that closes it.
  final Widget Function(BuildContext context, Widget close) builder;
  final Color? color;
  final World? world;
  final bool Function(World world)? stands;
  @override
  State<RulerStage> createState() => _RulerStageState();
}

class _RulerStageState extends State<RulerStage> {
  /// A press meant for the page under it must not close it unread.
  bool ready = false;
  late final Timer early;

  @override
  void initState() {
    super.initState();
    widget.world?.addListener(changed);
    early = Timer(const Duration(milliseconds: 800), () => ready = true);
  }

  @override
  void dispose() {
    widget.world?.removeListener(changed);
    early.cancel();
    super.dispose();
  }

  void changed() {
    if (!mounted || widget.stands!(widget.world!)) return;
    final route = ModalRoute.of(context);
    if (route?.isActive ?? false) Navigator.of(context).removeRoute(route!);
  }

  void close() {
    if (ready) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) close();
      },
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: widget.label,
        child: Material(
          color: widget.color ?? bgDeep.withValues(alpha: .94),
          child: Stack(
            children: [
              widget.builder(
                context,
                AppButton(
                  key: const Key('ruler-close'),
                  label: tr('Close'),
                  isTV: wide,
                  autofocus: true,
                  onPressed: close,
                ),
              ),
              if (isDesktop)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: WindowDragArea(
                    child: Align(
                      alignment: Alignment.topRight,
                      heightFactor: 1,
                      child: TopBarEnd(isTV: true),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessagePage extends StatefulWidget {
  const _MessagePage({required this.message, this.world});
  final RulerMessage message;
  final World? world;
  @override
  State<_MessagePage> createState() => _MessagePageState();
}

class _MessagePageState extends State<_MessagePage>
    with SingleTickerProviderStateMixin {
  RulerMessage get message => widget.message;
  late final clock = FireClock(this)..addListener(written);

  /// The seconds after which it starts and is done.
  static const starts = .5;
  late final double ends = starts + GoldWriting.secondsFor(message);
  bool signed = false;

  bool lit = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (lit) return;
    lit = true;
    final still = MediaQuery.disableAnimationsOf(context);
    signed = still;
    clock.light(still: still);
  }

  void written() {
    if (!signed && clock.seconds >= ends) setState(() => signed = true);
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    final from = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RulerSeal(size: wide ? 40 : 28),
        SizedBox(width: wide ? 14 : 10),
        Flexible(
          child: Text(
            tr('From the {ruler}', {'ruler': rulerName}),
            style: roleStyle(
              context,
              wide ? TextRole.heading : TextRole.label,
              color: sealGold,
            ),
          ),
        ),
      ],
    );
    final words = [
      from,
      if (message.drawing != null && message.text.isNotEmpty) ...[
        SizedBox(height: wide ? KageSpace.s3 : KageSpace.s2),
        // Large text on a small phone must leave room for the drawing.
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 900,
            maxHeight: MediaQuery.sizeOf(context).height * .3,
          ),
          child: SingleChildScrollView(
            child: Text(
              message.text,
              textAlign: wide ? TextAlign.center : TextAlign.start,
              style: roleStyle(
                context,
                wide ? TextRole.title : TextRole.heading,
                color: fgBright,
              ).copyWith(fontFamily: 'Inter', letterSpacing: 0),
            ),
          ),
        ),
      ],
    ];
    return RulerStage(
      label: tr('Message from the {ruler}', {'ruler': rulerName}),
      color: message.finish.ground?.withValues(alpha: .94),
      world: widget.world,
      stands: (world) => world.message?.id == message.id,
      builder: (context, close) => FinishOver(
        message.finish,
        child: SafeArea(
          minimum: wide
              ? const EdgeInsets.symmetric(horizontal: 96, vertical: 56)
              : const EdgeInsets.fromLTRB(24, 40, 24, 24),
          child: Column(
            crossAxisAlignment: wide
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Semantics(
                  image: message.drawing != null,
                  label: message.drawing == null
                      ? message.text
                      : tr('A drawing'),
                  child: Inked(
                    message.finish.ink,
                    child: GoldWriting(
                      message: message,
                      clock: clock,
                      from: starts,
                    ),
                  ),
                ),
              ),
              SizedBox(height: wide ? KageSpace.s5 : KageSpace.s4),
              AnimatedOpacity(
                opacity: signed ? 1 : 0,
                alwaysIncludeSemantics: true,
                duration: KageMotion.slow,
                child: AnimatedScale(
                  scale: signed ? 1 : 1.25,
                  alignment: wide ? Alignment.center : Alignment.centerLeft,
                  duration: KageMotion.slow,
                  curve: KageMotion.stampLand,
                  child: Column(
                    crossAxisAlignment: wide
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.start,
                    children: words,
                  ),
                ),
              ),
              SizedBox(height: wide ? KageSpace.s5 : KageSpace.s4),
              Align(
                alignment: wide ? Alignment.center : Alignment.centerLeft,
                heightFactor: 1,
                child: FrameOutdent(by: wide ? 0 : 7, child: close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The drawing of [message], or its words when it has none, written in gold
/// as [clock] runs on [from] a second. A clock that stands shows all of it.
class GoldWriting extends StatefulWidget {
  const GoldWriting({
    super.key,
    required this.message,
    required this.clock,
    required this.from,
  });
  final RulerMessage message;
  final FireClock clock;
  final double from;

  /// How long the brush takes: longer for more of it.
  static double secondsFor(RulerMessage message) {
    final drawing = message.drawing;
    if (drawing == null) return (message.text.length * .05).clamp(.8, 3);
    var long = 0.0;
    for (final line in drawing.strokes) {
      for (var i = 0; i + 1 < line.length; i++) {
        long += (line[i + 1] - line[i]).distance;
      }
    }
    return (long / drawing.brush * .055).clamp(1.2, 5);
  }

  @override
  State<GoldWriting> createState() => _GoldWritingState();
}

class _GoldWritingState extends State<GoldWriting> {
  _Writing? writing;

  @override
  void didUpdateWidget(GoldWriting old) {
    super.didUpdateWidget(old);
    if (old.message != widget.message) forget();
  }

  void forget() {
    writing?.words?.dispose();
    writing = null;
  }

  @override
  void dispose() {
    forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final box = Offset.zero & limits.biggest;
      if (box.isEmpty) return const SizedBox.expand();
      if (writing?.box != box) {
        forget();
        writing = _Writing(widget.message, box);
      }
      return RepaintBoundary(
        child: CustomPaint(
          size: box.size,
          painter: _WritingPainter(
            writing!,
            widget.clock,
            from: widget.from,
            takes: MediaQuery.disableAnimationsOf(context)
                ? 0
                : GoldWriting.secondsFor(widget.message),
          ),
        ),
      );
    },
  );
}

/// The strokes or words of a message, laid out in [box].
class _Writing {
  _Writing(RulerMessage message, this.box) {
    if (message.drawing case final drawing?) {
      strokes = inkIn(box, drawing, thickest: box.shortestSide * .15);
      total = strokes.fold(0.0, (sum, stroke) => sum + stroke.weight);
    } else {
      words = GoldWords(
        message.text,
        box,
        style: display,
        smallest: 14,
        largest: box.shortestSide * .3,
      );
    }
  }
  final Rect box;
  List<InkStroke> strokes = const [];
  double total = 0;
  GoldWords? words;

  /// Where it is being written after [share] of it.
  Offset head(double share) {
    if (words case final words?) return words.at(share);
    var left = share * total;
    for (final stroke in strokes) {
      if (left <= stroke.weight) return stroke.at(left);
      left -= stroke.weight;
    }
    return strokes.last.at(double.infinity);
  }

  /// How big its sparks are.
  double get grain => words == null ? strokes.first.brush : words!.size * .5;
}

class _WritingPainter extends CustomPainter {
  _WritingPainter(
    this.writing,
    this.clock, {
    required this.from,
    required this.takes,
  }) : super(repaint: clock);
  final _Writing writing;
  final FireClock clock;
  final double from, takes;

  double share(double seconds) =>
      takes == 0 ? 1 : ((seconds - from) / takes).clamp(0, 1);

  @override
  void paint(Canvas canvas, Size size) {
    final seconds = clock.seconds, heat = clock.heat, done = share(seconds);
    if (writing.words case final words?) {
      words.paint(canvas, seconds: seconds, heat: heat, share: done);
    } else {
      paintGoldInk(
        canvas,
        writing.strokes,
        seconds: seconds,
        heat: heat,
        drawn: done == 1 ? double.infinity : done * writing.total,
      );
    }
    if (takes > 0) sparks(canvas, seconds);
  }

  /// The brush sheds sparks where it goes. They fall and go out.
  void sparks(Canvas canvas, double seconds) {
    const each = .045, lives = 1.3;
    final all = takes ~/ each;
    final first = math.max(0, ((seconds - from - lives) / each).ceil());
    final last = math.min(all, ((seconds - from) / each).floor());
    for (var i = first; i < last; i++) {
      final chance = math.Random(i);
      final age = seconds - from - i * each;
      final way = Offset(
        (chance.nextDouble() - .5) * 2.6,
        -chance.nextDouble() * 1.6 + age * 1.9,
      );
      final at = writing.head(i / all) + way * (writing.grain * age);
      final left = 1 - age / lives;
      canvas.drawCircle(
        at,
        writing.grain * (.02 + .035 * chance.nextDouble()) * (.4 + .6 * left),
        Paint()..color = sealGlint.withValues(alpha: left),
      );
    }
  }

  @override
  bool shouldRepaint(_WritingPainter old) =>
      old.writing != writing || old.takes != takes;
}
