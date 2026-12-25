import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../data/models.dart';
import '../data/catalog.dart' show CatalogFailure;
import '../data/movies.dart' show ContentMode, contentModeOf;
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'components.dart';
import 'movies_pages.dart' show titleCardsOf;

// Browse messages describe the failed task, never an upstream name, URL or
// arbitrary exception. Keep the useful rate-limit instruction without naming it.
String catalogMessage(Object error, String fallback) =>
    error is CatalogFailure && error.statusCode == 429
    ? 'Too many requests. Wait a moment and retry.'
    : fallback;

class SchedulePage extends StatefulWidget {
  const SchedulePage({
    super.key,
    required this.services,
    required this.isTV,
    required this.onOpen,
  });
  final AppServices services;
  final bool isTV;
  final void Function(Anime) onOpen;
  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  final now = DateTime.now();
  late DateTime selected;
  List<Airing> rows = [];
  String? error;
  bool busy = true;
  int generation = 0, page = 1;
  bool retryAppend = false;
  bool more = false;
  // Desktop shows the whole week at once.
  int week = 0;
  bool mineOnly = false;
  Map<int, List<Airing>> days = {};

  /// Anime airing times come from AniList; series from the viewer's Trakt
  /// calendar, with movies & shows on and Trakt signed in.
  bool get anime => contentModeOf(widget.services.store) != ContentMode.movies;
  bool get shows =>
      contentModeOf(widget.services.store) != ContentMode.anime &&
      widget.services.trakt.signedIn;

  /// Series episodes airing in the [count] days from [from], as rows.
  Future<List<Airing>> showRows(DateTime from, int count) async {
    if (!shows) return const [];
    final cards = titleCardsOf(widget.services);
    final found = await widget.services.trakt.calendar(from, count);
    return [
      for (final e in found)
        Airing(
          cards.card(e.show),
          e.episode.number,
          e.at,
          label: e.episode.code,
        ),
    ];
  }

  /// [rows] with series rows mixed in by time.
  List<Airing> mixed(List<Airing> rows, List<Airing> series) => series.isEmpty
      ? rows
      : ([...rows, ...series]..sort((a, b) => a.at.compareTo(b.at)));

  @override
  void initState() {
    super.initState();
    selected = DateTime(now.year, now.month, now.day);
    unawaited(isDesktop ? loadWeek() : load());
  }

  DateTime get monday =>
      DateTime(now.year, now.month, now.day - (now.weekday - 1) + week * 7);

  Future<void> loadWeek() async {
    final g = ++generation;
    final start = monday;
    setState(() {
      busy = true;
      error = null;
      days = {};
    });
    try {
      final adult = widget.services.store.flag('AdultContent');
      // A failure of both would otherwise reach nobody for this one.
      final series = showRows(start, 7)..ignore();
      final result = await Future.wait([
        for (var i = 0; i < 7; i++)
          anime
              ? widget.services.catalog.schedule(
                  DateTime(start.year, start.month, start.day + i),
                  adult: adult,
                )
              : Future.value(const <Airing>[]),
      ]);
      final episodes = await series;
      // Rounded, since a day the clocks change is 23 or 25 hours long.
      int dayOf(DateTime at) =>
          (DateTime(at.year, at.month, at.day).difference(start).inHours / 24)
              .round();
      if (mounted && generation == g) {
        setState(
          () => days = {
            for (var i = 0; i < 7; i++)
              i: mixed(result[i], [
                for (final e in episodes)
                  if (dayOf(e.at) == i) e,
              ]),
          },
        );
      }
    } catch (e) {
      logCaught('schedule', e);
      if (mounted && generation == g) {
        setState(
          () => error = catalogMessage(
            e,
            'Airing times could not be loaded. Check your connection and retry.',
          ),
        );
      }
    } finally {
      if (mounted && generation == g) setState(() => busy = false);
    }
  }

  bool onList(Anime anime) =>
      // Series come from the viewer's own Trakt calendar.
      titleCardsOf(widget.services).title(anime) != null ||
      widget.services.store.entry(anime) != null ||
      widget.services.tracking.mergedCached(anime) != null;

