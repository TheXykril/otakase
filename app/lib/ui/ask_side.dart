// Where the ruler asks everybody: the question and a gate for every answer.
import 'dart:async';

import 'package:flutter/material.dart';

import '../data/finish.dart';
import '../data/question.dart';
import '../data/tongues.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import 'components.dart';
import 'finish.dart';
import 'gate.dart';
import 'profile_books.dart' show wholeWords;
import 'ruler_fields.dart' show OtherTongues;
import 'ruler_parts.dart';
import '../words/words.dart';

/// A gate to be. Its kanji follows its name until one is picked.
class _Plan {
  final name = TextEditingController();
  String? picked;

  String kanji(int place) =>
      picked ?? kanjiFor(name.text) ?? plainGates[place % plainGates.length];
}

/// The question to be. It outlives the page, so that a wrong Back loses
/// nothing, and goes once it is asked.
class _Draft {
  final text = TextEditingController();
  final gates = [for (var i = 0; i < 3; i++) _Plan()];
  final own = _Plan()
    ..name.text = tr('Something else')
    ..picked = ownGate;

  /// Whether people can write their own answer.
  bool open = true;
  int hours = 72;
  Finish finish = Finish.plain;

  /// All gates on the page, the last one for people's own answers.
  List<_Plan> get all => [...gates, if (open) own];

  /// The gates that have a name.
  int get named => all.where((gate) => gate.name.text.trim().isNotEmpty).length;

  List<TextEditingController> get texts => [
    text,
    for (final gate in all) gate.name,
  ];

  /// What is behind them, in every language it is known in.
  List<Answer> answers(Tongues tongues) => [
    for (final (i, gate) in all.indexed)
      if (gate.name.text.trim() case final name when name.isNotEmpty)
        Answer(gate.kanji(i), tongues.of(name), own: gate == own),
  ];

  bool get ready => text.text.trim().isNotEmpty && named > 1;
}

var _draft = _Draft();

class AskPage extends StatefulWidget {
  const AskPage(this.reign, {super.key});
  final Reign reign;

  @override
  State<AskPage> createState() => _AskPageState();
}

class _AskPageState extends State<AskPage> {
  Reign get reign => widget.reign;

  Future<void> send() async {
    final draft = _draft, tongues = reign.tongues;
    late List<Answer> answers;
    if (!await reign.ask(() async {
      await tongues.learn([for (final text in draft.texts) text.text]);
      answers = draft.answers(tongues);
      return reign.throne.ask(
        tongues.of(draft.text.text),
        answers,
        finish: draft.finish,
        hours: draft.hours,
      );
    })) {
      return;
    }
    _draft = _Draft();
    if (mounted && ModalRoute.of(context)!.isCurrent) {
      Navigator.pop(context, Decree(asked: answers));
    }
  }

  Future<void> pick(_Plan gate, int place) async {
    final kanji = await showDialog<String>(
      context: context,
      builder: (_) => _KanjiPicker(gate.kanji(place)),
    );
    if (kanji != null && mounted) setState(() => gate.picked = kanji);
  }

  Future<void> ready(OpenedGate gate) async {
    final tell = tr('Tell them');
    final choice = await chooseValue(
      context,
      tr('Is {name} in the app?', {'name': gate.name}),
      [tell, tr('Not yet')],
      note: tr('Everybody who voted for it sees its gate open again.'),
    );
    if (choice == tell && mounted) {
      await reign.ask(() => reign.throne.ready(gate));
    }
  }

