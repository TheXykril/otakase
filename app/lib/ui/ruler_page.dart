// The ruler's side: what they write, draw or summon here is in every open
// app a second later. Only the owner's account finds the way in.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core.dart' show errorMessage;
import '../data/account.dart' show AccountSession;
import '../data/search.dart' show SearchHit;
import '../data/world.dart';
import 'components.dart';
import 'device_status.dart';
import 'gold_fire.dart';
import 'gold_ink.dart';
import 'profile_books.dart';
import 'ruler_message.dart';
import 'ruler_parts.dart';
import 'summon_side.dart';

/// The logo in the top bar. Held on the owner's account it fills with gold
/// and opens their side; for everybody else it is just the logo.
class RulerDoor extends StatelessWidget {
  const RulerDoor({
    super.key,
    required this.session,
    required this.find,
    required this.child,
  });

  /// The account signed in here, asked as the logo is pressed.
  final AccountSession? Function() session;
  final TitleFinder find;
  final Widget child;

  @override
  Widget build(BuildContext context) => HoldToFill(
    canHold: () => session()?.owner ?? false,
    onHeld: () {
      final owner = session();
      if (owner == null) return;
      unawaited(
        Navigator.push(
          context,
          OtakaseRoute<void>(
            builder: (_) => RulerPage(Throne(owner), find: find),
          ),
        ),
      );
    },
    builder: (context, filled, _) => filled == 0
        ? child
        : ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (box) => LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: const [sealGold, sealGold, sealGlint, shadeClear],
              stops: [0, filled * .8, filled, filled],
            ).createShader(box),
            child: child,
          ),
  );
}

/// What is on the board. It outlives the page, so that a wrong Back loses
/// nothing, and goes once it is sent.
class _Draft {
  bool drawing = false;
  final text = TextEditingController(), words = TextEditingController();
  final strokes = <List<Offset>>[];
  double brush = 0;
  int hours = 24;

  RulerMessage get message => drawing
      ? RulerMessage(
          id: '',
          text: words.text.trim(),
          drawing: strokes.isEmpty ? null : Drawing(strokes, brush: brush),
        )
      : RulerMessage(id: '', text: text.text.trim());

  /// Whether there is something to send.
  bool get ready => drawing ? strokes.isNotEmpty : text.text.trim().isNotEmpty;
}

var _draft = _Draft();

/// Where the owner writes to everybody and puts a title on every Home.
class RulerPage extends StatefulWidget {
  const RulerPage(this.throne, {super.key, required this.find});
  final Throne throne;
  final TitleFinder find;
  @override
  State<RulerPage> createState() => _RulerPageState();
}

class _RulerPageState extends State<RulerPage> {
  WorldState? world;
  String? failure;
  bool busy = false;
  int asked = 0, summonHours = 24;

  /// What is looked for to summon, or null on the message side.
  SummonSearch? search;
  void searched() => setState(() {});

  void choose(bool summons) {
    if (summons == (search != null)) return;
    setState(() {
      failure = null;
      search?.dispose();
      search = summons
          ? (SummonSearch(widget.find)..addListener(searched))
          : null;
    });
  }

  late final Timer watch;

