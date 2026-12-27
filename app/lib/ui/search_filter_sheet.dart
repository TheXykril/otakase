import 'dart:async';

import 'package:flutter/material.dart';

import '../data/movies.dart' show ContentMode;
import '../data/search_filters.dart';
import '../desktop/desktop_core.dart';
import 'components.dart';
import '../words/words.dart';

/// Decades for the filters, newest first, keyed by their first year.
Map<String, String> _decades() {
  final now = DateTime.now().year ~/ 10 * 10;
  return {
    for (var d = now; d >= 1950; d -= 10) '$d': tr('{year}s', {'year': d}),
  };
}

/// Opens the Search filters: a menu under the Filters button on desktop, a
/// side panel on TV and a bottom sheet on phones.
Future<SearchFilters?> showSearchFilters(
  BuildContext context, {
  required SearchFilters initial,
  required List<SearchCategory> categories,
  required ContentMode mode,
  required bool isTV,
  ValueChanged<SearchFilters>? onChanged,
}) {
  final sheet = SearchFilterSheet(
    initial: initial,
    categories: categories,
    mode: mode,
    isTV: isTV,
    onChanged: onChanged,
  );
  if (isDesktop) {
    return showGeneralDialog<SearchFilters>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Close filters'),
      barrierColor: Colors.black38,
      transitionDuration: KageMotion.base,
      transitionBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      // A menu under the Filters button instead of a full-height panel.
      pageBuilder: (context, _, _) => Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: EdgeInsets.only(
            top: tvHeaderExtent(context) + 96,
            right: 48,
          ),
          child: Material(
            key: const Key('search-filter-menu'),
            color: panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(KageRadius.dialog),
              side: const BorderSide(color: line),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 680,
                maxHeight:
                    MediaQuery.sizeOf(context).height -
                    tvHeaderExtent(context) -
                    140,
              ),
              child: sheet,
            ),
          ),
        ),
      ),
    );
  }
  if (isTV) {
    return showGeneralDialog<SearchFilters>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Close filters'),
      barrierColor: Colors.black54,
      // A plate at the right edge, like the TV pickers, sized to its rows.
      pageBuilder: (context, _, _) => Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.all(KageSpace.s6),
          child: Material(
            color: panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(KageRadius.sheet),
              side: const BorderSide(color: line),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: MediaQuery.sizeOf(context).height * .9,
              ),
              child: sheet,
            ),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<SearchFilters>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: panel,
    builder: (context) => SafeArea(child: sheet),
  );
}

