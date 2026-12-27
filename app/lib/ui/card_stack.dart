import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'components.dart';
import 'gold.dart' show GoldStamp;
import '../words/words.dart';

/// One of a [CardStack].
class StackedCard {
  const StackedCard(this.id, {required this.name, required this.cover});
  final Object id;
  final String name, cover;
}

/// The next cards on top of each other. The top one can be dragged: right is
/// a yes, left a no.
class CardStack extends StatefulWidget {
  const CardStack({
    super.key,
    this.cardKey,
    required this.cards,
    required this.size,
    required this.stamp,
    required this.onOpen,
    required this.onAnswer,
    this.draggable = true,
    this.thread = 0,
  });
  final Key? cardKey;
  final List<StackedCard> cards;
  final Size size;

  /// The kanji a yes gets.
  final String stamp;
  final VoidCallback onOpen;
  final ValueChanged<bool> onAnswer;
  final bool draggable;

  /// The top card hangs alone on a red thread this long, 0 for a stack.
  final double thread;

  @override
  State<CardStack> createState() => _CardStackState();
}

class _CardStackState extends State<CardStack>
    with SingleTickerProviderStateMixin {
  /// How far the top card was moved, in widths of a card.
  late final moved = AnimationController.unbounded(vsync: this, value: 0);
  bool get hangs => widget.thread > 0;

  @override
  void didUpdateWidget(CardStack old) {
    super.didUpdateWidget(old);
    if (old.cards.first.id != widget.cards.first.id) {
      moved
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    moved.dispose();
    super.dispose();
  }

  Future<void> letGo(double speed) async {
    final to = moved.value + speed / 2000;
    final still = MediaQuery.disableAnimationsOf(context);
    if (to.abs() < .4) {
      if (still) {
        moved.value = 0;
      } else {
        await moved.animateTo(
          0,
          duration: KageMotion.base,
          curve: KageMotion.enter,
        );
      }
      return;
    }
    if (!still) {
      await moved.animateTo(
        to > 0 ? 2 : -2,
        duration: KageMotion.base,
        curve: KageMotion.enter,
      );
    }
    if (mounted) widget.onAnswer(to > 0);
  }

  @override
  Widget build(BuildContext context) {
    final Size(:width, :height) = widget.size;
    final top = widget.cards.first;
    return SizedBox(
      width: width + 16,
      height: height + 16 + widget.thread,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (i, card) in widget.cards.indexed.toList().reversed)
            if (i > 0)
              Positioned(
                left: i == 1 ? 14 : -4,
                top: i == 1 ? 2 : 8,
                // On a thread the next one only gets its picture ready.
                child: Visibility(
                  visible: !hangs,
                  maintainState: true,
                  child: Transform.rotate(
                    angle: i == 1 ? .055 : -.045,
                    child: _Card(
                      card,
                      size: widget.size,
                      shade: i == 1 ? .5 : .7,
                    ),
                  ),
                ),
              ),
          if (hangs)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _Hanging(
                    moved,
                    widget.size,
                    length: widget.thread,
                    color: context.accent,
                  ),
                ),
              ),
            ),
          Positioned(
            left: hangs ? 8 : 4,
            top: 8 + widget.thread,
            child: AnimatedBuilder(
              animation: moved,
              builder: (context, card) => Transform.translate(
                offset: _shift(moved.value, width),
                child: Transform.rotate(
                  angle: _lean(moved.value, hangs: hangs),
                  child: Stack(
                    children: [
                      card!,
                      if (moved.value > .05)
                        Positioned(
                          left: width * .1,
                          top: width * .1,
                          child: Opacity(
                            opacity: (moved.value * 2.5).clamp(0, 1),
                            child: GoldStamp(widget.stamp, size: width * .32),
                          ),
                        ),
                      if (moved.value < -.05)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: bgDeep.withValues(
                                  alpha: (-moved.value * 1.4).clamp(0, .7),
                                ),
                                borderRadius: BorderRadius.circular(
                                  KageRadius.poster,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              child: GestureDetector(
                onHorizontalDragUpdate: widget.draggable
                    ? (d) => moved.value += d.delta.dx / width
                    : null,
                onHorizontalDragEnd: widget.draggable
                    ? (d) => unawaited(letGo(d.velocity.pixelsPerSecond.dx))
                    : null,
                child: FocusBox(
                  key: widget.cardKey,
                  isTV: AppLayout.tvOf(context),
                  radius: KageRadius.poster,
                  outsideFrame: true,
                  semanticLabel: tr('About {name}', {'name': top.name}),
                  onPressed: widget.onOpen,
                  child: _Card(top, size: widget.size),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Offset _shift(double moved, double width) =>
    Offset(moved * width, moved.abs() * 18);

/// A card on a thread hangs a little askew.
double _lean(double moved, {required bool hangs}) =>
    moved * .16 - (hangs ? .05 : 0);

/// The thread from its place above to the top edge of the card, wherever that
/// is dragged. It lets go of a card that has its answer.
class _Hanging extends CustomPainter {
  _Hanging(this.moved, this.card, {required this.length, required this.color})
    : super(repaint: moved);
  final Animation<double> moved;
  final Size card;
  final double length;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final at = moved.value;
    if (at.abs() >= 1) return;
    final middle =
        Offset(8 + card.width / 2, 8 + length + card.height / 2) +
        _shift(at, card.width);
    final lean = _lean(at, hangs: true);
    final edge =
        middle +
        Offset(
          math.sin(lean) * card.height / 2,
          -math.cos(lean) * card.height / 2,
        );
    canvas.drawLine(
      Offset(size.width / 2, 0),
      edge,
      Paint()
        ..color = color.withValues(alpha: 1 - at.abs())
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(_Hanging old) =>
      old.card != card || old.length != length || old.color != color;
}

class _Card extends StatelessWidget {
  const _Card(this.card, {required this.size, this.shade = 0});
  final StackedCard card;
  final Size size;
  final double shade;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(KageRadius.poster),
    child: Stack(
      children: [
        CoverImage(card.cover, width: size.width, height: size.height),
        if (shade > 0)
          Positioned.fill(
            child: ColoredBox(color: bgDeep.withValues(alpha: shade)),
          ),
      ],
    ),
  );
}
