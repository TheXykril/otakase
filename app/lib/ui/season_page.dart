// In season: the new anime of the season as a stack of cards. Keep or skip,
// one after the other; what is kept fills the week below.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../data/in_season.dart';
import '../data/models.dart';
import '../data/movies.dart' show ContentMode, contentModeOf, genreTitle;
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import '../services.dart';
import 'card_stack.dart';
import 'components.dart';
import 'home_strip.dart';
import 'open_book.dart' show lengthText;
import 'profile_books.dart' show BooksHeader;
import 'season_week.dart';
import 'show_page.dart';
import 'whole_story_page.dart' show seenOf;
import '../words/words.dart';
import '../words/dates.dart';
import 'tab_note.dart';

const _offers = HomeOffers('SeasonOffers');

/// [anime]'s list, as AniList names it, or nothing.
String listOf(AppServices services, Anime anime) =>
    services.tracking.mergedCached(anime)?.status ??
    services.store.text('LocalStatus.${anime.key}');

SeasonStack stackOf(
  AppServices services,
  List<SeasonShow> shows,
  SeasonPicks picks,
) => SeasonStack(
  shows,
  picks,
  statusOf: (a) => listOf(services, a),
  seen: (a) => seenOf(services, a),
);

/// "Action, 12 episodes".
String cardFacts(Anime anime, {int genres = 2}) => [
  ...anime.genres.take(genres).map(genreTitle),
  if (anime.episodes > 1)
    tr('{episodes} episodes', {'episodes': anime.episodes})
  else if (anime.format == 'TV_SHORT' && anime.duration > 0)
    tr('{length} each', {'length': lengthText(anime.duration)}),
].indexed.map((w) => w.$1 == 0 ? w.$2 : w.$2.toLowerCase()).join(', ');

/// "From Wednesday 6 January, 17:45", or since when it is on.
String cardStart(SeasonShow show, DateTime now) {
  final at = show.starts;
  if (at == null) {
    final (year, month, _) = show.released;
    return month > 0 ? fromMonth(month) : tr('No date yet');
  }
  final day = fromDay(at);
  if (at.isBefore(now)) return tr('On since {day}', {'day': day});
  final from = tr('From {day}', {'day': day});
  return show.anime.nextEpisode == 1 ? '$from, ${clockTime(at)}' : from;
}

class SeasonPage extends StatefulWidget {
  const SeasonPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;

  @override
  State<SeasonPage> createState() => _SeasonPageState();
}

class _SeasonPageState extends State<SeasonPage> {
  AppServices get services => widget.services;
  bool get wide => widget.isTV || isDesktop;

  final season = Season.due(seasonClock());
  late final picks = SeasonPicks.read(services.store, season);
  List<SeasonShow>? shows;
  bool failed = false;

  /// The last answer, which can be taken back. What was kept goes on the list
  /// with the next answer, or when the page is left.
  ({SeasonShow show, bool kept})? last;
  SeasonShow? lastKept;