  @override
  void initState() {
    super.initState();
    unawaited(ask(widget.throne.look));
    // Apps come and go while the page is open.
    watch = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!busy) unawaited(ask(widget.throne.look, quiet: true));
    });
  }

  @override
  void dispose() {
    watch.cancel();
    search?.dispose();
    super.dispose();
  }

  /// Whether the server did it. A [quiet] ask fails without a word.
  Future<bool> ask(
    Future<WorldState> Function() what, {
    bool quiet = false,
  }) async {
    if (!quiet) {
      setState(() {
        busy = true;
        failure = null;
      });
    }
    final ask = ++asked;
    try {
      final answer = await what();
      // A slow count must not undo what was sent after it.
      if (mounted && ask == asked) setState(() => world = answer);
      return true;
    } catch (e) {
      if (mounted && !quiet) setState(() => failure = errorMessage(e));
      return false;
    } finally {
      if (mounted && !quiet) setState(() => busy = false);
    }
  }

  Future<void> send() async {
    final draft = _draft, message = draft.message;
    if (await ask(
      () => widget.throne.say(
        text: message.text,
        drawing: message.drawing,
        hours: draft.hours,
      ),
    )) {
      _draft = _Draft()..drawing = draft.drawing;
      if (mounted) setState(() {});
    }
  }

  Future<void> summon(SearchHit hit) async {
    if (await ask(() => widget.throne.summon(hit, hours: summonHours))) {
      search?.pick(null);
    }
  }

  /// How many apps are open, or have what [stands].
  Widget count(bool stands, String one, String Function(int) more) => Semantics(
    liveRegion: true,
    child: Text(switch ((world?.apps, stands)) {
      (null, _) => busy ? 'Counting open apps…' : 'Open apps not counted',
      (1, false) => '1 app is open now',
      (final n, false) => '$n apps are open now',
      (1, true) => one,
      (final int n, true) => more(n),
    }, style: uiStyle(context, color: stands ? sealGold : muted)),
  );

  List<Widget> get problem => [
    if (failure case final failure?) ...[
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
      '1 open app has your message',
      (n) => '$n open apps have your message',
    ),
    if (world?.message case final message?) ...[
      const SizedBox(height: KageSpace.s3),
      StandsNow(
        message.text.isEmpty ? 'Your drawing' : message.text,
        where: 'Out',
        until: message.until,
        isTV: isTV,
        onTakeBack: busy ? null : () => unawaited(ask(widget.throne.takeBack)),
      ),
    ],
    const SizedBox(height: KageSpace.s4),
    Row(
      children: [
        Expanded(
          child: AppSegmented<bool>(
            options: const [(false, 'Type'), (true, 'Draw')],
            selected: _draft.drawing,
            isTV: isTV,
            expand: true,
            onChanged: (value) => setState(() => _draft.drawing = value),
          ),
        ),
        if (_draft.drawing)
          for (final (key, label, icon, act) in [
            ('undo', 'Undo', LucideIcons.undo2, _draft.strokes.removeLast),
            ('clear', 'Clear', LucideIcons.trash2, _draft.strokes.clear),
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
        'Words under it',
        controller: _draft.words,
        child: TextField(
          key: const Key('ruler-words'),
          controller: _draft.words,
          maxLength: rulerWords,
          minLines: 1,
          maxLines: 3,
          style: uiStyle(context),
          decoration: const InputDecoration(
            hintText: 'Words under it, if you want',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: KageSpace.s4),
    ],
    StaysFor(
      label: 'Apps opened later show it for',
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
              label: 'Preview',
              isTV: isTV,
              onPressed: _draft.ready
                  ? () => unawaited(showRulerMessage(context, _draft.message))
                  : null,
            ),
          ),
          const SizedBox(width: KageSpace.s2),
          Expanded(
            child: HoldButton(
              key: const Key('ruler-send'),
              label: 'Hold to send',
              busyLabel: 'Sending…',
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
      'On Home in 1 open app',
      (n) => 'On Home in $n open apps',
    ),
    if (world?.summoned case final summoned?) ...[
      const SizedBox(height: KageSpace.s3),
      StandsNow(
        summoned.hit.names.first,
        where: 'On every Home',
        until: summoned.until,
        isTV: isTV,
        onTakeBack: busy ? null : () => unawaited(ask(widget.throne.release)),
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
        label: 'It stays on every Home for',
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
              label: 'Pick another',
              isTV: isTV,
              onPressed: busy ? null : () => search.pick(null),
            ),
          ),
          const SizedBox(width: KageSpace.s2),
          Expanded(
            child: HoldButton(
              key: const Key('summon-hold'),
              label: 'Hold to summon',
              busyLabel: 'Summoning…',
              isTV: isTV,
              busy: busy,
              onHeld: busy ? null : () => unawaited(summon(hit)),
            ),
          ),
        ],
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final isTV = AppLayout.tvOf(context);
    final search = this.search;
    final picking = search != null && search.picked == null;
    final stage = search == null
        ? _Board(draft: _draft, isTV: isTV, onChanged: () => setState(() {}))
        : picking
        ? CustomScrollView(slivers: [SummonResults(search, isTV: isTV)])
        : Center(child: SummonPreview(search));
    final above = [
      AppSegmented<bool>(
        options: const [(false, 'Message'), (true, 'Summon')],
        selected: search != null,
        isTV: isTV,
        expand: true,
        onChanged: choose,
      ),
      const SizedBox(height: KageSpace.s4),
      ...search == null ? aboveMessage(isTV) : aboveSummon(search, isTV),
    ];
    final below = search == null
        ? belowMessage(isTV)
        : belowSummon(search, isTV);
    final title = Row(
      children: [
        RulerSeal(size: isTV ? 40 : 26),
        const SizedBox(width: KageSpace.s3),
        Flexible(
          child: Text(
            'Shihaisha',
            style: isTV ? roleStyle(context, TextRole.title) : null,
          ),
        ),
      ],
    );
    if (!wide) {
      return Scaffold(
        appBar: AppBar(
          leading: const AppBackButton(),
          titleSpacing: 0,
          title: title,
          actions: [
            TopBarEnd(isTV: isTV),
            const SizedBox(width: KageSpace.s4),
          ],
        ),
        body: SafeArea(
          top: false,
          child: CustomScrollView(
            slivers: [
              if (picking) ...[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  sliver: SliverList.list(children: [...above, ...below]),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  sliver: SummonResults(search, isTV: isTV),
                ),
              ] else
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...above,
                        const SizedBox(height: KageSpace.s3),
                        Expanded(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 260),
                            child: stage,
                          ),
                        ),
                        const SizedBox(height: KageSpace.s4),
                        ...below,
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: Column(
        children: [
          const BooksHeader(isTV: true, back: true),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(48, 24, 48, 48),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: stage),
                  const SizedBox(width: KageSpace.s6),
                  SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Heading(child: title),
                          const SizedBox(height: KageSpace.s4),
                          ...above,
                          const SizedBox(height: KageSpace.s5),
                          ...below,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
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
  late final clock = FireClock(this, lasting: true);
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
              'Message',
              controller: draft.text,
              // Big already, and a word must not break.
              child: MediaQuery.withNoTextScaling(
                child: TextField(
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
                    hintText: 'Write to everybody',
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
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '$long of $rulerWords letters',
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
          label: 'Board to draw on',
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
                      'The board is full',
                      style: uiStyle(context, color: warn),
                    ),
                  )
                : Text(
                    'Draw here',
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
