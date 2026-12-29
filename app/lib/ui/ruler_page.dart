// The ruler's powers: what they write, draw or summon here is in every open
// app a second later.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/finish.dart';
import '../data/search.dart' show SearchHit;
import '../data/tongues.dart';
import '../data/world.dart';
import 'components.dart';
import 'finish.dart';
import 'gold_fire.dart';
import 'gold_ink.dart';
import 'ruler_fields.dart' show OtherTongues;
import 'ruler_message.dart';
import 'ruler_parts.dart';
import 'summon_side.dart';
import '../words/words.dart';

/// What is on the board. It outlives the page, so that a wrong Back loses
/// nothing, and goes once it is sent.
class _Draft {
  bool drawing = false;
  final text = TextEditingController(), words = TextEditingController();
  final strokes = <List<Offset>>[];
  double brush = 0;
  int hours = 24;
  Finish finish = Finish.plain;

  /// What is typed for the way it is sent in.
  TextEditingController get typed => drawing ? words : text;

  /// It in every language it is known in.
  RulerMessage message(Tongues tongues) => RulerMessage(
    id: '',
    said: tongues.of(typed.text),
    drawing: drawing && strokes.isNotEmpty
        ? Drawing(strokes, brush: brush)
        : null,
    finish: finish,
  );

  /// Whether there is something to send.
  bool get ready => drawing ? strokes.isNotEmpty : text.text.trim().isNotEmpty;
}

var _draft = _Draft();

/// Where the ruler writes to everybody, or puts a title on every Home. It
/// closes with true once the world has it.
class RulerPage extends StatefulWidget {
  const RulerPage.message(this.reign, {super.key}) : find = null;
  const RulerPage.summon(
    this.reign, {
    super.key,
    required TitleFinder this.find,
  });

  final Reign reign;
  final TitleFinder? find;
  @override
  State<RulerPage> createState() => _RulerPageState();
}

class _RulerPageState extends State<RulerPage> {
  Reign get reign => widget.reign;
  WorldState? get world => reign.world;
  bool get busy => reign.busy;
  int summonHours = 24;

  /// What is looked for to summon, or null for a message.
  late final SummonSearch? search = switch (widget.find) {
    final find? => SummonSearch(find),
    null => null,
  };

  @override
  void dispose() {
    search?.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final draft = _draft;
    late RulerMessage message;
    if (await reign.ask(() async {
      await reign.tongues.learn([draft.typed.text]);
      message = draft.message(reign.tongues);
      return reign.throne.say(
        said: message.said,
        drawing: message.drawing,
        finish: message.finish,
        hours: draft.hours,
      );
    })) {
      _draft = _Draft()..drawing = draft.drawing;
      done(Decree(message: message));
    }
  }

  /// Back to the room, unless Back was pressed meanwhile.
  void done(Decree decree) {
    if (mounted && ModalRoute.of(context)!.isCurrent) {
      Navigator.pop(context, decree);
    }
  }

  Future<void> summon(SearchHit hit) async {
    if (await reign.ask(() => reign.throne.summon(hit, hours: summonHours))) {
      done(Decree(summoned: hit));
    }
  }

  /// How many apps are open, or have what [stands].
  Widget count(bool stands, String one, String Function(int) more) => Semantics(
    liveRegion: true,
    child: Text(switch ((world?.apps, stands)) {
      (null, _) =>
        busy ? tr('Counting open apps…') : tr('Open apps not counted'),
      (1, false) => tr('1 app is open now'),
      (final n, false) => tr('{n} apps are open now', {'n': n}),
      (1, true) => one,
      (final int n, true) => more(n),
    }, style: uiStyle(context, color: stands ? sealGold : muted)),
  );

  List<Widget> get problem => [
    if (reign.failure case final failure?) ...[
      Semantics(
        liveRegion: true,
        child: Text(failure, style: uiStyle(context, color: danger)),
      ),
      const SizedBox(height: KageSpace.s3),
    ],
  ];