  /// Trackers whose list could not be read just now.
  List<String> unread = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_offers.clear(services));
    unawaited(load());
  }

  @override
  void dispose() {
    if (last case (:final show, kept: true)) {
      // Home listens to the store and must not rebuild while this page goes.
      scheduleMicrotask(() => unawaited(send(show, quiet: true)));
    }
    super.dispose();
  }

  Future<void> load() async {
    setState(() => failed = false);
    try {
      final (found, _) = await (
        services.catalog.newAnime(season),
        loadLists(),
      ).wait;
      if (!mounted) return;
      setState(() => shows = found);
      picks.count = found.length;
      // A tracker that did not answer last time gets another try.
      for (final show in found) {
        if (picks.unsent.contains(show.anime.id)) {
          await send(show, quiet: true);
        }
      }
    } catch (caught) {
      logCaught('season', caught);
      if (mounted) setState(() => failed = true);
    }
  }

  /// What is on a list already needs no card.
  Future<void> loadLists() async {
    if (!services.auth.hasAccounts) return;
    final lists = await services.tracking.combinedList(adult: false);
    unread = lists.notLoaded.where(services.auth.signedIn).toList();
  }

  SeasonStack get stack => stackOf(services, shows!, picks);

  void save() {
    picks.left = stack.left.length;
    unawaited(picks.save(services.store, season));
  }

  void answer(SeasonShow show, bool keep) {
    if (last case (show: final before, kept: true)) unawaited(send(before));
    setState(() {
      (keep ? picks.kept : picks.skipped).add(show.anime.id);
      if (keep) {
        picks.unsent.add(show.anime.id);
        lastKept = show;
      }
      last = (show: show, kept: keep);
    });
    save();
  }

  void takeBack() {
    final id = last!.show.anime.id;
    setState(() {
      for (final ids in [picks.kept, picks.skipped, picks.unsent]) {
        ids.remove(id);
      }
      if (last!.kept) lastKept = null;
      last = null;
    });
    save();
  }

  /// Puts what was kept on the list, unless it is on one already.
  Future<void> send(SeasonShow show, {bool quiet = false}) async {
    final anime = show.anime, store = services.store;
    final tracking = services.tracking;
    final messenger = quiet ? null : ScaffoldMessenger.maybeOf(context);
    try {
      if (listOf(services, anime).isEmpty) {
        await store.setLocalStatus(anime, 'PLANNING');
      }
      if (services.auth.hasAccounts) {
        for (final service in unread) {
          await tracking.entry(service, anime);
        }
        if (tracking.mergedCached(anime) == null) {
          try {
            await tracking.update(anime, status: 'PLANNING');
          } catch (_) {
            // One tracker is enough, the other one gets it with the next sync.
            if (tracking.mergedCached(anime) == null) rethrow;
          }
        }
      }
      picks.unsent.remove(anime.id);
      await picks.save(store, season);
    } catch (caught) {
      logCaught('season', caught);
      messenger?.showSnackBar(
        TabNote(
          content: Text(
            tr('{title} is kept here. Your list gets it next time.', {
              'title': anime.title,
            }),
          ),
        ),
      );
    }
  }

  void again() {
    setState(() {
      picks.skipped.clear();
      last = null;
    });
    save();
  }

  void openShow(Anime anime) => unawaited(
    Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) =>
            ShowPage(services: services, anime: anime, isTV: widget.isTV),
      ),
    ),
  );

  void openWeek() => unawaited(
    Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => SeasonWeekPage(
          services: services,
          season: season,
          kept: stack.kept,
          count: shows!.length,
          isTV: widget.isTV,
          onOpen: openShow,
        ),
      ),
    ),
  );

  String counted(SeasonStack stack) => wide
      ? tr('{answered} of {shows} new anime seen, {kept} kept', {
          'answered': stack.answered,
          'shows': shows!.length,
          'kept': stack.kept.length,
        })
      : tr('{answered} of {shows}, {kept} kept', {
          'answered': stack.answered,
          'shows': shows!.length,
          'kept': stack.kept.length,
        });

  /// What the viewer knows of the show before this one.
  (String, bool)? follows(SeasonShow show) {
    final before = show.follows;
    if (before == null) return null;
    final seen = seenOf(services, before);
    if (seen.done) {
      return (tr('You finished {title}', {'title': before.title}), true);
    }
    if (seen.episodes > 0) {
      return (
        tr('You are at episode {episodes} of {title}', {
          'episodes': seen.episodes,
          'title': before.title,
        }),
        true,
      );
    }
    return (tr('Goes on from {title}', {'title': before.title}), false);
  }

  Widget heading(SeasonStack? stack) => PageHeading(
    season.name,
    '旬',
    note: stack == null ? null : counted(stack),
    action: switch (last) {
      final last? => AppButton(
        key: const Key('season-back'),
        label: wide
            ? tr('Take back')
            : tr('Take back {title}', {'title': last.show.anime.title}),
        icon: LucideIcons.undo2,
        iconOnly: !wide,
        variant: ButtonVariant.secondary,
        isTV: widget.isTV,
        onPressed: takeBack,
      ),
      null => null,
    },
  );

  Widget about(SeasonShow show, {required int lines}) {
    final known = follows(show);
    final start = cardStart(show, seasonClock());
    return Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          show.anime.title,
          maxLines: wide ? 3 : 2,
          overflow: TextOverflow.ellipsis,
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: roleStyle(context, TextRole.title),
        ),
        SizedBox(height: wide ? 10 : 6),
        Text(
          wide || show.anime.genres.isEmpty
              ? cardFacts(show.anime, genres: 3)
              : cardFacts(show.anime),
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: roleStyle(context, TextRole.body, color: fgBright),
        ),
        Text(start, style: roleStyle(context, TextRole.meta)),
        if (known case (final words, final seen)?)
          Text(
            words,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: roleStyle(
              context,
              TextRole.meta,
              color: seen ? sealGold : muted,
            ),
          ),
        if (lines > 0 && show.anime.description.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            show.anime.description.replaceAll(RegExp(r'\s+'), ' '),
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: roleStyle(context, TextRole.meta),
          ),
        ],
      ],
    );
  }

  Widget button(SeasonShow show, bool keep) => AppButton(
    key: Key(keep ? 'season-keep' : 'season-skip'),
    label: keep ? tr('Keep') : tr('Skip'),
    icon: keep ? LucideIcons.check : LucideIcons.x,
    filled: keep,
    variant: keep ? null : ButtonVariant.secondary,
    isTV: widget.isTV,
    autofocus: keep && widget.isTV,
    onPressed: () => answer(show, keep),
  );

  Widget end(SeasonStack stack) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        tr('That was all of {name}', {'name': season.name}),
        style: roleStyle(context, TextRole.title),
      ),
      const SizedBox(height: 8),
      Text(
        stack.kept.isEmpty
            ? tr('You kept nothing this time.')
            : tr(
                'You kept {kept} of {shows}. They are on your Planning list.',
                {'kept': stack.kept.length, 'shows': shows!.length},
              ),
        style: roleStyle(context, TextRole.body),
      ),
      const SizedBox(height: KageSpace.s4),
      FrameOutdent(
        child: Wrap(
          children: [
            if (stack.kept.isNotEmpty)
              AppButton(
                key: const Key('season-week-button'),
                label: tr('Your {word} week', {'word': season.word}),
                filled: true,
                isTV: widget.isTV,
                autofocus: widget.isTV,
                onPressed: openWeek,
              ),
            if (picks.skipped.isNotEmpty)
              AppButton(
                key: const Key('season-again'),
                label: tr('See the skipped ones again'),
                variant: ButtonVariant.secondary,
                isTV: widget.isTV,
                autofocus: widget.isTV && stack.kept.isEmpty,
                onPressed: again,
              ),
          ],
        ),
      ),
    ],
  );

  Widget cards(SeasonStack stack, Size size) => CardStack(
    key: const Key('season-cards'),
    cardKey: const Key('season-card'),
    cards: [
      for (final SeasonShow(:anime) in stack.left.take(3))
        StackedCard(
          anime.id,
          name: anime.title,
          cover: anime.coverLarge.isEmpty ? anime.cover : anime.coverLarge,
        ),
    ],
    size: size,
    stamp: '旬',
    onOpen: () => openShow(stack.left.first.anime),
    onAnswer: (keep) => answer(stack.left.first, keep),
    draggable: !widget.isTV,
  );

  Widget widePage(SeasonStack stack) => LayoutBuilder(
    builder: (context, box) {
      final text = MediaQuery.textScalerOf(context).scale(1);
      final tall = math.max(220.0, box.maxHeight - 300 * math.max(1, text));
      final height = math.min(tall, 520.0), width = height * .7;
      final show = stack.left.firstOrNull;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(desktopSide, 0, desktopSide, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading(stack),
            const SizedBox(height: KageSpace.s4),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: height + 16),
              child: show == null
                  ? Padding(
                      padding: const EdgeInsets.only(top: KageSpace.s4),
                      child: end(stack),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        cards(stack, Size(width, height)),
                        const SizedBox(width: 64),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              about(show, lines: height > 360 ? 5 : 3),
                              const SizedBox(height: KageSpace.s4),
                              FrameOutdent(
                                child: Wrap(
                                  children: [
                                    button(show, false),
                                    button(show, true),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (lastKept case final kept?
                            when box.maxWidth >= 1200) ...[
                          const SizedBox(width: 40),
                          LastKept(kept, now: seasonClock()),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: KageSpace.s4),
            if (stack.kept.isNotEmpty)
              WeekBoxes(
                key: const Key('season-week'),
                shows: stack.kept,
                word: season.word,
                isTV: widget.isTV,
                onPressed: openWeek,
              ),
          ],
        ),
      );
    },
  );

  Widget phonePage(SeasonStack stack) {
    final show = stack.left.firstOrNull;
    if (show == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          heading(stack),
          const SizedBox(height: KageSpace.s5),
          end(stack),
        ],
      );
    }
    final text = math.max(1, MediaQuery.textScalerOf(context).scale(1));
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final height = math.min(
                math.max(220.0, box.maxHeight - 320 * text),
                (box.maxWidth - 90) / .7,
              );
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight - 20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      heading(stack),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: cards(stack, Size(height * .7, height)),
                      ),
                      about(show, lines: 0),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: FrameOutdent(
            child: Row(
              children: [
                Expanded(child: button(show, false)),
                Expanded(child: button(show, true)),
              ],
            ),
          ),
        ),
        if (stack.kept.isNotEmpty)
          AppButton(
            key: const Key('season-week'),
            label: tr('Your {word} week', {'word': season.word}),
            variant: ButtonVariant.text,
            onPressed: openWeek,
          )
        else
          const SizedBox(height: 12),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: bgDeep,
    body: Column(
      children: [
        BooksHeader(isTV: wide, back: true),
        Expanded(
          child: failed
              ? ListView(
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? desktopSide : 20,
                    vertical: wide ? 0 : 8,
                  ),
                  children: [
                    heading(null),
                    FailureView(
                      message: tr(
                        'The new anime could not be loaded. Check your '
                        'connection and retry.',
                      ),
                      onRetry: () => unawaited(load()),
                      isTV: widget.isTV,
                    ),
                  ],
                )
              : shows == null
              // Taller than a phone on its side.
              ? SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? desktopSide : 20,
                    vertical: wide ? 0 : 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading(null),
                      const SizedBox(height: KageSpace.s4),
                      const SkeletonBlock(width: 230, height: 330),
                    ],
                  ),
                )
              // Lists change on the pages opened from here.
              : ListenableBuilder(
                  listenable: Listenable.merge([
                    services.store,
                    services.tracking,
                  ]),
                  builder: (context, _) =>
                      wide ? widePage(stack) : phonePage(stack),
                ),
        ),
      ],
    ),
  );
}

