// What plays on another screen and is steered from this device: a cast, or
// an Otakase TV this device is the remote of.
import 'dart:async';

import 'package:flutter/material.dart';

import '../cast/screens.dart';
import '../core.dart' show errorMessage;
import '../data/app_log.dart';
import '../data/models.dart';
import '../data/to_play.dart';
import '../data/trakt.dart' show MediaTitle, TitleEpisode;
import '../data/tv_remote.dart';
import '../player/cast_session.dart';
import '../services.dart';
import 'cast_controls.dart';
import 'components.dart' show placeNote;
import 'movies_pages.dart' show TitlePage, titlePlay;
import 'open_book.dart' show BookPlaying;
import 'play.dart';
import 'playing_page.dart';
import 'show_page.dart';
import 'tv_controls.dart';
import '../words/words.dart';

/// What another screen plays, always as that screen last told it.
sealed class OtherScreen {
  const OtherScreen(this.services);
  final AppServices services;

  /// What plays on other screens now, a cast first. A TV this device [found]
  /// by itself was not chosen to be steered yet.
  static List<OtherScreen> of(AppServices services, {bool found = false}) => [
    if (services.casting.value case final cast?) OnCast(services, cast),
    if (services.remoteLink.value case final link?
        when (found || link != services.autoLink) &&
            (link.plays || link.starting != null))
      OnTV(services, link),
  ];

  /// The anime that plays there, or the film or series. Both null when it
  /// belongs to none, or may not be shown here.
  Anime? get anime;
  MediaTitle? get title;
  String? get key => anime?.key ?? title?.key;

  /// Season and episode are 0 for a film.
  int get season;
  int get episode;

  PlayTarget get target;

  /// What the episode that plays there says under its name.
  String get playsNow;

  Future<void> toggle();

  /// Plays [what] there, from the page of the same show.
  Future<void> play(BuildContext context, ToPlay what, {required bool isTV});

  /// Moves what plays there to the screen the viewer picked, at the same spot.
  Future<void> move(BuildContext context, PlayTarget to, {required bool isTV});

  /// What the head of the page shows while it plays there.
  BookPlaying head({required bool isTV, Widget? episode, String still = ''});

  /// What the page about it shows. The controls on it follow the rest by
  /// themselves.
  Object get _shown;
}

class OnCast extends OtherScreen {
  const OnCast(super.services, this.cast);
  final CastSession cast;

  @override
  Anime? get anime => cast.isTitle ? null : cast.anime;
  @override
  MediaTitle? get title => cast.request?.item;
  @override
  int get season => number(cast.request?.remote?['season']);
  @override
  int get episode =>
      cast.isTitle ? number(cast.request?.remote?['episode']) : cast.episode;
  @override
  PlayTarget get target => PlayOnCast(cast.device);
  @override
  String get playsNow => cast.device.playsNow;
  @override
  Object get _shown =>
      (cast, cast.device.id, cast.fullTitle, key, season, episode);

  @override
  Future<void> toggle() => cast.control('toggle');

  @override
  Future<void> play(BuildContext context, ToPlay what, {required bool isTV}) =>
      startPlaying(context, services, what, isTV: isTV, onPage: true);

  @override
  Future<void> move(
    BuildContext context,
    PlayTarget to, {
    required bool isTV,
  }) async {
    if (cast.gone) return;
    switch (to) {
      case PlayHere():
        final what = await cast.letGo();
        services.screens.choose(to);
        if (!context.mounted) return;
        await playHere(context, services, what, isTV: isTV);
      case PlayOnTV(:final tv):
        if (await playOnTV(context, services, tv, cast.now, onPage: true)) {
          services.screens.choose(to);
          await cast.letGo();
        }
      case PlayOnCast(:final device):
        services.screens.choose(to);
        await cast.moveTo(device);
    }
  }

