// The morning after: what played while somebody slept, and the way back to
// where they were still awake.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/episode_metadata.dart' show episodeNumber;
import '../data/nap.dart';
import '../data/trakt.dart' show TitleEpisode;
import '../data/watch_stats.dart' show nightOf;
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import '../desktop/player_bar.dart' show DesktopPlayerBar;
import '../data/to_play.dart';
import 'play.dart';
import '../services.dart';
import 'components.dart';
import 'gold.dart';
import 'movies_pages.dart' show titlePlay;
import 'profile_books.dart' show BooksHeader;
import '../words/words.dart';
import '../words/dates.dart';
import 'tab_note.dart';

Future<void> openNap(
  BuildContext context,
  AppServices services,
  Nap nap,
  bool isTV,
) => Navigator.push(context, napRoute(services, nap, isTV));

Route<void> napRoute(AppServices services, Nap nap, bool isTV) =>
    OtakaseRoute<void>(
      builder: (_) => NapPage(services: services, nap: nap, isTV: isTV),
    );

/// Takes the show back to the [index]th episode of the night and plays it,
/// in place of the page on top when [replace] is set.
Future<void> playFromNap(
  BuildContext context,
  AppServices services,
  Nap nap,
  int index,
  bool isTV, {
  bool replace = false,
}) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final spot = nap.spots[index];
  final gone = await Naps(services).goBack(nap, index);
  unawaited(
    gone.lists.then((problem) {
      if (problem == null || !messenger.mounted) return;
      messenger.showSnackBar(
        TabNote(mark: TabNote.failed, content: Text(problem)),
      );
    }),
  );
  var episodes = const <TitleEpisode>[];
  if (nap.title case final title?) {
    try {
      episodes = await services.trakt.episodes(title);
    } catch (caught) {
      logCaught('nap', caught);
    }
  }
  if (!navigator.mounted) return;
  final startAt = nap.from(index);
  await startPlaying(
    navigator.context,
    services,
    switch (nap.title) {
      final title? => ToPlay.title(
        titlePlay(
          services,
          title,
          episode: episodes.firstWhere(
            (e) => e.season == spot.season && e.number == spot.episode,
            orElse: () =>
                TitleEpisode(season: spot.season, number: spot.episode),
          ),
          episodes: episodes,
        ),
        startAt: startAt,
      ),
      null => ToPlay(
        nap.anime!,
        spot.episode,
        mode: services.store.text('SubOrDub'),
        startAt: startAt,
      ),
    },
    isTV: isTV,
    replace: replace,
  );
}

/// "last night", as the evening it began in is called [now].
String nightName(DateTime at, DateTime now) {
  final evening = DateTime.parse(nightOf(at));
  final days = DateTime.parse(nightOf(now)).difference(evening);
  // A day with a clock change is an hour short or long.
  return switch ((days.inHours / 24).round()) {
    0 => 'tonight',
    1 => tr('last night'),
    _ => onNight(evening.weekday),
  };
}

String _spotTime(NapSpot s) =>
    DesktopPlayerBar.time(Duration(seconds: s.position));

/// What an episode of the night looks like: its still, else the show's
/// picture.
class NapStill extends StatelessWidget {
  const NapStill(
    this.nap,
    this.spot, {
    super.key,
    this.still = '',
    required this.width,
    required this.height,
  });
  final Nap nap;
  final NapSpot spot;
  final String still;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    final own = still.isNotEmpty ? still : _saved;
    final wide = own.isNotEmpty ? own : nap.anime?.banner ?? nap.title!.fanart;
    if (wide.isNotEmpty) {
      return CoverImage(
        wide,
        banner: own.isEmpty,
        width: width,
        height: height,
      );
    }
    final anime = nap.anime;
    return EpisodeArtFallback(
      anime == null
          ? nap.title!.poster
          : anime.coverLarge.isNotEmpty
          ? anime.coverLarge
          : anime.cover,
      spot.episode,
      width: width,
      height: height,
    );
  }

  String get _saved {
    for (final e in nap.anime?.episodeArt ?? const []) {
      if (episodeNumber(e) == spot.episode) {
        return e['thumbnail'] as String? ?? '';
      }
    }
    return '';
  }
}

class NapPage extends StatefulWidget {
  const NapPage({
    super.key,
    required this.services,
    required this.nap,
    required this.isTV,
  });
  final AppServices services;
  final Nap nap;
  final bool isTV;

  @override
  State<NapPage> createState() => _NapPageState();
}

class _NapPageState extends State<NapPage> {
  /// The episode to go back to.
  int picked = 0;

  /// A TV's remote is on the stills, not on the buttons.
  bool onStills = false;
  bool leaving = false;
  final goFocus = FocusNode(debugLabel: 'Go back');

  /// Stills of the episodes by season and number, once they are found.
  var stills = const <(int, int), String>{};

