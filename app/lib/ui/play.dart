// Where a press on Play leads: to the player on this screen, to an Otakase
// TV, or to a cast device.
import 'dart:async';

import 'package:flutter/material.dart';

import '../cast/screens.dart';
import '../core.dart' show errorMessage;
import '../data/sounds.dart';
import '../data/to_play.dart';
import '../data/tv_remote.dart';
import '../player.dart';
import '../player/cast_session.dart';
import '../services.dart';
import 'components.dart';
import 'other_screen.dart';
import 'tv_page.dart';
import 'tab_note.dart';
import '../words/words.dart';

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
/// turns into the controls of another screen by itself: from anywhere else,
/// with [onPage] off, that page is opened. With [replace] what opens takes
/// the place of the page it was asked from. [on] picks another screen for
/// this once.
Future<void> startPlaying(
  BuildContext context,
  AppServices services,
  ToPlay what, {
  required bool isTV,
  bool onPage = false,
  bool replace = false,
  PlayTarget? on,
}) async {
  Sounds.instance.play(Sound.start);
  switch (on ?? services.screens.chosen) {
    case PlayOnTV(:final tv) when what.forTV != null:
      await playOnTV(
        context,
        services,
        tv,
        what,
        onPage: onPage,
        replace: replace,
      );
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

/// Plays [what] on this screen, over the page it is about.
Future<void> playHere(
  BuildContext context,
  AppServices services,
  ToPlay what, {
  required bool isTV,
}) {
  Sounds.instance.play(Sound.start);
  return _open(
    Navigator.of(context),
    playerFor(services, what, isTV: isTV, onPage: true),
    replace: false,
  );
}

/// What a phone says while a closed TV opens for it.
String openingTV(TVDevice tv) => tr(
  'Opening Otakase on {name}. If it asks who is watching, pick a profile there.',
  {'name': tv.name},
);

/// Starts [what] on [tv]. The page of a show or film turns into the controls
/// by itself: from anywhere else, with [onPage] off, the TV's page opens.
/// False when the TV did not take it.
Future<bool> playOnTV(
  BuildContext context,
  AppServices services,
  TVDevice tv,
  ToPlay what, {
  bool onPage = false,
  bool replace = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final link = await services.reachTV(
      tv,
      opening: () =>
          messenger.showSnackBar(TabNote(content: Text(openingTV(tv)))),
    );
    await link.send('start', args: what.forTV!);
    link.expect(what.name, what);
  } catch (e) {
    final note = TabNote(mark: TabNote.failed, content: Text(errorMessage(e)));
    messenger.showSnackBar(note);
    return false;
  }
  if (!onPage && context.mounted) {
    unawaited(
      _open(
        Navigator.of(context),
        TVPage(services: services),
        replace: replace,
      ),
    );
  }
  return true;
}

/// Opens the page with the controls of what is cast.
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
    pageOf(OnCast(services, cast), isTV: isTV),
    replace: replace,
  );
}

/// Opens the controls of what plays on another screen, a cast first.
Future<void> openElsewhere(
  BuildContext context,
  AppServices services,
  bool isTV,
) async {
  if (services.casting.value != null) {
    await openPlaying(context, services, isTV: isTV);
  } else if (services.remoteLink.value != null) {
    await _open(
      Navigator.of(context),
      TVPage(services: services),
      replace: false,
    );
  }
}