  Widget gate(BuildContext context, _Plan plan, int place, double width) {
    final isTV = AppLayout.tvOf(context), draft = _draft;
    final own = plan == draft.own;
    return SizedBox(
      width: width,
      child: ListenableBuilder(
        listenable: plan.name,
        builder: (context, _) => Column(
          children: [
            Stack(
              children: [
                FocusBox(
                  key: Key('ask-gate-$place'),
                  isTV: isTV,
                  semanticLabel: tr('Kanji on gate {place}: {kanji}', {
                    'place': place + 1,
                    'kanji': plan.kanji(place),
                  }),
                  semanticHint: tr('Pick another'),
                  onPressed: () => unawaited(pick(plan, place)),
                  child: AspectRatio(
                    aspectRatio: .86,
                    child: Inked(
                      draft.finish.ink,
                      child: Gate(
                        plan.kanji(place),
                        lit: plan.name.text.trim().isEmpty ? 0 : 1,
                      ),
                    ),
                  ),
                ),
                if (!own && draft.gates.length > (draft.open ? 1 : 2))
                  Positioned(
                    top: 0,
                    right: 0,
                    child: AppButton(
                      key: Key('ask-remove-$place'),
                      label: tr('Remove gate {place}', {'place': place + 1}),
                      icon: LucideIcons.x,
                      iconOnly: true,
                      size: ButtonSize.sm,
                      isTV: isTV,
                      onPressed: () => setState(() => draft.gates.remove(plan)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: KageSpace.s2),
            FieldName(
              tr('Answer {place}', {'place': place + 1}),
              controller: plan.name,
              child: RemoteTextInput(
                isTV: isTV && !isDesktop,
                builder: (focus, resting) => TextField(
                  key: Key('ask-name-$place'),
                  controller: plan.name,
                  focusNode: focus,
                  readOnly: resting,
                  maxLength: answerLetters,
                  textAlign: TextAlign.center,
                  textCapitalization: TextCapitalization.sentences,
                  // Two lines, but the keyboard keeps its "next".
                  minLines: 1,
                  maxLines: 2,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.next,
                  style: wholeWords(
                    context,
                    plan.name.text,
                    uiStyle(context, weight: FontWeight.w600),
                    width - 26,
                  ),
                  decoration: InputDecoration(
                    hintText: tr('Answer {place}', {'place': place + 1}),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    counterText: '',
                  ),
                ),
              ),
            ),
            if (own) ...[
              const SizedBox(height: KageSpace.s1),
              Text(
                tr('They write it'),
                style: uiStyle(context, size: 14, color: muted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reign,
    builder: (context, _) => page(context),
  );

  Widget page(BuildContext context) {
    final isTV = AppLayout.tvOf(context), draft = _draft;
    final size = MediaQuery.sizeOf(context), wide = size.width >= 900;
    // On a wide page the controls stand beside them.
    final across = wide ? 3 : 2, gap = wide ? 32.0 : 16.0;
    final width = wide
        ? ((size.width - 96 - 32 - 420 - gap * 2) / 3).clamp(150.0, 230.0)
        : (size.width - 40 - gap) / across;
    final gates = Wrap(
      alignment: WrapAlignment.center,
      spacing: gap,
      runSpacing: KageSpace.s4,
      children: [
        for (final (i, plan) in draft.all.indexed)
          gate(context, plan, i, width),
      ],
    );
    final full = draft.all.length == mostAnswers;
    return RulerFrame(
      name: tr('Ask'),
      ground: GateHall(finish: draft.finish),
      stage: wide
          ? Center(child: SingleChildScrollView(child: gates))
          : Align(alignment: Alignment.topCenter, child: gates),
      above: [
        for (final gate in reign.world?.gates ?? const <OpenedGate>[]) ...[
          _Behind(
            gate,
            isTV: isTV,
            onReady: reign.busy ? null : () => unawaited(ready(gate)),
            onForget: reign.busy
                ? null
                : () => unawaited(reign.ask(() => reign.throne.forget(gate))),
          ),
          const SizedBox(height: KageSpace.s3),
        ],
        FieldName(
          tr('Question'),
          controller: draft.text,
          child: RemoteTextInput(
            isTV: isTV && !isDesktop,
            multiline: true,
            builder: (focus, resting) => TextField(
              key: const Key('ask-question'),
              controller: draft.text,
              focusNode: focus,
              readOnly: resting,
              minLines: 1,
              maxLines: 3,
              maxLength: questionLetters,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              cursorColor: sealGold,
              style: roleStyle(
                context,
                TextRole.heading,
                color: fgBright,
                weight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: tr('What should I build next?'),
                counterText: '',
              ),
            ),
          ),
        ),
      ],
      below: [
        AppButton(
          key: const Key('ask-add'),
          label: full
              ? tr('No more than {most} gates', {'most': mostAnswers})
              : tr('Add a gate'),
          icon: full ? null : LucideIcons.plus,
          isTV: isTV,
          onPressed: full
              ? null
              : () => setState(() => draft.gates.add(_Plan())),
        ),
        const SizedBox(height: KageSpace.s3),
        PageSwitch(
          key: const Key('ask-own'),
          title: tr('People can write their own'),
          subtitle: tr('You read it without a name.'),
          value: draft.open,
          isTV: isTV,
          onChanged: !draft.open && full
              ? null
              : (on) => setState(() {
                  draft.open = on;
                  if (!on && draft.gates.length < 2) draft.gates.add(_Plan());
                }),
        ),
        const SizedBox(height: KageSpace.s3),
        ListenableBuilder(
          listenable: draft.text,
          builder: (context, _) => draft.text.text.trim().isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(bottom: KageSpace.s4),
                  child: OtherTongues(reign.tongues, draft.texts, named: true),
                ),
        ),
        StaysFor(
          label: tr('They can answer for'),
          hours: draft.hours,
          isTV: isTV,
          onChanged: (value) => setState(() => draft.hours = value),
        ),
        const SizedBox(height: KageSpace.s3),
        FinishFields(
          draft.finish,
          parts: const {FinishPart.ink, FinishPart.ground, FinishPart.effect},
          tongues: reign.tongues,
          ink: tr('Light'),
          usualGround: gateHall,
          onChanged: (value) => setState(() => draft.finish = value),
        ),
        const SizedBox(height: KageSpace.s4),
        if (reign.failure case final failure?) ...[
          Semantics(
            liveRegion: true,
            child: Text(failure, style: uiStyle(context, color: danger)),
          ),
          const SizedBox(height: KageSpace.s3),
        ],
        ListenableBuilder(
          listenable: Listenable.merge([
            draft.text,
            for (final gate in draft.all) gate.name,
          ]),
          builder: (context, _) {
            final ready = draft.ready && !reign.busy;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HoldButton(
                  key: const Key('ask-hold'),
                  label: tr('Hold to ask everybody'),
                  busyLabel: tr('Asking…'),
                  isTV: isTV,
                  busy: reign.busy,
                  onHeld: ready ? () => unawaited(send()) : null,
                ),
                if (draft.ready && draft.named < draft.all.length) ...[
                  const SizedBox(height: KageSpace.s2),
                  Text(
                    tr('Gates without a name stay out.'),
                    textAlign: TextAlign.center,
                    style: uiStyle(context, size: 14, color: muted),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

/// A gate that was opened: what is behind it comes next, or is there.
class _Behind extends StatelessWidget {
  const _Behind(
    this.gate, {
    required this.isTV,
    required this.onReady,
    required this.onForget,
  });
  final OpenedGate gate;
  final bool isTV;
  final VoidCallback? onReady, onForget;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
    decoration: BoxDecoration(
      color: panel,
      borderRadius: BorderRadius.circular(KageRadius.tile),
      border: Border.all(color: line),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 38,
          height: 48,
          child: Gate(gate.kanji, open: gate.ready ? 1 : .5),
        ),
        const SizedBox(width: KageSpace.s3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(gate.name, style: uiStyle(context, weight: FontWeight.w600)),
              Text(
                gate.ready
                    ? tr('In the app')
                    : tr('Opened {day}', {
                        'day': dayLabel(
                          DateTime.fromMillisecondsSinceEpoch(gate.at),
                        ),
                      }),
                style: uiStyle(context, size: 14, color: muted),
              ),
            ],
          ),
        ),
        gate.ready
            ? AppButton(
                key: Key('gate-forget-${gate.id}'),
                label: tr('Forget {name}', {'name': gate.name}),
                icon: LucideIcons.x,
                iconOnly: true,
                variant: ButtonVariant.text,
                size: ButtonSize.sm,
                isTV: isTV,
                onPressed: onForget,
              )
            : AppButton(
                key: Key('gate-ready-${gate.id}'),
                label: tr('It is ready'),
                variant: ButtonVariant.text,
                size: ButtonSize.sm,
                isTV: isTV,
                onPressed: onReady,
              ),
      ],
    ),
  );
}

/// Every kanji a gate can have.
class _KanjiPicker extends StatelessWidget {
  const _KanjiPicker(this.now);
  final String now;

  @override
  Widget build(BuildContext context) {
    final isTV = AppLayout.tvOf(context);
    return AlertDialog(
      title: Text(tr('Kanji on the gate')),
      insetPadding: const EdgeInsets.all(KageSpace.s5),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final (kanji, meaning) in [
                for (final MapEntry(:key, :value) in gateKanji.entries)
                  (key, value.split(' ').first),
                for (final (i, kanji) in plainGates.indexed)
                  (kanji, '${i + 1}'),
              ])
                FocusBox(
                  key: Key('kanji-$kanji'),
                  isTV: isTV,
                  autofocus: kanji == now,
                  selected: kanji == now,
                  semanticLabel: trKnown(meaning),
                  onPressed: () => Navigator.pop(context, kanji),
                  child: Container(
                    width: 64,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    color: kanji == now ? selectedPanel : null,
                    child: Column(
                      children: [
                        Text(
                          kanji,
                          textScaler: TextScaler.noScaling,
                          style: const TextStyle(
                            fontFamily: 'NotoSerifJP',
                            fontWeight: FontWeight.w900,
                            fontSize: 30,
                            height: 1.2,
                            color: gateGold,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            meaning,
                            style: uiStyle(context, size: 14, color: muted),
                          ),
                        ),
                      ],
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
