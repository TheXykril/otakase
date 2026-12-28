// The ruler's question on Home: big until it is answered, then a strip that
// leads back to the gates.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/question.dart';
import '../desktop/desktop_home.dart' show desktopSide;
import 'components.dart';
import 'finish.dart';
import 'gate.dart';
import 'gold.dart';
import 'ruler_parts.dart' show untilLabel;
import 'summoned.dart' show GoldHorizon;
import 'vote_page.dart';
import '../words/words.dart';

/// The gates of [question] side by side, closed with light behind them.
class GateRow extends StatelessWidget {
  const GateRow(this.question, {super.key, required this.widest});
  final Question question;

  /// The most one of them takes.
  final double widest;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final answer in question.answers)
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widest),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: widest * .05),
              child: AspectRatio(
                aspectRatio: .72,
                child: Inked(
                  question.finish.ink,
                  child: Gate(answer.kanji, lit: .75),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _AnswerButton extends StatelessWidget {
  const _AnswerButton(this.question, this.onAnswer, {this.focusNode});
  final Question question;
  final VoidCallback onAnswer;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return FrameOutdent(
      child: Wrap(
        spacing: wide ? 14 : 8,
        runSpacing: KageSpace.s1,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppButton(
            key: const Key('answer-question'),
            label: tr('Answer'),
            filled: true,
            isTV: wide,
            autofocus: focusNode != null,
            focusNode: focusNode,
            onPressed: onAnswer,
          ),
          Text(
            tr('Until {time}', {'time': untilLabel(question.until)}),
            style: roleStyle(context, TextRole.body, color: muted),
          ),
        ],
      ),
    );
  }
}

/// The question in the place of the phone's banner.
class QuestionCard extends StatelessWidget {
  const QuestionCard({
    super.key,
    required this.question,
    required this.onAnswer,
  });
  final Question question;
  final VoidCallback onAnswer;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(KageRadius.panel);
    return GoldFrame(
      corners: corners,
      child: ClipRRect(
        borderRadius: corners,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // The button does the same for a screen reader.
          excludeFromSemantics: true,
          onTap: onAnswer,
          child: GateHall(
            finish: question.finish,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GateRow(question, widest: 88),
                  const SizedBox(height: KageSpace.s5),
                  const AsksLine(),
                  const SizedBox(height: KageSpace.s2),
                  Heading(
                    child: Text(
                      question.text,
                      style: roleStyle(context, TextRole.title),
                    ),
                  ),
                  const SizedBox(height: KageSpace.s4),
                  _AnswerButton(question, onAnswer),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The question in the place of the big banner of a computer or TV.
class QuestionHero extends StatelessWidget {
  const QuestionHero({
    super.key,
    required this.question,
    required this.onAnswer,
    required this.height,
    required this.topInset,
    this.playFocus,
    this.dots,
  });
  final Question question;
  final VoidCallback onAnswer;
  final double height, topInset;

  /// The button's on a TV, where it takes the remote first.
  final FocusNode? playFocus;

  /// What moves on to the other banners.
  final Widget? dots;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const Key('question-hero'),
    height: height,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onAnswer,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GateHall(finish: question.finish),
          const Align(alignment: Alignment.bottomCenter, child: GoldHorizon()),
          Positioned(
            left: desktopSide,
            right: desktopSide,
            top: topInset,
            bottom: 36,
            child: LayoutBuilder(
              builder: (context, box) {
                final gates = question.answers.length;
                // Their beams stay under the bar at the top.
                final widest = math.min(230.0, (box.maxHeight - 90) * .72 / .9);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      flex: 4,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AsksLine(),
                          const SizedBox(height: 10),
                          Heading(
                            child: Text(
                              question.text,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: display.copyWith(
                                fontSize: question.text.length > 40 ? 40 : 56,
                              ),
                            ),
                          ),
                          const SizedBox(height: 26),
                          _AnswerButton(
                            question,
                            onAnswer,
                            focusNode: playFocus,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: KageSpace.s6),
                    Expanded(
                      flex: gates < 4 ? 4 : 5,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          GateRow(question, widest: widest),
                          SizedBox(
                            height: 64,
                            child: Align(
                              alignment: Alignment.bottomRight,
                              child: dots,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// What this person picked, until the vote ends. It opens the gates again.
class AnsweredStrip extends StatelessWidget {
  const AnsweredStrip({
    super.key,
    required this.answer,
    required this.until,
    required this.onOpen,
  });
  final Answer answer;
  final int until;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return FrameOutdent(
      child: FocusBox(
        key: const Key('answered-question'),
        isTV: wide,
        radius: KageRadius.panel,
        semanticHint: tr('See the gates or change your answer'),
        onPressed: onOpen,
        child: Container(
          decoration: BoxDecoration(
            color: gateDeep,
            border: Border.all(color: gateBrass.withValues(alpha: .6)),
            borderRadius: BorderRadius.circular(KageRadius.panel),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 20 : 14,
            vertical: wide ? 14 : 10,
          ),
          child: Row(
            children: [
              SizedBox(
                width: wide ? 52 : 40,
                height: wide ? 66 : 52,
                child: Gate(answer.kanji, open: .5),
              ),
              SizedBox(width: wide ? 20 : 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('You picked {name}', {'name': answer.name}),
                      style: roleStyle(
                        context,
                        TextRole.body,
                        color: fgBright,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      tr('Vote ends {time}', {'time': untilLabel(until)}),
                      style: roleStyle(context, TextRole.meta),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: KageSpace.s2),
              Icon(LucideIcons.chevronRight, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