  List<Widget> aboveMessage(bool isTV) => [
    count(
      world?.message != null,
      tr('1 open app has your message'),
      (n) => tr('{n} open apps have your message', {'n': n}),
    ),
    if (world?.message case final message?) ...[
      const SizedBox(height: KageSpace.s3),
      StandsNow(
        message.text.isEmpty ? tr('Your drawing') : message.text,
        detail: tr('Out until {time}', {'time': untilLabel(message.until)}),
        isTV: isTV,
        onTakeBack: busy
            ? null
            : () => unawaited(reign.ask(reign.throne.takeBack)),
      ),
    ],
    const SizedBox(height: KageSpace.s4),
    Row(
      children: [
        Expanded(
          child: AppSegmented<bool>(
            options: [(false, tr('Type')), (true, tr('Draw'))],
            selected: _draft.drawing,
            isTV: isTV,
            expand: true,
            onChanged: (value) => setState(() => _draft.drawing = value),
          ),
        ),
        if (_draft.drawing)
          for (final (key, label, icon, act) in [
            ('undo', tr('Undo'), LucideIcons.undo2, _draft.strokes.removeLast),
            ('clear', tr('Clear'), LucideIcons.trash2, _draft.strokes.clear),
          ]) ...[
            const SizedBox(width: KageSpace.s2),
            FrameOutdent(
              child: AppButton(
                key: Key('ruler-$key'),
                label: label,
                icon: icon,
                iconOnly: true,
                isTV: isTV,
                onPressed: _draft.strokes.isEmpty ? null : () => setState(act),
              ),
            ),
          ],
      ],
    ),
  ];