/// What was kept a moment ago, beside the next card.
class LastKept extends StatelessWidget {
  const LastKept(this.show, {super.key, required this.now});
  final SeasonShow show;
  final DateTime now;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 340,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(KageRadius.poster),
          child: show.anime.banner.isEmpty
              ? CoverImage(show.anime.cover, width: 106, height: 150)
              : CoverImage(
                  show.anime.banner,
                  width: 340,
                  height: 150,
                  banner: true,
                ),
        ),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(
            text: tr('Last kept: '),
            children: [
              TextSpan(
                text: show.anime.title,
                style: TextStyle(color: fgBright),
              ),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: roleStyle(context, TextRole.meta),
        ),
        Text(cardStart(show, now), style: roleStyle(context, TextRole.meta)),
      ],
    ),
  );
}

/// Leads from Home to a season that is about to start or has just begun,
/// while there are cards left.
class SeasonStrip extends StatelessWidget {
  const SeasonStrip({super.key, required this.services, required this.onOpen});
  final AppServices services;
  final VoidCallback onOpen;

  static bool shown(AppServices services) {
    final now = seasonClock(), season = Season.due(now), store = services.store;
    // A new profile has other things to find first.
    if (contentModeOf(store) == ContentMode.movies ||
        store.history.isEmpty && services.auth.accounts.isEmpty) {
      return false;
    }
    if (now.isAfter(season.start.add(const Duration(days: 28)))) return false;
    final picks = SeasonPicks.read(store, season);
    return (picks.count == 0 || picks.left > 0) &&
        _offers.open(services, now, since: season.opens);
  }

  static void offered(AppServices services) {
    final now = seasonClock();
    unawaited(_offers.count(services, now, since: Season.due(now).opens));
  }

  @override
  Widget build(BuildContext context) {
    final season = Season.due(seasonClock());
    final picks = SeasonPicks.read(services.store, season);
    return HomeStrip(
      key: const Key('season-strip'),
      mark: (wide) => KanjiMark('旬', size: wide ? 50 : 40),
      title: season.name,
      words: picks.count == 0
          ? tr('Pick what to watch from the new anime')
          : tr('{left} new anime left to look at', {'left': picks.left}),
      onOpen: onOpen,
    );
  }
}
