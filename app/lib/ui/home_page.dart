import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/sounds.dart';
import '../data/app_log.dart';
import '../data/availability.dart' show upcomingTitle;
import '../data/blocks.dart';
import '../data/connection.dart';
import '../cast/car_screen.dart';
import '../core.dart';
import '../data/models.dart';
import '../data/continuation.dart';
import '../data/festival.dart' show Stall;
import '../data/home_widgets.dart';
import '../data/in_season.dart';
import '../data/movies.dart';
import '../data/nap.dart';
import '../data/profiles.dart' show profileMarks;
import '../data/question.dart';
import '../data/tracking.dart';
import '../services.dart';
import '../desktop/desktop_core.dart';
import '../desktop/desktop_home.dart';
import 'components.dart';
import 'cover_wallpaper.dart';
import 'discovery_home.dart';
import 'gold.dart';
import 'home_market.dart';
import 'block_sample.dart';
import 'home_blocks.dart';
import 'ruler_touch.dart';
import 'home_question.dart';
import 'list_shelf.dart';
import 'market.dart';
import 'bento_page.dart' show BentoStrip;
import 'block_cards.dart';
import 'evening_page.dart' show EveningStrip, openEvening;
import 'season_page.dart' show SeasonStrip, stackOf;
import 'page_groups.dart' show openSchedule;
import 'nap_page.dart' show NapCard;
import 'next_episodes.dart';
import 'page_builder.dart';
import 'stalls.dart' show coverOf;
import 'summoned.dart';
import 'taste.dart';
import 'tour.dart';
import 'vote_page.dart';
import 'your_year.dart';
import '../data/trakt.dart' show MediaTitle;
import 'movies_pages.dart' show shelvesOf, titleCardsOf, titleCaption;
import '../words/words.dart';

/// Two lists that are each newest first, merged newest first while keeping
/// each list's own order.
List<WatchEntry> mergeRecent(List<WatchEntry> a, List<WatchEntry> b) {
  final out = <WatchEntry>[];
  var i = 0, j = 0;
  while (i < a.length || j < b.length) {
    if (j >= b.length || i < a.length && a[i].updated >= b[j].updated) {
      out.add(a[i++]);
    } else {
      out.add(b[j++]);
    }
  }
  return out;
}

class NativeTitle extends StatelessWidget {
  const NativeTitle(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => title.trim().isEmpty
      ? const SizedBox.shrink()
      : ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            decoration: BoxDecoration(
              color: bgDeep.withValues(alpha: .94),
              borderRadius: BorderRadius.circular(KageRadius.spine),
            ),
            child: Text(
              title.characters.join('\n'),
              maxLines: 9,
              overflow: TextOverflow.clip,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'NotoSansJP',
                fontSize: 15,
                height: 1.3,
                color: fgBright,
              ),
            ),
          ),
        );
}

/// The phone's banner: what to carry on with, or a trending pick.
class ResumeCard extends StatelessWidget {
  const ResumeCard({
    super.key,
    required this.entry,
    required this.onResume,
    required this.onOpen,
    this.kicker,
    this.action,
    this.onMenu,
    this.summoned = false,
  });
  final WatchEntry entry;

  /// The ruler put it here: it stands in gold and says so.
  final bool summoned;

  /// Long press, right click or the remote's Info key: more for it.
  final VoidCallback? onMenu;

  /// Replace the line above the title and the play button's name, for a
  /// film, a series or a trending pick.
  final String? kicker, action;
  final VoidCallback onOpen;

  /// Null while it can only be read about.
  final VoidCallback? onResume;

  static double heightOf(BuildContext context) => math.max(
    MediaQuery.sizeOf(context).height < 800 ? 244.0 : 292.0,
    292 * MediaQuery.textScalerOf(context).scale(1),
  );

