// The book that opens over the lower half of the page: bookmarks with a kanji
// and its word stick out of it, at the top on a phone and at the left side
// where there is room, and a page turns over when another is pulled.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../data/sounds.dart';
import 'components.dart';
import '../words/words.dart';

/// One page of it, with the bookmark that leads there.
class BookLeaf {
  const BookLeaf(this.kanji, this.label, this.build);
  final String kanji, label;
  final List<Widget> Function(BuildContext context) build;
}

/// What can be done with the whole thing it is about, at the foot of a page.
class BookEnd {
  const BookEnd(
    this.name,
    this.icon,
    this.label,
    this.onPressed, {
    this.hot = false,
    this.strong = false,
  });

  /// In its key.
  final String name;
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  /// Whether it takes something away, and whether it is what the page is for.
  final bool hot, strong;
}

class RulerBook extends StatefulWidget {
  const RulerBook({
    super.key,
    required this.leaves,
    required this.leaf,
    required this.onTurn,
    required this.end,
    required this.onClose,
    required this.onDrag,
    required this.onDropped,
    this.title = '',
  });

  /// What it is about. Empty for the whole app, whose pages have names enough.
  final String title;
  final List<BookLeaf> leaves;
  final int leaf;
  final ValueChanged<int> onTurn;
  final Widget end;
  final VoidCallback onClose;

  /// Its top edge pulled by so much, and let go with this speed.
  final ValueChanged<double> onDrag, onDropped;

