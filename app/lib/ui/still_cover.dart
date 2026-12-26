// What the player shows over a picture that has stood still for too long.
import 'dart:async';

import 'package:flutter/material.dart';

import '../player/still_picture.dart';
import 'components.dart';
import 'gold.dart';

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
  final ({String title, String line}) Function() words;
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
                child: GoldenPause(
                  words: widget.words(),
                  isTV: widget.isTV,
                  onWake: widget.onWake,
                ),
              )
            : null,
      ),
    );
  }
}

/// Black, with 間, the pause between two things, in gold. It changes place
/// every minute, so nothing stays lit in one spot.
class GoldenPause extends StatefulWidget {
  const GoldenPause({
    super.key,
    required this.words,
    required this.isTV,
    required this.onWake,
  });
  final ({String title, String line}) words;
  final bool isTV;
  final VoidCallback onWake;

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
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: 'Show the picture again',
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
          child: SafeArea(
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
                    constraints: BoxConstraints(
                      maxWidth: widget.isTV ? 560 : 340,
                    ),
                    child: words(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget words(BuildContext context) => Column(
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
      Text(
        widget.words.title,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: roleStyle(context, TextRole.heading, color: disabled),
      ),
      if (widget.words.line.isNotEmpty) ...[
        const SizedBox(height: KageSpace.s1),
        Text(
          widget.words.line,
          textAlign: TextAlign.center,
          style: roleStyle(context, TextRole.meta, color: trackRest),
        ),
      ],
    ],
  );
}