  @override
  Widget build(BuildContext context) {
    final anime = entry.anime;
    final knownDuration = entry.duration > 0;
    final height = heightOf(context);
    final titleStyle = anime.title.length > 38
        ? uiStyle(context, size: 28, weight: FontWeight.w700, height: 1.2)
        : display.copyWith(fontSize: 33, height: 1);
    final card = CardMenu(
      onMenu: onMenu,
      child: Container(
        key: const Key('resume-card'),
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(KageRadius.panel),
          border: Border.all(color: resumeEdge),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(KageRadius.panel),
          child: Semantics(
            container: true,
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpen,
              onLongPress: onMenu,
              onSecondaryTap: onMenu,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  HeroArt(anime, height: height),
                  if (anime.nativeTitle.isNotEmpty)
                    Positioned(
                      right: 10,
                      top: 16,
                      child: NativeTitle(anime.nativeTitle),
                    ),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 48, 42, 20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (summoned)
                            const SummonedLine()
                          else
                            Text(
                              (kicker ?? episodeCaption(entry)).toUpperCase(),
                              style: mono.copyWith(fontSize: 15, color: fg),
                            ),
                          const SizedBox(height: 8),
                          Text(
                            anime.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: titleStyle,
                          ),
                          const SizedBox(height: 12),
                          FrameOutdent(
                            child: AppButton(
                              key: const Key('home-resume'),
                              label: onResume == null
                                  ? tr('Details')
                                  : action ??
                                        (entry.position > 0
                                            ? tr('Resume')
                                            : tr('Play')),
                              icon: onResume == null
                                  ? LucideIcons.info
                                  : LucideIcons.play,
                              filled: true,
                              autofocus: true,
                              onPressed: onResume ?? onOpen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (knownDuration && entry.position > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: GoldBar(
                        entry.position / entry.duration,
                        burning: true,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return summoned
        ? GoldFrame(
            corners: BorderRadius.circular(KageRadius.panel),
            child: card,
          )
        : LookLies(deep: 20, seed: 3, radius: KageRadius.panel, child: card);
  }
}

/// The phone's banner while there is nothing to carry on with: a trending
/// pick.
class FeaturedCard extends StatelessWidget {
  const FeaturedCard(this.pick, {super.key});
  final HeroPick pick;

  /// On a short phone the full height pushes the button under the floating
  /// tab bar on first view, so the card gives some up there.
  static double heightOf(BuildContext context) => math.min(
    math.max(292.0, 292 * MediaQuery.textScalerOf(context).scale(1)),
    math.max(
      MediaQuery.textScalerOf(context).scale(220),
      MediaQuery.sizeOf(context).height * .4,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final height = heightOf(context);
    return SizedBox(
      key: const Key('discovery-featured'),
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KageRadius.panel),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // The button on the card does the same for a screen reader.
          excludeFromSemantics: true,
          onTap: pick.onDetails,
          child: Stack(
            fit: StackFit.expand,
            children: [
              HeroArt(pick.anime, height: height),
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(pick.kicker, style: uiStyle(context, color: muted)),
                      const SizedBox(height: 8),
                      Text(
                        pick.anime.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: uiStyle(
                          context,
                          size: 28,
                          weight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FrameOutdent(
                        child: AppButton(
                          key: const Key('discovery-open'),
                          label: tr('Details'),
                          icon: LucideIcons.info,
                          filled: true,
                          onPressed: pick.onDetails,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.services,
    required this.isTV,
    required this.onOpen,
    required this.onResume,
    required this.onSearch,
    this.active = true,
    this.topInset = 0,
  });
  final AppServices services;

  /// How often Continue watching was worked out, for tests.
  @visibleForTesting
  static int continuationBuilds = 0;

  /// How long what everybody gets, like trending, stays as it is. AniList's
  /// answers are kept that long anyway.
  static const lasts = Duration(minutes: 10);
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;
  final bool isTV, active;
  final double topInset;
  final void Function(Anime) onOpen;
  final void Function(WatchEntry) onResume;
  final VoidCallback onSearch;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  /// What a TV's remote rests on. Only the hero follows it: the rows below
  /// stay as they are.
  final focused = ValueNotifier<WatchEntry?>(null);
  Timer? artTimer;
  Timer? clock;
  String identity = '';
  final snapshots = <String, List<ListEntry>>{};
  final blocks = <String, GlobalKey<_AccountBlockState>>{};
  bool refreshScheduled = false;
  HomeData? featured;
  late final AppLifecycleListener lifecycle = AppLifecycleListener(
    onResume: () {
      if (mounted && showsTitles) {
        unawaited(widget.services.movies.syncIfStale());
      }
      if (mounted) lookOnline();
    },
  );

  /// Without internet the bento is what there is to watch.
  void lookOnline() {
    final bento = widget.services.bento;
    if (bento.bento != null) unawaited(bento.look());
  }

  /// Whether this profile's Home has films and series, and whether it has
  /// anime.
  bool get showsTitles =>
      contentModeOf(widget.services.store) != ContentMode.anime;
  bool get showsAnime =>
      contentModeOf(widget.services.store) != ContentMode.movies;
  bool titlesSynced = false;

  /// What the profile showed when Home was last built.
  ContentMode? content;

  /// Which pick the banner shows. It only moves when the viewer swipes or
  /// picks a dot: a resume card that changes on its own is easy to mis-tap.
  int banner = 0;
  void moveBanner(int step) => setState(() => banner += step);

  /// The films and series watched to the end; null until they are asked for
  /// again. There can be thousands.
  List<Anime>? finished;

  void titlesChanged() {
    finished = null;
    if (mounted && showsTitles && heard) setState(() {});
  }

  /// Whether news is worth a build now. Out of sight it waits for the build
  /// that comes with Home's return, but a phone's home screen widgets are
  /// fed from here too.
  bool get heard => !widget.isTV || onScreen(context);

  /// The ruler's title or question rises when it comes while Home is there.
  /// Meanwhile it can't be pressed: the finger was on its way to something
  /// else.
  late final arrival = AnimationController(
    vsync: this,
    duration: KageMotion.arrive,
    value: 1,
    // It has to wait as long with reduced motion.
    animationBehavior: AnimationBehavior.preserve,
  );
  String? summonedId, askedId;
  int? answer;
  late final market = HomeMarket(widget.services);
  String marketStamp = '';
  final heroPlay = FocusNode();

  /// What the ruler asks and nobody answered here yet.
  Question? get asking {
    final asked = widget.services.world.asked;
    return asked == null || widget.services.world.pickedFor(asked.id) != null
        ? null
        : asked;
  }

  void worldChanged() {
    if (!mounted) return;
    final world = widget.services.world, asked = world.asked;
    final summoned = world.summoned?.id;
    final picked = asked == null ? null : world.pickedFor(asked.id);
    if (market.stamp != marketStamp) {
      setState(() => marketStamp = market.stamp);
    }
    if (summoned == summonedId && asked?.id == askedId && picked == answer) {
      return;
    }
    final rises = asked != null && picked == null
        ? asked.id != askedId
        : summoned != summonedId && summonedPick(const []) != null;
    setState(() {
      summonedId = summoned;
      askedId = asked?.id;
      answer = picked;
      banner = 0;
      if (rises) {
        artTimer?.cancel();
        focused.value = null;
      }
    });
    if (rises) unawaited(arrival.forward(from: 0));
  }

  void answerQuestion() {
    if (arrival.isAnimating) return;
    final s = widget.services;
    unawaited(
      openVote(
        context,
        s.world,
        s.profiles?.active.mark ?? profileMarks.keys.first,
      ),
    );
  }

  // Continue watching and Up next are worked out once per change of the
  // lists, the history or the minute, not on every rebuild.
  int snapshotsVersion = 0, storeVersion = 0, minute = 0;
  Object? continuationKey;
  Continuation? continuationCache;
  void storeChanged() => storeVersion++;

  Continuation continuationNow() {
    if (!showsAnime) return const Continuation([], []);
    final key = (identity, snapshotsVersion, storeVersion, minute);
    if (key == continuationKey && continuationCache != null) {
      return continuationCache!;
    }
    HomePage.continuationBuilds++;
    final s = widget.services, store = s.store;
    final now = DateTime.now();
    final built = buildContinuation(
      snapshots.values.expand((e) => e).toList(),
      store.history,
      // 18+ titles stay off Home even when watched; lists and search keep
      // them.
      adult: false,
      now: now,
    );
    final starting = firstEpisodes(keptOfSeason(), now);
    final week = now.add(const Duration(days: 7)).millisecondsSinceEpoch;
    final soon = [
      for (final e in starting)
        if (e.airsAt.isAfter(now) && e.airingAt * 1000 < week) e,
    ];
    final result = soon.isEmpty
        ? built
        : Continuation(
            built.continueWatching,
            [...built.upNext, ...soon]
              ..sort((a, b) => a.airingAt.compareTo(b.airingAt)),
          );
    continuationKey = key;
    continuationCache = result;
    // Telling the alerts what is coming happens after the frame, not
    // while building it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      s.episodeAlerts.watch(
        [...built.upNext, ...starting],
        on: store.flag('EpisodeAlerts'),
        tv: s.screens.elsewhere != null,
        stills: !store.flag('HideEpisodeSpoilers'),
        watched: (out) => switch (out.anime) {
          final anime? =>
            (store.entry(anime)?.watched.contains(out.episode) ?? false) ||
                snapshots.values
                    .expand((e) => e)
                    .any(
                      (e) =>
                          sameShow(e.anime, anime) && e.progress >= out.episode,
                    ),
          null => s.movies.watched(
            out.series!,
            season: out.season,
            episode: out.episode,
          ),
        },
      );
    });
    return result;
  }

  /// Anime watched to the end, the last one first.
  List<Anime> lastFinished() {
    final listed = [
      for (final e in snapshots.values.expand((e) => e))
        if (e.status == 'COMPLETED') e,
    ];
    if (listed.isEmpty) return widget.services.store.localList('COMPLETED');
    int at(ListEntry e) => e.updatedAt?.millisecondsSinceEpoch ?? 0;
    return [
      for (final e in listed..sort((a, b) => at(b).compareTo(at(a)))) e.anime,
    ];
  }

  /// The new anime of the season, for somebody who went through it.
  List<SeasonShow>? newAnime;
  bool newAnimeAsked = false;

  List<SeasonShow> keptOfSeason() {
    final s = widget.services, season = Season.due(seasonClock());
    final picks = SeasonPicks.read(s.store, season);
    if (picks.count == 0) return const [];
    if (newAnime == null && !newAnimeAsked) {
      newAnimeAsked = true;
      unawaited(
        s.catalog
            .newAnime(season)
            .then((found) {
              if (!mounted) return;
              setState(() {
                newAnime = found;
                continuationKey = null;
              });
            })
            .catchError((Object caught) => logCaught('home_page', caught)),
      );
    }
    return switch (newAnime) {
      final shows? => stackOf(s, shows, picks).kept,
      _ => const [],
    };
  }

  /// Pulls the film and series watchlist and progress once titles show.
  Future<void> syncTitles({bool force = false}) async {
    titlesSynced = true;
    try {
      await widget.services.trakt.load();
      await widget.services.movies.sync(force: force);
    } catch (caught) {
      logCaught('home_page', caught);
      // Home keeps what is saved on this device.
    }
  }

  @override
  void initState() {
    super.initState();
    lifecycle;
    widget.services.movies.addListener(titlesChanged);
    final world = widget.services.world;
    summonedId = world.summoned?.id;
    askedId = world.asked?.id;
    answer = askedId == null ? null : world.pickedFor(askedId!);
    marketStamp = market.stamp;
    widget.services.world.addListener(worldChanged);
    widget.services.store.addListener(storeChanged);
    lookOnline();
    clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      minute++;
      if (onScreen(context)) setState(() {});
      // Picks up films and episodes watched on other devices meanwhile.
      if (widget.active && showsTitles) {
        unawaited(
          widget.services.movies.syncIfStale(gap: const Duration(minutes: 5)),
        );
      }
    });
  }

  @override
  void didUpdateWidget(HomePage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      scheduleRefresh();
    }
  }

  void scheduleRefresh() {
    if (refreshScheduled) return;
    refreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      refreshScheduled = false;
      if (mounted && widget.active) unawaited(catchUp());
    });
  }

  /// Back on Home: asks again only for what changed here meanwhile or has
  /// had time to change elsewhere. Every page opened from Home ends here, and
  /// a list of hundreds takes a TV a while to read.
  Future<void> catchUp() async {
    final loaded = loadedAt;
    if (loaded == null ||
        HomePage.clock().difference(loaded) > HomePage.lasts) {
      return refresh();
    }
    await Future.wait([
      if (showsTitles) widget.services.movies.syncIfStale(),
      for (final block in blocks.values) ?block.currentState?.loadIfDue(),
    ]);
  }

  /// When everything on Home was last asked for; null when some of it did
  /// not come.
  DateTime? loadedAt = HomePage.clock();

  /// The lists of films and series from Trakt, by name.
  Map<String, List<MediaTitle>> featuredTitles = {};

  /// Why trending did not come, and whether it is still on its way.
  String? featuredError;
  bool featuring = true;
  int featuredRequest = 0;

  /// Shows, films and series in the genres the profile likes.
  List<Anime> picked = [];

  bool featureRequested = false;

  Future<void> loadFeatured({bool refresh = false}) async {
    featureRequested = true;
    final request = ++featuredRequest;
    // Signed in, trending may stay as it is for as long as it is kept.
    final guest =
        !showsAnime || !['AniList', 'MAL'].any(widget.services.auth.signedIn);
    unawaited(
      pickedForYou(widget.services).then((found) {
        if (mounted) setState(() => picked = found);
      }),
    );
    setState(() {
      featuring = true;
      featuredError = null;
    });
    final titles = showsTitles
        ? shelvesOf(widget.services)
              .load(refresh: refresh && guest)
              .then((rows) {
                if (mounted) setState(() => featuredTitles = rows);
              })
        : Future<void>.value();
    try {
      if (!showsAnime) {
        await titles;
        return;
      }
      // Anime still shows without them; they come back on the next refresh.
      unawaited(titles.catchError((Object _) => loadedAt = null));
      if (refresh && guest) widget.services.catalog.clear();
      // Home never shows 18+ titles, whatever the account allows.
      final data = await widget.services.catalog.home(adult: false);
      if (mounted && request == featuredRequest) {
        setState(() => featured = data);
      }
    } catch (caught) {
      logCaught('home_page', caught);
      loadedAt = null;
      if (mounted && request == featuredRequest) {
        setState(
          () => featuredError = showsAnime
              ? errorMessage(caught)
              : tr('Movies and shows could not be loaded.'),
        );
      }
    } finally {
      if (mounted && request == featuredRequest) {
        setState(() => featuring = false);
      }
    }
  }

  /// What the banner takes turns with: the shows you are watching, or
  /// trending ones while there are none.
  List<HeroPick> heroPicks(
    List<WatchEntry> continuing,
    Map<String, MovieEntry> titleProgress,
    ValueChanged<Anime> onMenu,
  ) {
    if (continuing.isEmpty) {
      return [
        for (final a in trending().take(widget.isTV ? 1 : 5))
          HeroPick(
            anime: a,
            kicker: switch (titleCardsOf(widget.services).title(a)) {
              final t? =>
                t.isShow ? tr('Trending series') : tr('Trending movie'),
              _ => tr('Trending anime'),
            },
            action: titleCardsOf(widget.services).title(a)?.isShow == false
                ? tr('Play movie')
                : tr('Play episode 1'),
            onPlay: () => widget.onResume(WatchEntry(anime: a)),
            onDetails: () => widget.onOpen(a),
          ),
      ];
    }
    return [
      for (final e in continuing.take(3))
        HeroPick(
          entry: e,
          anime: e.anime,
          kicker: switch (titleProgress[e.anime.key]) {
            final t? => titleCaption(t),
            _ => episodeCaption(e),
          },
          action: switch (titleProgress[e.anime.key]) {
            final t? => titleAction(t),
            _ => episodeAction(e),
          },
          onPlay: () => widget.onResume(e),
          onDetails: () => widget.onOpen(e.anime),
          onMenu: () => onMenu(e.anime),
        ),
    ];
  }

  /// The title the ruler put on top of every Home, also of one that shows
  /// other things. Null without one, or when this device can't play it and
  /// hides such titles.
  HeroPick? summonedPick(List<WatchEntry> continuing) {
    final s = widget.services, hit = s.world.summoned?.hit;
    if (hit == null) return null;
    final card = hit.anime ?? titleCardsOf(s).card(hit.title!);
    if (s.availability.visible([card], upcomingOk: true).isEmpty) return null;
    void Function() settled(VoidCallback act) => () {
      if (!arrival.isAnimating) act();
    };
    HeroPick pick(WatchEntry entry, String? action) => HeroPick(
      anime: card,
      entry: entry,
      kicker: '',
      action: action ?? '',
      summoned: true,
      onPlay: action == null ? null : settled(() => widget.onResume(entry)),
      onDetails: settled(() => widget.onOpen(card)),
    );

    if (hit.title case final title?) {
      final left = s.movies.continuing
          .where((e) => e.title.key == title.key)
          .firstOrNull;
      return pick(
        left == null ? WatchEntry(anime: card) : titleEntry(left),
        upcomingTitle(title)
            ? null
            : left != null
            ? titleAction(left)
            : title.isShow
            ? tr('Play episode 1')
            : tr('Play movie'),
      );
    }
    final left = continuing.where((e) => sameShow(e.anime, card)).firstOrNull;
    if (left != null) {
      return pick(
        WatchEntry(
          anime: card,
          episode: left.episode,
          position: left.position,
          duration: left.duration,
          updated: left.updated,
        ),
        episodeAction(left),
      );
    }
    final listed = snapshots.values
        .expand((e) => e)
        .where((e) => sameShow(e.anime, card))
        .firstOrNull;
    final next = WatchEntry(anime: card, episode: (listed?.progress ?? 0) + 1);
    final show = listed?.anime ?? card;
    // Nothing of it is left to play when it isn't out or all is watched.
    final out =
        show.status != 'NOT_YET_RELEASED' &&
        (show.airedEpisodes == 0 || next.episode <= show.airedEpisodes);
    return pick(next, out ? episodeAction(next) : null);
  }

  WatchEntry titleEntry(MovieEntry e) => WatchEntry(
    anime: titleCardsOf(widget.services).card(e.title),
    episode: e.episode,
    position: e.position,
    duration: e.duration,
    updated: e.updated,
  );

  String titleAction(MovieEntry t) =>
      '${t.started ? tr('Resume') : tr('Play')}'
      '${t.title.isShow && t.episode > 0 ? ' ${t.code}' : ''}';

  String episodeAction(WatchEntry e) => e.position > 0
      ? tr('Resume episode {episode}', {'episode': e.episode})
      : tr('Play episode {episode}', {'episode': e.episode});

  /// Trending anime, films and series, taking turns.
  List<Anime> trending() {
    final cards = titleCardsOf(widget.services);
    final anime = [
      if (showsAnime)
        for (final a in featured?.trending ?? const <Anime>[])
          if (!a.isAdult) a,
    ];
    final films = [
      if (showsTitles)
        for (final t in dealt([
          featuredTitles['Trending movies'] ?? const <MediaTitle>[],
          featuredTitles['Trending shows'] ?? const <MediaTitle>[],
        ]))
          cards.card(t),
    ];
    return widget.services.availability.visible(dealt([anime, films]));
  }

  /// What the stalls of the night market have for this person: what isn't
  /// [known] to them first, and their own lists when nothing else is there.
  List<Anime> stalled(Set<String> known) {
    final own = [
      for (final e in snapshots.values.expand((e) => e))
        if (e.status == 'PLANNING') e.anime,
    ];
    final found = <String, Anime>{};
    for (final a in widget.services.availability.visible([
      ...dealt([picked, trending()]).where((a) => !known.contains(a.key)),
      ...own,
      ...trending(),
    ])) {
      if (a.isAdult || coverOf(a).isEmpty) continue;
      found.putIfAbsent(a.key, () => a);
    }
    return found.values.take(24).toList();
  }

  Future<void> refresh({bool forceSync = false}) async {
    loadedAt = HomePage.clock();
    unawaited(loadFeatured(refresh: true));
    await Future.wait([
      if (showsTitles) syncTitles(force: forceSync),
      ...blocks.values.map(
        (key) =>
            key.currentState?.load(forceSync: forceSync) ??
            Future<void>.value(),
      ),
    ]);
  }

  void focusEntry(ListEntry entry) {
    artTimer?.cancel();
    artTimer = Timer(
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : KageMotion.base,
      () {
        if (!mounted) return;
        if (entry.anime.airedEpisodes > 0 &&
            entry.progress >= entry.anime.airedEpisodes) {
          focused.value = null;
          return;
        }
        focused.value = WatchEntry(
          anime: entry.anime,
          episode: entry.progress + 1,
        );
      },
    );
  }

  /// A TV remote resting on a Continue watching card puts it in the hero.
  void focusWatch(WatchEntry entry) {
    artTimer?.cancel();
    artTimer = Timer(
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : KageMotion.base,
      () {
        if (mounted) focused.value = entry;
      },
    );
  }

  /// The hero pick for what a TV remote rests on: its Continue watching pick
  /// when it has one, otherwise the next episode from the list.
  HeroPick focusPick(WatchEntry e, List<HeroPick> picks) =>
      picks.where((p) => p.anime.key == e.anime.key).firstOrNull ??
      HeroPick(
        entry: e,
        anime: e.anime,
        kicker: tr('On your list · {episode}', {'episode': episodeCaption(e)}),
        action: tr('Play episode {episode}', {'episode': e.episode}),
        onPlay: () => widget.onResume(e),
        onDetails: () => widget.onOpen(e.anime),
      );

  @override
  void dispose() {
    widget.services.movies.removeListener(titlesChanged);
    widget.services.world.removeListener(worldChanged);
    arrival.dispose();
    focused.dispose();
    heroPlay.dispose();
    widget.services.store.removeListener(storeChanged);
    lifecycle.dispose();
    artTimer?.cancel();
    clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services, store = s.store;
    final stamp =
        '${s.auth.accounts.values.map((a) => '${a.service}:${a.userId}').join(',')}:${store.adultAllowed}';
    if (identity != stamp) {
      identity = stamp;
      snapshots.clear();
      snapshotsVersion++;
      focused.value = null;
    }
    if (content != contentModeOf(store)) {
      if (content != null) featureRequested = titlesSynced = false;
      finished = null;
      content = contentModeOf(store);
    }
    final continuation = continuationNow();
    // Films and series join Continue watching and the banner, and the Trakt
    // watchlist joins the Planning list.
    final titles = showsTitles, anime = showsAnime;
    if (titles && !titlesSynced) {
      titlesSynced = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(syncTitles());
      });
    }
    final cards = titleCardsOf(s);
    final titleProgress = <String, MovieEntry>{};
    final titleEntries = <WatchEntry>[
      if (titles)
        for (final e in s.movies.continuing) titleEntry(e),
    ];
    if (titles) {
      for (final e in s.movies.continuing) {
        titleProgress[cards.card(e.title).key] = e;
      }
    }
    final continuing = mergeRecent(
      continuation.continueWatching
          .where(
            (e) => !s.store.continueHidden(e.anime.key, e.episode, e.updated),
          )
          .toList(),
      titleEntries,
    );
    // The Android Auto screen lists the same row; films and shows stay on
    // the phone.
    CarScreen.instance.offer(
      continuing.where((e) => !titleProgress.containsKey(e.anime.key)),
    );
    // Nothing of a profile behind a lock shows on the phone's home screen.
    final locked = switch (s.profiles) {
      final all? => all.asks(all.active),
      _ => false,
    };
    final ahead = [
      if (!locked)
        for (final e in continuing.take(12))
          WidgetShow(
            e,
            title: titleProgress[e.anime.key]?.title,
            detail: WidgetShow.line(
              e,
              code: switch (titleProgress[e.anime.key]) {
                final t? when t.title.isShow && t.episode > 0 => t.code,
                _ => null,
              },
            ),
          ),
    ];
    HomeWidgets.instance.offer(
      preferences: store.preferences,
      profile: s.profileId,
      shows: ahead,
      next: locked ? const [] : continuation.upNext,
    );
    CoverWallpaper.instance.offer(
      preferences: store.preferences,
      profile: s.profileId,
      watching: ahead,
      next: locked ? const [] : continuation.upNext,
      ready:
          locked ||
          !anime ||
          snapshots.isNotEmpty ||
          !['AniList', 'MAL'].any(s.auth.signedIn),
      finished: () => locked ? const [] : lastFinished(),
      private: () => {
        for (final e in snapshots.values.expand((e) => e))
          if (e.isPrivate) e.anime.key,
      },
    );
    // Long press, right click or the remote's Info key on a Continue
    // watching card offers to take it off the row.
    Future<void> removeContinue(Anime card) async {
      final remove = tr('Remove from Continue watching');
      final choice = await chooseValue(context, card.title, [
        remove,
        tr('Cancel'),
      ], selected: tr('Cancel'));
      if (choice != remove || !mounted) return;
      Sounds.instance.play(Sound.away);
      if (titleProgress[card.key] case final t?) {
        await s.movies.hideContinue(t);
      } else if (continuing.where((e) => e.anime.key == card.key).firstOrNull
          case final h?) {
        await s.store.hideContinue(h.anime.key, h.episode, h.updated);
      }
      if (mounted) setState(() {});
    }

    final resume = continuing.firstOrNull;
    final configured = [
      if (anime) ...['AniList', 'MAL'].where(s.auth.signedIn),
    ];
    // Desktop and TV share one composition: a big hero, then wide Continue
    // watching cards. The phone keeps its banner and smaller cards.
    final wide = isDesktop || widget.isTV;
    final street = market.on(context);
    if (!featureRequested) {
      featureRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(loadFeatured());
      });
    }
    final summoned = summonedPick(continuing);
    bool other(Anime a) => summoned == null || !sameShow(a, summoned.anime);
    final rest = continuing.where((e) => other(e.anime)).toList();
    final picks = [
      ?summoned,
      ...heroPicks(
        rest,
        titleProgress,
        (a) => unawaited(removeContinue(a)),
      ).where((p) => other(p.anime)),
    ];
    // What the ruler asks comes before them all until it is answered.
    final question = asking, asks = question == null ? 0 : 1;
    final banners = asks + picks.length;
    final at = banners == 0 ? 0 : banner % banners;
    final pick = at < asks || banners == 0 ? null : picks[at - asks];
    // The show on the banner is not in the row below it too. A TV's banner
    // follows the remote along the row, so there the row keeps them all.
    final shelf = isDesktop || !widget.isTV
        ? continuing
              .where((e) => pick == null || !sameShow(e.anime, pick.anime))
              .toList()
        : continuing;
    // Films, series and what a profile without AniList or MAL keeps on this
    // device, on the same lists as everything else.
    final seenThrough = finished ??= [
      if (titles)
        for (final t in s.movies.finished) cards.card(t),
    ];
    final done = {for (final a in seenThrough) a.key};
    ShelfTitle inProgress(WatchEntry e) => ShelfTitle(
      e.anime,
      caption: titleCaption(titleProgress[e.anime.key]!),
      progress: e.duration > 0 ? e.position / e.duration : null,
    );
    final guest = anime && configured.isEmpty;
    final again = guest ? store.localList('REPEATING') : const <Anime>[];
    final going = [
      for (final e in continuing)
        if (!titleProgress.containsKey(e.anime.key) &&
            !again.any((a) => sameShow(a, e.anime)))
          e,
    ];
    final own = {
      for (final status in ShelfList.names.keys)
        status: dealt([
          [
            if (guest) ...[
              if (status == 'CURRENT')
                for (final e in going)
                  ShelfTitle(
                    e.anime,
                    caption: episodeCaption(e),
                    progress: e.duration > 0 ? e.position / e.duration : null,
                  ),
              for (final a in store.localList(status))
                if (status != 'PLANNING' && status != 'CURRENT' ||
                    !going.any((e) => sameShow(e.anime, a)))
                  ShelfTitle(a),
            ],
          ],
          switch (status) {
            'PLANNING' => [
              if (titles)
                for (final t in s.movies.watchlist)
                  if (!titleProgress.containsKey(cards.card(t).key))
                    ShelfTitle(cards.card(t)),
            ],
            'CURRENT' => [
              for (final e in titleEntries)
                if (!done.contains(e.anime.key)) inProgress(e),
            ],
            'REPEATING' => [
              for (final e in titleEntries)
                if (done.contains(e.anime.key)) inProgress(e),
            ],
            'COMPLETED' => [
              for (final a in seenThrough)
                if (!titleProgress.containsKey(a.key)) ShelfTitle(a),
            ],
            _ => const <ShelfTitle>[],
          },
        ]),
    }..removeWhere((_, titles) => titles.isEmpty);
    final led = pick?.entry != null || question != null || street != null;
    // Trending shows what is new to you: nothing from the rows above it.
    final known = <String>{
      for (final e in continuing) e.anime.key,
      for (final e in snapshots.values.expand((e) => e)) ...[
        e.anime.key,
        if (e.anime.malId > 0) 'mal:${e.anime.malId}',
      ],
      for (final t in own.values.expand((t) => t)) t.anime.key,
      // A phone's or TV's banner is one trending pick: the row still counts
      // from the first.
      for (final p in picks)
        if (isDesktop || p.entry != null || p.summoned) p.anime.key,
    };
    final trendingNow = trending()
        .where(
          (a) => !known.contains(a.key) && !known.contains('mal:${a.malId}'),
        )
        // Without a list of their own there is less below it.
        .take(
          configured.isEmpty
              ? 50
              : s.world.house.block('trending')?.options['count'] == null
              ? 10
              : 50,
        )
        .toList();
    String caption(WatchEntry e) => switch (titleProgress[e.anime.key]) {
      final t? => titleCaption(t),
      _ => episodeCaption(e),
    };
    final goods = street == null ? const <Anime>[] : stalled(known);
    void visit(Stall stall) => unawaited(
      market.open(
        context,
        street!,
        stall,
        goods,
        (show) => widget.onResume(WatchEntry(anime: show)),
      ),
    );
    // Until this person was on the street tonight, all of it shows.
    if (street != null) market.enter(street);
    final fronts = <RulerBanner>[
      if (question != null)
        ({required height, required topInset, playFocus, dots}) => QuestionHero(
          question: question,
          onAnswer: answerQuestion,
          height: height,
          topInset: topInset,
          playFocus: playFocus,
          dots: dots,
        ),
      if (street != null)
        ({required height, required topInset, playFocus, dots}) => MarketHero(
          street: market.street(street, goods),
          onStall: visit,
          height: height,
          topInset: topInset,
          playFocus: playFocus,
          dots: dots,
        ),
    ];
    // On a phone the street comes first, but after what the ruler put on
    // everybody's Home by hand.
    final streetLater = question != null || summoned != null;
    final phoneStreet = wide || street == null
        ? null
        : Padding(
            padding: EdgeInsets.only(top: streetLater ? 20 : 0),
            child: MarketStreet(
              street: market.street(street, goods),
              onStall: visit,
              folded: market.folded,
              onFold: () => setState(() => market.folded = !market.folded),
            ),
          );
    Widget bannerCard() {
      final entry = pick?.entry;
      const margin = EdgeInsets.symmetric(horizontal: 20);
      final card = pick == null
          ? QuestionCard(question: question!, onAnswer: answerQuestion)
          : entry == null
          ? FeaturedCard(pick)
          : ResumeCard(
              entry: entry,
              kicker: pick.kicker,
              action:
                  pick.summoned || titleProgress.containsKey(entry.anime.key)
                  ? pick.action
                  : null,
              summoned: pick.summoned,
              onResume: pick.onPlay,
              onOpen: pick.onDetails,
              onMenu: pick.onMenu,
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: banners < 2
                ? null
                : tr('Pick {at} of {count}', {'at': at + 1, 'count': banners}),
            onIncrease: banners < 2 ? null : () => moveBanner(1),
            onDecrease: banners < 2 ? null : () => moveBanner(-1),
            child: GestureDetector(
              onHorizontalDragEnd: banners < 2
                  ? null
                  : (d) {
                      final v = d.primaryVelocity ?? 0;
                      if (v.abs() > 200) moveBanner(v < 0 ? 1 : -1);
                    },
              child: pick?.summoned ?? true
                  ? Padding(
                      padding: margin,
                      child: Rising(arrival: arrival, child: card),
                    )
                  : NoteSpot(
                      pick?.entry == null ? 'covers' : 'continue',
                      child: Padding(padding: margin, child: card),
                    ),
            ),
          ),
          if (banners > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              // Screen readers move between picks on the card itself.
              child: ExcludeSemantics(
                child: Row(
                  key: const Key('home-banner-dots'),
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    for (var i = 0; i < banners; i++)
                      GestureDetector(
                        onTap: () => moveBanner(i - at),
                        child: AnimatedContainer(
                          duration: KageMotion.slow,
                          margin: const EdgeInsets.only(left: 8),
                          width: i == at ? 26 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: i != at
                                ? fgBright.withValues(alpha: .3)
                                : i < asks || picks[i - asks].summoned
                                ? sealGold
                                : context.accent,
                            borderRadius: BorderRadius.circular(
                              KageRadius.full,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    // 18+ shows stay off Home here too.
    final slept = Naps(s).last;
    final nap = slept?.anime?.isAdult ?? false ? null : slept;
    // One question an evening is enough.
    final evening =
        nap == null &&
        question == null &&
        !YearStrip.shown(s) &&
        EveningStrip.shown(s);
    final newSeason =
        nap == null &&
        question == null &&
        !YearStrip.shown(s) &&
        !evening &&
        SeasonStrip.shown(s);
    if ((evening || newSeason) && widget.active) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => evening ? EveningStrip.offered(s) : SeasonStrip.offered(s),
      );
    }
    final combined = s.auth.signedIn('AniList') && s.auth.signedIn('MAL');
    final lists = combined ? ['AniList'] : configured;
    // What the ruler set about the rows, and put between them.
    final now = DateTime.now().millisecondsSinceEpoch;
    final edit = EditScope.of(context);
    final shown = [
      for (final block in s.world.house.blocks)
        if ((edit != null || !block.blank) &&
            block.shown(
              now,
              screen: widget.isTV
                  ? 'tv'
                  : isDesktop
                  ? 'computer'
                  : 'phone',
              signedIn: configured.isNotEmpty || s.trakt.signedIn,
            ))
          block,
    ];
    Block part(String id) =>
        shown.where((block) => block.id == id).firstOrNull ?? Block(id);
    // The next episodes stand beside what you are watching while the ruler
    // left the two as they are.
    final watchingAt = shown.indexWhere((block) => block.id == 'continue');
    final beside =
        wide &&
        watchingAt >= 0 &&
        watchingAt + 1 < shown.length &&
        shown[watchingAt + 1].id == 'next' &&
        !_dressed(shown[watchingAt]) &&
        !shown[watchingAt].sets(frameSettings) &&
        !shown[watchingAt + 1].sets(frameSettings);
    List<UpcomingEpisode> upNext(Block block) =>
        continuation.upNext.take(block.number('count').round()).toList();
    final hands = BlockHands(
      services: s,
      isTV: widget.isTV,
      onOpen: widget.onOpen,
      onSearch: widget.onSearch,
    );
    if (edit != null) {
      final some = {
        for (final anime in [
          ...trendingNow,
          ...picked,
          for (final e in shelf) e.anime,
        ])
          if (!anime.isAdult) anime.key: anime,
      };
      edit.samples = (hands: hands, titles: some.values.take(10).toList());
    }
    double? watched(WatchEntry e) =>
        e.duration > 0 && e.position > 0 ? e.position / e.duration : null;
    Widget dressed(
      Block block,
      String title,
      String kanji,
      List<Anime> items,
    ) => BlockCards(
      block,
      title: title,
      kanji: kanji,
      titles: [for (final a in items) ShelfTitle(a)],
      isTV: widget.isTV,
      onOpen: widget.onOpen,
    );
    final rows = <String, List<Widget> Function(Block)>{
      'strips': (block) {
        final strips = block.several('show');
        return [
          if (strips.contains('bento'))
            BentoStrip(
              services: s,
              isTV: widget.isTV,
              padding: EdgeInsets.fromLTRB(
                wide ? desktopSide : 20,
                20,
                wide ? desktopSide : 20,
                wide ? 12 : 0,
              ),
            ),
          if (evening && strips.contains('evening'))
            Padding(
              padding: EdgeInsets.fromLTRB(
                wide ? desktopSide : 20,
                20,
                wide ? desktopSide : 20,
                wide ? 12 : 0,
              ),
              child: EveningStrip(
                onOpen: () => unawaited(openEvening(context, s, widget.isTV)),
              ),
            ),
          if (newSeason && strips.contains('season'))
            Padding(
              padding: EdgeInsets.fromLTRB(
                wide ? desktopSide : 20,
                20,
                wide ? desktopSide : 20,
                wide ? 12 : 0,
              ),
              child: SeasonStrip(
                services: s,
                onOpen: () => unawaited(
                  openSchedule(context, s, widget.isTV, season: true),
                ),
              ),
            ),
          if (YearStrip.shown(s) && strips.contains('year'))
            Padding(
              padding: EdgeInsets.fromLTRB(
                wide ? desktopSide : 20,
                20,
                wide ? desktopSide : 20,
                wide ? 12 : 0,
              ),
              child: YearStrip(
                onOpen: () => unawaited(openYourYear(context, s, widget.isTV)),
              ),
            ),
        ];
      },
      'continue': (block) {
        final days = block.number('days');
        final kept = days == 0
            ? shelf
            : [
                for (final e in shelf)
                  if (now - e.updated < days * Duration.millisecondsPerDay) e,
              ];
        return [
          if (_dressed(block))
            BlockCards(
              block,
              title: tr('Continue watching'),
              kanji: '続',
              titles: [
                for (final e in kept)
                  ShelfTitle(
                    e.anime,
                    caption: block.on('left') ? caption(e) : null,
                    progress: watched(e),
                    onFocused: isDesktop || !wide ? null : () => focusWatch(e),
                  ),
              ],
              isTV: widget.isTV,
              onOpen: (a) => wide
                  ? widget.onResume(
                      kept.firstWhere((e) => e.anime.key == a.key),
                    )
                  : widget.onOpen(a),
              onMenu: (a) => unawaited(removeContinue(a)),
            )
          else if (wide)
            _ContinueAndNext(
              continuing: DesktopContinueRow(
                entries: kept,
                onResume: widget.onResume,
                onMenu: (e) => unawaited(removeContinue(e.anime)),
                onFocused: isDesktop ? null : focusWatch,
                label: caption,
                minCard: isDesktop ? 380 : 260,
              ),
              upNext: beside && !block.own ? upNext(part('next')) : const [],
              onOpen: widget.onOpen,
            )
          else if (kept.isNotEmpty)
            PosterRow(
              title: tr('Continue watching'),
              kanji: '続',
              landscape: true,
              items: kept.map((e) => e.anime).toList(),
              isTV: false,
              onOpen: widget.onOpen,
              onMenu: (a) => unawaited(removeContinue(a)),
              progress: (a) =>
                  watched(kept.firstWhere((e) => e.anime.key == a.key)),
              captions: (a) =>
                  caption(kept.firstWhere((e) => e.anime.key == a.key)),
            ),
        ];
      },
      'next': (block) => [
        if ((!beside || block.own) && upNext(block).isNotEmpty)
          Padding(
            padding: wide
                ? const EdgeInsets.fromLTRB(desktopSide, 12, desktopSide, 4)
                : const EdgeInsets.fromLTRB(20, 28, 20, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: NextEpisodes(
                  episodes: upNext(block),
                  onOpen: widget.onOpen,
                ),
              ),
            ),
          ),
      ],
      'lists': (block) => [
        for (final service in lists)
          AccountBlock(
            key: blocks.putIfAbsent(
              '${combined ? 'Combined' : service} ${block.id}',
              () => GlobalKey<_AccountBlockState>(),
            ),
            block: block,
            service: service,
            combineTrackers: combined,
            active: widget.active,
            services: s,
            isTV: widget.isTV,
            known: snapshots[combined ? 'Combined' : service] ?? const [],
            own: own,
            onOpen: widget.onOpen,
            onSearch: widget.onSearch,
            onFocused: focusEntry,
            onLoaded: (entries) {
              if (mounted) {
                setState(() {
                  snapshots[combined ? 'Combined' : service] = entries;
                  snapshotsVersion++;
                });
              }
            },
            autofocus: !led && !block.own && service == lists.first,
          ),
        if (configured.isEmpty &&
            (own.isNotEmpty || titles && s.trakt.signedIn))
          _ListSection(
            block: block,
            lists: ShelfList.of(own),
            isTV: widget.isTV,
            child: _shelfOrHint(
              context,
              id: 'device',
              block: block,
              lists: ShelfList.of(own),
              isTV: widget.isTV,
              onOpen: widget.onOpen,
            ),
          ),
      ],
      'picked': (block) {
        final around = {...known, for (final a in trendingNow) a.key};
        final items = s.availability.visible(picked);
        return [
          if (_dressed(block))
            dressed(
              block,
              tr('Picked for you'),
              '選',
              PickedRow.fresh(items, around),
            )
          else
            PickedRow(
              items: items,
              known: around,
              isTV: widget.isTV,
              onOpen: widget.onOpen,
            ),
        ];
      },
      'trending': (block) => [
        if (_dressed(block))
          dressed(block, tr('Trending'), '熱', trendingNow)
        else
          PosterRow(
            title: tr('Trending'),
            kanji: '熱',
            // Numbers would lie below a banner that already took the top ones.
            ranked: resume != null || !isDesktop,
            items: trendingNow,
            isTV: widget.isTV,
            onOpen: widget.onOpen,
          ),
      ],
      'discover': (_) => [
        if (configured.isEmpty)
          DiscoveryHome(
            services: s,
            content: content!,
            data: featured,
            titles: featuredTitles,
            error: featuredError,
            busy: featuring,
            // With lists of your own, films end where anime does.
            rows: anime || !s.trakt.signedIn,
            known: {
              ...known,
              for (final a in trendingNow) a.key,
              for (final a in picked) a.key,
            },
            isTV: widget.isTV,
            onRetry: () => unawaited(loadFeatured(refresh: true)),
            onOpen: widget.onOpen,
          ),
      ],
    };
    return RefreshIndicator(
      onRefresh: () => refresh(forceSync: true),
      // Pulled down in the ruler's editor, the page goes to everybody.
      notificationPredicate: (scroll) =>
          EditScope.of(context) == null &&
          defaultScrollNotificationPredicate(scroll),
      color: context.accent,
      child: ListView(
        key: const PageStorageKey('home-scroll'),
        // The tour looks for what it explains further down too.
        scrollCacheExtent: store.flag('Tour') ? tourExtent : null,
        padding: EdgeInsets.only(bottom: contentBottom(context)),
        children: [
          for (final still in [
            if (isDesktop)
              Rising(
                arrival: arrival,
                child: DesktopHero(
                  picks: picks,
                  fronts: fronts,
                  topInset: widget.topInset,
                  index: banner,
                  onPick: (i) => setState(() => banner = i),
                ),
              )
            // The TV hero shows what the remote rests on, or what you are
            // watching.
            else if (widget.isTV)
              Rising(
                arrival: arrival,
                child: ValueListenableBuilder(
                  valueListenable: focused,
                  builder: (context, rests, _) {
                    final on = rests == null || rests.anime.isAdult
                        ? null
                        : rests;
                    return DesktopHero(
                      key: const Key('tv-home-hero'),
                      picks: on == null ? picks : [focusPick(on, picks)],
                      fronts: on == null ? fronts : const [],
                      topInset: widget.topInset,
                      remote: true,
                      playFocus: heroPlay,
                      onSummoned:
                          on != null &&
                              (fronts.isNotEmpty ||
                                  summoned != null && other(on.anime))
                          ? () {
                              focused.value = null;
                              heroPlay.requestFocus();
                            }
                          : null,
                    );
                  },
                ),
              ),
            if (banners == 0 && featuring && nap == null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  wide ? desktopSide : 20,
                  12,
                  wide ? desktopSide : 20,
                  0,
                ),
                child: SkeletonBlock(
                  height: wide
                      ? DesktopHero.heightOf(context, remote: widget.isTV) -
                            widget.topInset -
                            12
                      : FeaturedCard.heightOf(context),
                ),
              ),
            if (nap != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  wide ? desktopSide : 20,
                  wide ? 20 : 12,
                  wide ? desktopSide : 20,
                  wide ? 12 : 8,
                ),
                child: NapCard(services: s, nap: nap, isTV: widget.isTV),
              ),
            if (!streetLater) ?phoneStreet,
            // The card of a night slept through already leads to a show.
            if (!wide && (pick != null && nap == null || question != null))
              Padding(
                // Snow on the card needs the room.
                padding: EdgeInsets.only(
                  top: Scenery.of(context).lying == null ? 12 : 24,
                ),
                child: bannerCard(),
              ),
            if (streetLater) ?phoneStreet,
            if (market.fireworks case final from? when street == null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  wide ? desktopSide : 20,
                  20,
                  wide ? desktopSide : 20,
                  wide ? 12 : 0,
                ),
                child: FireworksLine(from),
              ),
            if (s.world.asked case final asked? when question == null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  wide ? desktopSide : 20,
                  20,
                  wide ? desktopSide : 20,
                  wide ? 12 : 0,
                ),
                child: AnsweredStrip(
                  answer: asked.answers[s.world.pickedFor(asked.id)!],
                  until: asked.until,
                  onOpen: answerQuestion,
                ),
              ),
          ])
            EditStill(child: still),
          for (final block in shown)
            EditSpot(
              block,
              key: ValueKey('block-${block.id}'),
              child: BlockFrame(
                block,
                children: rows[block.kind] != null
                    ? rows[block.kind]!(block)
                    : block.blank
                    ? [
                        Opacity(
                          opacity: .45,
                          child: HomeBlock(
                            filledIn(block, edit!.samples!.titles),
                            hands: hands,
                          ),
                        ),
                      ]
                    : [HomeBlock(block, hands: hands)],
              ),
            ),
        ],
      ),
    );
  }
}

/// Whether the ruler wants other cards in a row than the app has by itself.
bool _dressed(Block block) => block.sets([
  ...cardSettings,
  ...block.what!.settings.where(
    (setting) => const {'title', 'kanji', 'bar', 'left'}.contains(setting.key),
  ),
]);

/// Continue watching with the next episodes beside it, or below it where the
/// window is too narrow for both.
class _ContinueAndNext extends StatelessWidget {
  const _ContinueAndNext({
    required this.continuing,
    required this.upNext,
    required this.onOpen,
  });
  final DesktopContinueRow continuing;
  final List<UpcomingEpisode> upNext;
  final ValueChanged<Anime> onOpen;

