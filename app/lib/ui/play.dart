// Where a press on Play leads: to the player on this screen, to an Otakase
// TV, or to a cast device.
import 'dart:async';

import 'package:flutter/material.dart';

import '../cast/screens.dart';
import '../core.dart' show errorMessage;
import '../data/to_play.dart';
import '../data/tv_remote.dart';
import '../player.dart';
import '../player/cast_session.dart';
import '../services.dart';
import 'components.dart';
import 'movies_pages.dart' show TitlePage;
import 'playing_page.dart';
import 'remote_now_playing.dart';
import 'show_page.dart';

/// The player on this screen for [what]. [onPage] when it opens over the page
/// of the show or film itself.
PlayerPage playerFor(
  AppServices services,
  ToPlay what, {
  required bool isTV,
  bool onPage = false,
}) => what.request == null
    ? PlayerPage(
        services: services,
        anime: what.anime!,
        episode: what.episode,
        isTV: isTV,
        mode: what.mode,
        startAt: what.startAt,
        evening: what.evening,
        onPage: onPage,
      )
    : PlayerPage.title(
        services: services,
        isTV: isTV,
        startAt: what.startAt,
        request: what.request!,
        evening: what.evening,
        onPage: onPage,
      );

/// Plays [what] on the screen the viewer chose. The page of a show or film
/// turns into the controls of a cast by itself: from anywhere else, with
/// [onPage] off, that page is opened. With [replace] what opens takes the
/// place of the page it was asked from.
Future<void> startPlaying(
  BuildContext context,
  AppServices services,
  ToPlay what, {
  required bool isTV,
  bool onPage = false,
  bool replace = false,
}) async {
  switch (services.screens.chosen) {
    case PlayOnTV(:final tv) when what.forTV != null:
      await playOnTV(context, services, tv, what, replace: replace);
    case PlayOnCast(:final device):
      unawaited(CastSession.start(services, device, what));
      if (!onPage) {
        await openPlaying(context, services, isTV: isTV, replace: replace);
      }
    default:
      await _open(
        Navigator.of(context),
        playerFor(services, what, isTV: isTV, onPage: onPage),
        replace: replace,
      );
  }
}

Future<void> _open(
  NavigatorState navigator,
  Widget page, {
  required bool replace,
}) {
  final route = OtakaseRoute<void>(builder: (_) => page);
  return replace ? navigator.pushReplacement(route) : navigator.push(route);
}

/// Starts [what] on [tv] and opens the remote for it. False when the TV did
/// not take it.
Future<bool> playOnTV(
  BuildContext context,
  AppServices services,
  TVDevice tv,
  ToPlay what, {
  bool replace = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final link = services.controlTV(tv);
    await link.ready();
    await link.send('start', args: what.forTV!);
  } catch (e) {
    final note = SnackBar(content: Text(errorMessage(e)));
    messenger.showSnackBar(context.mounted ? placeNote(context, note) : note);
    return false;
  }
  if (!context.mounted) return true;
  unawaited(
    _open(
      Navigator.of(context),
      RemoteNowPlaying(services: services, starting: what.name),
      replace: replace,
    ),
  );
  return true;
}

/// Opens the page with the controls of what is cast: the page of the show or
/// film, or a plain one for a file that has none.
Future<void> openPlaying(
  BuildContext context,
  AppServices services, {
  required bool isTV,
  bool replace = false,
}) async {
  final cast = services.casting.value;
  if (cast == null) return;
  await _open(
    Navigator.of(context),
    !cast.isTitle
        ? ShowPage(services: services, anime: cast.anime, isTV: isTV)
        : switch (cast.request!.item) {
            final title? => TitlePage(
              services: services,
              title: title,
              isTV: isTV,
            ),
            null => PlayingPage(services: services, isTV: isTV),
          },
    replace: replace,
  );
}
