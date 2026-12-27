// The gate the ruler opened, in every app: what comes next, and later that it
// is there.
import 'package:flutter/material.dart';

import '../data/question.dart';
import '../data/sounds.dart';
import '../data/world.dart';
import 'components.dart';
import 'gate.dart';
import 'ruler_message.dart';
import '../words/words.dart';

/// Shows [gate] open up. It goes when [world] has it no longer.
Future<void> showOpenedGate(
  BuildContext context,
  OpenedGate gate, {
  World? world,
}) => overEverything(
  context,
  RulerStage(
    label: gate.headline,
    color: bgDeep,
    world: world,
    stands: (world) =>
        world.gates.any((g) => g.id == gate.id && g.ready == gate.ready),
    builder: (context, close) => WithSound(
      Sound.gate,
      child: _OpenedGate(gate: gate, close: close),
    ),
  ),
);

extension on OpenedGate {
  String get headline => ready
      ? tr('Ready now: {name}', {'name': name})
      : tr('Next up: {name}', {'name': name});
}

class _OpenedGate extends StatelessWidget {
  const _OpenedGate({required this.gate, required this.close});
  final OpenedGate gate;
  final Widget close;

  /// The crack shines a moment before the doors move.
  static const waits = KageMotion.gate;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return GateHall(
      dust: 1,
      child: SafeArea(
        minimum: wide
            ? const EdgeInsets.fromLTRB(96, 64, 96, 48)
            : const EdgeInsets.fromLTRB(24, 48, 24, 24),
        child: SizedBox.expand(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: .77,
                    child: Gate(
                      gate.kanji,
                      from: 0,
                      open: 1,
                      lit: 1,
                      hot: true,
                      wait: waits,
                      time: KageMotion.gate * 1.6,
                    ),
                  ),
                ),
              ),
              SizedBox(height: wide ? KageSpace.s5 : KageSpace.s7),
              TweenAnimationBuilder(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : waits + KageMotion.gate,
                curve: const Interval(.7, 1, curve: KageMotion.enter),
                builder: (context, shown, child) => Opacity(
                  opacity: shown,
                  alwaysIncludeSemantics: true,
                  child: child,
                ),
                child: Column(
                  children: [
                    Heading(
                      child: Text(
                        gate.headline,
                        textAlign: TextAlign.center,
                        style: roleStyle(context, TextRole.display),
                      ),
                    ),
                    const SizedBox(height: KageSpace.s2),
                    Text(
                      gate.ready
                          ? tr('You voted for this.')
                          : tr('The {ruler} opened this gate.', {
                              'ruler': rulerName,
                            }),
                      textAlign: TextAlign.center,
                      style: roleStyle(
                        context,
                        TextRole.body,
                        color: gateGlare,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: wide ? KageSpace.s5 : KageSpace.s6),
              close,
            ],
          ),
        ),
      ),
    );
  }
}