  @override
  Widget build(BuildContext context) {
    if (upNext.isEmpty) return continuing;
    final next = NextEpisodes(episodes: upNext, onOpen: onOpen);
    return LayoutBuilder(
      builder: (context, box) {
        if (continuing.entries.isEmpty || box.maxWidth < 1250) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              continuing,
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  desktopSide,
                  12,
                  desktopSide,
                  4,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: next,
                ),
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: RemoteColumn(child: continuing.besideColumn())),
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 12, desktopSide, 4),
              child: SizedBox(width: 460, child: RemoteColumn(child: next)),
            ),
          ],
        );
      },
    );
  }
}

class AccountBlock extends StatefulWidget {
  const AccountBlock({
    super.key,
    required this.service,
    required this.services,
    required this.isTV,
    required this.onOpen,
    required this.onSearch,
    required this.block,
    this.known = const [],
    this.own = const {},
    this.onFocused,
    this.onLoaded,
    this.autofocus = false,
    this.combineTrackers = false,
    this.active = true,
  });

  /// How long a list stays as it is without a change from here.
  static const lasts = Duration(minutes: 2);
  final String service;
  final AppServices services;
  final bool isTV, autofocus, combineTrackers;

  /// Whether Home is the page on screen.
  final bool active;

  /// The list as it last loaded, to show until it has loaded again.
  final List<ListEntry> known;

