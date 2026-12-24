import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;

import '../data/models.dart';
import '../desktop/desktop_core.dart';
import 'components.dart';

/// One title on a list.
class ShelfTitle {
  const ShelfTitle(this.anime, {this.caption, this.progress, this.onFocused});
  final Anime anime;
  final String? caption;
  final double? progress;
  final VoidCallback? onFocused;
}

/// One list on the shelf, named by its AniList status.
class ShelfList {
  const ShelfList(this.status, this.titles);
  final String status;
  final List<ShelfTitle> titles;

  /// Every list the shelf can hold, in its order, with its name and kanji.
  static const names = {
    'PLANNING': ('Planning', '予'),
    'CURRENT': ('Watching', '観'),
    'PAUSED': ('Paused', '休'),
    'COMPLETED': ('Completed', '済'),
    'DROPPED': ('Dropped', '棄'),
  };
  String get name => names[status]!.$1;
  String get kanji => names[status]!.$2;
}

/// All your lists on one shelf, each behind a book spine. The spine of the
/// list you are in stays at the left edge while its covers pass, and opens a
/// menu that jumps to another list.
class ListShelf extends StatefulWidget {
  const ListShelf({
    super.key,
    required this.id,
    required this.lists,
    required this.isTV,
    required this.onOpen,
    this.start = '',
    this.onPicked,
    this.autofocus = false,
  });

  /// Tells the covers of two shelves apart.
  final String id;
  final List<ShelfList> lists;
  final bool isTV, autofocus;
  final ValueChanged<Anime> onOpen;

  /// The status of the list to open at, and what the menu picked.
  final String start;
  final ValueChanged<String>? onPicked;

  /// Covers a list shows before its "Show all" tile.
  static const few = 10;
  @override
  State<ListShelf> createState() => _ListShelfState();
}

/// One place on the shelf: a spine, a cover or a "Show all" tile.
typedef _Slot = ({int list, int title, double start, double width});

class _ListShelfState extends State<ListShelf> {
  static const spine = -1;
  final scroll = ScrollController();
  final row = GlobalKey<RemoteFocusRowState>();
  final spines = <String, GlobalKey>{};
  final whole = <String>{};
  bool placed = false;

  /// The list whose menu is open.
  int? opened;

  // Worked out by each build.
  List<_Slot> slots = [];
  double side = 0, gap = 0, spineWidth = 0, coverHeight = 0, end = 0;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  bool folds(ShelfList l) =>
      l.titles.length > ListShelf.few + 1 && !whole.contains(l.status);

  void measure(double cover) {
    slots = [];
    var at = side;
    void add(int list, int title, double width) {
      slots.add((list: list, title: title, start: at, width: width));
      at += width + gap;
    }

    for (final (i, l) in widget.lists.indexed) {
      add(i, spine, spineWidth);
      final shown = folds(l) ? ListShelf.few + 1 : l.titles.length;
      for (var t = 0; t < shown; t++) {
        add(i, t, cover);
      }
    }
    end = at - gap + side;
  }

  int spineSlot(int list) =>
      slots.indexWhere((s) => s.list == list && s.title == spine);

  /// Where the shelf has to scroll for [list] to start at the left edge.
  double offsetOf(int list) => math.min(
    slots[spineSlot(list)].start - side,
    scroll.position.maxScrollExtent,
  );