  List<Widget> belowMessage(bool isTV) => [
    if (_draft.drawing) ...[
      FieldName(
        tr('Words under it'),
        controller: _draft.words,
        child: RemoteTextInput(
          multiline: true,
          builder: (focus, resting) => TextField(
            focusNode: focus,
            readOnly: resting,
            key: const Key('ruler-words'),
            controller: _draft.words,
            maxLength: rulerWords,
            minLines: 1,
            maxLines: 3,
            style: uiStyle(context),
            decoration: InputDecoration(
              hintText: tr('Words under it, if you want'),
              counterText: '',
            ),
          ),
        ),
      ),
    ],
    OtherTongues(reign.tongues, [_draft.typed]),
    const SizedBox(height: KageSpace.s3),
    FinishFields(
      _draft.finish,
      parts: const {FinishPart.ink, FinishPart.ground, FinishPart.effect},
      tongues: reign.tongues,
      ink: tr('Writing'),
      onChanged: (value) => setState(() => _draft.finish = value),
    ),
    const SizedBox(height: KageSpace.s4),
    StaysFor(
      label: tr('Apps opened later show it for'),
      hours: _draft.hours,
      isTV: isTV,
      onChanged: (value) => setState(() => _draft.hours = value),
    ),
    const SizedBox(height: KageSpace.s4),
    ...problem,
    ListenableBuilder(
      listenable: Listenable.merge([_draft.text, _draft.words]),
      builder: (context, _) => Row(
        children: [
          FrameOutdent(
            child: AppButton(
              key: const Key('ruler-preview'),
              label: tr('Preview'),
              isTV: isTV,
              onPressed: _draft.ready
                  ? () => unawaited(
                      showRulerMessage(context, _draft.message(reign.tongues)),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: KageSpace.s2),
          Expanded(
            child: HoldButton(
              key: const Key('ruler-send'),
              label: tr('Hold to send'),
              busyLabel: tr('Sending…'),
              isTV: isTV,
              busy: busy,
              onHeld: _draft.ready && !busy ? () => unawaited(send()) : null,
            ),
          ),
        ],
      ),
    ),
  ];

  List<Widget> aboveSummon(SummonSearch search, bool isTV) => [
    count(
      world?.summoned != null,
      tr('On Home in 1 open app'),
      (n) => tr('On Home in {n} open apps', {'n': n}),
    ),
    if (world?.summoned case final summoned?) ...[
      const SizedBox(height: KageSpace.s3),
      StandsNow(
        summoned.hit.names.first,
        detail: tr('On every Home until {time}', {
          'time': untilLabel(summoned.until),
        }),
        isTV: isTV,
        onTakeBack: busy
            ? null
            : () => unawaited(reign.ask(reign.throne.release)),
      ),
    ],
    if (search.picked == null) ...[
      const SizedBox(height: KageSpace.s4),
      SummonField(search),
    ],
  ];

  List<Widget> belowSummon(SummonSearch search, bool isTV) => [
    if (search.picked != null) ...[
      StaysFor(
        label: tr('It stays on every Home for'),
        hours: summonHours,
        isTV: isTV,
        onChanged: (value) => setState(() => summonHours = value),
      ),
      const SizedBox(height: KageSpace.s4),
    ],
    ...problem,
    if (search.picked case final hit?)
      Row(
        children: [
          FrameOutdent(
            child: AppButton(
              key: const Key('summon-other'),
              label: tr('Pick another'),
              isTV: isTV,
              onPressed: busy ? null : () => search.pick(null),
            ),
          ),
          const SizedBox(width: KageSpace.s2),
          Expanded(
            child: HoldButton(
              key: const Key('summon-hold'),
              label: tr('Hold to summon'),
              busyLabel: tr('Summoning…'),
              isTV: isTV,
              busy: busy,
              onHeld: busy ? null : () => unawaited(summon(hit)),
            ),
          ),
        ],
      ),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([reign, search]),
    builder: (context, _) => page(context),
  );

  Widget page(BuildContext context) {
    final isTV = AppLayout.tvOf(context);
    final search = this.search;
    final picking = search != null && search.picked == null;
    final stage = search == null
        ? _Board(draft: _draft, isTV: isTV, onChanged: () => setState(() {}))
        : picking
        ? null
        : Center(child: SummonPreview(search));
    final above = search == null
        ? aboveMessage(isTV)
        : aboveSummon(search, isTV);
    final below = search == null
        ? belowMessage(isTV)
        : belowSummon(search, isTV);
    return RulerFrame(
      name: search == null ? tr('Message') : tr('Summon'),
      stage: stage,
      results: picking ? SummonResults(search, isTV: isTV) : null,
      above: above,
      below: below,
    );
  }
}

/// The black lacquer board: it is typed on, or drawn on with a finger or
/// the mouse, and what is on it is gold at once.
class _Board extends StatefulWidget {
  const _Board({
    required this.draft,
    required this.isTV,
    required this.onChanged,
  });
  final _Draft draft;
  final bool isTV;

  /// The first stroke came or the last one went.
  final VoidCallback onChanged;
  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> with SingleTickerProviderStateMixin {
  late final clock = FireClock(this, burns: null);
  _Draft get draft => widget.draft;
  bool lit = false;

  /// The finger that draws and its stroke. Others on the board are ignored.
  int? finger;
  List<Offset> stroke = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (lit) return;
    lit = true;
    clock.light(still: MediaQuery.disableAnimationsOf(context));
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  int get points => draft.strokes.fold(0, (sum, line) => sum + line.length);
  bool get full =>
      draft.strokes.length >= Drawing.mostStrokes ||
      points >= Drawing.mostPoints;

  /// What was made of each stroke, and from what.
  final made = Map<List<Offset>, ((int, double, bool), InkStroke)>.identity();

  /// The strokes on a board this wide. Only the one being drawn is made
  /// again as it grows.
  List<InkStroke> ink(double width) => [
    for (var i = 0; i < draft.strokes.length; i++) inkOf(i, width),
  ];

  InkStroke inkOf(int i, double width) {
    final line = draft.strokes[i];
    final lifted = finger == null || line != stroke;
    final from = (line.length, width, lifted);
    if (made[line] case (final old, final ink) when old == from) return ink;
    final ink = InkStroke(
      [for (final point in line) point * (width / 1000)],
      brush: draft.brush * width / 1000,
      seed: i,
      lifted: lifted,
    );
    made[line] = (from, ink);
    return ink;
  }

  /// A place on the board in thousandths of its width.
  Offset place(PointerEvent event) {
    final size = context.size!;
    final at = event.localPosition;
    return Offset(
          at.dx.clamp(0, size.width).toDouble(),
          at.dy.clamp(0, size.height).toDouble(),
        ) *
        (1000 / size.width);
  }

  void press(PointerDownEvent event) {
    if (finger != null || full) return;
    FocusManager.instance.primaryFocus?.unfocus();
    finger = event.pointer;
    if (draft.strokes.isEmpty) {
      final size = context.size!;
      draft.brush = (size.shortestSide / size.width * 110).roundToDouble();
    }
    stroke = [place(event)];
    setState(() => draft.strokes.add(stroke));
    widget.onChanged();
  }

  void move(PointerMoveEvent event) {
    if (event.pointer != finger || points >= Drawing.mostPoints) return;
    final at = place(event);
    if ((at - stroke.last).distance < 6) return;
    setState(() => stroke.add(at));
  }

  void lift(PointerEvent event) {
    if (event.pointer != finger) return;
    setState(() => finger = null);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: bgDeep,
      borderRadius: BorderRadius.circular(KageRadius.tile),
      border: Border.all(color: sealEdge),
    ),
    child: draft.drawing ? drawn(context) : typed(context),
  );

  Widget typed(BuildContext context) => ListenableBuilder(
    listenable: draft.text,
    builder: (context, _) {
      final long = draft.text.text.length;
      final size =
          (long <= 24
              ? 40.0
              : long <= 80
              ? 30.0
              : 22.0) *
          (widget.isTV ? 1.6 : 1);
      return Column(
        children: [
          Expanded(
            child: FieldName(
              tr('Message'),
              controller: draft.text,
              // Big already, and a word must not break.
              child: MediaQuery.withNoTextScaling(
                child: RemoteTextInput(
                  multiline: true,
                  builder: (focus, resting) => TextField(
                    focusNode: focus,
                    readOnly: resting,
                    key: const Key('ruler-text'),
                    controller: draft.text,
                    expands: true,
                    maxLines: null,
                    maxLength: rulerWords,
                    textAlign: TextAlign.center,
                    textAlignVertical: TextAlignVertical.center,
                    textCapitalization: TextCapitalization.sentences,
                    cursorColor: sealGold,
                    style: display.copyWith(fontSize: size, color: sealGold),
                    decoration: InputDecoration(
                      hintText: tr('Write to everybody'),
                      hintStyle: display.copyWith(
                        fontSize: size,
                        color: disabled,
                      ),
                      counterText: '',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.all(20),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              tr('{length} of {most} letters', {
                'length': long,
                'most': rulerWords,
              }),
              style: uiStyle(context, size: 14, color: muted),
            ),
          ),
        ],
      );
    },
  );

  Widget drawn(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: Semantics(
          label: tr('Board to draw on'),
          // The page must not scroll under the brush.
          child: RawGestureDetector(
            gestures: {
              EagerGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                    EagerGestureRecognizer.new,
                    (_) {},
                  ),
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.precise,
              child: Listener(
                key: const Key('ruler-board'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: press,
                onPointerMove: move,
                onPointerUp: lift,
                onPointerCancel: lift,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(KageRadius.tile),
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _InkPainter(ink, clock),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      if (draft.strokes.isEmpty || full)
        IgnorePointer(
          child: Align(
            alignment: full ? Alignment.bottomCenter : Alignment.center,
            child: full
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      tr('The board is full'),
                      style: uiStyle(context, color: warn),
                    ),
                  )
                : Text(
                    tr('Draw here'),
                    style: display.copyWith(
                      fontSize: widget.isTV ? 40 : 28,
                      color: disabled,
                    ),
                  ),
          ),
        ),
    ],
  );
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.ink, this.clock) : super(repaint: clock);
  final List<InkStroke> Function(double width) ink;
  final FireClock clock;

  @override
  void paint(Canvas canvas, Size size) =>
      paintGoldInk(canvas, ink(size.width), seconds: clock.seconds);

  @override
  bool shouldRepaint(_InkPainter old) => true;
}