class FilterButton extends StatelessWidget {
  const FilterButton({
    super.key,
    required this.count,
    required this.onPressed,
    this.isTV = false,
  });
  final int count;
  final bool isTV;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => FocusBox(
    key: const Key('search-filters'),
    isTV: isTV,
    onPressed: onPressed,
    radius: KageRadius.input,
    outsideFrame: true,
    // Same surface as the search field beside it.
    child: Container(
      constraints: BoxConstraints(minHeight: isTV ? 52 : 48),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: fgBright.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(KageRadius.input),
        border: Border.all(color: lineStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.slidersHorizontal, size: isTV ? 22 : 20),
          const SizedBox(width: 8),
          Text(tr('Filters'), style: uiStyle(context, weight: FontWeight.w600)),
          if (count > 0) ...[
            const SizedBox(width: 8),
            Container(
              key: const Key('search-filters-count'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              decoration: BoxDecoration(
                color: context.accent,
                borderRadius: BorderRadius.circular(KageRadius.full),
              ),
              child: Text(
                '$count',
                style: uiStyle(
                  context,
                  size: 14,
                  color: bgDeep,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// One category among the filters. Pressing it picks it, a second press
/// leaves it out, a third clears it.
class CategoryChip extends StatelessWidget {
  const CategoryChip({
    super.key,
    required this.category,
    required this.filters,
    required this.isTV,
    required this.onChanged,
    this.autofocus = false,
  });
  final SearchCategory category;
  final SearchFilters filters;
  final bool isTV, autofocus;
  final ValueChanged<SearchFilters> onChanged;

  @override
  Widget build(BuildContext context) {
    final out = filters.without.contains(category.name);
    return AppChip(
      key: ValueKey('category-${category.name}'),
      label: out ? tr('No {name}', {'name': category.label}) : category.label,
      icon: out ? LucideIcons.minus : LucideIcons.check,
      selected: out || filters.categories.contains(category.name),
      isTV: isTV,
      autofocus: autofocus,
      onPressed: () => onChanged(filters.toggle(category.name)),
    );
  }
}

/// Every filter of Search. With [onChanged] each choice applies at once and
/// there is no button to confirm them.
class SearchFilterSheet extends StatefulWidget {
  const SearchFilterSheet({
    super.key,
    required this.initial,
    required this.categories,
    required this.mode,
    this.isTV = false,
    this.onChanged,
  });
  final SearchFilters initial;
  final List<SearchCategory> categories;
  final ContentMode mode;
  final bool isTV;
  final ValueChanged<SearchFilters>? onChanged;
  @override
  State<SearchFilterSheet> createState() => _SearchFilterSheetState();
}

class _SearchFilterSheetState extends State<SearchFilterSheet> {
  late SearchFilters filters = widget.initial;

  void change(SearchFilters next) {
    setState(() => filters = next);
    widget.onChanged?.call(next);
  }

  /// One single-choice filter: its name, the current value on the right,
  /// and a picker with [any] first.
  Widget valueRow(
    String title,
    Map<String, String> values,
    String? selected,
    String any,
    SearchFilters Function(String?) choose, {
    String? note,
  }) => AppRow(
    key: ValueKey('filter-$title'),
    isTV: widget.isTV,
    title: title,
    value: values[selected] ?? any,
    divider: true,
    onTap: () async {
      final value = await chooseValue(
        context,
        title,
        [any, ...values.values],
        selected: values[selected] ?? any,
        note: note,
      );
      if (value == null || !mounted) return;
      change(
        choose(values.entries.where((e) => e.value == value).firstOrNull?.key),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().year;
    final years = {
      for (var i = 0; i < 50; i++) '${now + 1 - i}': '${now + 1 - i}',
    };
    final side = widget.isTV ? 28.0 : 20.0;
    final f = filters;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, widget.isTV ? 24 : 0, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Heading(
                  child: Text(
                    tr('Filters'),
                    style: uiStyle(context, size: 24, weight: FontWeight.w700),
                  ),
                ),
              ),
              AppButton(
                key: const Key('filters-reset'),
                label: tr('Reset'),
                variant: ButtonVariant.text,
                isTV: widget.isTV,
                onPressed: () =>
                    change(SearchFilters(sort: f.sort, hideSeen: f.hideSeen)),
              ),
              AppButton(
                label: tr('Close'),
                icon: LucideIcons.x,
                iconOnly: true,
                variant: ButtonVariant.text,
                isTV: widget.isTV,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: side - 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                  child: Text(
                    tr('Pick any categories. Press one again to leave it out.'),
                    style: uiStyle(context, size: 15, color: muted),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Wrap(
                    spacing: widget.isTV ? 12 : 8,
                    runSpacing: widget.isTV ? 12 : 8,
                    children: [
                      for (final c in widget.categories)
                        CategoryChip(
                          category: c,
                          filters: f,
                          isTV: widget.isTV,
                          autofocus:
                              widget.isTV && c == widget.categories.first,
                          onChanged: change,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: AppSegmented<String?>(
                    options: [
                      (null, tr('All')),
                      for (final MapEntry(:key, :value) in searchKinds.entries)
                        // Anime is a kind of its own only beside the others.
                        if (key != 'ANIME' || widget.mode == ContentMode.both)
                          (key, value),
                    ],
                    selected: f.kind,
                    expand: true,
                    isTV: widget.isTV,
                    keyOf: (v) => ValueKey('filter-kind-${v ?? 'ALL'}'),
                    onChanged: (v) => change(f.copyWith(kind: () => v)),
                  ),
                ),
                const SizedBox(height: 10),
                valueRow(
                  tr('Rating'),
                  searchScores,
                  f.minScore?.toString(),
                  tr('Any rating'),
                  (v) => f.copyWith(minScore: () => int.tryParse(v ?? '')),
                ),
                // A year is narrower than a decade; one of them is kept.
                valueRow(
                  tr('Year'),
                  years,
                  f.year?.toString(),
                  tr('Any year'),
                  (v) => f.copyWith(
                    year: () => int.tryParse(v ?? ''),
                    decade: v == null ? null : () => null,
                  ),
                ),
                valueRow(
                  tr('Decade'),
                  _decades(),
                  f.decade?.toString(),
                  tr('Any decade'),
                  (v) => f.copyWith(
                    decade: () => int.tryParse(v ?? ''),
                    year: v == null ? null : () => null,
                  ),
                ),
                valueRow(
                  tr('Season'),
                  searchSeasons,
                  f.season,
                  tr('Any season'),
                  (v) => f.copyWith(season: () => v),
                ),
                valueRow(
                  tr('Length'),
                  searchLengths,
                  f.length,
                  tr('Any length'),
                  (v) => f.copyWith(length: () => v),
                  note: tr(
                    'Short is a movie under 90 minutes or episodes under 30. Long is a movie over 2 hours or episodes over 1 hour.',
                  ),
                ),
                valueRow(
                  tr('Language'),
                  searchLanguages,
                  f.language,
                  tr('Any language'),
                  (v) => f.copyWith(language: () => v),
                  note: tr('The language it was made in.'),
                ),
                // Anime has no age rating in its catalog.
                if (widget.mode != ContentMode.anime)
                  valueRow(
                    tr('Age rating'),
                    searchAges,
                    f.age,
                    tr('Any age'),
                    (v) => f.copyWith(age: () => v),
                    note: widget.mode == ContentMode.both
                        ? tr(
                            'Anime has no age rating, so this shows movies and series only.',
                          )
                        : null,
                  ),
                valueRow(
                  tr('Status'),
                  searchStatuses,
                  f.status,
                  tr('Any status'),
                  (v) => f.copyWith(status: () => v),
                ),
                AppRow(
                  key: const Key('filter-hide-seen'),
                  isTV: widget.isTV,
                  title: tr("Hide what I've seen"),
                  subtitle: tr('Typing a title still finds it.'),
                  toggle: f.hideSeen,
                  onTap: () => change(f.copyWith(hideSeen: !f.hideSeen)),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        // TV applies each choice at once and needs no button for it.
        if (widget.onChanged == null)
          Padding(
            // The button brings room for its focus ring.
            padding: EdgeInsets.fromLTRB(side - 7, 8, side - 7, 20),
            child: AppButton(
              key: const Key('filters-apply'),
              label: tr('Show results'),
              variant: ButtonVariant.primary,
              isTV: widget.isTV,
              onPressed: () => Navigator.pop(context, filters),
            ),
          ),
      ],
    );
  }
}