  Widget weekItem(Airing row) {
    final mine = onList(row.anime);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FocusBox(
        key: ValueKey('week-${row.anime.key}-${row.episode}'),
        isTV: true,
        radius: KageRadius.md,
        outsideFrame: true,
        onPressed: () => widget.onOpen(row.anime),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: mine ? selectedPanel : panel,
            border: Border.all(color: mine ? context.accent : line),
            borderRadius: BorderRadius.circular(KageRadius.md),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(KageRadius.sm),
                child: CoverImage(row.anime.cover, width: 56, height: 80),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${clockTime(row.at)}${mine ? ' · ON YOUR LIST' : ''}',
                      style: mono.copyWith(
                        fontSize: 14,
                        color: mine ? context.accentText : muted,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      row.anime.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: uiStyle(
                        context,
                        size: 17,
                        weight: FontWeight.w600,
                        color: fgBright,
                        height: 1.25,
                      ),
                    ),
                    Text(
                      row.episodeLabel,
                      style: uiStyle(context, size: 15, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget desktopWeek() {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final start = monday;
    final end = DateTime(start.year, start.month, start.day + 6);
    final today = DateTime(now.year, now.month, now.day);
    String day(DateTime d) => '${months[d.month - 1]} ${d.day}';
    Widget arrow(IconData icon, String tip, int step) => IconButton(
      tooltip: tip,
      onPressed: () {
        setState(() => week += step);
        unawaited(loadWeek());
      },
      style: IconButton.styleFrom(
        backgroundColor: fgBright.withValues(alpha: .08),
      ),
      icon: Icon(icon, size: 20),
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(48, 16, 48, contentBottom(context)),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Heading(
              child: Text(
                week == 0
                    ? 'This week'
                    : week == 1
                    ? 'Next week'
                    : week == -1
                    ? 'Last week'
                    : 'Week of ${day(start)}',
                style: uiStyle(context, size: 32, weight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 12),
            ExcludeSemantics(
              child: Text(
                '暦',
                style: TextStyle(
                  fontFamily: 'NotoSansJP',
                  fontSize: 26,
                  color: context.accentText,
                ),
              ),
            ),
            const SizedBox(width: 20),
            Text(
              '${day(start)} – ${day(end)}',
              style: uiStyle(context, size: 17, color: muted),
            ),
            const Spacer(),
            AppSegmented<bool>(
              isTV: true,
              options: const [(true, 'My list only'), (false, 'Everything')],
              selected: mineOnly,
              onChanged: (value) => setState(() => mineOnly = value),
            ),
            const SizedBox(width: 16),
            arrow(LucideIcons.chevronLeft, 'Previous week', -1),
            const SizedBox(width: 8),
            arrow(LucideIcons.chevronRight, 'Next week', 1),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'When episodes air. They can play a little later.',
          style: uiStyle(context, size: 15, color: muted),
        ),
        const SizedBox(height: 22),
        if (error != null)
          FailureView(message: error!, onRetry: loadWeek, isTV: true),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < 7; i++) ...[
              if (i > 0) const SizedBox(width: 16),
              Expanded(
                child: Builder(
                  builder: (context) {
                    final date = DateTime(
                      start.year,
                      start.month,
                      start.day + i,
                    );
                    final isToday = date == today;
                    final rows = (days[i] ?? const <Airing>[])
                        .where((r) => widget.services.store.visible(r.anime))
                        .where((r) => !mineOnly || onList(r.anime))
                        .toList();
                    return Column(
                      key: ValueKey('week-day-$i'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: isToday ? context.accent : line,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${names[i]} ${date.day}',
                                  style: uiStyle(
                                    context,
                                    weight: FontWeight.w700,
                                    color: isToday ? fgBright : fg,
                                  ),
                                ),
                              ),
                              Text(
                                isToday
                                    ? 'TODAY'
                                    : busy
                                    ? ''
                                    : '${rows.length} '
                                          '${rows.length == 1 ? 'ep' : 'eps'}',
                                style: mono.copyWith(
                                  fontSize: 14,
                                  color: isToday ? context.accentText : muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (busy && days.isEmpty)
                          const SkeletonBlock(height: 100)
                        else if (rows.isEmpty && error == null)
                          Text(
                            mineOnly ? 'Nothing from your list' : 'Quiet day',
                            style: uiStyle(context, size: 15, color: muted),
                          ),
                        for (final row in rows) weekItem(row),
                      ],
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Future<void> load({bool append = false}) async {
    final g = ++generation;
    final requestedPage = append ? page + 1 : 1;
    setState(() {
      busy = true;
      error = null;
      if (!append) {
        page = 1;
        more = false;
        rows = [];
      }
    });
    try {
      final series = append ? null : showRows(selected, 1);
      series?.ignore();
      final result = anime
          ? await widget.services.catalog.schedule(
              selected,
              adult: widget.services.store.flag('AdultContent'),
              page: requestedPage,
            )
          : const <Airing>[];
      final episodes = [
        for (final e in await series ?? const <Airing>[])
          if (DateTime(e.at.year, e.at.month, e.at.day) == selected) e,
      ];
      if (mounted && generation == g) {
        setState(() {
          page = requestedPage;
          rows = append ? [...rows, ...result] : mixed(result, episodes);
          more = result.length == 50;
        });
      }
    } catch (e) {
      logCaught('schedule', e);
      if (mounted && generation == g) {
        setState(() {
          error = catalogMessage(
            e,
            'Airing times could not be loaded. Check your connection and retry.',
          );
          retryAppend = append;
        });
      }
    } finally {
      if (mounted && generation == g) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isDesktop) return desktopWeek();
    final shown = [
      for (final row in rows)
        if (!mineOnly || onList(row.anime)) row,
    ];
    final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    return ListView(
      padding: EdgeInsets.fromLTRB(
        widget.isTV ? 48 : 20,
        20,
        widget.isTV ? 48 : 20,
        contentBottom(context),
      ),
      children: [
        const PageHeading('Schedule', '暦'),
        const SizedBox(height: 8),
        const Text(
          'When episodes air. They can play a little later.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 20),
        // The whole week fits: one cell per day, no scrolling.
        WeekStrip(
          monday: monday,
          selected: selected,
          today: DateTime(now.year, now.month, now.day),
          isTV: widget.isTV,
          onChanged: (date) {
            selected = date;
            unawaited(load());
          },
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: AppSegmented<bool>(
            isTV: widget.isTV,
            expand: !widget.isTV,
            options: const [(true, 'My list only'), (false, 'Everything')],
            selected: mineOnly,
            onChanged: (value) => setState(() => mineOnly = value),
          ),
        ),
        const SizedBox(height: 20),
        if (busy && rows.isEmpty) const SkeletonBlock(height: 180),
        if (error != null)
          FailureView(
            message: error!,
            onRetry: () => load(append: retryAppend),
            isTV: widget.isTV,
          ),
        if (!busy && shown.isEmpty && error == null)
          EmptyState(
            message: mineOnly && rows.isNotEmpty
                ? 'Nothing from your list airs this day.'
                : 'Nothing airs this day.',
          ),
        for (final row in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FocusBox(
              isTV: widget.isTV,
              onPressed: () => widget.onOpen(row.anime),
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  SizedBox(
                    width: widget.isTV ? 88 : 64,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        clockTime(row.at),
                        style: uiStyle(context, size: 15, color: muted),
                      ),
                    ),
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(KageRadius.md),
                    child: CoverImage(row.anime.cover, width: 58, height: 84),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (onList(row.anime))
                          Text(
                            'ON YOUR LIST',
                            style: mono.copyWith(
                              fontSize: 12,
                              letterSpacing: 1.5,
                              color: context.accentText,
                            ),
                          ),
                        Text(
                          row.anime.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: uiStyle(context, weight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          row.episodeLabel,
                          style: const TextStyle(color: muted),
                        ),
                      ],
                    ),
                  ),
                  const Icon(LucideIcons.chevronRight, color: muted),
                ],
              ),
            ),
          ),
        if (more && error == null)
          AppButton(
            label: 'Load more',
            disabledReason: busy ? 'More airing times are loading.' : null,
            onPressed: busy ? null : () => unawaited(load(append: true)),
            isTV: widget.isTV,
          ),
      ],
    );
  }
}

/// The seven days of one week as equal cells: weekday over date, today in
/// Shu, the chosen day raised. Fits a phone without scrolling.
class WeekStrip extends StatelessWidget {
  const WeekStrip({
    super.key,
    required this.monday,
    required this.selected,
    required this.today,
    required this.onChanged,
    this.isTV = false,
  });
  final DateTime monday, selected, today;
  final ValueChanged<DateTime> onChanged;
  final bool isTV;

  static const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: panel,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(KageRadius.input),
    ),
    child: Row(
      children: [
        for (var i = 0; i < 7; i++)
          if (DateTime(monday.year, monday.month, monday.day + i)
              case final date)
            Expanded(
              child: FocusBox(
                selected: date == selected,
                semanticLabel:
                    '${names[i]} ${date.day}${date == today ? ', today' : ''}',
                key: ValueKey('schedule-day-$i'),
                isTV: isTV,
                radius: KageRadius.segment,
                onPressed: () => onChanged(date),
                child: AnimatedContainer(
                  duration: KageMotion.fast,
                  padding: EdgeInsets.symmetric(vertical: isTV ? 10 : 8),
                  decoration: BoxDecoration(
                    color: date == selected ? panelRaised : Colors.transparent,
                    borderRadius: BorderRadius.circular(KageRadius.segment),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          names[i].toUpperCase(),
                          style: mono.copyWith(
                            fontSize: isTV ? 14 : 12,
                            letterSpacing: 1,
                            color: date == today ? context.accentText : muted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${date.day}',
                          style: uiStyle(
                            context,
                            weight: FontWeight.w700,
                            color: date == selected
                                ? fgBright
                                : date == today
                                ? context.accentText
                                : fg,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      // Shu mark under the chosen day.
                      Container(
                        width: 16,
                        height: 2,
                        color: date == selected
                            ? context.accent
                            : Colors.transparent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    ),
  );
}
