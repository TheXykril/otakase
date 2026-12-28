// How a message, a question, the market and the fireworks look when the ruler
// dressed them: for everybody who sees them, and the fields to do it with.
import 'package:flutter/material.dart';

import '../data/effects.dart';
import '../data/finish.dart';
import '../data/tongues.dart';
import 'components.dart';
import 'home_blocks.dart' show EffectView;
import 'ruler_fields.dart';
import 'ruler_leaves.dart' show EffectPick;
import '../words/words.dart';

/// Turns the gold of [child] into [ink], as light and dark as it was.
class Inked extends StatelessWidget {
  const Inked(this.ink, {super.key, required this.child});
  final Color? ink;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ink = this.ink;
    if (ink == null) return child;
    // Gold is about two thirds as light as white.
    List<double> of(double part) => [
      part * .299 * 1.45,
      part * .587 * 1.45,
      part * .114 * 1.45,
      0,
      0,
    ];
    return ColorFiltered(
      colorFilter: ColorFilter.matrix([
        ...of(ink.r),
        ...of(ink.g),
        ...of(ink.b),
        0,
        0,
        0,
        1,
        0,
      ]),
      child: child,
    );
  }
}

/// [child] with what the ruler lets move over it. Nothing of it is pressed.
class FinishOver extends StatelessWidget {
  const FinishOver(this.finish, {super.key, required this.child});
  final Finish finish;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      if (finish.effect case final effect?)
        Positioned.fill(child: IgnorePointer(child: EffectView(effect))),
    ],
  );
}

/// What of a [Finish] there is to set for one power.
enum FinishPart { ground, ink, colors, effect, words }

/// The fields of a [Finish], folded until the ruler wants them.
class FinishFields extends StatefulWidget {
  const FinishFields(
    this.value, {
    super.key,
    required this.parts,
    required this.tongues,
    required this.onChanged,
    this.ink = '',
    this.usualGround,
    this.usualInk,
    this.usualColors = const [],
  });
  final Finish value;
  final Set<FinishPart> parts;
  final Tongues tongues;
  final ValueChanged<Finish> onChanged;

  /// What is in the ink's colour here.
  final String ink;
  final Color? usualGround, usualInk;
  final List<Color> usualColors;

  @override
  State<FinishFields> createState() => _FinishFieldsState();
}

class _FinishFieldsState extends State<FinishFields> {
  late bool open = !widget.value.empty;

  List<Color> get colors =>
      widget.value.colors.isEmpty ? widget.usualColors : widget.value.colors;

  @override
  Widget build(BuildContext context) {
    final value = widget.value, put = widget.onChanged;
    bool has(FinishPart part) => widget.parts.contains(part);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: WordButton(
                  tr('How it looks'),
                  key: const Key('finish-open'),
                  icon: open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  onPressed: () => setState(() => open = !open),
                ),
              ),
            ),
            if (!value.empty)
              WordButton(
                tr('As it came'),
                key: const Key('finish-plain'),
                icon: LucideIcons.undo2,
                onPressed: () => put(Finish.plain),
              ),
          ],
        ),
        if (open) ...[
          const SizedBox(height: KageSpace.s2),
          if (has(FinishPart.words)) ...[
            WordsField(
              label: tr('Your own line'),
              value: value.words,
              most: 80,
              tongues: widget.tongues,
              onChanged: (words) => put(value.copy(words: words)),
            ),
            const SizedBox(height: KageSpace.s3),
          ],
          if (has(FinishPart.colors))
            ColorsField([
              for (final (i, color) in colors.indexed)
                (
                  label: '${i + 1}',
                  value: color,
                  usual: color,
                  set: (color) => put(
                    value.copy(
                      colors: [
                        ...colors.take(i),
                        // The last one stays.
                        if (color != null)
                          color
                        else if (colors.length == 1)
                          colors.first,
                        ...colors.skip(i + 1),
                      ],
                    ),
                  ),
                ),
              if (colors.length < Effect.mostColors)
                (
                  label: tr('One more'),
                  value: null,
                  usual: panelRaised,
                  set: (color) {
                    if (color != null) {
                      put(value.copy(colors: [...colors, color]));
                    }
                  },
                ),
            ], free: tr('Take away')),
          if (has(FinishPart.ink) || has(FinishPart.ground))
            ColorsField([
              if (has(FinishPart.ink))
                (
                  label: widget.ink,
                  value: value.ink,
                  usual: widget.usualInk ?? sealGold,
                  set: (color) => put(value.copy(ink: () => color)),
                ),
              if (has(FinishPart.ground))
                (
                  label: tr('Behind it'),
                  value: value.ground,
                  usual: widget.usualGround ?? bgDeep,
                  set: (color) => put(value.copy(ground: () => color)),
                ),
            ]),
          if (has(FinishPart.effect)) ...[
            const SizedBox(height: KageSpace.s3),
            EffectPick(
              value.effect?.name ?? '',
              onPick: (effect) => put(value.copy(effect: () => effect)),
              onNone: () => put(value.copy(effect: () => null)),
            ),
          ],
        ],
      ],
    );
  }
}
