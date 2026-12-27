// What an episode that just came out leads to, from the pile, the bell and a
// notification, and the card that tells about it on a TV.
import 'dart:async';

import 'package:flutter/material.dart';

import '../cast/screens.dart';
import '../core.dart' show errorMessage;
import '../data/app_log.dart';
import '../data/episode_alerts.dart';
import '../data/models.dart';
import '../data/sounds.dart';
import '../data/to_play.dart';
import '../data/trakt.dart';
import '../services.dart';
import 'components.dart';
import 'downloads_page.dart';
import 'movies_pages.dart';
import 'play.dart';
import 'show_page.dart';
import 'tab_note.dart';

/// Opens the show or series [out] is an episode of.
Future<void> openEpisodeOut(
  BuildContext context,
  AppServices services,
  EpisodeOut out, {
  required bool isTV,
}) {
  services.episodeAlerts.markRead(out.id);
  if (out.series case final series?) {
    return openTitle(context, services, series, isTV);
  }
  return Navigator.push(
    context,
    OtakaseRoute<void>(
      builder: (_) =>
          ShowPage(services: services, anime: out.anime!, isTV: isTV),
    ),
  );
}

/// Plays [out] on the screen titles play on, or [on] another one.
Future<void> playEpisodeOut(
  BuildContext context,
  AppServices services,
  EpisodeOut out, {
  required bool isTV,
  PlayTarget? on,
}) async {
  services.episodeAlerts.markRead(out.id);
  final what = await _toPlay(services, out);
  if (!context.mounted) return;
  await startPlaying(context, services, what, isTV: isTV, on: on);
}

Future<ToPlay> _toPlay(AppServices services, EpisodeOut out) async {
  final series = out.series;
  if (series == null) {
    return ToPlay(
      out.anime!,
      out.episode,
      mode: services.store.text('SubOrDub'),
    );
  }
  var episodes = <TitleEpisode>[];
  try {
    episodes = await services.trakt.episodes(series);
  } catch (caught) {
    logCaught('episode_out', caught);
    // It plays without the names of the others.
  }
  return ToPlay.title(
    titlePlay(
      services,
      series,
      episode: episodes.firstWhere(
        (e) => e.season == out.season && e.number == out.episode,
        orElse: () => TitleEpisode(season: out.season, number: out.episode),
      ),
      episodes: episodes,
    ),
  );
}

/// Does what a button of Android's notification about episode [number] of
/// the anime [id] says: "tv", "here", "save" or "show".
Future<void> answerEpisodeOut(
  BuildContext context,
  AppServices services, {
  required String what,
  required int id,
  required int number,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final alerts = services.episodeAlerts..check();
    final out =
        alerts.out
            .where((e) => e.anime?.id == id && e.episode == number)
            .firstOrNull ??
        EpisodeOut(
          await services.catalog.detail(
            Anime(id: id, title: ''),
            adult: services.store.adultAllowed,
          ),
          number,
          0,
        );
    if (!context.mounted) return;
    switch (what) {
      case 'save':
        alerts.markRead(out.id);
        await downloadEpisode(
          context,
          services,
          out.anime!,
          number,
          services.store.text('SubOrDub'),
        );
      case 'tv' || 'here':
        await services.stopPlayback?.call();
        if (!context.mounted) return;
        Navigator.of(context).popUntil((route) => route.isFirst);
        await playEpisodeOut(
          context,
          services,
          out,
          isTV: false,
          on: what == 'tv' ? services.screens.elsewhere : const PlayHere(),
        );
      default:
        if (services.playerStatus != null) return;
        await openEpisodeOut(context, services, out, isTV: false);
    }
  } catch (caught) {
    messenger.showSnackBar(
      TabNote(mark: TabNote.failed, content: Text(errorMessage(caught))),
    );
  }
}

/// Slides a card about [out] over the page a TV shows, and takes it away
/// again. The bell keeps it.
void tellEpisodeOut(
  OverlayState overlay,
  EpisodeOut out, {
  VoidCallback? onGone,
}) {
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => EpisodeOutCard(
      out,
      onGone: () {
        entry.remove();
        onGone?.call();
      },
    ),
  );
  overlay.insert(entry);
}

class EpisodeOutCard extends StatefulWidget {
  const EpisodeOutCard(this.out, {super.key, required this.onGone});
  final EpisodeOut out;
  final VoidCallback onGone;
  @override
  State<EpisodeOutCard> createState() => _EpisodeOutCardState();
}

class _EpisodeOutCardState extends State<EpisodeOutCard>
    with SingleTickerProviderStateMixin {
  late final slide = AnimationController(
    vsync: this,
    duration: KageMotion.slow,
    reverseDuration: KageMotion.base,
  );
  late final place = slide.drive(
    Tween(
      begin: const Offset(1.2, 0),
      end: Offset.zero,
    ).chain(CurveTween(curve: KageMotion.enter)),
  );
  Timer? _leave;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_leave != null) return;
    Sounds.instance.play(Sound.news);
    if (MediaQuery.disableAnimationsOf(context)) {
      slide.value = 1;
    } else {
      slide.forward();
    }
    _leave = Timer(KageMotion.told, () async {
      if (!MediaQuery.disableAnimationsOf(context)) await slide.reverse();
      if (mounted) widget.onGone();
    });
  }

  @override
  void dispose() {
    _leave?.cancel();
    slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final out = widget.out;
    final picture = out.wide.isNotEmpty ? out.wide : out.cover;
    return Positioned(
      top: 84,
      right: 40,
      width: 470,
      child: IgnorePointer(
        child: SlideTransition(
          position: place,
          child: Semantics(
            liveRegion: true,
            container: true,
            // The overlay has no style for words of its own.
            child: Material(
              color: panelRaised,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                side: const BorderSide(color: lineStrong),
                borderRadius: BorderRadius.circular(KageRadius.spine),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CoverImage(picture, width: 172, height: 104, banner: true),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: KageSpace.s5,
                          vertical: KageSpace.s3,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              out.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: uiStyle(
                                context,
                                size: 22,
                                weight: FontWeight.w600,
                                color: fgBright,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: KageSpace.s1),
                            Text(
                              out.words,
                              style: uiStyle(
                                context,
                                size: 19,
                                color: sealGold,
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
          ),
        ),
      ),
    );
  }
}
