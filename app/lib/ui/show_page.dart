import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../data/episode_metadata.dart';
import '../data/models.dart';
import '../data/story.dart';
import '../data/synced_resume.dart';
import '../data/to_play.dart';
import '../data/tracking.dart';
import '../data/whole_story.dart';
import '../data/movies.dart' show genreTitle;
import '../player/cast_session.dart';
import '../services.dart';
import 'book_spine.dart';
import 'cast_controls.dart';
import 'components.dart';
import 'downloads_page.dart';
import 'episode_controls.dart';
import 'more_page.dart' show openDetail;
import 'open_book.dart';
import 'play.dart';
import 'screen_menu.dart';
import 'status_editor.dart';
import 'story_page.dart';
import 'tour.dart';
import 'whole_story_page.dart';
import 'play_on.dart';
import '../desktop/desktop_core.dart';
import '../words/words.dart';

/// An episode's own name without the "Episode 3 - " that some sources put
/// in front, so it doesn't read "3. Episode 3 - Killing Magic".
String episodeName(String title, int ep) {
  final name = title.trim();
  final lead = RegExp(
    '^(?:episode|ep\\.?)\\s*0*$ep\\s*(?:[-–—:.]\\s*)?',
    caseSensitive: false,
  );
  return name.replaceFirst(lead, '').trim();
}

class ShowPage extends StatefulWidget {
  const ShowPage({
    super.key,
    required this.services,
    required this.anime,
    required this.isTV,
    this.heroTag,
    this.episode,
  });
  final AppServices services;
  final Anime anime;
  final bool isTV;
  final Object? heroTag;

  /// The episode Play starts with, when a link named one.
  final int? episode;
  @override
  State<ShowPage> createState() => _ShowPageState();
}

class _ShowPageState extends State<ShowPage> {
  late Anime anime;
  late String mode;
  bool loading = true;
  String? error;
  SyncedResume remote = noResume;

  /// The seasons and films this belongs with, once they are found.
  WholeStory? whole;
  late int? askedEpisode = widget.episode;
  final playFocus = FocusNode(debugLabel: 'Resume or Play');

  final jumpButtonFocus = FocusNode(debugLabel: 'Go to episode');
  final revealedEpisodes = <int>{};
  final shelf = GlobalKey<EpisodeShelfState>();
  final episodeFocus = <int, FocusNode>{};
  FocusNode focusForEpisode(int ep) =>
      episodeFocus.putIfAbsent(ep, () => FocusNode(debugLabel: 'Episode $ep'));

  bool seenEpisode(int ep) =>
      (widget.services.store.entry(anime)?.watched.contains(ep) ?? false) ||
      ep <= widget.services.tracking.progress(anime);

  bool hiddenEpisode(int ep) =>
      widget.services.store.flag('HideEpisodeSpoilers') &&
      !seenEpisode(ep) &&
      !revealedEpisodes.contains(ep);

  int resumeEpisode(int ep) {
    final entry = widget.services.store.entry(anime);
    return seenEpisode(ep)
        ? 0
        : max(entry?.resumeFor(ep) ?? 0, remote.forEpisode(ep));
  }

  /// Its name, or nothing while it has none or the viewer hides them.
  String episodeTitle(int ep) => hiddenEpisode(ep)
      ? ''
      : episodeName(art(ep)?['title'] as String? ?? '', ep);

  Widget episodeArtwork(int ep, {double width = 560}) {
    final height = width * 9 / 16;
    final thumbnail = art(ep)?['thumbnail'] as String? ?? '';
    if (thumbnail.isNotEmpty || anime.banner.isNotEmpty) {
      return CoverImage(
        thumbnail.isNotEmpty ? thumbnail : anime.banner,
        banner: thumbnail.isEmpty,
        width: width,
        height: height,
      );
    }
    return EpisodeArtFallback(cover, ep, width: width, height: height);
  }

  String get cover =>
      anime.coverLarge.isNotEmpty ? anime.coverLarge : anime.cover;

