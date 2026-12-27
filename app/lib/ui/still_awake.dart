// What the player shows when nobody has touched anything for an hour at
// night: a question while it fades out, then a dark screen.
import 'package:flutter/material.dart';

import '../player/awake.dart';
import 'components.dart';
import 'gold.dart';
import '../words/dates.dart';
import '../words/words.dart';

/// Lies over the player while [night] asks and once it has stopped, and takes
/// every key and touch away from what is under it.
class NightCover extends StatefulWidget {
  const NightCover({
    super.key,
    required this.night,
    required this.isTV,
    required this.child,
  });

  /// Null when the player isn't to notice.
  final NightWatch? night;
  final bool isTV;
  final Widget child;

  @override
  State<NightCover> createState() => _NightCoverState();
}

class _NightCoverState extends State<NightCover> {
  final awake = FocusNode(debugLabel: 'Still awake');

  @override
  void initState() {
    super.initState();
    widget.night?.addListener(asked);
  }

  @override
  void dispose() {
    widget.night?.removeListener(asked);
    awake.dispose();
    super.dispose();
  }

  void asked() {
    if (widget.night?.phase != NightPhase.asking) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) awake.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final night = widget.night;
    if (night == null) return widget.child;
    return ListenableBuilder(
      listenable: night,
      builder: (context, child) {
        final covered = night.phase != NightPhase.watching;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: covered,
              child: ExcludeSemantics(excluding: covered, child: child),
            ),
            if (night.phase == NightPhase.asking)
              StillAwake(
                faded: night.faded,
                isTV: widget.isTV,
                focusNode: awake,
                onAwake: night.wake,
              ),
            if (night.stoppedAt case final time?) StoppedAt(time),
          ],
        );
      },
      child: widget.child,
    );
  }
}

class StillAwake extends StatelessWidget {
  const StillAwake({
    super.key,
    required this.faded,
    required this.isTV,
    required this.onAwake,
    this.focusNode,
  });

  /// How far the picture is gone, 0 to 1.
  final ValueNotifier<double> faded;
  final bool isTV;
  final VoidCallback onAwake;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (event) {
      if (event.delta != Offset.zero) onAwake();
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onAwake,
      child: ValueListenableBuilder(
        valueListenable: faded,
        builder: (context, gone, child) => ColoredBox(
          color: bgDeep.withValues(alpha: .6 + .4 * gone),
          child: child,
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(KageSpace.s5),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isTV ? 620 : 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: MoltenMark.kanji(
                        '眠',
                        size: isTV ? 104 : 72,
                        lasting: true,
                      ),
                    ),
                    SizedBox(height: isTV ? KageSpace.s5 : KageSpace.s4),
                    Semantics(
                      container: true,
                      header: true,
                      liveRegion: true,
                      child: Text(
                        tr('Still awake?'),
                        textAlign: TextAlign.center,
                        style: roleStyle(
                          context,
                          TextRole.heading,
                          color: fgBright,
                        ),
                      ),
                    ),
                    const SizedBox(height: KageSpace.s2),
                    Text(
                      tr(
                        'An hour without a touch. Picture and sound fade out '
                        'slowly, then it stops.',
                      ),
                      textAlign: TextAlign.center,
                      style: roleStyle(context, TextRole.body),
                    ),
                    SizedBox(height: isTV ? KageSpace.s6 : KageSpace.s5),
                    AppButton(
                      key: const Key('still-awake'),
                      label: tr("I'm awake"),
                      variant: ButtonVariant.secondary,
                      isTV: isTV,
                      focusNode: focusNode,
                      onPressed: onAwake,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A dark room: only when it stopped.
class StoppedAt extends StatelessWidget {
  const StoppedAt(this.time, {super.key});
  final DateTime time;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: Center(
      child: Text(
        tr('Stopped at {time}', {'time': clockTime(time)}),
        style: roleStyle(context, TextRole.meta, color: trackRest),
      ),
    ),
  );
}
