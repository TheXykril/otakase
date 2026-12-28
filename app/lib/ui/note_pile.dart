import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../data/sounds.dart';
import 'components.dart';
import 'gold.dart';
import '../words/words.dart';

/// One card of a [NotePile].
class PileNote {
  const PileNote({
    required this.id,
    required this.headline,
    required this.child,
    this.onClear,
  });
  final String id;

  /// What a screen reader says when the card comes up from behind.
  final String headline;
  final Widget child;

  /// Called when it was swept off sideways. A card without it stays: it
  /// springs back.
  final VoidCallback? onClear;
}

/// Cards piled on each other: a swipe up or down goes between them, one
/// sideways clears the card in front. A new card comes up from behind and
/// sinks back, so nothing moves away under a finger. Its edge stays gold until
/// it was in front.
class NotePile extends StatefulWidget {
  const NotePile(this.notes, {super.key});
  final List<PileNote> notes;

  static double cardHeight(BuildContext context) =>
      76 + roomForText(context, 44);

  /// How much of the page [count] cards cover.
  static double heightOf(BuildContext context, int count) => count == 0
      ? 0
      : cardHeight(context) + _edge * math.min(count - 1, _edges);

  @override
  State<NotePile> createState() => _NotePileState();
}

/// How much of a card shows over the one before it, and of how many.
const _edge = 9.0, _edges = 2;

/// How far up the front card is lifted before it goes to the back.
const _lift = 92.0;

/// How much of a card stays behind the front one when it comes up: the room
/// under its words.
const _tucked = 10.0;

/// The room beside the cards; the dots are in it.
const _side = 20.0;

/// How fast a finger leaves the card for a short swipe to count.
const _fling = 500.0;

double _part(double value, double from, double to) =>
    ((value - from) / (to - from)).clamp(0, 1);

/// A card that is on its way out, [from] and [to] being its place sideways.
typedef _Leaving = ({PileNote note, double from, double to});

class _NotePileState extends State<NotePile> with TickerProviderStateMixin {
  List<PileNote> cards = const [];

  /// The card in front. Between two whole numbers the first of them is being
  /// lifted off the second.
  late final turn = AnimationController.unbounded(vsync: this);

  /// How far the front card is pulled sideways.
  late final slide = AnimationController.unbounded(vsync: this);

  /// How far the second card has come up.
  late final peek = AnimationController(vsync: this, duration: KageMotion.slow);

  /// From 1 to 0 while the cards close a gap or make room.
  late final settle = AnimationController(
    vsync: this,
    duration: KageMotion.slow,
  );