  /// [leaving] closes a page that stands between this one and the player.
  Future<void> episodeInfo(int ep, {VoidCallback? leaving}) async {
    await openDetail(
      context,
      StatefulBuilder(
        builder: (context, update) => EpisodeInfo(
          episode: ep,
          title: switch (episodeTitle(ep)) {
            '' => tr('Episode {episode}', {'episode': ep}),
            final name => '$ep. $name',
          },
          airdate: art(ep)?['airdate'] as String? ?? '',
          description: art(ep)?['description'] as String? ?? '',
          duration: anime.duration,
          position: resumeEpisode(ep),
          seen: seenEpisode(ep),
          hidden: hiddenEpisode(ep),
          isTV: widget.isTV,
          artwork: episodeArtwork(ep),
          onPlay: () {
            Navigator.pop(context);
            leaving?.call();
            unawaited(play(ep));
          },
          // Downloads are for phones and computers; a TV streams.
          onDownload: widget.isTV && !isDesktop
              ? null
              : () => downloadAnimeEpisode(
                  context,
                  widget.services,
                  anime,
                  ep,
                  mode,
                ),
          onReveal: () {
            setState(() => revealedEpisodes.add(ep));
            update(() {});
          },
        ),
      ),
      widget.isTV,
    );
  }

  Future<void> jumpToEpisode() async {
    jumpButtonFocus.requestFocus();
    final target = await chooseEpisode(
      context,
      total: anime.airedEpisodes,
      current: nextEpisode,
      isTV: widget.isTV,
    );
    if (!mounted) return;
    if (target == null) {
      jumpButtonFocus.requestFocus();
    } else {
      (await bring(target))?.requestFocus();
    }
  }

  /// Brings [ep] onto the shelf, for the remote to go to.
  Future<FocusNode?> bring(int ep) async {
    await shelf.currentState?.show(ep - 1);
    return mounted ? focusForEpisode(ep) : null;
  }

