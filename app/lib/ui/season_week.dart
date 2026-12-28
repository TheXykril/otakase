// The week a season makes out of what was kept from it.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/in_season.dart';
import '../data/models.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import '../services.dart';
import 'components.dart';
import 'profile_books.dart' show BooksHeader;
import 'settings.dart' show notificationSettingsShown;
import '../words/words.dart';
import '../words/dates.dart';

BoxDecoration get _band => BoxDecoration(
  border: Border(right: BorderSide(color: hairline)),
  gradient: LinearGradient(colors: [bgDeep, panel, bgDeep], stops: [0, .55, 1]),
);

BoxDecoration _box({bool today = false}) => BoxDecoration(
  color: panel,
  border: Border.all(color: today ? goldRest : line),
  borderRadius: BorderRadius.circular(KageRadius.tile),
);

String? _when(SeasonShow show) => switch (show.airs) {
  final at? => clockTime(at),
  _ => null,
};

/// "From 6 January", or "From 6 Jan" when [short], until it has started.
String? _from(SeasonShow show, DateTime now, {bool short = false}) =>
    switch (show.starts) {
      final at? when at.isAfter(now) => tr('From {day}', {
        'day': short ? shortDayAndMonth(at) : dayAndMonth(at),
      }),
      _ => null,
    };

/// The seven days in a row, with the covers of what is kept.
class WeekBoxes extends StatelessWidget {
  const WeekBoxes({
    super.key,
    required this.shows,
    required this.word,
    required this.isTV,
    required this.onPressed,
  });
  final List<SeasonShow> shows;
  final String word;
  final bool isTV;
  final VoidCallback onPressed;

  static const _cover = Size(62, 90), _side = 48.0, _gap = 10.0, _pad = 7.0;

  /// The box of a day with so many covers, each [step] after the one before.
  static double _width(int covers, double step) =>
      _side + _pad * 2 + _cover.width + math.max(0, covers - 1) * step + 2;