  Nap get nap => widget.nap;
  AppServices get services => widget.services;

  @override
  void initState() {
    super.initState();
    unawaited(findStills());
  }

  @override
  void dispose() {
    goFocus.dispose();
    super.dispose();
  }

  Future<void> findStills() async {
    try {
      final found = switch (nap.title) {
        final title? => {
          for (final e in await services.trakt.episodes(title))
            (e.season, e.number): e.thumbnail,
        },
        null => {
          for (final e in (await services.catalog.detail(
            nap.anime!,
            adult: services.store.flag('AdultContent'),
          )).episodeArt)
            (0, episodeNumber(e)): e['thumbnail'] as String? ?? '',
        },
      };
      if (mounted) setState(() => stills = found);
    } catch (caught) {
      logCaught('nap', caught);
    }
  }

  Future<void> goBack(int index) async {
    if (leaving) return;
    setState(() {
      picked = index;
      leaving = true;
    });
    await playFromNap(
      context,
      services,
      nap,
      index,
      widget.isTV,
      replace: true,
    );
  }

  Future<void> sawItAll() async {
    if (leaving) return;
    leaving = true;
    await Naps(services).forget();
    if (mounted) Navigator.pop(context);
  }

  bool goesOn(int index) => index == nap.spots.length - 1 && !nap.ended;

  String get goLabel {
    final episode = nap.label(nap.spots[picked], inLine: true);
    return goesOn(picked)
        ? tr('Go on with {episode}', {'episode': episode})
        : tr('Go back to {episode}', {'episode': episode});
  }

  /// What going back changes, or nothing.
  String get note {
    final undone = nap.undone(picked);
    if (undone.isEmpty) return '';
    final from = undone.first, to = undone.last;
    final names = nap.spots.any((s) => s.season != from.season)
        ? {'from': nap.label(from), 'to': nap.label(to)}
        : {'from': from.episode, 'to': to.episode};
    final what = switch ((undone.length, names['from'])) {
      (1, _) => nap.label(from),
      (2, int()) => tr('Episodes {from} and {to}', names),
      (2, _) => tr('{from} and {to}', names),
      (_, int()) => tr('Episodes {from} to {to}', names),
      _ => tr('{from} to {to}', names),
    };
    final lists = nap.title != null
        ? [if (services.trakt.signedIn) 'Trakt']
        : services.auth.accounts.keys.toList();
    return lists.isEmpty
        ? trn(
            undone.length,
            '{episodes} becomes unwatched again.',
            '{episodes} become unwatched again.',
            {'episodes': what},
          )
        : trn(
            undone.length,
            '{episodes} becomes unwatched again, on {lists} too.',
            '{episodes} become unwatched again, on {lists} too.',
            {'episodes': what, 'lists': lists.join(tr(' and '))},
          );
  }

  String title(int index) {
    final s = nap.spots[index], name = nap.label(s);
    final cut = index == 0 || goesOn(index);
    return cut ? '$name, ${_spotTime(s)}' : name;
  }

  String caption(int index) => index == 0
      ? tr('You were awake here')
      : goesOn(index)
      ? tr('Stopped here')
      : tr('Nothing pressed');

  bool hidden(int index) =>
      index > 0 &&
      !nap.spots[index].seen &&
      services.store.flag('HideEpisodeSpoilers');

  /// How deep in the night the [index]th episode is, 0 to 1.
  double deep(int index) => index / math.max(1, nap.spots.length - 1);