  /// Films and series for each list, by its status.
  final Map<String, List<ShelfTitle>> own;

  /// What the ruler set about the lists.
  final Block block;
  final void Function(Anime) onOpen;
  final VoidCallback onSearch;
  final void Function(ListEntry)? onFocused;
  final void Function(List<ListEntry>)? onLoaded;
  @override
  State<AccountBlock> createState() => _AccountBlockState();
}

class _AccountBlockState extends State<AccountBlock> {
  late List<ListEntry> entries = widget.known;
  String stamp = '';
  bool busy = true;
  String? error;
  List<String> notLoaded = [];
  int generation = 0;
  String get username =>
      widget.services.auth.account(widget.service)?.username ?? '';
  String get listKey => widget.combineTrackers ? 'Combined' : widget.service;
  String get signature =>
      '${widget.services.auth.account(widget.service)?.token}:${widget.combineTrackers ? widget.services.auth.account('MAL')?.token : ''}:$username:${widget.services.store.flag('AdultContent')}:${widget.services.tracking.revision}';
  @override
  void initState() {
    super.initState();
    Connection.instance.addListener(connectionChanged);
    unawaited(load());
  }

  @override
  void dispose() {
    Connection.instance.removeListener(connectionChanged);
    super.dispose();
  }

  /// A list shown as it was last time is asked for again.
  void connectionChanged() {
    if (!Connection.instance.offline && notLoaded.isNotEmpty && !busy) {
      unawaited(load());
    }
  }

