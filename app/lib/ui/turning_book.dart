// A book whose pages turn: two side by side on a wide screen, one at a time on
// a phone. It opens at its cover.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/sounds.dart';
import 'components.dart';

class TurningBook extends StatefulWidget {
  const TurningBook({
    super.key,
    required this.count,
    required this.leaf,
    required this.spread,
    required this.place,
    required this.onPlace,
  });

  /// How many pages there are, the cover first.
  final int count;

  /// The page at a place, null where the book has none.
  final Widget? Function(int index) leaf;

  /// Two pages at a time. The cover then lies on the right with nothing
  /// beside it, and place 1 shows pages 1 and 2.
  final bool spread;
  final int place;

  /// A finger turned a page.
  final ValueChanged<int> onPlace;

  static int places(int count, {required bool spread}) =>
      spread ? 1 + count ~/ 2 : count;

  @override
  State<TurningBook> createState() => _TurningBookState();
}

class _TurningBookState extends State<TurningBook>
    with SingleTickerProviderStateMixin {
  late final turn = AnimationController(
    vsync: this,
    duration: KageMotion.pageTurn,
  );

  /// The lower of the two places it turns between, and whether it turns.
  late int low = widget.place;
  bool turning = false;
  double width = 1;

  int get places => TurningBook.places(widget.count, spread: widget.spread);

  @override
  void dispose() {
    turn.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TurningBook old) {
    super.didUpdateWidget(old);
    if (old.place == widget.place || turning) return;
    final forward = widget.place > old.place;
    // Further than the next page there is nothing to turn.
    if ((widget.place - old.place).abs() > 1 ||
        MediaQuery.disableAnimationsOf(context)) {
      low = widget.place;
      return;
    }
    low = math.min(old.place, widget.place);
    turning = true;
    turn.value = forward ? 0 : 1;
    unawaited(_finish(forward));
  }

  Future<void> _finish(bool forward) async {
    Sounds.instance.play(Sound.page);
    await turn
        .animateTo(forward ? 1 : 0, curve: KageMotion.pageSwing)
        .orCancel
        .catchError((Object _) {});
    if (!mounted) return;
    setState(() {
      turning = false;
      if (forward) low++;
    });
    if (widget.place != low) widget.onPlace(low);
  }

  void drag(DragUpdateDetails d) {
    if (!turning) {
      final forward = d.delta.dx < 0;
      if (d.delta.dx == 0 || (forward ? low >= places - 1 : low <= 0)) return;
      setState(() {
        turning = true;
        if (!forward) low--;
        turn.value = forward ? 0 : 1;
      });
    }
    turn.value -= d.delta.dx / width;
  }

  void drop(DragEndDetails d) {
    if (!turning || turn.isAnimating) return;
    final speed = d.primaryVelocity ?? 0;
    unawaited(_finish(speed.abs() > 200 ? speed < 0 : turn.value > .5));
  }

  /// The page on one side at [place].
  Widget? side(int place, {required bool right}) {
    if (!widget.spread) return right ? at(place) : null;
    return at(place * 2 + (right ? 0 : -1));
  }

  Widget? at(int index) => index < 0 || index >= widget.count
      ? null
      : KeyedSubtree(key: ValueKey('leaf-$index'), child: widget.leaf(index)!);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      width = box.maxWidth;
      final half = widget.spread ? box.maxWidth / 2 : box.maxWidth;
      Positioned lie(Widget child, {required bool right}) => Positioned(
        left: right ? box.maxWidth - half : 0,
        width: half,
        top: 0,
        bottom: 0,
        child: child,
      );
      final book = !turning
          ? Stack(
              children: [
                if (side(low, right: false) case final page?)
                  lie(page, right: false),
                if (side(low, right: true) case final page?)
                  lie(page, right: true),
              ],
            )
          : AnimatedBuilder(
              animation: turn,
              builder: (context, _) => Stack(
                children: [
                  if (side(low, right: false) case final page?)
                    lie(page, right: false),
                  if (side(low + 1, right: true) case final page?)
                    lie(page, right: true),
                  ..._leafInTheAir(lie),
                ],
              ),
            );
      return GestureDetector(
        onHorizontalDragUpdate: drag,
        onHorizontalDragEnd: drop,
        child: book,
      );
    },
  );

  /// The page that turns: its front until it stands up, then its back.
  List<Widget> _leafInTheAir(
    Positioned Function(Widget child, {required bool right}) lie,
  ) {
    final t = turn.value;
    // On a phone the page is gone once it stands.
    final angle = t * (widget.spread ? math.pi : math.pi / 2);
    final front = angle < math.pi / 2;
    final page = front ? side(low, right: true) : side(low + 1, right: false);
    if (page == null || angle == math.pi / 2) return const [];
    return [
      lie(
        Transform(
          alignment: front ? Alignment.centerLeft : Alignment.centerRight,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .0007)
            ..rotateY(front ? angle : angle - math.pi),
          child: ExcludeSemantics(
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                color: bgDeep.withValues(alpha: .55 * math.sin(angle)),
              ),
              child: page,
            ),
          ),
        ),
        right: front,
      ),
    ];
  }
}
