import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/continuation.dart';
import '../data/models.dart';
import 'components.dart';
import 'gold.dart';
import 'open_book.dart';
import '../words/dates.dart';
import '../words/words.dart';

/// The next episodes of shows you are caught up with, soonest first: one
/// plate of short rows with the day and time each one airs.
class NextEpisodes extends StatefulWidget {
  const NextEpisodes({super.key, required this.episodes, required this.onOpen});
  final List<UpcomingEpisode> episodes;
  final ValueChanged<Anime> onOpen;

  @override
  State<NextEpisodes> createState() => _NextEpisodesState();
}

class _NextEpisodesState extends State<NextEpisodes> {
  static const few = 3;
  bool all = false;

  /// Only the time that is left moves, once a minute.
  late final minute = Timer.periodic(
    const Duration(minutes: 1),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    minute;
  }

  @override
  void dispose() {
    minute.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final episodes = widget.episodes;
    if (episodes.isEmpty) return const SizedBox.shrink();
    final wide = AppLayout.tvOf(context);
    // One more than a few takes the room of the button that would show it.
    final folds = episodes.length > few + 1;
    final shown = folds && !all ? episodes.take(few) : episodes;
    final now = DateTime.now();
    return Column(
      key: const ValueKey('section-Next episodes'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(tr('Next episodes'), kanji: '待'),
        SizedBox(height: wide ? 16 : 14),
        LookLies(
          deep: wide ? 12 : 9,
          seed: 7,
          radius: KageRadius.panel,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: panel,
              border: Border.all(color: hairline),
              borderRadius: BorderRadius.circular(KageRadius.panel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, e) in shown.indexed) ...[
                  if (i > 0) const Divider(height: 1, color: hairline),
                  _EpisodeRow(
                    key: ValueKey('next-${e.anime.key}'),
                    e,
                    day: e.day(now),
                    time: clockTime(e.airsAt),
                    left: i == 0 ? e.airsAt.difference(now) : null,
                    onPressed: () => widget.onOpen(e.anime),
                  ),
                ],
                if (folds) ...[
                  const Divider(height: 1, color: hairline),
                  FocusBox(
                    key: const Key('next-episodes-all'),
                    isTV: wide,
                    radius: KageRadius.md,
                    frameGap: 2,
                    onPressed: () => setState(() => all = !all),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      alignment: Alignment.center,
                      child: Text(
                        all
                            ? tr('Show fewer')
                            : tr('Show {episodes} more', {
                                'episodes': episodes.length - few,
                              }),
                        style: uiStyle(
                          context,
                          size: 15,
                          weight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow(
    this.episode, {
    super.key,
    required this.day,
    required this.time,
    required this.left,
    required this.onPressed,
  });
  final UpcomingEpisode episode;
  final String day, time;

  /// Until it airs, for the first of them: its last day burns down in gold.
  final Duration? left;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final a = episode.anime;
    final left = switch (this.left) {
      final left? when left.inHours < 24 && !left.isNegative => left,
      _ => null,
    };
    final soon = left == null
        ? null
        : tr('in {length}', {
            'length': lengthText(math.max(1, left.inMinutes)),
          });
    // At the largest text sizes the time beside the title leaves it a word
    // wide, so it moves below.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.4;
    final when = [
      Text(day, style: uiStyle(context, size: 15, weight: FontWeight.w600)),
      Text(
        time,
        style: mono.copyWith(
          fontSize: uiStyle(context, size: 15).fontSize,
          color: muted,
        ),
      ),
    ];
    return FocusBox(
      isTV: AppLayout.tvOf(context),
      radius: KageRadius.md,
      frameGap: 2,
      semanticLabel: [
        '${a.title}\n${tr('Episode {n}', {'n': episode.episode})}',
        '$day $time',
        ?soon,
      ].join(', '),
      onPressed: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(KageRadius.thumb),
              child: CoverImage(a.cover, width: 42, height: 58),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: uiStyle(
                      context,
                      weight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text.rich(
                    TextSpan(
                      text: tr('Episode {episode}', {
                        'episode': episode.episode,
                      }),
                      children: [
                        if (soon != null)
                          TextSpan(
                            text: ' · $soon',
                            style: const TextStyle(color: sealGold),
                          ),
                      ],
                    ),
                    style: uiStyle(context, size: 15, color: muted),
                  ),
                  if (stacked) Wrap(spacing: 10, children: when),
                  if (left != null) ...[
                    const SizedBox(height: 6),
                    GoldBar(
                      1 - left.inSeconds / Duration.secondsPerDay,
                      round: KageRadius.mark,
                      burning: true,
                    ),
                  ],
                ],
              ),
            ),
            if (!stacked) ...[
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: when,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
