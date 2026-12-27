import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart';
import '../data/models.dart';
import '../data/sounds.dart';
import '../data/tv_remote.dart';
import '../data/trakt.dart';
import '../services.dart';
import 'community_page.dart';
import 'components.dart';
import 'gold.dart';
import 'tv_controls.dart';
import '../words/words.dart';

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
    askScoreDue(services, () => navigator?.context, isTV: isTV);
  }
}

/// Asks for a score of the show or film that was just finished, if one is.
/// It waits a frame, as what finished it may still be closing.
void askScoreDue(
  AppServices services,
  BuildContext? Function() where, {
  required bool isTV,
}) {
  final title = services.titleRatingDue, anime = services.ratingDue;
  if (title == null && anime == null) return;
  title == null ? services.ratingDue = null : services.titleRatingDue = null;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = where();
    if (context == null || !context.mounted) return;
    unawaited(
      title == null
          ? askRating(context, services, anime!, isTV)
          : askTitleRating(context, services, title, isTV),
    );
  });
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
          Icon(LucideIcons.smartphone, color: context.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Text(tr('Rate {name} on your phone', {'name': name})),
          ),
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
            content: Text(
              tr('The score was not saved: {reason}', {
                'reason': errorMessage(e),
              }),
            ),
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
              tr('The score was not sent to Trakt: {reason}', {
                'reason': errorMessage(e),
              }),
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
  late int score = widget.initial == 0 ? 7 : widget.initial;
  final number = FocusNode(debugLabel: 'Score'),
      save = FocusNode(debugLabel: 'Save score');

  @override
  void dispose() {
    number.dispose();
    save.dispose();
    super.dispose();
  }

  void step(int by) => setState(() => score = scoreAfter(score, by));

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: panel,
    title: Text(
      widget.finished
          ? tr('How was {name}?', {'name': widget.name})
          : tr('Rate {name}', {'name': widget.name}),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    ),
    content: SizedBox(
      width: widget.isTV ? 460 : 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.note case final note?)
            Text(note, style: uiStyle(context, color: muted)),
          Row(
            children: [
              ScoreDial(
                key: const Key('score'),
                score: score,
                height: widget.isTV ? 150 : 124,
                isTV: widget.isTV,
                focusNode: number,
                autofocus: widget.isTV,
                onStep: step,
                onPressed: save.requestFocus,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Text(
                        scoreWords[score - 1],
                        style: uiStyle(
                          context,
                          size: 24,
                          weight: FontWeight.w700,
                          color: fgBright,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // The arrows of a remote and a keyboard do this from
                    // the number itself.
                    ExcludeFocus(
                      excluding: widget.isTV,
                      child: FrameOutdent(
                        child: Row(
                          children: [
                            for (final by in [-1, 1])
                              ScoreStep(
                                by,
                                score: score,
                                isTV: widget.isTV,
                                onStep: step,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FrameOutdent(
            child: Row(
              children: [
                Expanded(
                  child: AppButton(
                    key: const Key('score-save'),
                    label: tr('Save'),
                    filled: true,
                    isTV: widget.isTV,
                    focusNode: save,
                    onPressed: () => Navigator.pop(context, score),
                  ),
                ),
                AppButton(
                  key: const Key('score-skip'),
                  label: widget.finished ? tr('Skip') : tr('Cancel'),
                  isTV: widget.isTV,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// What each score from 1 to 10 says.
List<String> get scoreWords => [
  tr('Appalling'),
  tr('Horrible'),
  tr('Very bad'),
  tr('Bad'),
  tr('Average'),
  tr('Fine'),
  tr('Good'),
  tr('Very good'),
  tr('Great'),
  tr('Masterpiece'),
];

/// [score] after − or +. The first press of either starts in the middle of
/// the good ones.
int scoreAfter(int score, int by) => score == 0 ? 7 : (score + by).clamp(1, 10);

void _step(int score, int by, ValueChanged<int> onStep) {
  final next = scoreAfter(score, by);
  if (next != score) {
    unawaited(HapticFeedback.selectionClick());
    Sounds.instance.note(next);
  }
  onStep(by);
}

/// The golden score. Left and Right of a remote or a keyboard change it.
class ScoreDial extends StatelessWidget {
  const ScoreDial({
    super.key,
    required this.score,
    required this.height,
    required this.isTV,
    required this.onStep,
    required this.onPressed,
    this.focusNode,
    this.autofocus = false,
    this.lasting = false,
  });

  /// From 1 to 10, or 0 without one.
  final int score;
  final double height;
  final bool isTV, autofocus;

  /// Gets -1 or 1.
  final ValueChanged<int> onStep;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  /// The gold flows on instead of sinking to a glow after a while.
  final bool lasting;

  KeyEventResult turn(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (by == 0) return KeyEventResult.ignored;
    _step(score, by, onStep);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: tr('Score'),
    value: score == 0
        ? tr('No score')
        : tr('{score} of 10, {words}', {
            'score': score,
            'words': scoreWords[score - 1],
          }),
    increasedValue: tr('{score} of 10', {'score': scoreAfter(score, 1)}),
    decreasedValue: tr('{score} of 10', {'score': scoreAfter(score, -1)}),
    onIncrease: () => onStep(1),
    onDecrease: () => onStep(-1),
    excludeSemantics: true,
    child: Focus(
      skipTraversal: true,
      canRequestFocus: false,
      onKeyEvent: turn,
      child: FocusBox(
        isTV: isTV,
        focusNode: focusNode,
        autofocus: autofocus,
        onPressed: onPressed,
        child: ScoreNumber(score, height: height, lasting: lasting),
      ),
    ),
  );
}

/// − or + beside a [ScoreDial].
class ScoreStep extends StatelessWidget {
  const ScoreStep(
    this.by, {
    super.key,
    required this.score,
    required this.isTV,
    required this.onStep,
  });
  final int by, score;
  final bool isTV;

  /// Gets -1 or 1.
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) => AppButton(
    label: by < 0 ? tr('Lower') : tr('Higher'),
    icon: by < 0 ? LucideIcons.minus : LucideIcons.plus,
    iconOnly: true,
    isTV: isTV,
    onPressed: scoreAfter(score, by) == score
        ? null
        : () => _step(score, by, onStep),
  );
}

/// A score as a big golden number, or a dim 評 without one.
class ScoreNumber extends StatelessWidget {
  const ScoreNumber(
    this.score, {
    super.key,
    required this.height,
    this.lasting = false,
  });
  final int score;
  final double height;

  /// The gold flows on instead of sinking to a glow after a while.
  final bool lasting;
  @override
  Widget build(BuildContext context) => SizedBox(
    // Room for both digits of 10, so nothing moves on the way there.
    width: height * .92,
    height: height,
    child: Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: score == 0
            ? KanjiMark('評', size: height * .6, color: lineStrong)
            : MoltenMark(
                '$score',
                style: display.copyWith(fontSize: height * .8, height: 1),
                lasting: lasting,
              ),
      ),
    ),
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
          : tr('what you watched'),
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
        placeNote(
          context,
          SnackBar(content: Text(tr('Scored {score} / 10', {'score': score}))),
        ),
      );
    }
  } catch (e) {
    if (score != null && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        placeNote(
          context,
          SnackBar(
            content: Text(
              tr('The score was not saved: {reason}', {
                'reason': errorMessage(e),
              }),
            ),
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
    note: tr('Skips in {left}s', {'left': left}),
  );
}
