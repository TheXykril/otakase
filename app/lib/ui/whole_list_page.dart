// Every title of one of your lists on a page of its own, under the kanji and
// name it has on Home.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../data/models.dart';
import '../desktop/desktop_core.dart';
import '../words/words.dart';
import 'book_spine.dart';
import 'components.dart';
import 'list_shelf.dart';
import 'profile_books.dart' show BooksHeader;

/// The orders a list can stand in, by their stored name.
Map<String, String> get listSorts => {
  'HOME': tr('As on Home'),
  'NAME': tr('A to Z'),
  'SCORE': tr('Top rated'),
  'NEWEST': tr('Newest'),
};

/// Those of [titles] that [typed] is in, in the order [sort].
List<ShelfTitle> arranged(List<ShelfTitle> titles, String typed, String sort) {
  final words = typed.trim().toLowerCase();
  final found = [
    for (final t in titles)
      if (words.isEmpty ||
          [
            t.anime.title,
            t.anime.nativeTitle,
            ...t.anime.titles,
          ].any((name) => name.toLowerCase().contains(words)))
        t,
  ];
  int byName(ShelfTitle a, ShelfTitle b) =>
      a.anime.title.toLowerCase().compareTo(b.anime.title.toLowerCase());
  int then(int first, ShelfTitle a, ShelfTitle b) =>
      first == 0 ? byName(a, b) : first;
  return switch (sort) {
    'NAME' => found..sort(byName),
    'SCORE' =>
      found..sort((a, b) => then(b.anime.score.compareTo(a.anime.score), a, b)),
    'NEWEST' =>
      found..sort((a, b) => then(b.anime.year.compareTo(a.anime.year), a, b)),
    _ => found,
  };
}

class WholeListPage extends StatefulWidget {
  const WholeListPage({
    super.key,
    required this.lists,
    required this.status,
    required this.isTV,
    required this.onOpen,
    this.scored = false,
  });

  /// The lists as Home has them, also after a title moved to another one.
  final ValueListenable<List<ShelfList>> lists;

  /// The list to open.
  final String status;
  final bool isTV, scored;
  final ValueChanged<Anime> onOpen;
  @override
  State<WholeListPage> createState() => _WholeListPageState();
}

class _WholeListPageState extends State<WholeListPage> {
  final query = TextEditingController();
  final heading = GlobalKey(), scroll = ScrollController();
  final typing = FocusNode(debugLabel: 'Find in the list');
  final findFocus = FocusNode(debugLabel: 'Find');
  late String status = widget.status;
  String sort = 'HOME';
  bool open = false, finding = false, editing = false;

  bool get remote => widget.isTV && !isDesktop;