  /// From 0 to 1 while a card leaves.
  late final leave = AnimationController(vsync: this, duration: KageMotion.slow)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) setState(() => leaving = null);
    });
  late final moving = Listenable.merge([turn, slide, peek, settle, leave]);

  /// How much deeper each card lay before the pile changed.
  Map<String, double> moved = const {};
  _Leaving? leaving;
  Timer? peeking;

  /// The cards that came while others were here and were not in front yet.
  final unseen = <String>{};

  /// Where the drag that is going on began, and how far it pulled.
  int held = 0;
  double pulled = 0, width = 0;

  int get front => cards.isEmpty ? 0 : turn.value.round() % cards.length;

  @override
  void initState() {
    super.initState();
    cards = widget.notes;
  }

  @override
  void didUpdateWidget(NotePile old) {
    super.didUpdateWidget(old);
    take(widget.notes);
  }

  @override
  void dispose() {
    peeking?.cancel();
    for (final c in [turn, slide, peek, settle, leave]) {
      c.dispose();
    }
    super.dispose();
  }

  void run(
    AnimationController c,
    double target, {
    Curve curve = KageMotion.enter,
    VoidCallback? then,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) {
      c.value = target;
      then?.call();
      return;
    }
    final going = c.animateTo(target, duration: KageMotion.slow, curve: curve);
    if (then != null) unawaited(going.then((_) => then()));
  }

  /// Puts the pile in order for [notes]: cards that were there keep their
  /// places, new ones go behind the front one. One that can't be cleared,
  /// such as what a TV starts to play, comes to the front itself.
  void take(List<PileNote> notes, {_Leaving? cleared}) {
    final given = {for (final n in notes) n.id: n};
    final had = {for (final c in cards) c.id};
    if (had.length == given.length && had.every(given.containsKey)) {
      cards = [for (final c in cards) given[c.id]!];
      return;
    }
    final before = {
      for (var i = 0; i < cards.length; i++)
        cards[i].id: ((i - front) % cards.length).toDouble(),
    };
    final next = [for (final c in cards) ?given[c.id]];
    final ahead = [
      for (var i = 0; i < cards.length; i++) cards[(front + i) % cards.length],
    ].where((c) => given.containsKey(c.id)).firstOrNull;
    final gone = cards.isEmpty || given.containsKey(cards[front].id)
        ? null
        : cards[front];
    final fresh = notes.where((n) => !had.contains(n.id)).toList();
    var at = 0;
    PileNote? looksOut;
    if (ahead == null) {
      next.addAll(fresh);
    } else {
      at = next.indexWhere((c) => c.id == ahead.id);
      final lead = fresh.where((n) => n.onClear == null).firstOrNull;
      final behind = [
        for (final n in fresh)
          if (n != lead) n,
      ];
      next.insertAll(at + 1, behind);
      if (lead != null) {
        next.insert(at, lead);
      } else {
        looksOut = behind.firstOrNull;
      }
    }
    unseen
      ..addAll([for (final n in fresh) n.id])
      ..retainAll(given.keys)
      ..remove(next.elementAtOrNull(at)?.id);
    if (given.containsKey(leaving?.note.id)) leaving = null;
    if (cleared != null || gone != null) {
      leaving = cleared ?? (note: gone!, from: slide.value, to: slide.value);
      leave.value = 0;
      run(leave, 1);
    }
    cards = next;
    held = at;
    turn.value = at.toDouble();
    slide.value = pulled = 0;
    moved = {
      for (var i = 0; i < next.length; i++)
        next[i].id:
            (before[next[i].id] ?? (i - at) % next.length - 1) -
            (i - at) % next.length,
    };
    settle.value = 1;
    run(settle, 0);
    peeking?.cancel();
    if (looksOut == null) {
      peek.value = 0;
    } else {
      run(peek, 1);
      Sounds.instance.play(Sound.news);
      peeking = Timer(KageMotion.lookOut, () => run(peek, 0));
    }
  }

  void go(int by) {
    if (cards.length < 2) return;
    HapticFeedback.selectionClick();
    Sounds.instance.play(Sound.card);
    turnTo(front + by);
  }

  void turnTo(int card) {
    peeking?.cancel();
    if (peek.value > 0) run(peek, 0);
    run(
      turn,
      card.toDouble(),
      then: () {
        unseen.remove(cards.elementAtOrNull(front)?.id);
        turn.value = front.toDouble();
      },
    );
  }

  void clear([double way = 1]) {
    final note = cards[front];
    if (note.onClear == null) return;
    HapticFeedback.lightImpact();
    Sounds.instance.play(Sound.away);
    final cleared = (note: note, from: slide.value, to: way * (width + _side));
    note.onClear!();
    if (!mounted) return;
    setState(
      () => take([
        for (final n in cards)
          if (n.id != note.id) n,
      ], cleared: cleared),
    );
  }

  void endTurn(DragEndDetails end) {
    final speed = end.primaryVelocity ?? 0, by = turn.value - held;
    final way = speed.abs() > _fling
        ? -speed.sign
        : by.abs() > .35
        ? by.sign
        : 0.0;
    // Thrown back the way it came: it stays.
    if (way == 0 || by * way < 0) {
      turnTo(held);
    } else {
      HapticFeedback.selectionClick();
      Sounds.instance.play(Sound.card);
      turnTo(held + way.toInt());
    }
  }

  void pull(DragUpdateDetails drag) {
    pulled += drag.primaryDelta!;
    slide.value = cards[front].onClear == null
        ? pulled / (1 + pulled.abs() / 78)
        : pulled;
  }

  void endPull(DragEndDetails end) {
    final speed = end.primaryVelocity ?? 0;
    final far = pulled.abs() > width * .35;
    final thrown = speed.abs() > _fling && speed * pulled > 0;
    if (cards[front].onClear != null && (far || thrown)) {
      clear(pulled.sign);
    } else {
      run(slide, 0, curve: KageMotion.springBack);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty && leaving == null) return const SizedBox.shrink();
    final tall = NotePile.cardHeight(context);
    final out = tall - _tucked;
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SizedBox(
          height: tall + out,
          child: LayoutBuilder(
            builder: (context, box) {
              width = box.maxWidth;
              return AnimatedBuilder(
                animation: moving,
                builder: (context, _) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ...pile(tall, out),
                    if (cards.length > 1) dots(tall),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// The cards from the deepest to the one on top.
  List<Widget> pile(double tall, double out) {
    final n = cards.length, low = turn.value.floor(), up = turn.value - low;
    final placed = [
      for (var i = 0; i < n; i++)
        (
          card: i,
          rank: (i - low) % n,
          depth: switch ((
            (i - low) % n,
            (moved[cards[i].id] ?? 0) * settle.value,
          )) {
            (0, final gap) => gap - up,
            (final rank, final gap) => math.max(0.0, rank - up + gap),
          },
        ),
    ]..sort((a, b) => b.rank - a.rank);
    return [
      // The lifted card is already at the back too, or a pile of two or
      // three would find it there all at once.
      if (up > 0 && n <= 3)
        place(cards[low % n], n - up, tall, out, back: true, fade: up),
      for (final p in placed)
        if (p.depth < _edges + 1)
          place(
            cards[p.card],
            p.depth,
            tall,
            out,
            front: p.card == front,
            x: p.card == front ? slide.value : 0,
            rise: (p.card - front) % n == 1 ? peek.value : 0,
          ),
      if (leaving case final gone?)
        place(
          gone.note,
          0,
          tall,
          out,
          x: gone.from + (gone.to - gone.from) * leave.value,
          fade: gone.to == gone.from ? 1 - leave.value : 1,
        ),
    ];
  }

  Widget place(
    PileNote note,
    double depth,
    double tall,
    double out, {
    bool front = false,
    bool back = false,
    double x = 0,
    double rise = 0,
    double fade = 1,
  }) {
    final lifted = _part(-depth, 0, 1), deep = math.max(0.0, depth);
    final under = math.min(deep, _edges.toDouble());
    final inset = _side + 10 * under * (1 - .4 * rise);
    return Positioned(
      key: ValueKey(back ? '${note.id} at the back' : note.id),
      left: inset,
      right: inset,
      bottom: _edge * under * (1 - rise) + out * rise + _lift * lifted,
      height: tall,
      child: Opacity(
        opacity:
            fade *
            (1 - _part(lifted, .55, 1)) *
            (1 - _part(deep, 2, 3)) *
            (1 - _part(x.abs(), width * .6, width)),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.translationValues(x, 0, 0)
            ..rotateZ(x * .0002)
            ..scaleByDouble(1 - .05 * lifted, 1 - .05 * lifted, 1, 1),
          child: GestureDetector(
            // A screen reader has the card's own actions.
            excludeFromSemantics: true,
            onTap: front || back ? null : () => go(1),
            onVerticalDragStart: cards.length < 2
                ? null
                : (_) {
                    turn.stop();
                    held = turn.value.round();
                  },
            onVerticalDragUpdate: cards.length < 2
                ? null
                : (drag) =>
                      turn.value = (turn.value - drag.primaryDelta! / _lift)
                          .clamp(held - 1, held + 1),
            onVerticalDragEnd: cards.length < 2 ? null : endTurn,
            onHorizontalDragStart: (_) {
              slide.stop();
              pulled = slide.value;
            },
            onHorizontalDragUpdate: pull,
            onHorizontalDragEnd: endPull,
            child: card(note, under, front: front, rise: rise),
          ),
        ),
      ),
    );
  }

  Widget card(
    PileNote note,
    double under, {
    required bool front,
    required double rise,
  }) {
    final corners = BorderRadius.circular(KageRadius.spine);
    final many = cards.length > 1;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: [
          BoxShadow(
            color: scrim,
            offset: Offset(0, front ? 8 : 4),
            blurRadius: front ? 24 : 10,
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            ignoring: !front,
            child: ExcludeFocus(
              excluding: !front,
              child: ExcludeSemantics(
                excluding: !front,
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  label: many
                      ? tr('Card {front} of {cards}', {
                          'front': this.front + 1,
                          'cards': cards.length,
                        })
                      : null,
                  onDismiss: note.onClear == null ? null : clear,
                  customSemanticsActions: {
                    if (many) ...{
                      CustomSemanticsAction(label: tr('Next card')): () =>
                          go(1),
                      CustomSemanticsAction(label: tr('Previous card')): () =>
                          go(-1),
                    },
                    if (note.onClear != null)
                      CustomSemanticsAction(label: tr('Clear')): clear,
                  },
                  child: RepaintBoundary(child: _Rise(rise, child: note.child)),
                ),
              ),
            ),
          ),
          if (under > 0)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: bgDeep.withValues(alpha: .2 * under * (1 - rise)),
                  borderRadius: corners,
                ),
              ),
            ),
          if (under > 0 && unseen.contains(note.id))
            Opacity(
              opacity: math.min(1, under) * (1 - rise),
              child: ClipRRect(
                borderRadius: corners,
                child: const Align(
                  alignment: Alignment.topCenter,
                  child: GoldBar(1),
                ),
              ),
            ),
          if (rise > 0)
            Semantics(
              container: true,
              liveRegion: true,
              label: note.headline,
              child: const SizedBox.expand(),
            ),
        ],
      ),
    );
  }

  /// How many cards there are, and which one is in front.
  Widget dots(double tall) => Positioned(
    right: 4,
    bottom: 0,
    height: tall,
    child: ExcludeSemantics(
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(3),
          // Pages go by under them.
          decoration: BoxDecoration(
            color: bgDeep.withValues(alpha: .75),
            borderRadius: BorderRadius.circular(KageRadius.full),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: math.min(
              6,
              (tall - 6 - 5 * cards.length) / (cards.length - 1),
            ),
            children: [
              for (var i = 0; i < cards.length; i++)
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == front ? sealGold : lineStrong,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// How far the card around a widget has come up from behind the front one.
class _Rise extends InheritedWidget {
  const _Rise(this.value, {required super.child});
  final double value;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Rise>()?.value ?? 0;

  @override
  bool updateShouldNotify(_Rise old) => value != old.value;
}

/// How a card in the pile looks: a lying book with its picture first. While
/// it comes up from behind it has 新, new, in place of its button.
class PileCard extends StatelessWidget {
  const PileCard({
    super.key,
    required this.band,
    required this.title,
    required this.caption,
    required this.onPressed,
    this.bandWidth,
    this.tail = '',
    this._captionColor,
    this.icon,
    this.trailing,
    this.progress,
  });

  /// The picture or the kanji at the start, as wide as a [PileCover] or
  /// [bandWidth], such as a [PilePicture].
  final Widget band;
  final double? bandWidth;

  /// The first line. [tail] follows [title] and stays whole when that is too
  /// long, such as "episode 7". Large text has room for it only below.
  final String title, tail, caption;
  final Color? _captionColor;
  Color get captionColor => _captionColor ?? muted;

  /// Before the caption, in its colour.
  final IconData? icon;
  final Widget? trailing;

  /// A line at the bottom edge.
  final Widget? progress;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final large = largeText(context), rise = _Rise.of(context);
    final start = bandWidth ?? PileCover.widthOf(context);
    final end = rise < .5 ? trailing : const KanjiMark('新', size: 30);
    final first = uiStyle(
      context,
      size: 17,
      weight: FontWeight.w600,
      color: fgBright,
      height: 1.25,
    );
    return Material(
      color: panelRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KageRadius.spine),
        side: BorderSide(color: lineStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            container: true,
            button: true,
            child: InkWell(
              onTap: onPressed,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: start, child: band),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: first,
                              ),
                            ),
                            if (tail.isNotEmpty && !large)
                              Text(', $tail', style: first),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (icon != null) ...[
                              Icon(icon, size: 16, color: captionColor),
                              const SizedBox(width: 7),
                            ],
                            Expanded(
                              child: Text(
                                tail.isNotEmpty && large
                                    ? '${tail[0].toUpperCase()}${tail.substring(1)}, $caption'
                                    : caption,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: uiStyle(
                                  context,
                                  size: 15,
                                  color: captionColor,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (end == null)
                    const SizedBox(width: 14)
                  else
                    SizedBox(
                      width: 66,
                      child: Center(
                        child: Opacity(
                          opacity: (1 - 2 * rise).abs(),
                          child: end,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (progress != null)
            Positioned(left: start, right: 0, bottom: 0, child: progress!),
        ],
      ),
    );
  }
}

/// Text so large that a card has to do without some of its picture.
bool largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) > 1.3;

/// "episode 7" for [PileCard.tail], shorter where there is little room.
String episodeTail(BuildContext context, int episode) => tightActions(context)
    ? tr('ep {n}', {'n': episode})
    : tr('episode {n}', {'n': episode});

/// A wide picture for [PileCard.band]. While the card comes up it reaches on
/// under the words and fades there.
class PilePicture extends StatelessWidget {
  const PilePicture(this.picture, {super.key, required this.width});
  final String picture;

  /// The [PileCard.bandWidth].
  final double width;

  @override
  Widget build(BuildContext context) {
    final rise = _Rise.of(context), full = width * 1.44;
    final shown = width + (full - width) * rise;
    return OverflowBox(
      alignment: Alignment.centerLeft,
      minWidth: shown,
      maxWidth: shown,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              panelRaised.withValues(alpha: 0),
              panelRaised.withValues(alpha: rise),
            ],
            stops: const [.25, 1],
          ),
        ),
        child: ClipRect(
          child: OverflowBox(
            minWidth: full,
            maxWidth: full,
            child: CoverImage(
              picture,
              width: full,
              height: NotePile.cardHeight(context),
              banner: true,
            ),
          ),
        ),
      ),
    );
  }
}

/// A cover with the spine of a book beside it, for [PileCard.band].
class PileCover extends StatelessWidget {
  const PileCover(this.cover, {super.key, this.icon = LucideIcons.film});
  final String cover;

  /// In place of a missing cover.
  final IconData icon;

  static const _spine = 22.0, _front = 53.0;
  static double widthOf(BuildContext context) =>
      largeText(context) ? _front : _spine + _front;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!largeText(context))
        SizedBox(
          width: _spine,
          child: ColoredBox(
            color: bgDeep,
            child: Center(child: KanjiMark('任', size: 14)),
          ),
        ),
      Expanded(
        child: cover.isEmpty
            ? ColoredBox(
                color: panel,
                child: Icon(icon, color: muted),
              )
            : CoverImage(
                cover,
                width: _front,
                height: NotePile.cardHeight(context),
              ),
      ),
    ],
  );
}