  @override
  void didUpdateWidget(AccountBlock old) {
    super.didUpdateWidget(old);
    // Under the player every sent resume point is a change; the list is
    // asked for once when Home is back.
    if (widget.active && stamp != signature) unawaited(load());
  }

  DateTime? loadedAt;

  /// Loads the list again when it changed here, or was loaded a while ago.
  Future<void> loadIfDue() async {
    final loaded = loadedAt;
    if (loaded == null ||
        stamp != signature ||
        notLoaded.isNotEmpty ||
        error != null ||
        HomePage.clock().difference(loaded) > AccountBlock.lasts) {
      await load();
    }
  }

  Future<void> load({bool forceSync = false}) async {
    final g = ++generation;
    stamp = signature;
    loadedAt = HomePage.clock();
    setState(() {
      busy = true;
      error = null;
      notLoaded = [];
    });
    try {
      final s = widget.services;
      List<ListEntry> result;
      List<String> failed = [];
      if (widget.combineTrackers) {
        final page = await s.tracking.combinedList(
          adult: s.store.flag('AdultContent'),
        );
        result = page.entries;
        failed = page.notLoaded;
        if (mounted && g == generation) {
          s.listSync.afterLoad(page, force: forceSync);
        }
      } else {
        final page = await s.tracking.list(
          widget.service,
          adult: s.store.flag('AdultContent'),
        );
        result = page.entries;
        if (page.fromCache) failed = [widget.service];
      }
      // The full list still feeds sync above; Home only drops 18+ rows.
      result = result.where((e) => !e.anime.isAdult).toList();
      if (mounted && g == generation) {
        setState(() {
          entries = result;
          notLoaded = failed;
        });
        widget.onLoaded?.call(result);
        if (widget.isTV && result.isNotEmpty && widget.autofocus) {
          widget.onFocused?.call(result.first);
        }
      }
    } catch (e) {
      if (mounted && g == generation) {
        setState(() => error = errorMessage(e));
      }
    } finally {
      if (mounted && g == generation) setState(() => busy = false);
    }
  }