  @override
  void initState() {
    super.initState();
    anime = widget.anime;
    mode = widget.services.store.text('SubOrDub');
    unawaited(load());
    // Learned while the viewer reads, so the card says it next time.
    unawaited(widget.services.availability.check(anime));
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final a = await widget.services.catalog.detail(
        widget.anime,
        adult: widget.services.store.flag('AdultContent'),
      );
      if (mounted) setState(() => anime = a);
      unawaited(findStory());
    } catch (caught) {
      logCaught('show_page', caught);
      if (mounted) {
        setState(
          () => error = tr(
            'Show details are unavailable. Your saved data is shown.',
          ),
        );
      }
    }
    final p = await widget.services.tracking.resume(anime);
    if (mounted) {
      setState(() {
        remote = p;
        loading = false;
      });
      await showNoteOnce(context, widget.services, titleListNote);
    }
  }

  Future<void> findStory() async {
    if (anime.related.isEmpty) return;
    try {
      final found = await widget.services.catalog.wholeStory(
        anime,
        adult: widget.services.store.flag('AdultContent'),
      );
      if (mounted && found != null) setState(() => whole = found);
    } catch (caught) {
      // The page still has its row of related shows.
      logCaught('show_page', caught);
    }
  }

  void openWhole(WholeStory story) => unawaited(
    Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => WholeStoryPage(
          services: widget.services,
          story: story,
          from: anime,
          isTV: widget.isTV,
          onOpen: (a) =>
              a.id == anime.id ? Navigator.pop(context) : openShow(a),
        ),
      ),
    ),
  );

  @override
  void dispose() {
    playFocus.dispose();
    jumpButtonFocus.dispose();
    for (final node in episodeFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// The cast that plays this show.
  CastSession? get cast => switch (widget.services.casting.value) {
    final cast? when onCast(cast) => cast,
    _ => null,
  };
  bool onCast(CastSession cast) => !cast.isTitle && cast.anime.key == anime.key;

  Future<void> play(int ep, {int startAt = 0}) async {
    askedEpisode = null;
    final cast = this.cast;
    if (cast != null && cast.episode == ep && startAt == 0) {
      return cast.control('toggle');
    }
    await startPlaying(
      context,
      widget.services,
      ToPlay(anime, ep, mode: mode, startAt: startAt),
      isTV: widget.isTV,
      onPage: true,
    );
  }

  /// What happened before [next], once the show was left alone for weeks.
  StoryDetails? story(int next) {
    final entry = widget.services.store.entry(anime);
    final listed = widget.services.tracking.mergedCached(anime);
    final since = max(
      entry?.updated ?? 0,
      listed?.updatedAt?.millisecondsSinceEpoch ?? 0,
    );
    if (since == 0 || next >= anime.airedEpisodes && seenEpisode(next)) {
      return null;
    }
    final last = DateTime.fromMillisecondsSinceEpoch(since);
    if (!StorySoFar.forgotten(last)) return null;
    final seen = [
      for (var ep = max(1, next - StorySoFar.reach * 2); ep < next; ep++)
        if (seenEpisode(ep)) ep,
    ];
    final story = StorySoFar.of([
      for (final ep in seen)
        if (art(ep) case final art?)
          Scene(
            episode: ep,
            still: art['thumbnail'] as String? ?? '',
            words: art['description'] as String? ?? '',
          ),
    ], last);
    if (story == null) return null;
    final resumed = resumeEpisode(next) > 0;
    void leaveFor(int ep, [int startAt = 0]) {
      Navigator.pop(context);
      unawaited(play(ep, startAt: startAt));
    }

    return StoryDetails(
      story: story,
      title: anime.title,
      last: tr('episode {last}', {'last': seen.last}),
      unfinished: resumed ? tr('episode {next}', {'next': next}) : '',
      play: resumed
          ? tr('Resume episode {next}', {'next': next})
          : tr('Play episode {next}', {'next': next}),
      onPlay: () => leaveFor(next),
      again: resumed
          ? tr('Episode {next} from its start', {'next': next})
          : tr('From episode 1'),
      onAgain: () => resumed ? leaveFor(next, 1) : leaveFor(1, 1),
      onScene: (scene) => unawaited(
        episodeInfo(scene.episode, leaving: () => Navigator.pop(context)),
      ),
    );
  }

  /// What else there is to do with [ep], behind the button with the dots.
  Future<void> more(int ep) async {
    final services = widget.services, link = services.remoteLink.value;
    final save = 'Download episode $ep';
    final queue = remoteQueues(link)
        ? tr('Add to queue on {name}', {'name': link!.tv.name})
        : '';
    final picked = await chooseValue(context, anime.title, [
      save,
      if (queue.isNotEmpty) queue,
    ]);
    if (picked == null || !mounted) return;
    if (picked == save) {
      return downloadAnimeEpisode(context, services, anime, ep, mode);
    }
    final what = ToPlay(anime, ep, mode: mode);
    await queueOnTV(context, services, link!.tv, what.forTV!, what.name);
  }

  int get nextEpisode {
    final h = widget.services.store.entry(anime);
    var ep = h == null
        ? widget.services.tracking.progress(anime) + 1
        : h.watched.contains(h.episode)
        ? h.episode + 1
        : h.episode;
    if (remote.valid && remote.episode > ep) ep = remote.episode;
    ep = askedEpisode ?? ep;
    return anime.airedEpisodes > 0
        ? ep.clamp(1, anime.airedEpisodes)
        : max(1, ep);
  }

  List<Json>? _artSource;
  Map<int, Json> _artByEpisode = const {};

  /// Episode artwork and titles by number, rebuilt only when the list
  /// changes: rows ask several times each, and long shows have hundreds.
  Json? art(int ep) {
    if (!identical(_artSource, anime.episodeArt)) {
      _artSource = anime.episodeArt;
      _artByEpisode = {
        for (final e in anime.episodeArt.reversed) episodeNumber(e): e,
      };
    }
    return _artByEpisode[ep];
  }

  int get watched => max(
    widget.services.store.entry(anime)?.watched.length ?? 0,
    widget.services.tracking.progress(anime),
  );
  bool get started {
    final h = widget.services.store.entry(anime);
    return (h?.position ?? 0) > 0 ||
        (h?.watched.isNotEmpty ?? false) ||
        widget.services.tracking.progress(anime) > 0 ||
        remote.valid;
  }

  bool get soon => anime.status == 'NOT_YET_RELEASED';

  Widget subOrDub() => AppSegmented<String>(
    isTV: widget.isTV,
    keyOf: (value) => ValueKey('show-mode-$value'),
    options: [('sub', tr('Sub')), ('dub', tr('Dub'))],
    selected: mode,
    onChanged: (value) => setState(() => mode = value),
  );

  Widget jumpButton({bool iconOnly = false}) => AppButton(
    key: const Key('episode-jump'),
    focusNode: jumpButtonFocus,
    label: tr('Go to episode'),
    icon: LucideIcons.hash,
    iconOnly: iconOnly,
    size: iconOnly ? ButtonSize.sm : ButtonSize.md,
    isTV: widget.isTV,
    onPressed: jumpToEpisode,
  );

  Widget actions(int last) {
    final unavailable = soon ? tr('No episodes have aired yet.') : null;
    final entry = widget.services.tracking.mergedCached(anime);
    final local = widget.services.auth.hasAccounts
        ? ''
        : widget.services.store.text('LocalStatus.${anime.key}');
    final label = entry == null
        ? (anilistStatuses[local] ?? tr('Add to list'))
        : (anilistStatuses[entry.status] ??
              malStatuses[entry.status] ??
              tr('List status'));
    final resume = resumeEpisode(last) > 0;
    final playLabel = playLabelOn(
      widget.services,
      resume: resume,
      here: resume
          ? tr('Resume episode {last}', {'last': last})
          : tr('Play episode {last}', {'last': last}),
    );
    final controls = FrameOutdent(
      child: !wide
          ? phoneActions(last, playLabel, label, unavailable)
          : RemoteButtonRow(
              isTV: widget.isTV,
              onDown: anime.airedEpisodes > 0 ? () => bring(last) : null,
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppButton(
                    key: const Key('show-play'),
                    disabledReason: unavailable,
                    label: playLabel,
                    icon: LucideIcons.play,
                    filled: true,
                    isTV: widget.isTV,
                    autofocus: true,
                    focusNode: playFocus,
                    onPressed: soon ? null : () => play(last),
                  ),
                  if (isDesktop)
                    ScreenButton(
                      key: const Key('show-screen'),
                      services: widget.services,
                      isTV: widget.isTV,
                    ),
                  NoteSpot(
                    'title-list',
                    child: AppButton(
                      key: const Key('show-status'),
                      label: label,
                      trailingIcon: LucideIcons.chevronDown,
                      isTV: widget.isTV,
                      onPressed: () => editListStatus(
                        context,
                        widget.services,
                        anime,
                        widget.isTV,
                      ),
                    ),
                  ),
                  if (isDesktop)
                    AppButton(
                      key: const Key('show-download'),
                      disabledReason: unavailable,
                      label: tr('Download'),
                      icon: LucideIcons.download,
                      isTV: widget.isTV,
                      onPressed: soon
                          ? null
                          : () => downloadAnimeEpisode(
                              context,
                              widget.services,
                              anime,
                              last,
                              mode,
                            ),
                    ),
                  if (anime.airedEpisodes > 12) jumpButton(),
                  if (!about.isEmpty)
                    AppButton(
                      key: const Key('show-about'),
                      label: tr('About'),
                      icon: LucideIcons.info,
                      isTV: widget.isTV,
                      onPressed: () =>
                          openDetail(context, about.page(), widget.isTV),
                    ),
                  subOrDub(),
                ],
              ),
            ),
    );
    if (unavailable == null) return controls;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        controls,
        const SizedBox(height: 8),
        Text(
          unavailable,
          key: const Key('show-action-explanation'),
          style: uiStyle(context, color: muted),
        ),
      ],
    );
  }

  /// Phone: one primary button, then one row of compact actions, so the
  /// episodes start on the first screen.
  Widget phoneActions(
    int last,
    String playLabel,
    String listLabel,
    String? unavailable,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppButton(
        key: const Key('show-play'),
        disabledReason: unavailable,
        label: playLabel,
        icon: LucideIcons.play,
        filled: true,
        autofocus: true,
        focusNode: playFocus,
        onPressed: soon ? null : () => play(last),
      ),
      const SizedBox(height: KageSpace.s2),
      ActionRow(
        screen: ScreenButton(
          key: const Key('show-screen'),
          services: widget.services,
          inRow: true,
        ),
        list: NoteSpot(
          'title-list',
          child: AppButton(
            key: const Key('show-status'),
            label: listLabel,
            trailingIcon: LucideIcons.chevronDown,
            size: ButtonSize.sm,
            frameGap: ActionRow.frameGap,
            onPressed: () =>
                editListStatus(context, widget.services, anime, widget.isTV),
          ),
        ),
        more: AppButton(
          key: const Key('show-more'),
          disabledReason: unavailable,
          label: tr('More actions'),
          icon: LucideIcons.ellipsis,
          iconOnly: true,
          size: ButtonSize.sm,
          frameGap: ActionRow.frameGap,
          onPressed: soon ? null : () => unawaited(more(last)),
        ),
      ),
    ],
  );

  static String titleCase(String value) => value
      .split('_')
      .where((w) => w.isNotEmpty)
      .map((w) => w[0] + w.substring(1).toLowerCase())
      .join(' ');

  TitleAbout get about => TitleAbout(
    overview: anime.description,
    lines: wide ? null : 3,
    facts: {
      tr('Genres'): anime.genres.map(genreTitle).join(', '),
      tr('Studio'): anime.studio,
      tr('Format'): anime.formatLabel,
      tr('Status'): trKnown(titleCase(anime.status)),
      tr('Length'): anime.duration > 0
          ? tr('About {length} per episode', {
              'length': lengthText(anime.duration),
            })
          : '',
      tr('Also known as'): anime.titles
          .where((t) => t != anime.title)
          .take(2)
          .join(', '),
    },
  );

  Widget still(int ep, double width) {
    final seen = seenEpisode(ep), seconds = resumeEpisode(ep);
    final cast = this.cast, playing = cast?.episode == ep;
    final entry = widget.services.store.entry(anime);
    final length = entry?.episode == ep && (entry?.duration ?? 0) > 0
        ? entry!.duration
        : anime.duration * 60;
    return EpisodeStill(
      key: ValueKey('episode-$ep'),
      number: ep,
      name: episodeTitle(ep),
      state: playing
          ? cast!.device.playsNow
          : seen
          ? tr('Watched')
          : seconds > 0 && length > seconds
          ? tr('{minutes} min left', {
              'minutes': max(1, (length - seconds) ~/ 60),
            })
          : seconds > 0
          ? tr('Started')
          : length > 0
          ? lengthText(length ~/ 60)
          : '',
      width: width,
      art: episodeArtwork(ep, width: width),
      isTV: widget.isTV,
      focusNode: focusForEpisode(ep),
      seen: seen,
      resumed: !seen && seconds > 0,
      current: cast == null ? started && ep == nextEpisode : playing,
      playing: playing,
      hidden: hiddenEpisode(ep),
      onPlay: () => play(ep),
      onMore: () => unawaited(episodeInfo(ep)),
    );
  }

  void openShow(Anime a, [Object? tag]) => unawaited(
    Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => ShowPage(
          services: widget.services,
          anime: a,
          isTV: widget.isTV,
          heroTag: tag,
        ),
      ),
    ),
  );

  bool get wide => widget.isTV || isDesktop;

  @override
  Widget build(BuildContext context) => PosterNavigation(
    onOpen: openShow,
    child: Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.services.store,
          widget.services.tracking,
        ]),
        builder: (context, _) => WithCast(
          services: widget.services,
          plays: onCast,
          builder: (context, cast) {
            if (!widget.services.store.visible(anime)) {
              return SafeArea(
                child: Center(
                  child: AppButton(
                    label: tr('This title is unavailable · Back'),
                    isTV: widget.isTV,
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              );
            }
            final next = nextEpisode, aired = anime.airedEpisodes;
            final side = EdgeInsets.symmetric(horizontal: wide ? 48 : 20);
            return OpenBookPage(
              services: widget.services,
              isTV: widget.isTV,
              backKey: const Key('show-back'),
              heroTag: widget.heroTag,
              title: anime.title,
              nativeTitle: anime.nativeTitle,
              cover: cover,
              banner: anime.banner,
              overview: anime.description,
              facts: [
                if (anime.year > 0) '${anime.year}',
                if (anime.episodes == 1)
                  anime.formatLabel
                else if (anime.episodes > 0)
                  tr('{episodes} episodes', {'episodes': anime.episodes}),
                if (anime.studio.isNotEmpty) anime.studio,
                if (anime.score > 0) '★ ${anime.score.toStringAsFixed(1)}',
              ],
              actions: actions(next),
              playing: cast == null
                  ? null
                  : castHead(
                      cast,
                      isTV: widget.isTV,
                      still: hiddenEpisode(cast.episode)
                          ? ''
                          : art(cast.episode)?['thumbnail'] as String? ?? '',
                      episode: anime.episodes == 1
                          ? null
                          : CastEpisode(
                              cast.episode,
                              episodeTitle(cast.episode),
                            ),
                    ),
              story: switch (story(next)) {
                final story? => StoryStrip(story),
                null => null,
              },
              sections: [
                SizedBox(height: wide ? 24 : 16),
                if (loading)
                  Padding(padding: side, child: const SkeletonBlock(height: 3)),
                if (error != null)
                  Padding(
                    padding: side,
                    child: Text(error!, style: uiStyle(context, color: muted)),
                  ),
                EpisodesHeading(
                  isTV: widget.isTV,
                  count: aired > 0
                      ? tr('{watched} of {aired} watched', {
                          'watched': watched,
                          'aired': aired,
                        })
                      : tr('{watched} watched', {'watched': watched}),
                  tools: [
                    if (!wide) ...[
                      if (aired > 12) ...[
                        jumpButton(iconOnly: true),
                        const SizedBox(width: KageSpace.s2),
                      ],
                      subOrDub(),
                    ],
                  ],
                ),
                if (aired == 0)
                  Padding(
                    padding: side,
                    child: Text(
                      tr(
                        'Episode availability is checked when you press Play.',
                      ),
                      style: uiStyle(context, color: muted),
                    ),
                  )
                else
                  EpisodeShelf(
                    key: shelf,
                    isTV: widget.isTV,
                    id: anime.key,
                    count: aired,
                    start: (cast?.episode ?? next) - 1,
                    spine: (height) => BookSpine(
                      kanji: '話',
                      name: tr('Episodes'),
                      letters: tr('Episodes').length,
                      height: height,
                    ),
                    still: (i, width) => still(i + 1, width),
                  ),
                if (whole case final story?)
                  Padding(
                    padding: side.copyWith(top: KageSpace.s5),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: WholeStoryStrip(
                          story: story,
                          from: anime,
                          onOpen: () => openWhole(story),
                        ),
                      ),
                    ),
                  ),
                if (!wide && !about.isEmpty) AboutSection(about),
                for (final (title, items) in [
                  (
                    tr('Related'),
                    [
                      for (final a in anime.related)
                        if (whole?.part(a) == null) a,
                    ],
                  ),
                  (
                    tr('More like this'),
                    widget.services.availability.visible(anime.recommended),
                  ),
                ])
                  PosterRow(
                    title: title,
                    items: items.where(widget.services.store.visible).toList(),
                    isTV: widget.isTV,
                    onOpen: openShow,
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