  @override
  void dispose() {
    query.dispose();
    typing.dispose();
    findFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void toTop() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> chooseList(List<ShelfList> lists) async {
    final at = placeOf(context, heading);
    const gap = 8.0;
    final width = widget.isTV ? 300.0 : 260.0;
    setState(() => open = true);
    final picked = await openSpineMenu<String>(
      context,
      [
        for (final l in lists)
          PopupMenuItem(
            value: l.status,
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SpineMenuRow(
              kanji: l.kanji,
              name: l.name,
              count: l.titles.length,
              selected: l.status == status,
            ),
          ),
      ],
      // Under the heading, from its left edge.
      from: Rect.fromLTRB(0, at.bottom + gap, at.left - gap, at.bottom + gap),
      gap: gap,
      width: width,
    );
    if (!mounted) return;
    setState(() {
      open = false;
      status = picked ?? status;
    });
    if (picked != null) toTop();
  }

  Future<void> chooseSort() async {
    final names = listSorts;
    final value = await chooseValue(context, tr('Sort'), [
      ...names.values,
    ], selected: names[sort]);
    if (value == null || !mounted) return;
    setState(
      () => sort = names.entries.firstWhere((e) => e.value == value).key,
    );
    toTop();
  }

  void find() {
    setState(() => finding = editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) edit(typing);
    });
  }

  void stopFinding() {
    setState(() {
      finding = editing = false;
      query.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) findFocus.requestFocus();
    });
  }

  void edit(FocusNode focus) {
    setState(() => editing = true);
    focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !focus.hasFocus || !editing) return;
      focus.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.requestKeyboard();
    });
  }

  Widget field() => RemoteTextInput(
    isTV: widget.isTV,
    focusNode: typing,
    onActivate: remote ? edit : null,
    onFocusChanged: (focused) {
      if (mounted && !focused && editing) setState(() => editing = false);
    },
    builder: (focus, _) => FieldName(
      tr('Search titles'),
      controller: query,
      child: TextField(
        key: const Key('list-search-field'),
        focusNode: focus,
        controller: query,
        readOnly: remote && !editing,
        onTap: remote ? () => edit(focus) : null,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: tr('Search titles'),
          prefixIcon: const Icon(LucideIcons.search),
        ),
        onChanged: (_) {
          setState(() {});
          toTop();
        },
        // On a TV the focus stays here, so Down goes on to the covers.
        onEditingComplete: widget.isTV ? () {} : null,
        onSubmitted: (_) => setState(() => editing = false),
      ),
    ),
  );

  Widget name(ShelfList list, List<ShelfList> lists) {
    final large = widget.isTV;
    return FocusBox(
      key: heading,
      isTV: widget.isTV,
      outsideFrame: true,
      radius: KageRadius.sm,
      semanticLabel: trn(
        list.titles.length,
        '{name}, {n} title',
        '{name}, {n} titles',
        {'name': list.name},
      ),
      semanticHint: lists.length > 1 ? tr('Choose a list') : null,
      onPressed: lists.length > 1 ? () => unawaited(chooseList(lists)) : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KanjiMark(list.kanji, size: large ? 52 : 40),
          SizedBox(width: large ? 16 : 12),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        list.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: uiStyle(
                          context,
                          size: large ? 30 : 26,
                          weight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (lists.length > 1) ...[
                      const SizedBox(width: 8),
                      Icon(
                        LucideIcons.chevronDown,
                        size: 22,
                        color: open ? context.accentText : muted,
                      ),
                    ],
                  ],
                ),
                Text(
                  trn(list.titles.length, '{n} title', '{n} titles'),
                  style: roleStyle(context, TextRole.meta),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The name of the list with what can be done to it, or the field that Find
  /// puts in their place.
  Widget top(ShelfList list, List<ShelfList> lists) {
    final order = listSorts[sort]!;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Row(
        children: finding
            ? [
                Expanded(child: field()),
                SizedBox(width: widget.isTV ? 14 : 4),
                IconButton(
                  key: const Key('list-search-close'),
                  tooltip: tr('Close'),
                  icon: const Icon(LucideIcons.x),
                  onPressed: stopFinding,
                ),
              ]
            : [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: name(list, lists),
                  ),
                ),
                const SizedBox(width: 12),
                if (widget.isTV) ...[
                  AppButton(
                    key: const Key('list-find'),
                    label: tr('Find'),
                    icon: LucideIcons.search,
                    focusNode: findFocus,
                    variant: ButtonVariant.secondary,
                    isTV: true,
                    onPressed: find,
                  ),
                  const SizedBox(width: 14),
                  AppButton(
                    key: const Key('list-sort'),
                    label: order,
                    trailingIcon: LucideIcons.chevronDown,
                    variant: ButtonVariant.secondary,
                    isTV: true,
                    onPressed: chooseSort,
                  ),
                ] else ...[
                  IconButton(
                    key: const Key('list-find'),
                    focusNode: findFocus,
                    tooltip: tr('Find'),
                    icon: const Icon(LucideIcons.search),
                    onPressed: find,
                  ),
                  IconButton(
                    key: const Key('list-sort'),
                    tooltip: '${tr('Sort')}: $order',
                    icon: const Icon(LucideIcons.arrowUpDown),
                    onPressed: chooseSort,
                  ),
                ],
              ],
      ),
    );
  }

  Widget covers(List<ShelfTitle> titles, {required double side}) {
    if (titles.isEmpty) {
      return SingleChildScrollView(
        child: EmptyState(
          message: query.text.trim().isEmpty
              ? tr('This list is empty now.')
              : tr('Nothing found. Try another title or spelling.'),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final gap = widget.isTV ? 26.0 : 12.0;
        final room = box.maxWidth - 2 * side;
        final text = MediaQuery.textScalerOf(context).scale(1);
        final least = isDesktop
            ? 180.0
            : widget.isTV
            ? 140.0
            : (text > 1.2 ? 140.0 : 104.0);
        final columns = math.max(2, ((room + gap) / (least + gap)).floor());
        final width = (room - gap * (columns - 1)) / columns;
        return GridView.builder(
          key: PageStorageKey('whole-$status'),
          controller: scroll,
          padding: EdgeInsets.fromLTRB(side, 12, side, contentBottom(context)),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: widget.isTV ? 16 : 10,
            mainAxisExtent:
                width * (widget.isTV ? 194 / 143 : 184 / 132) +
                (widget.isTV ? 84 : 92) * text,
          ),
          itemCount: titles.length,
          itemBuilder: (_, i) => PosterCard(
            key: ValueKey('whole-${titles[i].anime.key}'),
            anime: titles[i].anime,
            cropped: true,
            width: width,
            isTV: widget.isTV,
            autofocus: remote && i == 0 && query.text.isEmpty,
            onOpen: () => widget.onOpen(titles[i].anime),
            onFocused: titles[i].onFocused,
            caption: titles[i].caption,
            progress: titles[i].progress,
            scored: widget.scored,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !finding,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) stopFinding();
    },
    child: Scaffold(
      backgroundColor: bgDeep,
      body: Column(
        children: [
          BooksHeader(isTV: widget.isTV, back: true),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: widget.lists,
              builder: (context, lists, _) {
                // A list whose last title left is gone from Home as well.
                final list =
                    lists.where((l) => l.status == status).firstOrNull ??
                    ShelfList(status, const []);
                final side = widget.isTV ? 48.0 : 20.0;
                return Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        side,
                        widget.isTV ? 16 : 12,
                        widget.isTV ? side : 8,
                        4,
                      ),
                      child: top(list, lists),
                    ),
                    Expanded(
                      child: covers(
                        arranged(list.titles, query.text, sort),
                        side: side,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