  @override
  BookPlaying head({required bool isTV, Widget? episode, String still = ''}) =>
      BookPlaying(
        screen: CastScreenName(screen: this, isTV: isTV),
        episode: episode,
        controls: CastControls(cast: cast, isTV: isTV),
        still: still,
      );
}

class OnTV extends OtherScreen {
  const OnTV(super.services, this.link);
  final RemoteLink link;

  /// What this device sent there and does not play yet.
  ToPlay? get _sent => link.starting?.what;
  bool get visible => remoteVisible(services, link.status);

  /// What plays there in words, for what has no page of its own.
  String get name =>
      link.starting?.name ??
      (visible
          ? '${link.status['title'] ?? ''}'
          : tr('Playing on {name}', {'name': link.tv.name}));

  @override
  Anime? get anime => switch (_sent) {
    final sent? => sent.anime,
    null => visible ? link.anime : null,
  };
  @override
  MediaTitle? get title => switch (_sent) {
    final sent? => sent.request?.item,
    null => visible ? link.title : null,
  };
  @override
  int get season => switch (_sent) {
    final sent? => number(sent.request?.remote?['season']),
    null => number((link.status['start'] as Map?)?['season']),
  };
  @override
  int get episode => switch (_sent) {
    final sent? => sent.number,
    null => number(
      (link.status['start'] as Map?)?['episode'] ?? link.status['episode'],
    ),
  };
  @override
  PlayTarget get target => PlayOnTV(link.tv);
  // It can be a computer too.
  @override
  String get playsNow => tr('Playing now');
  @override
  Object get _shown => (link, link.tv.name, name, key, season, episode);

  @override
  Future<void> toggle() => link
      .send(link.status['playing'] == true ? 'pause' : 'play')
      .catchError((Object caught) {
        logCaught('other_screen', caught);
      });

  @override
  Future<void> play(BuildContext context, ToPlay what, {required bool isTV}) =>
      playOnTV(context, services, link.tv, what, onPage: true);

  /// What plays there as this device would send it, null for a file only the
  /// TV has.
  Json? get _start => switch (link.status) {
    {'start': final Map start} => start.cast<String, dynamic>(),
    {'anilist_id': final int id} when id > 0 && link.status['room'] != true => {
      'anilist_id': id,
      'episode': episode,
      'mode': link.status['mode'],
    },
    _ => null,
  };
  bool get movable => link.starting == null && visible && _start != null;

  @override
  Future<void> move(
    BuildContext context,
    PlayTarget to, {
    required bool isTV,
  }) async {
    final start = _start;
    if (start == null || to is PlayOnTV && to.tv.id == link.tv.id) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ToPlay what;
    try {
      what = await toPlayFrom(services, {
        ...start,
        'position': link.status['position'],
      });
      await link.send('stop');
    } catch (caught) {
      logCaught('other_screen', caught);
      if (!context.mounted) return;
      messenger?.showSnackBar(
        placeNote(context, SnackBar(content: Text(errorMessage(caught)))),
      );
      return;
    }
    services.screens.choose(to);
    if (!context.mounted) return;
    switch (to) {
      case PlayHere():
        await playHere(context, services, what, isTV: isTV);
      case PlayOnTV(:final tv):
        await playOnTV(context, services, tv, what, onPage: true);
      case PlayOnCast(:final device):
        unawaited(CastSession.start(services, device, what));
    }
  }

  @override
  BookPlaying head({required bool isTV, Widget? episode, String still = ''}) =>
      BookPlaying(
        screen: TVScreenName(screen: this, isTV: isTV),
        episode: episode,
        controls: TVControls(screen: this, isTV: isTV),
        still: still,
      );
}

