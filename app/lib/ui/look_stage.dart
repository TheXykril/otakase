import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../data/outside.dart';
import '../data/sky.dart';
import 'look_scenes.dart';
import 'look_sky.dart';
import 'tokens.dart';

/// Holds what the scenery around the tabs has to know: the sky outside, where
/// the land begins, and where the cards are that rain and lightning meet.
class LookStage extends StatefulWidget {
  const LookStage({
    super.key,
    required this.outside,
    required this.wide,
    required this.header,
    required this.ground,
    required this.child,
  });
  final Outside outside;

  /// See [LookPage].
  final bool wide;
  final double header, ground;
  final Widget child;

  /// Null on the pages over the tabs, which have no sky.
  static LookStageState? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Staged>()?.stage;

  @override
  State<LookStage> createState() => LookStageState();
}

class LookStageState extends State<LookStage>
    with SingleTickerProviderStateMixin {
  /// How far the last lightning has gone, from 0 to 1.
  late final _lightning = AnimationController(
    vsync: this,
    duration: KageMotion.lightning,
    value: 1,
    // Shortened to a moment it would be a hard flash.
    animationBehavior: AnimationBehavior.preserve,
  );
  Listenable get lightning => _lightning;

  /// The last bolt, by number.
  int _bolt = 0;

  SkyNow? get sky => widget.outside.now;

  /// Changes when a page of another make is needed.
  (bool, double, double) get place =>
      (widget.wide, widget.header, widget.ground);

  @override
  void initState() {
    super.initState();
    _hear(widget.outside);
  }

  @override
  void didUpdateWidget(LookStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.outside == widget.outside) return;
    _leave(oldWidget.outside);
    _hear(widget.outside);
  }

  void _hear(Outside outside) {
    outside.addListener(_changed);
    outside.world.struck.addListener(strike);
  }

  void _leave(Outside outside) {
    outside.removeListener(_changed);
    outside.world.struck.removeListener(strike);
  }

  @override
  void dispose() {
    _leave(widget.outside);
    _lightning.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  /// Lightning now, unless there was some a moment ago or another page is
  /// over this one.
  void strike() {
    if (_lightning.isAnimating || !TickerMode.valuesOf(context).enabled) return;
    _bolt++;
    unawaited(_lightning.forward(from: 0));
  }

  Strike get bolt => (
    seed: _bolt,
    light: boltLight(
      _lightning.value,
      still: MediaQuery.disableAnimationsOf(context),
    ),
  );

  final _cards = <_RenderCard>{};

  /// The page as it stands now. [cards] looks up where they are, which only
  /// works once the page is laid out.
  LookPage page(Size size, {bool cards = false}) {
    final at = <LookCard>[];
    LookCard? bar;
    if (cards) {
      final stage = context.findRenderObject()!;
      for (final card in _cards) {
        final edge = card.edge(stage);
        if (edge == null || edge.top > size.height) continue;
        if (edge.right < 0 || edge.left > size.width) continue;
        if (card.bar) {
          bar = (edge: edge, seed: card.seed);
        } else if (edge.top > widget.header) {
          at.add((edge: edge, seed: card.seed));
        }
      }
    }
    return LookPage(
      size,
      wide: widget.wide,
      header: widget.header,
      ground: widget.ground,
      cards: at,
      bar: bar,
    );
  }

  @override
  Widget build(BuildContext context) =>
      _Staged(stage: this, sky: sky, place: place, child: widget.child);
}

class _Staged extends InheritedWidget {
  const _Staged({
    required this.stage,
    required this.sky,
    required this.place,
    required super.child,
  });
  final LookStageState stage;
  final SkyNow? sky;
  final (bool, double, double) place;

  @override
  bool updateShouldNotify(_Staged old) =>
      old.stage != stage || old.sky != sky || old.place != place;
}

/// Tells the stage where a card is, while that is on screen.
class CardOnStage extends SingleChildRenderObjectWidget {
  const CardOnStage({
    super.key,
    required this.radius,
    required this.seed,
    required this.bar,
    required Widget super.child,
  });
  final double radius;
  final int seed;
  final bool bar;

  static LookStageState? _stage(BuildContext context) =>
      Visibility.of(context) ? LookStage.of(context) : null;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCard(_stage(context), radius: radius, seed: seed, bar: bar);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderCard)
        ..stage = _stage(context)
        ..radius = radius
        ..seed = seed
        ..bar = bar;
}

class _RenderCard extends RenderProxyBox {
  _RenderCard(
    this._stage, {
    required this.radius,
    required this.seed,
    required this.bar,
  });
  double radius;
  int seed;
  bool bar;

  LookStageState? get stage => _stage;
  LookStageState? _stage;
  set stage(LookStageState? stage) {
    if (stage == _stage) return;
    _stage?._cards.remove(this);
    _stage = stage;
    if (attached) stage?._cards.add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _stage?._cards.add(this);
  }

  @override
  void detach() {
    _stage?._cards.remove(this);
    super.detach();
  }

  /// Where it is on [stage], or null before it has a place.
  RRect? edge(RenderObject stage) => !hasSize || size.isEmpty
      ? null
      : RRect.fromRectAndRadius(
          MatrixUtils.transformRect(getTransformTo(stage), Offset.zero & size),
          Radius.circular(radius),
        );
}

/// The bolt in the sky, behind the page.
class LookBolt extends StatelessWidget {
  const LookBolt({super.key});

  @override
  Widget build(BuildContext context) =>
      _Struck((canvas, page, bolt) => drawBolt(canvas, page, bolt));
}

/// What a bolt does to the page itself.
class LookStruck extends StatelessWidget {
  const LookStruck({super.key});

  @override
  Widget build(BuildContext context) => _Struck(
    (canvas, page, bolt) => drawStruck(canvas, page, bolt.light),
    cards: true,
  );
}

class _Struck extends StatelessWidget {
  const _Struck(this.draw, {this.cards = false});
  final void Function(Canvas canvas, LookPage page, Strike bolt) draw;
  final bool cards;

  @override
  Widget build(BuildContext context) {
    final stage = LookStage.of(context)!;
    return ListenableBuilder(
      listenable: stage.lightning,
      builder: (context, _) => stage._lightning.isCompleted
          ? const SizedBox.shrink()
          : IgnorePointer(
              child: RepaintBoundary(
                child: SizedBox.expand(
                  child: CustomPaint(painter: _Bolt(stage, draw, cards)),
                ),
              ),
            ),
    );
  }
}

class _Bolt extends CustomPainter {
  _Bolt(this.stage, this.draw, this.cards) : super(repaint: stage.lightning);
  final LookStageState stage;
  final void Function(Canvas canvas, LookPage page, Strike bolt) draw;
  final bool cards;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    draw(canvas, stage.page(size, cards: cards), stage.bolt);
  }

  @override
  bool shouldRepaint(_Bolt old) => old.stage != stage;
}
