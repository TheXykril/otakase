import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mergeSort;
import 'package:flutter/material.dart';

import '../data/blocks.dart';
import '../data/models.dart';
import '../desktop/desktop_core.dart';
import 'components.dart';
import 'list_shelf.dart' show ShelfList, ShelfTitle;

/// A row of titles in the cards the ruler chose for it.
class BlockCards extends StatelessWidget {
  const BlockCards(
    this.block, {
    super.key,
    required this.titles,
    required this.isTV,
    required this.onOpen,
    this.title = '',
    this.kanji = '',
    this.onMenu,
    this.count,
  });
  final Block block;
  final List<ShelfTitle> titles;
  final bool isTV;
  final ValueChanged<Anime> onOpen;

  /// The heading where the ruler did not write one. Empty for none.
  final String title, kanji;
  final ValueChanged<Anime>? onMenu;

  /// More than that stand behind it, said beside the heading.
  final int? count;

  @override
  Widget build(BuildContext context) {
    final shown = titles.take(block.number('count').round()).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    final side = isTV ? 48.0 : 20.0;
    final heading = orElse(block.text('title'), title);
    final mark = orElse(block.text('kanji'), kanji);
    final two = block.choice('flow') == 'two' && shown.length > 1;
    return Padding(
      key: ValueKey('section-${block.id}-$title'),
      padding: const EdgeInsets.only(top: 28, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (heading.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 14),
              child: Row(
                children: [
                  Expanded(
                    child: SectionLabel(
                      heading,
                      kanji: mark.isEmpty ? null : mark,
                    ),
                  ),
                  if (count case final count?)
                    Text(
                      '$count',
                      style: mono.copyWith(
                        fontSize: 16,
                        color: context.ink(muted),
                      ),
                    ),
                ],
              ),
            ),
          LayoutBuilder(
            builder: (context, box) {
              final look = _Look(block, context, box.maxWidth, isTV);
              if (block.choice('flow') == 'grid') {
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: side, vertical: 8),
                  child: Wrap(
                    spacing: look.gap,
                    runSpacing: look.gap + 8,
                    children: [
                      for (final (i, title) in shown.indexed)
                        _card(context, look, title, i),
                    ],
                  ),
                );
              }
              return Column(
                children: [
                  if (!two)
                    _Row(this, shown, look)
                  else ...[
                    _Row(this, [
                      for (var i = 0; i < shown.length; i += 2) shown[i],
                    ], look),
                    _Row(
                      this,
                      [for (var i = 1; i < shown.length; i += 2) shown[i]],
                      look,
                      first: false,
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, _Look look, ShelfTitle title, int i) {
    final anime = title.anime;
    final key = ValueKey('${block.id}-${anime.key}');
    void open() => onOpen(anime);
    final menu = onMenu == null ? null : () => onMenu!(anime);
    final progress = block.on('bar') ? title.progress : null;
    switch (look.card) {
      case 'cover' || 'wide':
        final wide = look.card == 'wide';
        return PosterCard(
          key: key,
          anime: anime,
          onOpen: open,
          isTV: isTV,
          width: look.width,
          landscape: wide,
          cropped: !wide,
          caption: title.caption,
          progress: progress,
          rank: block.on('ranked') ? i + 1 : null,
          named: look.named,
          lined: look.lined,
          scored: block.on('score'),
          onFocused: title.onFocused,
          onMenu: menu,
        );
      case final card:
        return CardMenu(
          onMenu: menu,
          child: FocusBox(
            key: key,
            isTV: isTV,
            outsideFrame: true,
            radius: card == 'round' ? KageRadius.full : KageRadius.poster,
            semanticLabel: [anime.title, ?title.caption].join('\n'),
            onPressed: open,
            onLongPress: menu,
            onFocused: title.onFocused,
            child: switch (card) {
              'spine' => _Spine(anime, look),
              'round' => _Round(anime, look),
              _ => _Name(anime, look),
            },
          ),
        );
    }
  }
}

/// How big everything in a row is.
class _Look {
  _Look(this.block, BuildContext context, double room, this.isTV)
    : card = block.choice('card'),
      gap = block.number('gap') * (isTV ? 2 : 1),
      named = block.on('names'),
      lined = block.on('lines'),
      text = MediaQuery.textScalerOf(context).scale(1),
      width = _widthOf(block, room, isTV);

  static double _widthOf(Block block, double room, bool isTV) {
    final card = block.choice('card'), size = block.number('size');
    final wide = card == 'wide';
    final usual = isDesktop
        ? (wide ? 380.0 : 200.0)
        : isTV
        ? (wide ? 340.0 : 143.0)
        : (wide ? 218.0 : 132.0);
    final most = room - (isTV ? 96 : 40);
    if (card == 'spine') return math.min(most, usual * size * .4);
    if (!isDesktop || card == 'round' || card == 'name') {
      return math.min(most, usual * size);
    }
    // A computer's row fills the window from edge to edge.
    return math.min(
      most,
      fittedCardWidth(
        room,
        usual * size,
        padding: isTV ? 48 : 20,
        gap: block.number('gap') * (isTV ? 2 : 1),
      ),
    );
  }

  final Block block;
  final bool isTV, named, lined;
  final String card;
  final double gap, width, text;

  double get height {
    final under = !named
        ? 6
        : card == 'wide'
        ? (isTV ? 6 : 0) + (lined ? (text > 1 ? 70 : 48) : 34)
        : (isTV ? 62 : 76) + (lined ? 46 : 0);
    return switch (card) {
      'wide' => width * 9 / 16 + 12 + under * text,
      'spine' => width / .4 * 1.45,
      'round' => width + (named ? (isTV ? 64 : 58) * text : 0),
      'name' => 52 * text,
      _ => width * (isTV ? 194 / 143 : 184 / 132) + under * text,
    };
  }
}

class _Row extends StatefulWidget {
  const _Row(this.cards, this.titles, this.look, {this.first = true});
  final BlockCards cards;
  final List<ShelfTitle> titles;
  final _Look look;

  /// The upper one of two.
  final bool first;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look, cards = widget.cards;
    final side = cards.isTV ? 48.0 : 20.0, named = look.card == 'name';
    return SizedBox(
      height: look.height + 16,
      child: RemoteFocusRow(
        isTV: cards.isTV,
        controller: scroll,
        itemCount: widget.titles.length,
        itemWidth: look.width,
        spacing: look.gap,
        padding: side,
        child: ListView.separated(
          key: PageStorageKey('block-${cards.block.id}-${widget.first}'),
          controller: scroll,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.symmetric(horizontal: side, vertical: 8),
          itemCount: widget.titles.length,
          separatorBuilder: (_, _) => SizedBox(width: look.gap),
          itemBuilder: (context, i) => RemoteFocusItem(
            index: i,
            child: SizedBox(
              width: named ? null : look.width,
              child: Align(
                alignment: Alignment.topLeft,
                widthFactor: named ? 1 : null,
                child: cards._card(
                  context,
                  look,
                  widget.titles[i],
                  look.block.choice('flow') == 'two'
                      ? i * 2 + (widget.first ? 0 : 1)
                      : i,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A cover seen as the back of a book.
class _Spine extends StatelessWidget {
  const _Spine(this.anime, this.look);
  final Anime anime;
  final _Look look;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(KageRadius.spine),
    child: SizedBox(
      width: look.width,
      height: look.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CoverImage(anime.cover, width: look.width * 3, height: look.height),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bgDeep80, bgDeep70],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: RotatedBox(
              quarterTurns: 1,
              child: Center(
                child: Text(
                  anime.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: uiStyle(
                    context,
                    weight: FontWeight.w600,
                    color: fgBright,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Round extends StatelessWidget {
  const _Round(this.anime, this.look);
  final Anime anime;
  final _Look look;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: look.width,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipOval(
          child: CoverImage(anime.cover, width: look.width, height: look.width),
        ),
        if (look.named) ...[
          const SizedBox(height: 7),
          Text(
            anime.title,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: uiStyle(context, weight: FontWeight.w500, height: 1.3),
          ),
        ],
      ],
    ),
  );
}

class _Name extends StatelessWidget {
  const _Name(this.anime, this.look);
  final Anime anime;
  final _Look look;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minHeight: 48, maxWidth: look.width * 2.4),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: BoxDecoration(
      color: context.ink(panel),
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(KageRadius.chip),
    ),
    child: Center(
      widthFactor: 1,
      child: Text(
        anime.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: uiStyle(context, weight: FontWeight.w600),
      ),
    ),
  );
}

/// The lists of a person as tabs over one row, or each in a row of its own.
class BlockLists extends StatefulWidget {
  const BlockLists(
    this.block, {
    super.key,
    required this.lists,
    required this.isTV,
    required this.onOpen,
    this.start = '',
    this.onPicked,
  });
  final Block block;

  final List<ShelfList> lists;
  final bool isTV;
  final ValueChanged<Anime> onOpen;
  final String start;
  final ValueChanged<String>? onPicked;

  @override
  State<BlockLists> createState() => _BlockListsState();
}

class _BlockListsState extends State<BlockLists> {
  late String at = widget.start;

  @override
  Widget build(BuildContext context) {
    final block = widget.block, lists = widget.lists, isTV = widget.isTV;
    if (lists.isEmpty) return const SizedBox.shrink();
    final counts = block.on('counts');
    // The heading stands over all of them already.
    final plain = block.put('title', null).put('kanji', null);
    if (block.choice('look') == 'each') {
      return Column(
        children: [
          for (final list in lists)
            BlockCards(
              plain,
              titles: list.titles,
              isTV: isTV,
              onOpen: widget.onOpen,
              title: list.name,
              kanji: list.kanji,
              count: counts ? list.titles.length : null,
            ),
        ],
      );
    }
    final now = lists.where((list) => list.status == at).firstOrNull;
    final open = now ?? lists.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(isTV ? 48 : 20, 14, isTV ? 48 : 20, 0),
          child: Row(
            children: [
              for (final list in lists)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: AppChip(
                    label: counts
                        ? '${list.name}  ${list.titles.length}'
                        : list.name,
                    selected: list.status == open.status,
                    onPressed: () {
                      setState(() => at = list.status);
                      widget.onPicked?.call(list.status);
                    },
                    isTV: isTV,
                  ),
                ),
            ],
          ),
        ),
        BlockCards(
          plain,
          key: ValueKey(open.status),
          titles: open.titles,
          isTV: isTV,
          onOpen: widget.onOpen,
        ),
      ],
    );
  }
}

/// [said] by the ruler, or else [usual].
String orElse(String said, String usual) => said.isEmpty ? usual : said;

/// A person's lists as the ruler set them.
extension Listed on Block {
  /// The ones to show in their order, each sorted.
  List<ShelfList> listed(List<ShelfList> lists) => [
    for (final status in several('show'))
      for (final list in lists)
        if (list.status == status) ShelfList(status, _sorted(list.titles)),
  ];

  List<ShelfTitle> _sorted(List<ShelfTitle> titles) {
    final sorted = [
      for (final title in titles)
        on('bar')
            ? title
            : ShelfTitle(
                title.anime,
                caption: title.caption,
                left: title.left,
                onFocused: title.onFocused,
              ),
    ];
    int many(ShelfTitle title) => title.left ?? 1 << 30;
    final by = switch (choice('sort')) {
      'name' => (
        ShelfTitle a,
        ShelfTitle b,
      ) => a.anime.title.toLowerCase().compareTo(b.anime.title.toLowerCase()),
      'score' => (ShelfTitle a, ShelfTitle b) => b.anime.score.compareTo(
        a.anime.score,
      ),
      'new' => (ShelfTitle a, ShelfTitle b) => b.anime.year.compareTo(
        a.anime.year,
      ),
      'short' => (ShelfTitle a, ShelfTitle b) => many(a).compareTo(many(b)),
      _ => null,
    };
    // Titles that are equal in it stay as they are in the list.
    if (by != null) mergeSort(sorted, compare: by);
    return sorted;
  }
}
