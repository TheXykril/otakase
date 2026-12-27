import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// Follows Android's back swipe: the page shrinks into a card under the
/// finger and shows the one it goes back to, then falls away or grows back.
///
/// [page] draws the page's usual way in and out.
class BackSwipe extends StatefulWidget {
  const BackSwipe({
    super.key,
    required this.route,
    required this.animation,
    required this.page,
    required this.child,
  });
  final PageRoute<dynamic> route;
  final Animation<double> animation;
  final Widget Function(Widget child) page;
  final Widget child;
  @override
  State<BackSwipe> createState() => _BackSwipeState();
}

enum _Swipe { none, held, left }

class _BackSwipeState extends State<BackSwipe> with WidgetsBindingObserver {
  var swipe = _Swipe.none;

  /// Where the finger came in, how high, and how far the page has come.
  var edge = SwipeEdge.left;
  double startY = 0, moveY = 0, far = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.animation.removeStatusListener(_backInPlace);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    final route = widget.route;
    if (backEvent.isButtonEvent ||
        !route.isCurrent ||
        !route.popGestureEnabled ||
        MediaQuery.disableAnimationsOf(context)) {
      return false;
    }
    route.handleStartBackGesture(progress: 1 - backEvent.progress);
    setState(() {
      swipe = _Swipe.held;
      edge = backEvent.swipeEdge;
      startY = backEvent.touchOffset?.dy ?? 0;
      moveY = 0;
      far = backEvent.progress;
    });
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (swipe != _Swipe.held) return;
    setState(() {
      moveY = (backEvent.touchOffset?.dy ?? startY) - startY;
      far = backEvent.progress;
    });
    widget.route.handleUpdateBackGestureProgress(
      progress: 1 - backEvent.progress,
    );
  }

  @override
  void handleCommitBackGesture() {
    if (swipe != _Swipe.held) return;
    setState(() => swipe = _Swipe.left);
    widget.route.handleCommitBackGesture();
  }

  @override
  void handleCancelBackGesture() {
    if (swipe != _Swipe.held) return;
    widget.route.handleCancelBackGesture();
    if (widget.animation.isCompleted) {
      setState(() => swipe = _Swipe.none);
    } else {
      widget.animation.addStatusListener(_backInPlace);
    }
  }

  void _backInPlace(AnimationStatus status) {
    if (status.isAnimating) return;
    widget.animation.removeStatusListener(_backInPlace);
    if (mounted) setState(() => swipe = _Swipe.none);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final side = edge == SwipeEdge.right ? -1 : 1;
    return AnimatedBuilder(
      animation: widget.animation,
      // The page keeps its place in the tree, and so its state.
      child: KeyedSubtree(key: _page, child: widget.child),
      builder: (context, child) {
        if (swipe == _Swipe.none) return widget.page(child!);
        final gone = 1 - widget.animation.value;
        final card = KageMotion.enter.transform(
          swipe == _Swipe.left ? far : gone,
        );
        final fall = swipe == _Swipe.left
            ? KageMotion.enter.transform(gone)
            : 0.0;
        final lift =
            size.height * .04 * (moveY / math.max(size.height, 1)).clamp(-1, 1);
        return ColoredBox(
          color: Colors.black.withValues(alpha: .55 * (1 - fall)),
          child: Opacity(
            opacity: 1 - fall,
            child: Transform.translate(
              offset: Offset(
                side * size.width * (.04 * card + .16 * fall),
                lift * card,
              ),
              child: Transform.scale(
                scale: 1 - .1 * card,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      KageRadius.swiped * card,
                    ),
                    border: Border.all(
                      color: lineStrong.withValues(alpha: lineStrong.a * card),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      KageRadius.swiped * card,
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  final _page = GlobalKey();
}