  List<ShelfList> lists() {
    final titles = <String, List<ShelfTitle>>{};
    for (final raw in entries) {
      final e = normalizeTrackerEntry(raw);
      final status = e.status;
      titles
          .putIfAbsent(status, () => [])
          .add(
            ShelfTitle(
              e.anime,
              // Every planned title is at nothing and every finished one is
              // full, so those say what they are instead.
              caption:
                  e.progress <= 0 ||
                      status == 'PLANNING' ||
                      status == 'COMPLETED'
                  ? null
                  : e.anime.episodes > 0
                  ? '${e.progress}/${e.anime.episodes}'
                  : tr('{progress} watched', {'progress': e.progress}),
              left: e.anime.episodes > 0 ? e.anime.episodes - e.progress : null,
              progress: episodeProgress(
                widget.services.store.entry(e.anime),
                watched: e.progress,
              ),
              onFocused: () => widget.onFocused?.call(raw),
            ),
          );
    }
    return ShelfList.of(titles, widget.own);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.services.store;
    final lists = this.lists();
    return _ListSection(
      block: widget.block,
      lists: lists,
      isTV: widget.isTV,
      notes: [
        for (final service in notLoaded)
          TextButton(
            key: ValueKey('retry-$service'),
            onPressed: busy ? null : load,
            child: Text(
              tr('{service} not loaded, retry', {'service': service}),
              style: uiStyle(context, size: 15, color: muted),
            ),
          ),
      ],
      child: busy && entries.isEmpty
          ? const NoteSpot(
              'loading',
              child: Padding(
                padding: EdgeInsets.all(20),
                child: SkeletonBlock(height: 184),
              ),
            )
          : error != null
          ? FailureView(message: error!, onRetry: load, isTV: widget.isTV)
          : _shelfOrHint(
              context,
              id: listKey,
              block: widget.block,
              lists: lists,
              isTV: widget.isTV,
              onOpen: widget.onOpen,
              onSearch: widget.onSearch,
              autofocus: widget.autofocus,
              start: anilistStatus(store.text('ListCategory.$listKey')),
              // Saved in the tracker's own words, as other devices expect.
              onPicked: (status) => unawaited(
                store.set(
                  'ListCategory.$listKey',
                  // MyAnimeList has no word for a rewatch.
                  widget.service == 'MAL' && status != 'REPEATING'
                      ? malStatus(status)
                      : status,
                ),
              ),
            ),
    );
  }
}

