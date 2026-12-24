// The ruler's side: what they write or draw here is in every open app a
// second later. Only the owner's account finds the way in.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart' show errorMessage;
import '../data/account.dart' show AccountSession;
import '../data/world.dart';
import '../data/watch_party.dart' show partyStartLabel;
import 'components.dart';
import 'device_status.dart';
import 'gold_fire.dart';
import 'gold_ink.dart';
import 'profile_books.dart';
import 'ruler_message.dart';

/// Fills up while it is held and calls [onHeld] once full. Letting go or
/// sliding off empties it.
class HoldToFill extends StatefulWidget {
  const HoldToFill({
    super.key,
    required this.builder,
    required this.onHeld,
    this.canHold,
    this.focusable = false,
  });
  final Widget Function(BuildContext context, double filled, bool focused)
  builder;
  final VoidCallback onHeld;

  /// Asked as it is pressed.
  final bool Function()? canHold;

  /// Whether a held Enter key fills it too.
  final bool focusable;
  @override
  State<HoldToFill> createState() => _HoldToFillState();
}

class _HoldToFillState extends State<HoldToFill>
    with SingleTickerProviderStateMixin {
  late final filled = AnimationController(
    vsync: this,
    duration: KageMotion.hold,
    reverseDuration: KageMotion.slow,
    // It has to be held as long with reduced motion.
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(full);
  Offset pressed = Offset.zero;
  bool focused = false;

  void full(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    unawaited(HapticFeedback.heavyImpact());
    unawaited(filled.reverse());
    widget.onHeld();
  }

  void hold() {
    if (widget.canHold?.call() ?? true) unawaited(filled.forward());
  }

  void leave() {
    if (filled.status == AnimationStatus.forward) unawaited(filled.reverse());
  }

  KeyEventResult key(FocusNode _, KeyEvent event) {
    if (![
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.numpadEnter,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.select,
    ].contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) hold();
    if (event is KeyUpEvent) leave();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    filled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: widget.focusable,
    skipTraversal: !widget.focusable,
    onKeyEvent: widget.focusable ? key : null,
    onFocusChange: (value) {
      setState(() => focused = value);
      if (!value) leave();
    },
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        pressed = event.position;
        hold();
      },
      onPointerMove: (event) {
        if ((event.position - pressed).distance > 24) leave();
      },
      onPointerUp: (_) => leave(),
      onPointerCancel: (_) => leave(),
      child: AnimatedBuilder(
        animation: filled,
        builder: (context, _) =>
            widget.builder(context, filled.value, focused && FocusRings.show),
      ),
    ),
  );
}

/// The logo in the top bar. Held on the owner's account it fills with gold
/// and opens their side; for everybody else it is just the logo.
class RulerDoor extends StatelessWidget {
  const RulerDoor({super.key, required this.session, required this.child});

  /// The account signed in here, asked as the logo is pressed.
  final AccountSession? Function() session;
  final Widget child;

