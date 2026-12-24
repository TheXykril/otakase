import 'dart:async';

import 'package:flutter/material.dart';

import '../core.dart';
import '../data/models.dart';
import '../data/tv_remote.dart';
import '../data/trakt.dart';
import '../services.dart';
import 'community_page.dart';
import 'components.dart';
import 'remote_now_playing.dart';

/// Whether finishing [episode] finishes the show, so a score is asked for
/// when the player closes. A show still airing is not finished however many
/// episodes are out.
bool finishesShow(AppServices services, Anime anime, int episode) =>
    services.store.flag('ScoreOnCompletion') &&
    anime.episodes > 0 &&
    episode >= anime.episodes &&
    anime.status != 'RELEASING' &&
    anime.status != 'NOT_YET_RELEASED';

/// Asks for a score once a player that finished a show closes. Registered
/// on the app's navigator: the player can't ask itself, it is gone by then.
class RatingPrompt extends NavigatorObserver {
  RatingPrompt(this.services, {required this.isTV});
  final AppServices services;
  final bool isTV;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // Dialogs inside the player pop too; only the page itself counts.
    if (route is! PageRoute) return;
    final title = services.titleRatingDue;
    if (title != null) {
      services.titleRatingDue = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = navigator?.context;
        if (context == null || !context.mounted) return;
        unawaited(askTitleRating(context, services, title, isTV));
      });
      return;
    }
    final anime = services.ratingDue;
    if (anime == null) return;
    services.ratingDue = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = navigator?.context;
      if (context == null || !context.mounted) return;
      unawaited(askRating(context, services, anime, isTV));
    });
  }
}

/// The viewer's score for [anime] from 1 to 10, or 0 without one.
int animeScore(AppServices services, Anime anime) {
  final current =
      services.tracking.mergedCached(anime)?.score ??
      services.store.integer('LocalScore.${anime.key}') * 10.0;
  return (current / 10).round().clamp(0, 10);
}

/// Keeps a score from 1 to 10 for a finished show, on the trackers too, and
/// marks it completed.
Future<void> saveAnimeScore(
  AppServices services,
  Anime anime,
  int score,
) async {
  if (services.auth.hasAccounts) {
    await services.tracking.update(
      anime,
      status: 'COMPLETED',
      score: score * 10.0,
    );
  }
  await services.store.set('LocalScore.${anime.key}', score);
  await services.store.setLocalStatus(anime, 'COMPLETED');
}

/// With a phone remote controlling this TV, the score is asked on the
/// phone: the TV only says so, and no answer in ten seconds skips it.
/// Null when no phone is connected, so the TV asks itself.
Future<int?>? scoreOnPhone(
  BuildContext context,
  AppServices services,
  String name,
  int initial,
) {
  final remote = services.tvRemote;
  if (!remote.phoneConnected) return null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  const wait = Duration(seconds: 10);
  final note = placeNote(
    context,
    SnackBar(
      key: const Key('rate-on-phone'),
      duration: wait,
      content: Row(
        children: [
          const Icon(LucideIcons.smartphone, color: shu),
          const SizedBox(width: 12),
          Expanded(child: Text('Rate $name on your phone')),
        ],
      ),
    ),
  );
  final shown = messenger?.showSnackBar(note);
  return remote.askScore(name, initial, wait: wait).whenComplete(() {
    shown?.close();
  });
}

Future<void> askRating(
  BuildContext context,
  AppServices services,
  Anime anime,
  bool isTV,
) async {
  final initial = animeScore(services, anime);
  final phone = scoreOnPhone(context, services, anime.title, initial);
  final score =
      await (phone ??
          showDialog<int>(
            context: context,
            builder: (_) =>
                RateDialog(name: anime.title, initial: initial, isTV: isTV),
          ));
  if (score == null || score <= 0 || !context.mounted) return;
  try {
    await saveAnimeScore(services, anime, score);
    // Scored on the phone: no question waits on the TV screen.
    if (phone == null && context.mounted) {
      await offerRatingShare(context, services, anime, score.toDouble(), isTV);
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        placeNote(
          context,
          SnackBar(
            content: Text('The score was not saved: ${errorMessage(e)}'),
          ),
        ),
      );
    }
  }
}

/// Asks for a score from 1 to 10 for a film or show and keeps it, on Trakt
/// too when signed in. [finished] words it for the end of playback.
Future<void> askTitleRating(
  BuildContext context,
  AppServices services,
  MediaTitle title,
  bool isTV, {
  bool finished = true,
}) async {
  final initial = services.movies.score(title);
  final score =
      await ((finished
              ? scoreOnPhone(context, services, title.title, initial)
              : null) ??
          showDialog<int>(
            context: context,
            builder: (_) => RateDialog(
              name: title.title,
              initial: initial,
              isTV: isTV,
              finished: finished,
            ),
          ));
  if (score == null || score <= 0 || !context.mounted) return;
  try {
    await services.movies.rate(title, score);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        placeNote(
          context,
          SnackBar(
            content: Text(
              'The score was not sent to Trakt: ${errorMessage(e)}',
            ),
          ),
        ),
      );
    }
  }
}