/// The shelf, or what to do while there is nothing on it.
Widget _shelfOrHint(
  BuildContext context, {
  required String id,
  required Block block,
  required List<ShelfList> lists,
  required bool isTV,
  required ValueChanged<Anime> onOpen,
  bool autofocus = false,
  String start = '',
  ValueChanged<String>? onPicked,
  VoidCallback? onSearch,
}) {
  final (shown, open) = (block.listed(lists), block.choice('open'));
  if (shown.isEmpty) {
    return Padding(
      padding: EdgeInsets.fromLTRB(isTV ? 48 : 20, 8, isTV ? 48 : 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Nothing here yet. Titles you plan to watch show up here.'),
            style: uiStyle(context, color: muted),
          ),
          if (onSearch != null) ...[
            const SizedBox(height: 16),
            FrameOutdent(
              child: AppButton(
                key: const Key('list-search'),
                label: trAs('button', 'Search'),
                icon: LucideIcons.search,
                isTV: isTV,
                autofocus: autofocus,
                onPressed: onSearch,
              ),
            ),
          ],
        ],
      ),
    );
  }
  final at = open.isEmpty ? start : open;
  final look = block.choice('look');
  if (look != 'spines') {
    return BlockLists(
      block,
      key: ValueKey('lists-$id-$look'),
      lists: shown,
      isTV: isTV,
      onOpen: onOpen,
      start: at,
      onPicked: onPicked,
    );
  }
  return ListShelf(
    id: id,
    lists: shown,
    isTV: isTV,
    onOpen: onOpen,
    autofocus: autofocus,
    start: at,
    onPicked: onPicked,
    few: block.number('count').round(),
    size: block.number('size'),
    scored: block.on('score'),
  );
}