  Future<void> jump(int list) async {
    final target = offsetOf(list);
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(target);
    } else {
      await scroll.animateTo(
        target,
        duration: KageMotion.slow,
        curve: KageMotion.move,
      );
    }
  }

  Future<void> openMenu(int list) async {
    final lists = widget.lists;
    if (lists.length < 2) return jump(list);
    final screen = MediaQuery.sizeOf(context);
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    Rect place() {
      final box =
          spines[lists[list].status]!.currentContext!.findRenderObject()!
              as RenderBox;
      return box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    }

    final width = widget.isTV ? 300.0 : 236.0;
    // Too far right for the menu to fit beside it: bring the list over.
    if (place().right + gap + width > screen.width - 8) await jump(list);
    if (!mounted) return;
    final from = place();
    final left = from.right + gap;
    final rowHeight = math.max(
      widget.isTV ? 44.0 : 48.0,
      (coverHeight - 16) / 4,
    );
    setState(() => opened = list);
    final picked = await showMenu<int>(
      context: context,
      requestFocus: true,
      color: panel,
      constraints: BoxConstraints.tightFor(width: width),
      position: RelativeRect.fromLTRB(
        left,
        from.top,
        overlay.size.width - left - width,
        0,
      ),
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: lineStrong),
        borderRadius: BorderRadius.circular(KageRadius.menu),
      ),
      items: [
        for (final (i, l) in lists.indexed)
          PopupMenuItem(
            value: i,
            height: rowHeight,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: _MenuRow(l, selected: i == list),
          ),
      ],
    );
    if (!mounted) return;
    setState(() => opened = null);
    if (picked != null) {
      widget.onPicked?.call(lists[picked].status);
      await jump(picked);
    }
    // The page behind a menu takes no focus until the frame after it closes.
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) row.currentState?.focusItem(spineSlot(picked ?? list));
  }

  /// Opens at the list picked last time, unless the shelf already kept its
  /// place from before.
  void placeOnce() {
    if (placed) return;
    placed = true;
    final list = widget.lists.indexWhere((l) => l.status == widget.start);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      if (scroll.offset == 0 && list > 0) scroll.jumpTo(offsetOf(list));
      // The spines were placed before the kept offset was known.
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      side = widget.isTV ? 48 : 20;
      gap = widget.isTV ? 26 : 12;
      final cover = isDesktop
          ? fittedCardWidth(box.maxWidth, 200, padding: side, gap: gap)
          : widget.isTV
          ? 180.0
          : 132.0;
      final height = cover * (widget.isTV ? 194 / 143 : 184 / 132);
      coverHeight = height;
      final text = MediaQuery.textScalerOf(context).scale(1);
      // As tall as a cover with its title, so the name has room.
      final spineHeight =
          height + 12 + (widget.isTV ? 56 : 62) * text.clamp(1, 1.3);
      spineWidth = spineHeight * .225;
      measure(cover);
      placeOnce();
      // On a phone the last list can come up to the left edge too, however
      // short it is.
      final last = slots[spineSlot(widget.lists.length - 1)].start - side;
      final tail = widget.isTV
          ? side
          : math.max(side, side + last + box.maxWidth - end);
      return SizedBox(
        height: height + 23 + 103 * text,
        child: RemoteFocusRow(
          key: row,
          isTV: widget.isTV,
          controller: scroll,
          itemCount: slots.length,
          place: (i) {
            final s = slots[i];
            return (
              // A cover stops right of the spine that stays, not under it.
              s.start - (s.title == spine ? side : side + spineWidth + gap),
              s.start + s.width,
            );
          },
          child: ListenableBuilder(
            listenable: scroll,
            child: covers(height, tail),
            builder: (context, covers) {
              final at = spinesAt(), here = current(at);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Semantics(
                    sortKey: const OrdinalSortKey(1),
                    child: ClipRect(
                      clipper: _RightOf(at[here] + spineWidth + 4),
                      child: covers,
                    ),
                  ),
                  for (final (i, l) in widget.lists.indexed)
                    Positioned(
                      left: at[i],
                      top: 15,
                      width: spineWidth,
                      height: spineHeight,
                      child: Semantics(
                        sortKey: const OrdinalSortKey(0),
                        child: NoteSpot(
                          i == here ? 'lists' : '',
                          child: RemoteFocusItem(
                            index: spineSlot(i),
                            child: FocusBox(
                              key: spines.putIfAbsent(l.status, GlobalKey.new),
                              isTV: widget.isTV,
                              outsideFrame: true,
                              radius: KageRadius.poster,
                              semanticLabel:
                                  '${l.name}, ${l.titles.length} '
                                  '${l.titles.length == 1 ? 'title' : 'titles'}',
                              autofocus: widget.autofocus && i == 0,
                              onFocused: () {
                                final x = spinesAt()[i];
                                if (x < 0 || x + spineWidth > box.maxWidth) {
                                  unawaited(jump(i));
                                }
                              },
                              semanticHint: widget.lists.length > 1
                                  ? 'Choose a list'
                                  : null,
                              onPressed: () => unawaited(openMenu(i)),
                              child: _Spine(
                                l,
                                height: spineHeight,
                                menu: widget.lists.length > 1,
                                current: i == here,
                                open: opened == i,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
    },
  );

  /// Where each spine stands now. The one of the current list stays at the
  /// left edge until the next one pushes it out.
  List<double> spinesAt() {
    final offset = scroll.hasClients ? scroll.offset : 0.0;
    final at = [
      for (var i = 0; i < widget.lists.length; i++)
        slots[spineSlot(i)].start - offset,
    ];
    for (var i = 0; i < at.length; i++) {
      if (at[i] >= side) continue;
      // Gone from the screen, margin and all, once the next one is in place.
      final next = i + 1 < at.length ? at[i + 1] : double.infinity;
      final left = ((next - side) / (spineWidth + gap)).clamp(0.0, 1.0);
      at[i] = side - (side + spineWidth) * (1 - left);
    }
    return at;
  }

  int current(List<double> at) =>
      math.max(0, at.lastIndexWhere((x) => x <= side + .5));

  Widget covers(double height, double tail) => ListView.custom(
    key: PageStorageKey('lists-${widget.id}'),
    controller: scroll,
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    padding: EdgeInsets.fromLTRB(side, 15, math.max(0, tail - gap), 8),
    itemExtentBuilder: (i, _) => i < slots.length ? slots[i].width + gap : null,
    childrenDelegate: _Places(
      (context, i) {
        final s = slots[i];
        if (s.title == spine) return const SizedBox.shrink();
        final l = widget.lists[s.list];
        final more = folds(l) && s.title == ListShelf.few;
        return Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: s.width,
            child: RemoteFocusItem(
              index: i,
              child: more
                  ? showAll(l, i, height)
                  : card(l, l.titles[s.title], s),
            ),
          ),
        );
      },
      childCount: slots.length,
      length: end - 2 * side + gap,
    ),
  );

  Widget card(ShelfList l, ShelfTitle t, _Slot s) => PosterCard(
    key: ValueKey('${widget.id}-${l.status}-${t.anime.key}'),
    anime: t.anime,
    cropped: true,
    width: s.width,
    isTV: widget.isTV,
    onOpen: () => widget.onOpen(t.anime),
    onFocused: t.onFocused,
    caption: t.caption,
    progress: t.progress,
  );

  Widget showAll(ShelfList l, int slot, double height) => FocusBox(
    key: ValueKey('${widget.id}-${l.status}-all'),
    isTV: widget.isTV,
    outsideFrame: true,
    radius: KageRadius.poster,
    semanticLabel: 'Show all ${l.titles.length} in ${l.name}',
    onPressed: () {
      setState(() => whole.add(l.status));
      // The cover that takes the tile's place takes its focus too.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) row.currentState?.focusItem(slot);
      });
    },
    child: Container(
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(KageRadius.poster),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '+${l.titles.length - ListShelf.few}',
            style: mono.copyWith(fontSize: 26, color: fgBright),
          ),
          const SizedBox(height: 6),
          Text('Show all', style: uiStyle(context, size: 15, color: muted)),
        ],
      ),
    ),
  );
}

/// Knows how long the shelf is. A list guesses that from the items on screen,
/// and spines and covers differ, so a jump to the last list fell short.
class _Places extends SliverChildBuilderDelegate {
  _Places(super.builder, {super.childCount, required this.length});
  final double length;
  @override
  double? estimateMaxScrollOffset(
    int firstIndex,
    int lastIndex,
    double leadingScrollOffset,
    double trailingScrollOffset,
  ) => length;
}

/// Hides the covers that have passed behind the spine at the left edge.
class _RightOf extends CustomClipper<Rect> {
  const _RightOf(this.left);
  final double left;
  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(left, -40, size.width + 40, size.height + 40);
  @override
  bool shouldReclip(_RightOf old) => old.left != left;
}

/// A list's name down the spine of a book, letters upright. Everything on it
/// is sized by the spine.
class _Spine extends StatelessWidget {
  const _Spine(
    this.list, {
    required this.height,
    required this.menu,
    required this.current,
    required this.open,
  });
  final ShelfList list;
  final double height;

  /// The list you are in reads brighter than the others.
  final bool current;

  /// Whether pressing it opens a menu, and whether that is open.
  final bool menu, open;

  /// The longest name sets the size of the letters on every spine.
  static final _longest = ShelfList.names.values
      .map((n) => n.$1.length)
      .reduce(math.max);

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.only(top: height * .03, bottom: height * .015),
    decoration: BoxDecoration(
      color: open ? selectedPanel : panel,
      border: Border.all(color: open ? lineStrong : line),
      borderRadius: BorderRadius.circular(KageRadius.poster),
    ),
    child: Column(
      children: [
        MediaQuery.withNoTextScaling(
          child: KanjiMark(list.kanji, size: height * .115),
        ),
        SizedBox(height: height * .03),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final step = box.maxHeight / _longest;
              return Column(
                children: [
                  for (final letter in list.name.toUpperCase().characters)
                    SizedBox(
                      height: step,
                      child: Center(
                        child: Text(
                          letter,
                          textScaler: TextScaler.noScaling,
                          // Every letter here is about as wide as the next,
                          // so none looks thin in the column.
                          style: TextStyle(
                            fontFamily: 'RedHatMono',
                            fontWeight: FontWeight.w700,
                            fontSize: step / 1.22,
                            height: 1,
                            color: current ? fgBright : muted,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        SizedBox(height: height * .02),
        if (menu)
          Icon(
            LucideIcons.chevronDown,
            size: height * .07,
            color: open ? accentText : muted,
          ),
      ],
    ),
  );
}

class _MenuRow extends StatefulWidget {
  const _MenuRow(this.list, {required this.selected});
  final ShelfList list;
  final bool selected;
  @override
  State<_MenuRow> createState() => _MenuRowState();
}

class _MenuRowState extends State<_MenuRow> {
  @override
  void initState() {
    super.initState();
    if (!widget.selected) return;
    // The remote starts on the list you are in.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Focus.of(context).requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 40),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: widget.selected ? selectedPanel : null,
      borderRadius: BorderRadius.circular(KageRadius.md),
    ),
    child: Row(
      children: [
        KanjiMark(
          widget.list.kanji,
          size: 24,
          color: widget.selected ? shu : muted,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            widget.list.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: uiStyle(
              context,
              weight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              color: widget.selected ? fgBright : fg,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${widget.list.titles.length}',
          style: mono.copyWith(
            fontSize: uiStyle(context, size: 15).fontSize,
            color: muted,
          ),
        ),
      ],
    ),
  );
}