class RateDialog extends StatefulWidget {
  const RateDialog({
    super.key,
    required this.name,
    required this.initial,
    required this.isTV,
    this.finished = true,
    this.note,
  });
  final String name;
  final int initial;
  final bool isTV, finished;

  /// Said under the question, such as how long the TV still waits.
  final String? note;
  @override
  State<RateDialog> createState() => _RateDialogState();
}

class _RateDialogState extends State<RateDialog> {
  late int score = widget.initial;

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: panel,
    title: Text(
      widget.finished ? 'You finished ${widget.name}' : 'Rate ${widget.name}',
    ),
    content: SizedBox(
      width: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.note == null ? 'How was it?' : 'How was it? ${widget.note}',
            style: uiStyle(context, color: muted),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 1; i <= 10; i++)
                FocusBox(
                  isTV: widget.isTV,
                  autofocus: i == (score == 0 ? 7 : score),
                  radius: KageRadius.full,
                  selected: i == score,
                  semanticLabel: '$i of 10',
                  onPressed: () => setState(() => score = i),
                  child: Container(
                    width: widget.isTV ? 52 : 40,
                    height: widget.isTV ? 52 : 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i <= score ? shu : panelRaised,
                      shape: BoxShape.circle,
                      border: Border.all(color: i <= score ? shu : line),
                    ),
                    child: Text(
                      '$i',
                      style: uiStyle(
                        context,
                        weight: FontWeight.w600,
                        color: i <= score ? bgDeep : fg,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            score == 0 ? 'Pick a score' : '$score / 10',
            style: uiStyle(context, weight: FontWeight.w600),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Not now'),
      ),
      TextButton(
        onPressed: score == 0 ? null : () => Navigator.pop(context, score),
        child: const Text('Save score'),
      ),
    ],
  );
}

/// On the phone: the TV this phone controls asks for a score. The phone
/// shows the score buttons while the TV waits and sends what is picked;
/// Not now, or the TV giving up, skips it.
Future<void> answerTVScore(
  BuildContext context,
  AppServices services,
  RemoteLink link,
  Map ask,
) async {
  final id = '${ask['id']}';
  final score = await showDialog<int>(
    context: context,
    builder: (_) => PhoneRateDialog(
      link: link,
      id: id,
      name: remoteVisible(services, link.status)
          ? '${ask['name'] ?? ''}'
          : 'what you watched',
      initial: number(ask['score']).clamp(0, 10),
      seconds: number(ask['seconds']).clamp(1, 60),
    ),
  );
  final waiting = link.status['rate'];
  if (waiting is! Map || waiting['id'] != id) return;
  try {
    await link.send('rate', args: {'id': id, 'score': score ?? 0});
    if (score != null && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        placeNote(context, SnackBar(content: Text('Scored $score / 10'))),
      );
    }
  } catch (e) {
    if (score != null && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        placeNote(
          context,
          SnackBar(
            content: Text('The score was not saved: ${errorMessage(e)}'),
          ),
        ),
      );
    }
  }
}

/// The score dialog on the phone, counting down the TV's wait and closing
/// on its own once the TV stops waiting.
class PhoneRateDialog extends StatefulWidget {
  const PhoneRateDialog({
    super.key,
    required this.link,
    required this.id,
    required this.name,
    required this.initial,
    required this.seconds,
  });
  final RemoteLink link;
  final String id, name;
  final int initial, seconds;
  @override
  State<PhoneRateDialog> createState() => _PhoneRateDialogState();
}

class _PhoneRateDialogState extends State<PhoneRateDialog> {
  late int left = widget.seconds;
  Timer? tick;
  bool closed = false;

  @override
  void initState() {
    super.initState();
    tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (left <= 1) {
        close();
      } else {
        setState(() => left--);
      }
    });
    widget.link.addListener(check);
  }

  /// The TV took a score some other way or stopped waiting.
  void check() {
    final ask = widget.link.status['rate'];
    if (ask is! Map || ask['id'] != widget.id || !widget.link.live) close();
  }

  void close() {
    // A score already picked closed it: pop nothing under it.
    if (closed || !mounted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    closed = true;
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    tick?.cancel();
    widget.link.removeListener(check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RateDialog(
    name: widget.name,
    initial: widget.initial,
    isTV: false,
    note: 'Skips in ${left}s',
  );
}