  @override
  Widget build(BuildContext context) {
    final week = weekOf(shows).take(7).toList();
    return FrameOutdent(
      child: FocusBox(
        isTV: AppLayout.tvOf(context),
        radius: KageRadius.tile,
        semanticLabel: tr('Your {word} week, {shows} kept', {
          'word': word,
          'shows': shows.length,
        }),
        onPressed: onPressed,
        child: LayoutBuilder(
          builder: (context, box) {
            // Covers slide under each other when the week is a full one.
            final bare = week.fold(
              _gap * 6,
              (w, day) => w + _width(day.length, 0),
            );
            final under = week.fold(
              0,
              (n, day) => n + math.max(0, day.length - 1),
            );
            final step = under == 0
                ? 0.0
                : ((box.maxWidth - bare) / under).clamp(
                    14.0,
                    _cover.width + _pad,
                  );
            return FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, day) in weekdays.indexed) ...[
                    if (i > 0) const SizedBox(width: _gap),
                    _day(context, day, week[i], step),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _day(
    BuildContext context,
    (String, String) day,
    List<SeasonShow> shows,
    double step,
  ) => Container(
    width: _width(shows.length, step),
    height: _cover.height + _pad * 2 + 2,
    clipBehavior: Clip.antiAlias,
    decoration: _box(),
    child: Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _side,
          child: DecoratedBox(
            decoration: _band,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: MediaQuery.withNoTextScaling(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    KanjiMark(day.$1, size: 24),
                    Text(
                      day.$2.substring(0, 3),
                      style: roleStyle(context, TextRole.meta),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        for (final (i, show) in shows.indexed.toList().reversed)
          Positioned(
            left: _side + _pad + i * step,
            top: _pad,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                boxShadow: [BoxShadow(color: scrim, blurRadius: 6)],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(KageRadius.thumb),
                child: CoverImage(
                  show.anime.cover,
                  width: _cover.width,
                  height: _cover.height,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class SeasonWeekPage extends StatelessWidget {
  const SeasonWeekPage({
    super.key,
    required this.services,
    required this.season,
    required this.kept,
    required this.count,
    required this.isTV,
    required this.onOpen,
  });
  final AppServices services;
  final Season season;
  final List<SeasonShow> kept;

  /// How many new anime the season has.
  final int count;
  final bool isTV;
  final ValueChanged<Anime> onOpen;

  bool get wide => isTV || isDesktop;

  Widget heading(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      PageHeading(tr('Your {word} week', {'word': season.word}), '週'),
      Text(
        tr('{kept} kept from {count}', {'kept': kept.length, 'count': count}),
        style: roleStyle(context, TextRole.meta),
      ),
    ],
  );

  /// Offers the note about new episodes, or says that it comes.
  Widget alerts(BuildContext context) => ListenableBuilder(
    listenable: services.store,
    builder: (context, _) => services.store.flag('EpisodeAlerts')
        ? Text(
            isTV || isDesktop
                ? tr(
                    'Otakase tells you when each one starts, while it is open.',
                  )
                : tr('You get a note when each one starts.'),
            style: roleStyle(context, TextRole.meta),
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: AppButton(
              key: const Key('season-alerts'),
              label: tr('Tell me when they start'),
              icon: LucideIcons.bell,
              variant: ButtonVariant.secondary,
              isTV: isTV,
              onPressed: () =>
                  unawaited(services.store.set('EpisodeAlerts', true)),
            ),
          ),
  );

  @override
  Widget build(BuildContext context) {
    final week = weekOf(kept), now = seasonClock();
    final today = now.isBefore(season.start) ? null : now.weekday - 1;
    return Scaffold(
      backgroundColor: bgDeep,
      body: Column(
        children: [
          BooksHeader(isTV: wide, back: true),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final columns =
                    wide && box.maxWidth - desktopSide * 2 >= 7 * 150;
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    wide ? desktopSide : 20,
                    16,
                    wide ? desktopSide : 20,
                    32,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      heading(context),
                      const SizedBox(height: KageSpace.s4),
                      if (columns)
                        _columns(context, week, now, today)
                      else
                        for (final (i, shows) in week.indexed)
                          if (shows.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _dayList(
                                context,
                                i,
                                shows,
                                now,
                                i == today,
                              ),
                            ),
                      if (notificationSettingsShown) ...[
                        const SizedBox(height: KageSpace.s3),
                        alerts(context),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _dayList(
    BuildContext context,
    int day,
    List<SeasonShow> shows,
    DateTime now,
    bool today,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (day == 7)
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: Text(
            tr('No day yet'),
            style: roleStyle(context, TextRole.meta),
          ),
        ),
      Container(
        clipBehavior: Clip.antiAlias,
        decoration: _box(today: today),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (day < 7)
                Semantics(
                  label: weekdays[day].$2,
                  child: Container(
                    width: 48,
                    decoration: _band,
                    padding: const EdgeInsets.only(top: 14),
                    alignment: Alignment.topCenter,
                    child: KanjiMark(
                      weekdays[day].$1,
                      size: 26,
                      color: today ? sealGold : null,
                    ),
                  ),
                ),
              Expanded(
                child: Column(
                  children: [
                    for (final (i, show) in shows.indexed) ...[
                      if (i > 0) Divider(height: 1, color: line),
                      _row(context, show, now),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _row(BuildContext context, SeasonShow show, DateTime now) => FocusBox(
    key: Key('season-week-${show.anime.id}'),
    isTV: AppLayout.tvOf(context),
    autofocus: isTV && show == weekOf(kept).expand((day) => day).first,
    radius: KageRadius.poster,
    onPressed: () => onOpen(show.anime),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(KageRadius.thumb),
            child: CoverImage(show.anime.cover, width: 48, height: 68),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  show.anime.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: roleStyle(
                    context,
                    TextRole.body,
                    color: fgBright,
                    weight: FontWeight.w600,
                  ),
                ),
                if (_from(show, now) case final from?)
                  Text(from, style: roleStyle(context, TextRole.meta)),
              ],
            ),
          ),
          if (_when(show) case final time?) ...[
            const SizedBox(width: 12),
            Text(time, style: _time(context)),
          ],
        ],
      ),
    ),
  );

  TextStyle _time(BuildContext context) => mono.copyWith(
    fontSize: roleStyle(context, TextRole.body).fontSize,
    color: sealGold,
  );

  Widget _columns(
    BuildContext context,
    List<List<SeasonShow>> week,
    DateTime now,
    int? today,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, day) in weekdays.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(
              child: FocusTraversalGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 7),
                      child: Row(
                        children: [
                          KanjiMark(
                            day.$1,
                            size: 28,
                            color: i == today ? sealGold : null,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              i == today ? tr('Today') : day.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: roleStyle(
                                context,
                                TextRole.meta,
                                color: week[i].isEmpty ? muted : fgBright,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final show in week[i]) _tile(context, show, now),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
      if (week[7].isNotEmpty) ...[
        const SizedBox(height: KageSpace.s4),
        Text(tr('No day yet'), style: roleStyle(context, TextRole.meta)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final show in week[7])
              SizedBox(width: 164, child: _tile(context, show, now)),
          ],
        ),
      ],
    ],
  );

  Widget _tile(BuildContext context, SeasonShow show, DateTime now) => FocusBox(
    key: Key('season-week-${show.anime.id}'),
    isTV: AppLayout.tvOf(context),
    autofocus: isTV && show == weekOf(kept).expand((day) => day).first,
    radius: KageRadius.poster,
    onPressed: () => onOpen(show.anime),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) => ClipRRect(
            borderRadius: BorderRadius.circular(KageRadius.poster),
            child: CoverImage(
              show.anime.cover,
              width: box.maxWidth,
              height: box.maxWidth * 1.42,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (_when(show) case final time?) Text(time, style: _time(context)),
        Text(
          show.anime.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: roleStyle(
            context,
            TextRole.meta,
            color: fgBright,
            weight: FontWeight.w600,
          ),
        ),
        if (_from(show, now, short: true) case final from?)
          Text(
            from,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: roleStyle(context, TextRole.meta),
          ),
        const SizedBox(height: 6),
      ],
    ),
  );
}