  Widget still(int index, double width) {
    final s = nap.spots[index];
    final height = width * 9 / 16;
    final on = index == picked;
    final wide = widget.isTV;
    return FocusBox(
      key: Key('nap-$index'),
      isTV: wide,
      radius: KageRadius.md,
      frameGap: 0,
      showFocusBorder: false,
      semanticLabel: '${title(index)}. ${caption(index)}',
      semanticHint: goesOn(index)
          ? tr('Goes on from here')
          : tr('Goes back here'),
      selected: on,
      onFocusChanged: (value) {
        if (!widget.isTV || isDesktop && !FocusRings.show) return;
        setState(() {
          onStills = value;
          if (value) picked = index;
        });
      },
      onPressed: widget.isTV && !isDesktop
          ? () => unawaited(goBack(index))
          : () => setState(() => picked = index),
      child: AnimatedContainer(
        duration: KageMotion.fast,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          border: Border.all(
            width: 3,
            color: !on
                ? shadeClear
                : wide && !isDesktop && !onStills
                ? trackRest
                : fgBright,
          ),
          borderRadius: BorderRadius.circular(KageRadius.md + 6),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(KageRadius.md),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hidden(index))
                  EpisodeArtFallback(
                    nap.anime?.cover ?? nap.title!.poster,
                    s.episode,
                    width: width,
                    height: height,
                  )
                else
                  NapStill(
                    nap,
                    s,
                    still: stills[(s.season, s.episode)] ?? '',
                    width: width,
                    height: height,
                  ),
                ColoredBox(color: bgDeep.withValues(alpha: .72 * deep(index))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget words(int index) => ExcludeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title(index),
          style: roleStyle(
            context,
            TextRole.body,
            color: index == picked ? fgBright : fg,
            weight: FontWeight.w600,
          ),
        ),
        Text(
          caption(index),
          style: roleStyle(
            context,
            TextRole.meta,
            color: index == 0 ? sealGold : muted,
          ),
        ),
      ],
    ),
  );

  String get lastTouch => nap.screen == 'tv'
      ? tr('{time} last button', {'time': clockTime(nap.awake.time)})
      : tr('{time} last touch', {'time': clockTime(nap.awake.time)});
  String get stoppedAt => nap.ended
      ? tr('{time} the end', {'time': clockTime(nap.stopped.time)})
      : tr('{time} stopped by itself', {'time': clockTime(nap.stopped.time)});

  Widget time(String text, {bool gold = false}) => Text(
    text,
    style: roleStyle(context, TextRole.kicker, color: gold ? sealGold : muted),
  );

  static const _dusk = [sealGold, sealGlint, resumeEdge, line],
      _dims = [0.0, .12, .5, 1.0];

  Widget button() => AppButton(
    key: const Key('nap-go'),
    label: goLabel,
    icon: goesOn(picked) ? LucideIcons.play : LucideIcons.rotateCcw,
    filled: true,
    isTV: widget.isTV,
    autofocus: true,
    focusNode: goFocus,
    onPressed: leaving ? null : () => unawaited(goBack(picked)),
  );

  Widget all() => AppButton(
    key: const Key('nap-all'),
    label: tr('I saw it all'),
    variant: ButtonVariant.secondary,
    isTV: widget.isTV,
    onPressed: leaving ? null : () => unawaited(sawItAll()),
  );

  Widget heading() {
    final wide = widget.isTV;
    final played = {
      'show': nap.name,
      'night': nightName(nap.stopped.time, DateTime.now()),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KanjiMark('眠', size: wide ? 52 : 42),
        SizedBox(width: wide ? 18 : 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                header: true,
                namesRoute: true,
                child: Text(
                  tr('Did you fall asleep?'),
                  style: uiStyle(
                    context,
                    size: wide ? 30 : 25,
                    weight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
              ),
              const SizedBox(height: KageSpace.s1),
              Text(switch (nap.screen) {
                'tv' => tr(
                  '{show} played on {night}, and nobody touched the remote.',
                  played,
                ),
                'computer' => tr(
                  '{show} played on {night}, and nobody touched the '
                  'computer.',
                  played,
                ),
                _ => tr(
                  '{show} played on {night}, and nobody touched the phone.',
                  played,
                ),
              }, style: roleStyle(context, TextRole.meta)),
            ],
          ),
        ),
      ],
    );
  }

  /// The night from left to right.
  Widget across(double width) {
    const gap = 6.0;
    final n = nap.spots.length;
    // Part of the next one shows when there are more than fit.
    final each = width / (n > 4 ? 4.3 : n) - gap - 12;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < n; i++)
                Padding(
                  padding: const EdgeInsets.only(right: gap),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      still(i, each),
                      const SizedBox(height: KageSpace.s2),
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: SizedBox(width: each, child: words(i)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, KageSpace.s4, 0, 0),
            child: SizedBox(
              width: n * (each + gap + 12) - gap - 12,
              child: Column(
                children: [
                  Container(
                    height: 4,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: _dusk,
                        stops: _dims,
                      ),
                      borderRadius: BorderRadius.circular(KageRadius.full),
                    ),
                  ),
                  const SizedBox(height: KageSpace.s2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [time(lastTouch, gold: true), time(stoppedAt)],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The night from top to bottom, on a phone.
  Widget down() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      time(lastTouch, gold: true),
      const SizedBox(height: KageSpace.s2),
      IntrinsicHeight(
        child: Row(
          children: [
            Container(
              width: 4,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: _dusk,
                  stops: _dims,
                ),
                borderRadius: BorderRadius.circular(KageRadius.full),
              ),
            ),
            const SizedBox(width: KageSpace.s3),
            Expanded(
              child: Column(
                children: [
                  for (var i = 0; i < nap.spots.length; i++)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: () => setState(() => picked = i),
                      child: Row(
                        children: [
                          still(i, 140),
                          const SizedBox(width: KageSpace.s2),
                          Expanded(child: words(i)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: KageSpace.s2),
      time(stoppedAt),
      if (note.isNotEmpty) ...[
        const SizedBox(height: KageSpace.s4),
        Text(note, style: roleStyle(context, TextRole.meta)),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final wide = widget.isTV;
    final side = wide ? desktopSide : 20.0;
    return Scaffold(
      backgroundColor: bgDeep,
      body: Column(
        children: [
          BooksHeader(isTV: wide, back: true),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(side, 16, side, 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: math.max(0, box.maxHeight - 40),
                  ),
                  child: Column(
                    mainAxisAlignment: wide
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading(),
                      SizedBox(height: wide ? KageSpace.s6 : KageSpace.s5),
                      if (!wide)
                        down()
                      else
                        // Down from any still is the button that names it,
                        // not the one that lies under it.
                        CallbackShortcuts(
                          bindings: {
                            const SingleActivator(LogicalKeyboardKey.arrowDown):
                                goFocus.requestFocus,
                          },
                          child: across(box.maxWidth - 2 * side),
                        ),
                      if (wide) ...[
                        const SizedBox(height: KageSpace.s6),
                        Wrap(
                          spacing: KageSpace.s3,
                          runSpacing: KageSpace.s3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            button(),
                            all(),
                            if (note.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: KageSpace.s2,
                                ),
                                child: Text(
                                  note,
                                  style: roleStyle(context, TextRole.meta),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!wide)
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FrameOutdent(child: button()),
                  const SizedBox(height: KageSpace.s2),
                  FrameOutdent(child: all()),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// On Home the day after: the way back in one press on a phone, or a strip
/// that opens [NapPage].
class NapCard extends StatelessWidget {
  const NapCard({
    super.key,
    required this.services,
    required this.nap,
    required this.isTV,
  });
  final AppServices services;
  final Nap nap;
  final bool isTV;

  String get where {
    return tr('You were last awake in {episode}, at {time}.', {
      'episode': nap.label(nap.awake, inLine: true),
      'time': _spotTime(nap.awake),
    });
  }

  void open(BuildContext context) =>
      unawaited(openNap(context, services, nap, isTV));

  void go(BuildContext context, int index) =>
      unawaited(playFromNap(context, services, nap, index, isTV));

  @override
  Widget build(BuildContext context) =>
      AppLayout.tvOf(context) ? strip(context) : card(context);

  Widget strip(BuildContext context) => FrameOutdent(
    child: FocusBox(
      key: const Key('nap-strip'),
      isTV: true,
      radius: KageRadius.panel,
      onPressed: () => open(context),
      child: Container(
        decoration: BoxDecoration(
          color: panel,
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(KageRadius.panel),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        child: Row(
          children: [
            const KanjiMark('眠', size: 50),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Did you fall asleep to {name}?', {'name': nap.name}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: roleStyle(
                      context,
                      TextRole.body,
                      color: fgBright,
                      weight: FontWeight.w600,
                    ),
                  ),
                  Text(where, style: roleStyle(context, TextRole.meta)),
                ],
              ),
            ),
            const SizedBox(width: KageSpace.s2),
            const Icon(LucideIcons.chevronRight, color: muted),
          ],
        ),
      ),
    ),
  );

  Widget card(BuildContext context) {
    final last = nap.spots.length - 1;
    return Container(
      decoration: BoxDecoration(
        color: panel,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(KageRadius.panel),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label: tr('What played while you slept'),
            excludeSemantics: true,
            onTap: () => open(context),
            child: GestureDetector(
              key: const Key('nap-picture'),
              onTap: () => open(context),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: LayoutBuilder(
                  builder: (context, box) => Stack(
                    fit: StackFit.expand,
                    children: [
                      NapStill(
                        nap,
                        nap.awake,
                        width: box.maxWidth,
                        height: box.maxHeight,
                      ),
                      if (nap.awake.length > 0)
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 14,
                          child: GoldBar(
                            nap.awake.position / nap.awake.length,
                            height: 4,
                            round: 2,
                            track: scrim,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const KanjiMark('眠', size: 32),
                    const SizedBox(width: KageSpace.s3),
                    Expanded(
                      child: Text(
                        nap.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: roleStyle(
                          context,
                          TextRole.heading,
                          color: fgBright,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: KageSpace.s2),
                Text(where, style: roleStyle(context, TextRole.meta)),
                const SizedBox(height: KageSpace.s4),
                Row(
                  children: [
                    Expanded(
                      flex: 6,
                      child: AppButton(
                        key: const Key('nap-back'),
                        label: tr('Go back there'),
                        filled: true,
                        onPressed: () => go(context, 0),
                      ),
                    ),
                    const SizedBox(width: KageSpace.s2),
                    Expanded(
                      flex: 5,
                      child: AppButton(
                        key: const Key('nap-on'),
                        label: nap.ended
                            ? tr('I saw it all')
                            : nap.label(nap.stopped),
                        variant: ButtonVariant.secondary,
                        onPressed: nap.ended
                            ? () => unawaited(Naps(services).forget())
                            : () => go(context, last),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