/// What to play for a start as [ToPlay.forTV] sends it, with all the player
/// wants to know about it.
Future<ToPlay> toPlayFrom(AppServices services, Json start) async {
  final startAt = number(start['position']);
  if (start['title'] case final Map sent) {
    var title = MediaTitle.fromJson(sent.cast<String, dynamic>());
    try {
      title = await services.trakt.details(title);
    } catch (caught) {
      logCaught('other_screen', caught);
      // What was sent is enough to play from.
    }
    var episodes = <TitleEpisode>[];
    TitleEpisode? episode;
    if (title.isShow) {
      try {
        episodes = await services.trakt.episodes(title);
      } catch (caught) {
        logCaught('other_screen', caught);
        // Plays this one episode without a next one.
      }
      final season = number(start['season']), at = number(start['episode']);
      episode = episodes.firstWhere(
        (e) => e.season == season && e.number == at,
        orElse: () => TitleEpisode(season: season, number: at),
      );
    }
    return ToPlay.title(
      titlePlay(services, title, episode: episode, episodes: episodes),
      startAt: startAt,
    );
  }
  final anime = await services.catalog.detail(
    Anime(id: number(start['anilist_id']), title: ''),
    adult: services.store.adultAllowed,
  );
  if (anime.isAdult && !services.store.adultAllowed) {
    throw StateError(tr('This profile hides 18+ titles.'));
  }
  return ToPlay(
    anime,
    number(start['episode']),
    mode: '${start['mode'] ?? services.store.text('SubOrDub')}',
    startAt: startAt,
  );
}

/// The page about what plays on [screen], which has its controls.
Widget pageOf(OtherScreen screen, {required bool isTV, Key? key}) =>
    switch (screen) {
      OtherScreen(:final anime?) => ShowPage(
        key: key,
        services: screen.services,
        anime: anime,
        isTV: isTV,
      ),
      OtherScreen(:final title?) => TitlePage(
        key: key,
        services: screen.services,
        title: title,
        isTV: isTV,
      ),
      _ => PlayingPage(
        key: key,
        services: screen.services,
        isTV: isTV,
        onCast: screen is OnCast,
      ),
    };

/// Rebuilds a page with the other screen that [plays] what the page is about,
/// and with null while there is none. It follows the chosen screen too.
class WithOtherScreen extends StatefulWidget {
  const WithOtherScreen({
    super.key,
    required this.services,
    required this.plays,
    required this.builder,
  });
  final AppServices services;
  final bool Function(OtherScreen screen) plays;
  final Widget Function(BuildContext context, OtherScreen? screen) builder;
  @override
  State<WithOtherScreen> createState() => _WithOtherScreenState();
}

class _WithOtherScreenState extends State<WithOtherScreen> {
  late final services = widget.services;
  OtherScreen? screen;

  /// What [screen] played when the page was last built, and the chosen screen.
  Object? shown;

  /// The cast and the TV listened to.
  CastSession? cast;
  RemoteLink? link;

  void find() {
    screen = OtherScreen.of(services).where(widget.plays).firstOrNull;
    shown = (screen?._shown, services.screens.chosen);
  }

  @override
  void initState() {
    super.initState();
    services.casting.addListener(follow);
    services.remoteLink.addListener(follow);
    services.screens.addListener(told);
    listen();
    find();
  }

  @override
  void didUpdateWidget(WithOtherScreen old) {
    super.didUpdateWidget(old);
    find();
  }

  @override
  void dispose() {
    services.casting.removeListener(follow);
    services.remoteLink.removeListener(follow);
    services.screens.removeListener(told);
    cast?.removeListener(told);
    link?.removeListener(told);
    super.dispose();
  }

  void listen() {
    final nextCast = services.casting.value,
        nextLink = services.remoteLink.value;
    if (nextCast != cast) {
      cast?.removeListener(told);
      cast = nextCast?..addListener(told);
    }
    if (nextLink != link) {
      link?.removeListener(told);
      link = nextLink?..addListener(told);
    }
  }

  void follow() {
    listen();
    told();
  }

  /// Another screen tells where it is every second, the page changes only
  /// with what plays.
  void told() {
    final before = shown;
    find();
    if (shown != before) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, screen);
}
