import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;

import '../data/models.dart';
import '../desktop/desktop_core.dart';
import 'book_spine.dart';
import 'components.dart';
import 'whole_list_page.dart';
import '../words/words.dart';

/// One title on a list.
class ShelfTitle {
  const ShelfTitle(
    this.anime, {
    this.caption,
    this.progress,
    this.left,
    this.onFocused,
  });
  final Anime anime;
  final String? caption;
  final double? progress;

  /// Episodes still to watch, where that is known.
  final int? left;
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
    'REPEATING': ('Rewatching', '再'),
    'PAUSED': ('Paused', '休'),
    'COMPLETED': ('Completed', '済'),
    'DROPPED': ('Dropped', '棄'),
  };

  /// The lists that hold something, those of [a] and [b] taking turns.
  static List<ShelfList> of(
    Map<String, List<ShelfTitle>> a, [
    Map<String, List<ShelfTitle>> b = const {},
  ]) => [
    for (final status in names.keys)
      if (dealt<ShelfTitle>([a[status] ?? [], b[status] ?? []])
          case final titles when titles.isNotEmpty)
        ShelfList(status, titles),
  ];

  /// The letters of the longest name.
  static int get longest =>
      names.values.map((n) => tr(n.$1).length).reduce(math.max);
  String get name => tr(names[status]!.$1);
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
    this.few = 10,
    this.size = 1,
    this.scored = false,
  });

  /// Tells the covers of two shelves apart.
  final String id;
  final List<ShelfList> lists;
  final bool isTV, autofocus;
  final ValueChanged<Anime> onOpen;

  /// The status of the list to open at, and what the menu picked.
  final String start;
  final ValueChanged<String>? onPicked;

  /// Covers a list shows before its "Show all" tile, which opens the whole
  /// list on a page of its own.
  final int few;

  /// How big the covers are, against the usual.
  final double size;
  final bool scored;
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

  /// What the page of a whole list shows, kept as new as the shelf.
  late final latest = ValueNotifier(widget.lists);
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

  @override
  void didUpdateWidget(ListShelf old) {
    super.didUpdateWidget(old);
    // A page that listens cannot be rebuilt while this one is.
    final lists = widget.lists;
    WidgetsBinding.instance.addPostFrameCallback((_) => latest.value = lists);
  }

  bool folds(ShelfList l) => l.titles.length > widget.few + 1;

  void openWhole(ShelfList l) => unawaited(
    Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => WholeListPage(
          lists: latest,
          status: l.status,
          isTV: widget.isTV,
          onOpen: widget.onOpen,
          scored: widget.scored,
        ),
      ),
    ),
  );

  void measure(double cover) {
    slots = [];
    var at = side;
    void add(int list, int title, double width) {
      slots.add((list: list, title: title, start: at, width: width));
      at += width + gap;
    }

    for (final (i, l) in widget.lists.indexed) {
      add(i, spine, spineWidth);
      final shown = folds(l) ? widget.few + 1 : l.titles.length;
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

  /// Where the shelf may come to rest under a finger: with a list or a whole
  /// cover at the left edge. The first cover of a list rests with its spine.
  List<_Rest> rests() {
    final last = scroll.position.maxScrollExtent;
    return [
      for (final s in slots)
        if (s.title != 0)
          (
            at: math.min(
              s.start - side - (s.title == spine ? 0 : spineWidth + gap),
              last,
            ),
            list: s.title == spine,
          ),
    ];
  }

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
    Rect place() => placeOf(context, spines[lists[list].status]!);
    final width = widget.isTV ? 300.0 : 236.0;
    // Too far right for the menu to fit beside it: bring the list over.
    if (place().right + gap + width > screen.width - 8) await jump(list);
    if (!mounted) return;
    final rowHeight = math.max(
      widget.isTV ? 44.0 : 48.0,
      (coverHeight - 16) / 4,
    );
    setState(() => opened = list);
    final picked = await openSpineMenu<int>(
      context,
      [
        for (final (i, l) in lists.indexed)
          PopupMenuItem(
            value: i,
            height: rowHeight,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SpineMenuRow(
              kanji: l.kanji,
              name: l.name,
              count: l.titles.length,
              selected: i == list,
            ),
          ),
      ],
      from: place(),
      gap: gap,
      width: width,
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
      if (widget.lists.isEmpty) return const SizedBox.shrink();
      side = widget.isTV ? 48 : 20;
      gap = widget.isTV ? 26 : 12;
      final cover = isDesktop
          ? fittedCardWidth(
              box.maxWidth,
              200 * widget.size,
              padding: side,
              gap: gap,
            )
          : (widget.isTV ? 180.0 : 132.0) * widget.size;
      final height = cover * (widget.isTV ? 194 / 143 : 184 / 132);
      coverHeight = height;
      final text = MediaQuery.textScalerOf(context).scale(1);
      // As tall as a cover with its title, so the name has room.
      final spineHeight =
          height + 12 + (widget.isTV ? 56 : 62) * text.clamp(1, 1.3);
      spineWidth = BookSpine.widthOf(spineHeight);
      measure(cover);
      placeOnce();
      // By finger and remote the last list can come up to the left edge too,
      // however short it is.
      final last = slots[spineSlot(widget.lists.length - 1)].start - side;
      final tail = isDesktop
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
              // The list with the remote on it is the one at the left edge.
              math.max(
                s.start + s.width,
                isDesktop
                    ? 0
                    : slots[spineSlot(s.list)].start - side + box.maxWidth,
              ),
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
                              semanticLabel: trn(
                                l.titles.length,
                                '{name}, {n} title',
                                '{name}, {n} titles',
                                {'name': l.name},
                              ),
                              autofocus: widget.autofocus && i == 0,
                              onFocused: () {
                                final x = spinesAt()[i];
                                if (x < 0 || x + spineWidth > box.maxWidth) {
                                  unawaited(jump(i));
                                }
                              },
                              semanticHint: widget.lists.length > 1
                                  ? tr('Choose a list')
                                  : null,
                              onPressed: () => unawaited(openMenu(i)),
                              child: BookSpine(
                                kanji: l.kanji,
                                name: l.name,
                                letters: ShelfList.longest,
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
    // A remote and a mouse wheel move the shelf in steps of their own.
    physics: widget.isTV || isDesktop ? null : _SnapPhysics(rests),
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    padding: EdgeInsets.fromLTRB(side, 15, math.max(0, tail - gap), 8),
    itemExtentBuilder: (i, _) => i < slots.length ? slots[i].width + gap : null,
    childrenDelegate: _Places(
      (context, i) {
        final s = slots[i];
        if (s.title == spine) return const SizedBox.shrink();
        final l = widget.lists[s.list];
        final more = folds(l) && s.title == widget.few;
        return Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: s.width,
            child: RemoteFocusItem(
              index: i,
              child: more ? showAll(l, height) : card(l, l.titles[s.title], s),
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
    scored: widget.scored,
  );

  Widget showAll(ShelfList l, double height) => FocusBox(
    key: ValueKey('${widget.id}-${l.status}-all'),
    isTV: widget.isTV,
    outsideFrame: true,
    radius: KageRadius.poster,
    semanticLabel: tr('Show all {titles} in {name}', {
      'titles': l.titles.length,
      'name': l.name,
    }),
    onPressed: () => openWhole(l),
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
            '+${l.titles.length - widget.few}',
            style: mono.copyWith(fontSize: 26, color: fgBright),
          ),
          const SizedBox(height: 6),
          Text(tr('Show all'), style: uiStyle(context, size: 15, color: muted)),
        ],
      ),
    ),
  );
}

/// A place where the shelf may rest, and whether a list starts there.
typedef _Rest = ({double at, bool list});

/// Brings the shelf to rest with a list or a whole cover at the left edge. A
/// fling stops where the next list starts, however hard it was.
class _SnapPhysics extends ScrollPhysics {
  const _SnapPhysics(this.rests, {super.parent});
  final List<_Rest> Function() rests;

  @override
  _SnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _SnapPhysics(rests, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final free = super.createBallisticSimulation(position, velocity);
    final places = rests();
    if (position.outOfRange || places.isEmpty) return free;
    final from = position.pixels, tolerance = toleranceFor(position);
    var to = from;
    if (free == null || velocity == 0) {
      to = _nearest(places, from);
    } else {
      final way = velocity.sign;
      final ahead = [
        for (final r in places)
          if ((r.at - from) * way > tolerance.distance) r,
      ];
      if (ahead.isEmpty) return free;
      final end = free.x(double.infinity);
      final lists = [
        for (final r in ahead)
          if (r.list) r.at * way,
      ];
      final stop = lists.isEmpty ? end * way : lists.reduce(math.min);
      to = _nearest(ahead, math.min(end * way, stop) * way);
    }
    if ((to - from).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      from,
      to,
      velocity,
      tolerance: tolerance,
    );
  }

  static double _nearest(List<_Rest> places, double x) => places
      .map((r) => r.at)
      .reduce((a, b) => (b - x).abs() < (a - x).abs() ? b : a);

  @override
  bool get allowImplicitScrolling => false;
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