/// The heading of your lists, and what stands under it.
class _ListSection extends StatelessWidget {
  const _ListSection({
    required this.block,
    required this.lists,
    required this.isTV,
    required this.child,
    this.notes = const [],
  });
  final Block block;
  final List<ShelfList> lists;
  final bool isTV;
  final List<Widget> notes;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('section-Your list'),
    padding: const EdgeInsets.only(top: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: isTV ? 48 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SectionLabel(
                      orElse(block.text('title'), tr('Your list')),
                      kanji: orElse(block.text('kanji'), '録'),
                    ),
                  ),
                  if (block.on('counts'))
                    Text(
                      '${block.listed(lists).fold(0, (sum, list) => sum + list.titles.length)}',
                      style: mono.copyWith(
                        fontSize: 16,
                        color: context.ink(muted),
                      ),
                    ),
                ],
              ),
              ...notes,
            ],
          ),
        ),
        child,
      ],
    ),
  );
}

/// How far into the episode in progress the viewer is, or null when nothing is
/// half watched: a finished episode (the store clears its position) or one the
/// tracker already counts as watched has no line.
double? episodeProgress(WatchEntry? h, {int watched = 0}) =>
    h == null ||
        h.episode <= watched ||
        h.position <= 0 ||
        h.duration <= 0 ||
        h.watched.contains(h.episode)
    ? null
    : (h.position / h.duration).clamp(0.0, 1.0);
