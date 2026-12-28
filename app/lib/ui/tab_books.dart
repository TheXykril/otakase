import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/sounds.dart';
import 'components.dart';

/// One of the [TabBooks].
class TabBook {
  const TabBook(
    this.id,
    this.icon,
    this.kanji,
    this.title,
    this.onOpen, {
    this.caption = '',
    this.waiting = false,
    this.lit = false,
  });
  final String id, kanji, title, caption;
  final IconData icon;
  final VoidCallback onOpen;

  /// Whether something there waits to be seen.
  final bool waiting;

  /// Whether it stands out without that.
  final bool lit;
}

/// Books that slide up from behind a phone's tabs while a finger holds one of
/// them. The finger goes on to a book and lets go there; anywhere else they go
/// back. A screen reader opens them without a finger, so they stay for it.
class TabBooks extends StatefulWidget {
  const TabBooks({
    super.key,
    required this.books,
    required this.open,
    required this.bottom,
    required this.side,
  });
  final List<TabBook> Function() books;

  /// Told whether they are out.
  final ValueNotifier<bool> open;

  /// From the bottom and the side of the page to the tabs' top corner.
  final double bottom, side;

  @override
  State<TabBooks> createState() => TabBooksState();
}

class TabBooksState extends State<TabBooks>
    with SingleTickerProviderStateMixin {
  late final rise = AnimationController(
    vsync: this,
    duration: KageMotion.slow,
    reverseDuration: KageMotion.base,
  );
  List<TabBook> books = const [];
  final places = <String, GlobalKey>{};
  String? under;

  bool get isOpen =>
      rise.status == AnimationStatus.forward ||
      rise.status == AnimationStatus.completed;

  @override
  void dispose() {
    rise.dispose();
    super.dispose();
  }

  void open() {
    if (isOpen) return;
    HapticFeedback.mediumImpact();
    Sounds.instance.play(Sound.sheet);
    setState(() {
      books = widget.books();
      under = null;
    });
    widget.open.value = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      rise.value = 1;
    } else {
      rise.forward();
    }
  }

  void close() {
    if (rise.isDismissed) return;
    setState(() => under = null);
    widget.open.value = false;
    if (MediaQuery.disableAnimationsOf(context)) {
      rise.value = 0;
    } else {
      rise.reverse();
    }
  }

  /// The finger that opened them is at [global] now.
  void point(Offset global) {
    String? found;
    for (final book in books) {
      final box = places[book.id]?.currentContext?.findRenderObject();
      if (box is RenderBox &&
          (Offset.zero & box.size).contains(box.globalToLocal(global))) {
        found = book.id;
      }
    }
    if (found == under) return;
    if (found != null) HapticFeedback.selectionClick();
    setState(() => under = found);
  }

  void letGo() {
    final book = books.where((b) => b.id == under).firstOrNull;
    book == null ? close() : pick(book);
  }

  void pick(TabBook book) {
    close();
    book.onOpen();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: rise,
    builder: (context, _) {
      if (rise.isDismissed) return const SizedBox.shrink();
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: close,
              onVerticalDragStart: (_) => close(),
              child: Semantics(
                button: true,
                label: MaterialLocalizations.of(context)
                    .modalBarrierDismissLabel,
                child: FadeTransition(
                  opacity: rise,
                  child: ColoredBox(color: scrim),
                ),
              ),
            ),
          ),
          Positioned(
            left: widget.side,
            right: widget.side,
            bottom: widget.bottom,
            top: 0,
            // Nothing of them shows through the tabs they come from.
            child: ClipRect(
              child: Align(
                alignment: Alignment.bottomRight,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 290),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: KageSpace.s2),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (i, book) in books.indexed) _book(i, book),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _book(int index, TabBook book) {
    // The one on top leaves the tabs first.
    final late = index / books.length * .4;
    final moved = CurvedAnimation(
      parent: rise,
      curve: Interval(late, late + .6, curve: KageMotion.enter),
      reverseCurve: KageMotion.exit,
    );
    final chosen = under == book.id, lit = book.waiting || book.lit;
    return SlideTransition(
      position: Tween(
        begin: Offset(0, books.length - index + .3),
        end: Offset.zero,
      ).animate(moved),
      child: FrameOutdent(
        by: 3,
        child: FocusBox(
          key: ValueKey('tab-book-${book.id}'),
          isTV: false,
          radius: KageRadius.spine,
          frameGap: 1,
          onPressed: () => pick(book),
          child: BookTile(
            key: places.putIfAbsent(book.id, GlobalKey.new),
            height: 62,
            bandWidth: 62,
            bandColor: chosen ? context.accent : panelRaised,
            edge: chosen || lit ? context.accent : lineStrong,
            color: panel,
            band: WaitingDot(
              key: ValueKey('tab-book-dot-${book.id}'),
              shown: book.waiting,
              color: chosen ? bgDeep : null,
              child: Icon(book.icon, size: 24, color: chosen ? bgDeep : fg),
            ),
            title: book.title,
            caption: book.caption,
            lines: 2,
            captionColor: lit ? fgBright : muted,
            trailing: KanjiMark(book.kanji, size: 26),
          ),
        ),
      ),
    );
  }
}