  /// Whether there is room for the bookmarks at its side.
  static bool sideways(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 700;

  @override
  State<RulerBook> createState() => _RulerBookState();
}

class _RulerBookState extends State<RulerBook> with TickerProviderStateMixin {
  late final opens = AnimationController(
    vsync: this,
    duration: KageMotion.bookOpen,
  );
  late final turns =
      AnimationController(vsync: this, duration: KageMotion.bookTurn)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) setState(() => old = null);
        });

  /// The page that is turning away.
  int? old;
  bool started = false;
  final marks = <String, GlobalKey>{};

  int get at => widget.leaf.clamp(0, widget.leaves.length - 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (started) return;
    started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      opens.value = 1;
    } else {
      opens.forward();
    }
  }

  @override
  void didUpdateWidget(RulerBook before) {
    super.didUpdateWidget(before);
    if (before.leaf == widget.leaf) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => showMark());
    if (MediaQuery.disableAnimationsOf(context)) return;
    if (before.leaf >= widget.leaves.length) return;
    old = before.leaf;
    turns.forward(from: 0);
  }

  /// Brings the bookmark of the open page into sight.
  void showMark() {
    if (!mounted) return;
    final mark = marks[widget.leaves[at].kanji]?.currentContext;
    if (mark == null) return;
    unawaited(
      Scrollable.ensureVisible(
        mark,
        alignment: .5,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : KageMotion.base,
        curve: KageMotion.enter,
      ),
    );
  }

  void turnTo(int i) {
    if (i == at || i < 0 || i >= widget.leaves.length) return;
    Sounds.instance.play(Sound.card);
    widget.onTurn(i);
  }

  @override
  void dispose() {
    opens.dispose();
    turns.dispose();
    super.dispose();
  }

  Widget leafPage(BuildContext context, int i) {
    final leaf = widget.leaves[i];
    return _Paper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head(context, widget.title.isNotEmpty ? widget.title : leaf.label),
          Expanded(
            child: GestureDetector(
              // What slides sideways by itself takes the finger first.
              onHorizontalDragEnd: (end) {
                final speed = end.primaryVelocity ?? 0;
                if (speed.abs() > 250) turnTo(at + (speed < 0 ? 1 : -1));
              },
              child: ListView(
                key: PageStorageKey('book-page-${leaf.kanji}'),
                padding: const EdgeInsets.fromLTRB(20, 0, 18, 18),
                // What a finger drags must not be thrown away under it.
                scrollCacheExtent: const ScrollCacheExtent.pixels(600),
                children: leaf.build(context),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 18, 6),
            child: widget.end,
          ),
        ],
      ),
    );
  }

  /// The top of a page: its name, what it is pulled by, and the way out.
  Widget head(BuildContext context, String name) => GestureDetector(
    key: const Key('book-head'),
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onVerticalDragUpdate: (at) => widget.onDrag(at.delta.dy),
    onVerticalDragEnd: (end) => widget.onDropped(end.primaryVelocity ?? 0),
    onVerticalDragCancel: () => widget.onDropped(0),
    child: Column(
      children: [
        const SizedBox(height: 7),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: fgBright.withValues(alpha: .28),
            borderRadius: BorderRadius.circular(KageRadius.full),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 6, 0),
          child: Row(
            children: [
              Expanded(
                child: Heading(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: roleStyle(
                      context,
                      TextRole.heading,
                      color: fgBright,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              FocusBox(
                key: const Key('book-close'),
                semanticLabel: tr('Close'),
                radius: KageRadius.sm,
                frameGap: 0,
                onPressed: widget.onClose,
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(LucideIcons.x, size: 22, color: muted),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  /// Turned by [angle] about its spine.
  static Matrix4 swung(double angle) => Matrix4.identity()
    ..setEntry(3, 2, .0009)
    ..rotateY(angle);

  Widget mark(BuildContext context, int i, {required bool side}) {
    final leaf = widget.leaves[i], on = i == at;
    final ink = on
        ? readableOn(context.accent, bgDeep, fgBright, 4.5)
        : fgBright;
    const round = Radius.circular(KageRadius.sm);
    return AnimatedPadding(
      key: marks.putIfAbsent(leaf.kanji, GlobalKey.new),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : KageMotion.base,
      curve: KageMotion.enter,
      padding: side
          ? EdgeInsets.only(left: on ? 0 : 10, bottom: 4)
          : EdgeInsets.only(top: on ? 0 : 6, right: 4),
      child: FocusBox(
        key: Key('leaf-${leaf.kanji}'),
        selected: on,
        autofocus: on && started && opens.value == 0,
        semanticLabel: leaf.label,
        radius: KageRadius.xs,
        frameGap: 0,
        onPressed: () => turnTo(i),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: on ? context.accent : panelRaised,
            borderRadius: side
                ? const BorderRadius.horizontal(left: round)
                : const BorderRadius.vertical(top: round),
          ),
          child: Row(
            mainAxisSize: side ? MainAxisSize.max : MainAxisSize.min,
            children: [
              KanjiMark(leaf.kanji, size: 21, color: ink),
              const SizedBox(width: KageSpace.s2),
              Flexible(
                child: Text(
                  leaf.label,
                  maxLines: side ? 2 : 1,
                  style: uiStyle(
                    context,
                    size: 15,
                    height: 1.15,
                    weight: FontWeight.w600,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget bookmarks(BuildContext context, {required bool side}) {
    final all = [
      for (var i = 0; i < widget.leaves.length; i++)
        mark(context, i, side: side),
    ];
    return FocusTraversalGroup(
      child: side
          ? SizedBox(
              width: 156,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: all,
                ),
              ),
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: all,
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final many = widget.leaves.length > 1, now = at;
    final side = RulerBook.sideways(context);
    // Made once, so that turning only moves them.
    final page = leafPage(context, now);
    final before = switch (old) {
      final old? when old < widget.leaves.length => leafPage(context, old),
      _ => null,
    };
    return AnimatedBuilder(
      animation: opens,
      builder: (context, child) {
        final way = KageMotion.enter.transform(opens.value);
        return Opacity(
          opacity: math.min(1, opens.value * 3),
          child: Transform.translate(
            offset: Offset(0, 30 * (1 - way)),
            child: child,
          ),
        );
      },
      child: Flex(
        direction: side ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (many) bookmarks(context, side: side),
          Expanded(
            child: AnimatedBuilder(
              animation: Listenable.merge([opens, turns]),
              builder: (context, _) {
                final open = KageMotion.enter.transform(opens.value);
                final turn = KageMotion.pageSwing.transform(turns.value);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Transform(
                      key: ValueKey(widget.leaves[now].kanji),
                      transform: swung((1 - open) * -70 * math.pi / 180),
                      child: page,
                    ),
                    if (before != null)
                      IgnorePointer(
                        key: ValueKey(widget.leaves[old!].kanji),
                        child: Transform(
                          transform: swung(turn * -104 * math.pi / 180),
                          child: turn > .86 ? const SizedBox.expand() : before,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A page with the edges of those under it, darker where it goes into the
/// spine.
class _Paper extends StatelessWidget {
  const _Paper({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const corners = BorderRadius.horizontal(
      left: Radius.circular(KageRadius.xs),
      right: Radius.circular(KageRadius.md),
    );
    final paper = Color.lerp(panel, fgBright, .07)!;
    BoxShadow edge(double off, double light) => BoxShadow(
      color: Color.lerp(panel, fgBright, light)!,
      offset: Offset(off, off),
      spreadRadius: -off / 3,
    );
    return Padding(
      // The edges stay on the screen.
      padding: const EdgeInsets.only(right: 5, bottom: 5),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: corners,
          boxShadow: [
            const BoxShadow(
              color: scrim,
              offset: Offset(0, 14),
              blurRadius: 34,
            ),
            edge(6, .16),
            edge(3, .26),
          ],
        ),
        child: ClipRRect(
          borderRadius: corners,
          child: DecoratedBox(
            decoration: BoxDecoration(color: paper),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [bgDeep.withValues(alpha: .6), bgDeepClear],
                  stops: const [0, .09],
                ),
              ),
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