  @override
  Widget build(BuildContext context) => HoldToFill(
    // The server checks again who asks.
    canHold: () => session()?.role == 'admin',
    onHeld: () {
      final owner = session();
      if (owner == null) return;
      unawaited(
        Navigator.push(
          context,
          OtakaseRoute<void>(builder: (_) => RulerPage(Throne(owner))),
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

/// Where the owner writes to everybody.
class RulerPage extends StatefulWidget {
  const RulerPage(this.throne, {super.key});
  final Throne throne;
  @override
  State<RulerPage> createState() => _RulerPageState();
}

class _RulerPageState extends State<RulerPage> {
  WorldState? world;
  String? failure;
  bool busy = false;
  int asked = 0;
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

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final isTV = AppLayout.tvOf(context);
    final board = _Board(
      draft: _draft,
      isTV: isTV,
      onChanged: () => setState(() {}),
    );
    final standing = world?.message;
    final above = [
      Semantics(
        liveRegion: true,
        child: Text(switch ((world?.apps, standing != null)) {
          (null, _) => busy ? 'Counting open apps…' : 'Open apps not counted',
          (1, false) => '1 app is open now',
          (final n, false) => '$n apps are open now',
          (1, true) => '1 open app has your message',
          (final n, true) => '$n open apps have your message',
        }, style: uiStyle(context, color: standing == null ? muted : sealGold)),
      ),
      if (standing != null) ...[
        const SizedBox(height: KageSpace.s3),
        _Standing(
          standing,
          isTV: isTV,
          onTakeBack: busy
              ? null
              : () => unawaited(ask(widget.throne.takeBack)),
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
                  onPressed: _draft.strokes.isEmpty
                      ? null
                      : () => setState(act),
                ),
              ),
            ],
        ],
      ),
    ];
    final below = [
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
      Text(
        'Apps opened later show it for',
        style: uiStyle(context, color: muted),
      ),
      const SizedBox(height: KageSpace.s2),
      AppSegmented<int>(
        options: const [
          (1, '1 hour'),
          (24, '1 day'),
          (72, '3 days'),
          (168, '1 week'),
        ],
        selected: _draft.hours,
        isTV: isTV,
        expand: true,
        onChanged: (value) => setState(() => _draft.hours = value),
      ),
      const SizedBox(height: KageSpace.s4),
      if (failure case final failure?) ...[
        Semantics(
          liveRegion: true,
          child: Text(failure, style: uiStyle(context, color: danger)),
        ),
        const SizedBox(height: KageSpace.s3),
      ],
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
              child: _SendButton(
                isTV: isTV,
                busy: busy,
                onHeld: _draft.ready && !busy ? () => unawaited(send()) : null,
              ),
            ),
          ],
        ),
      ),
    ];
    final title = Row(
      children: [
        RulerSeal(size: isTV ? 40 : 26),
        const SizedBox(width: KageSpace.s3),
        Flexible(
          child: Text(
            'Message',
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
                          child: board,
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
                  Expanded(child: board),
                  const SizedBox(width: KageSpace.s6),
                  SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Heading(child: title),
                          const SizedBox(height: KageSpace.s2),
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

/// The message everybody has now, and the way to take it back.
class _Standing extends StatelessWidget {
  const _Standing(this.message, {required this.isTV, required this.onTakeBack});
  final RulerMessage message;
  final bool isTV;
  final VoidCallback? onTakeBack;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
    decoration: BoxDecoration(
      color: panel,
      borderRadius: BorderRadius.circular(KageRadius.tile),
      border: Border.all(color: line),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message.text.isEmpty ? 'Your drawing' : message.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: uiStyle(context, weight: FontWeight.w600),
              ),
              Text(
                'Out until ${partyStartLabel(DateTime.fromMillisecondsSinceEpoch(message.until), DateTime.now())}',
                style: uiStyle(context, size: 14, color: muted),
              ),
            ],
          ),
        ),
        AppButton(
          key: const Key('ruler-take-back'),
          label: 'Take it back',
          variant: ButtonVariant.text,
          size: ButtonSize.sm,
          isTV: isTV,
          onPressed: onTakeBack,
        ),
      ],
    ),
  );
}

/// Gold flows into it while it is held.
class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.isTV,
    required this.busy,
    required this.onHeld,
  });
  final bool isTV, busy;
  final VoidCallback? onHeld;

  @override
  Widget build(BuildContext context) {
    final on = onHeld != null;
    return Semantics(
      button: true,
      enabled: on,
      onLongPress: onHeld,
      child: HoldToFill(
        key: const Key('ruler-send'),
        focusable: on,
        canHold: () => on,
        onHeld: () => onHeld?.call(),
        builder: (context, filled, focused) {
          Widget label(Color color) => Center(
            child: Text(
              busy
                  ? 'Sending…'
                  : filled > 0
                  ? 'Keep holding'
                  : 'Hold to send',
              textAlign: TextAlign.center,
              style: uiStyle(context, weight: FontWeight.w600, color: color),
            ),
          );
          return Container(
            constraints: BoxConstraints(
              minHeight: AppButton.heightOf(ButtonSize.md, isTV),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KageRadius.button),
              border: Border.all(
                color: focused
                    ? fgBright
                    : on
                    ? sealGold
                    : line,
                width: focused ? 2 : 1.5,
              ),
            ),
            decoration: BoxDecoration(
              color: bgDeep,
              borderRadius: BorderRadius.circular(KageRadius.button),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                label(on ? fgBright : muted),
                if (filled > 0)
                  Positioned.fill(
                    child: ClipRect(
                      clipper: _Filled(filled),
                      child: CustomPaint(
                        painter: _Gold(filled),
                        child: label(sealChar),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The left part of a box, [share] of it.
class _Filled extends CustomClipper<Rect> {
  const _Filled(this.share);
  final double share;
  @override
  Rect getClip(Size size) =>
      Offset.zero & Size(size.width * share, size.height);
  @override
  bool shouldReclip(_Filled old) => old.share != share;
}

class _Gold extends CustomPainter {
  const _Gold(this.share);
  final double share;
  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & Size(size.width * share, size.height);
    canvas.drawRect(
      box,
      Paint()
        ..shader = MoltenGold.shader(
          box,
          seconds: share * 1.1,
          grain: size.height,
          along: true,
        ),
    );
  }

  @override
  bool shouldRepaint(_Gold old) => old.share != share;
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
