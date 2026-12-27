import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/sounds.dart';
import '../data/trakt.dart' show MediaTitle;
import 'components.dart';
import 'gold.dart';
import 'open_book.dart';
import 'rate_prompt.dart';
import '../words/words.dart';
import '../words/dates.dart';

/// What the player shows once a film, a show's last episode or the newest
/// episode out has been watched.
enum EndStage {
  /// Gold mends the book and 完 lands on it: the show or film is complete.
  stamp,

  /// The credits of a finale play small in a corner, beside the stats.
  credits,

  /// The stats on their own, for an ending with no credits times.
  stats,

  /// Where to next: the sequel first, then picks.
  picks,

  /// The newest episode out was watched; the next one has a date.
  caughtUp,

  /// Nothing to offer: a short quiet end, then back to the page.
  quiet,
}

/// A show or film offered at the end.
class EndPick {
  const EndPick({
    required this.card,
    required this.note,
    required this.open,
    this.title,
    this.name,
    this.follows = false,
  });
  final Anime card;

  /// What the part of a story is called, shorter than its title.
  final String? name;

  /// It goes on with what was just watched, so it stands first and bigger.
  final bool follows;

  /// The film or show behind [card], for a pick that is no anime.
  final MediaTitle? title;

  /// What a phone remote needs to list this pick and open it there.
  Json get remote => {
    'name': card.title,
    'note': note,
    'cover': card.coverLarge.isNotEmpty ? card.coverLarge : card.cover,
    if (title case final t?) 'title': t.remote else 'anilist_id': card.id,
  };

  /// Why it is offered: Part 4, Sequel, Similar.
  final String note;
  final VoidCallback open;
}

/// One number of the stats.
class EndStat {
  const EndStat(this.label, this.value, [this.note = '']);
  final String label, value, note;
}

/// Everything the end screen shows, gathered while the last episode plays.
class EndingInfo {
  const EndingInfo({
    required this.title,
    this.nativeTitle = '',
    this.caughtUp = false,
    this.kicker = '',
    this.tracker = '',
    this.art = '',
    this.cover = '',
    this.picks = const [],
    this.nextAt,
    this.nextEpisode = 0,
    this.aired = 0,
    this.total = 0,
    this.hero,
    this.stats = const [],
    this.canScore = false,
    this.why = '',
    this.play,
    this.whole,
  });
  final String title;

  /// Down the spine of the book, as on the show's own page.
  final String nativeTitle;

  /// The newest episode out was watched; more are coming.
  final bool caughtUp;

  /// What happened, such as "Series complete".
  final String kicker;

  /// Where the finish was recorded, such as "Marked completed on AniList".
  final String tracker;

  /// A wide picture for the background, and the cover, or ''.
  final String art, cover;
  final List<EndPick> picks;

  /// When the next episode airs, when known.
  final DateTime? nextAt;
  final int nextEpisode, aired, total;

  /// How long it was watched, and the rest of the stats.
  final EndStat? hero;
  final List<EndStat> stats;

  /// Whether a score can be given here.
  final bool canScore;

  /// Why the first pick is not simply the part that came out next.
  final String why;

  /// Plays the first pick right away, and what its button says.
  final (String, VoidCallback)? play;

  /// Opens the whole story this is a part of.
  final VoidCallback? whole;

  bool get hasStats => hero != null || stats.isNotEmpty;
}

/// Text sizes scale with the screen, so one layout fits a phone held
/// sideways, a computer and a TV.
double _scaleOf(Size size) =>
    math.min(size.width / 1280, size.height / 720).clamp(.5, 1.6);

/// Whether the page is higher than wide: a phone that steers a cast is held
/// upright.
bool _tall(Size size) => size.height > size.width;

/// [_scaleOf] for a page that puts its parts under each other when [_tall].
double _pageScale(Size size) =>
    _tall(size) ? (size.width / 640).clamp(.5, 1.2) : _scaleOf(size);

/// A phone.
bool _low(double s) => s < .7;

TextStyle _words(
  BuildContext context,
  double size, {
  Color color = muted,
  FontWeight weight = FontWeight.w400,
}) => uiStyle(context, size: size, color: color, weight: weight, height: 1.35);

/// The picture behind an end screen: the art, darkened, or plain black.
class EndBackdrop extends StatelessWidget {
  const EndBackdrop({super.key, required this.art, this.shade = .78});
  final String art;
  final double shade;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: bgDeep),
        if (art.isNotEmpty)
          CoverImage(
            art,
            width: c.maxWidth,
            height: c.maxHeight,
            banner: true,
            wash: true,
          ),
        ColoredBox(color: bgDeep.withValues(alpha: shade)),
      ],
    ),
  );
}

/// The last page of the book: the book itself on the left, and beside it
/// [children], or under it on an upright phone.
class _LastPage extends StatelessWidget {
  const _LastPage({
    super.key,
    required this.behind,
    required this.book,
    required this.children,
  });
  final Widget behind;
  final Widget Function(double height) book;
  final List<Widget> Function(double scale) children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final s = _pageScale(c.biggest);
      final notch = MediaQuery.viewPaddingOf(context);
      final edge = 72 * s;
      if (_tall(c.biggest)) {
        final across = c.maxWidth - edge;
        return Stack(
          fit: StackFit.expand,
          children: [
            behind,
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: edge / 2,
                    vertical: edge,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Center(
                          child: book(
                            math.min(
                              c.maxHeight * .36,
                              across * .9 / OpenBook.aspect,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: edge * .7),
                      ...children(s),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          behind,
          Padding(
            padding: EdgeInsets.only(
              left: math.max(edge, notch.left + 8),
              right: math.max(edge, notch.right + 8),
            ),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: book(
                    math.min(
                      c.maxHeight * .73,
                      c.maxWidth * .4 / OpenBook.aspect,
                    ),
                  ),
                ),
                SizedBox(width: edge),
                Expanded(child: _Middle(children: children(s))),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// [children] halfway down the screen, or scrolling where they are too many.
class _Middle extends StatelessWidget {
  const _Middle({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: c.maxHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: KageSpace.s2),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ),
    ),
  );
}

/// The show as an open book. A finished one is mended with gold, and 完 lies
/// on its corner.
class _Book extends StatelessWidget {
  const _Book(this.info, {required this.height, this.land});
  final EndingInfo info;
  final double height;

  /// From nothing to a mended and stamped book, or null for one that is not
  /// finished.
  final Animation<double>? land;

  static const done = AlwaysStoppedAnimation(1.0);

  @override
  Widget build(BuildContext context) {
    final book = OpenBook(
      title: info.title,
      nativeTitle: info.nativeTitle,
      cover: info.cover,
      height: height,
    );
    final land = this.land;
    if (land == null) return book;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        book,
        Positioned(
          right: 0,
          top: 0,
          child: MendedCover(
            info.cover,
            height: height,
            mend: land.drive(CurveTween(curve: const Interval(0, .75))),
          ),
        ),
        Positioned(
          right: height * -.03,
          bottom: height * -.03,
          child: AnimatedBuilder(
            animation: land,
            builder: (context, child) {
              final late = const Interval(.55, 1).transform(land.value);
              final t = KageMotion.stampLand.transform(late);
              return Opacity(
                opacity: late,
                child: Transform.rotate(
                  angle: (-25 + 16 * t) * math.pi / 180,
                  child: Transform.scale(scale: 2.4 - 1.4 * t, child: child),
                ),
              );
            },
            child: GoldStamp('完', size: height * .27),
          ),
        ),
      ],
    );
  }
}

/// The name of the show beside a big red [kanji], and [note] under it.
class _Head extends StatelessWidget {
  const _Head(
    this.title, {
    required this.kanji,
    required this.note,
    required this.scale,
  });
  final String title, kanji, note;
  final double scale;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      KanjiMark(kanji, size: 60 * scale),
      SizedBox(width: 18 * scale),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Heading(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: uiStyle(
                  context,
                  size: math.max(20, 38 * scale),
                  weight: FontWeight.w700,
                  color: fgBright,
                  height: 1.15,
                ),
              ),
            ),
            if (note.isNotEmpty) Text(note, style: _words(context, 20 * scale)),
          ],
        ),
      ),
    ],
  );
}

/// Over the last frame gold mends the book and 完 lands on it: the show or
/// film is complete. The page with the stats has the book in the same place.
class EndStamp extends StatefulWidget {
  const EndStamp({super.key, required this.info});
  final EndingInfo info;
  @override
  State<EndStamp> createState() => _EndStampState();
}

class _EndStampState extends State<EndStamp>
    with SingleTickerProviderStateMixin {
  late final land = AnimationController(vsync: this, duration: KageMotion.stamp)
    ..addStatusListener((status) {
      if (status.isCompleted) unawaited(HapticFeedback.heavyImpact());
    })
    ..forward();

  @override
  void initState() {
    super.initState();
    Sounds.instance.play(Sound.finish);
  }

  @override
  void dispose() {
    land.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _LastPage(
    key: const Key('end-stamp'),
    behind: const ColoredBox(color: bg60),
    book: (height) => _Book(widget.info, height: height, land: land),
    children: (s) => [
      Text(
        widget.info.title,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: display.copyWith(fontSize: 54 * s),
      ),
      SizedBox(height: 14 * s),
      if (widget.info.kicker.isNotEmpty)
        Text(
          widget.info.kicker,
          style: _words(
            context,
            24 * s,
            color: fgBright,
            weight: FontWeight.w600,
          ),
        ),
      if (widget.info.tracker.isNotEmpty)
        Text(widget.info.tracker, style: _words(context, 20 * s)),
    ],
  );
}

/// Holds an end screen's buttons in a focus scope of their own. The
/// player keeps focus on the picture while it plays, so without one a TV
/// remote stayed on the hidden picture and the buttons were out of reach:
/// a fresh scope lets the stage's autofocus button take the focus.
class EndFocus extends StatelessWidget {
  const EndFocus({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      FocusScope(debugLabel: 'End screen', child: child);
}

/// The stats as lines in the book, and the score under them.
class _Stats extends StatelessWidget {
  const _Stats({
    required this.info,
    required this.scale,
    required this.isTV,
    required this.score,
    required this.onStep,
    required this.scoreNote,
    required this.scoreShown,
  });
  final EndingInfo info;
  final double scale;
  final bool isTV, scoreShown;
  final int score;
  final ValueChanged<int> onStep;
  final String? scoreNote;

  @override
  Widget build(BuildContext context) {
    final s = scale, size = math.max(20 * s, AppLayout.minTextOf(context));
    // Room for "Everyone's score", the longest of the names.
    final names = MediaQuery.textScalerOf(context).scale(size) * 9.2;
    Widget line(String name, Widget child) {
      final said = Text(name, style: _words(context, size));
      return LayoutBuilder(
        // Large text has no room for two columns.
        builder: (context, c) => names > c.maxWidth * .5
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [said, child],
              )
            : Row(
                children: [
                  SizedBox(width: names, child: said),
                  Expanded(child: child),
                ],
              ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final stat in [?info.hero, ...info.stats])
          MergeSemantics(
            child: Container(
              padding: EdgeInsets.symmetric(vertical: _low(s) ? 4 : 11 * s),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: hairline)),
              ),
              child: line(
                stat.label,
                Text.rich(
                  TextSpan(
                    text: stat.value,
                    style: _words(
                      context,
                      24 * s,
                      color: fgBright,
                      weight: FontWeight.w700,
                    ),
                    children: [
                      if (stat.note.isNotEmpty)
                        TextSpan(
                          text: '   ${stat.note}',
                          style: _words(context, 18 * s),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (info.canScore && scoreShown) ...[
          SizedBox(height: 8 * s),
          line(tr('Your score'), switch (scoreNote) {
            final note? => EndScoreNote(note, scale: s),
            null => EndScoreRow(
              score: score,
              onStep: onStep,
              isTV: isTV,
              scale: s,
            ),
          }),
        ],
      ],
    );
  }
}

/// The score as a golden number between − and +, and what it says.
class EndScoreRow extends StatelessWidget {
  const EndScoreRow({
    super.key,
    required this.score,
    required this.onStep,
    required this.isTV,
    this.scale = 1,
  });

  /// From 1 to 10, or 0 without one.
  final int score;
  final ValueChanged<int> onStep;
  final bool isTV;
  final double scale;

  /// Left and Right change the score, so Up and Down lead away from it even
  /// where the buttons are beside it.
  KeyEventResult leave(BuildContext context, KeyEvent event) {
    final way = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      _ => null,
    };
    if (way == null || event is KeyUpEvent) return KeyEventResult.ignored;
    if (!FocusScope.of(context).focusInDirection(way)) {
      FocusScope.of(context).nextFocus();
    }
    return KeyEventResult.handled;
  }

  Widget step(int by) => ExcludeFocus(
    // The arrows of a remote and a keyboard do this from the number itself.
    excluding: isTV,
    child: ScoreStep(
      by,
      key: Key(by < 0 ? 'end-score-lower' : 'end-score-higher'),
      score: score,
      isTV: isTV,
      onStep: onStep,
    ),
  );

  @override
  Widget build(BuildContext context) => FrameOutdent(
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            step(-1),
            Focus(
              skipTraversal: true,
              canRequestFocus: false,
              onKeyEvent: (_, event) => leave(context, event),
              child: ScoreDial(
                key: const Key('end-score'),
                score: score,
                height: math.max(48, 92 * scale),
                isTV: isTV,
                lasting: true,
                onStep: onStep,
                // Scored: on to the buttons.
                onPressed: () =>
                    score == 0 ? onStep(1) : FocusScope.of(context).nextFocus(),
              ),
            ),
            step(1),
          ],
        ),
        ExcludeSemantics(
          child: Padding(
            // Starts where the frames of the buttons do.
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Text(
              score == 0 ? tr('Not scored yet') : scoreWords[score - 1],
              style: _words(
                context,
                24 * scale,
                color: score == 0 ? muted : fgBright,
                weight: score == 0 ? FontWeight.w400 : FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// A line in place of the score, such as "Rate it on your phone".
class EndScoreNote extends StatelessWidget {
  const EndScoreNote(this.text, {super.key, this.scale = 1});
  final String text;
  final double scale;
  @override
  Widget build(BuildContext context) => Padding(
    key: const Key('end-score-note'),
    padding: EdgeInsets.symmetric(vertical: 11 * scale),
    child: Row(
      children: [
        Icon(
          LucideIcons.smartphone,
          size: math.max(18, 24 * scale),
          color: context.accent,
        ),
        SizedBox(width: 12 * scale),
        Expanded(
          child: Text(
            text,
            style: _words(
              context,
              24 * scale,
              color: fgBright,
              weight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The buttons of an end screen: the way on first.
class _Buttons extends StatelessWidget {
  const _Buttons({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) =>
      FrameOutdent(child: Wrap(runSpacing: 4, children: children));
}

/// Beside the credits of a finale: the stats, the score, and a way past
/// the credits. The picture itself sits in [creditsPicture].
class EndCreditsPanel extends StatelessWidget {
  const EndCreditsPanel({
    super.key,
    required this.info,
    required this.isTV,
    required this.score,
    required this.onStep,
    this.scoreNote,
    this.scoreShown = true,
    required this.onSkip,
    required this.onFullScreen,
  });
  final EndingInfo info;
  final bool isTV;
  final int score;
  final ValueChanged<int> onStep;

  /// Said in place of the score, such as while a phone remote asks for it.
  final String? scoreNote;

  /// False leaves the score out, once a phone skipped it.
  final bool scoreShown;
  final VoidCallback onSkip, onFullScreen;

  /// Where the picture goes while the credits play: on the left, with room
  /// for the buttons under it.
  static Rect creditsPicture(Size size) {
    final s = _scaleOf(size);
    final width = size.width * .44, height = width * 9 / 16;
    return Rect.fromLTWH(
      math.max(40, 72 * s),
      math.max(8, (size.height - height - 80) / 2),
      width,
      height,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final s = _scaleOf(c.biggest);
      final picture = creditsPicture(c.biggest);
      return Stack(
        key: const Key('end-credits'),
        fit: StackFit.expand,
        children: [
          Positioned(
            left: picture.left,
            top: picture.bottom + 10,
            width: picture.width,
            child: _Buttons(
              children: [
                AppButton(
                  key: const Key('end-skip-credits'),
                  label: tr('Skip credits'),
                  variant: ButtonVariant.primary,
                  autofocus: true,
                  onPressed: onSkip,
                  isTV: isTV,
                ),
                AppButton(
                  label: tr('Full screen'),
                  icon: LucideIcons.maximize,
                  variant: ButtonVariant.secondary,
                  onPressed: onFullScreen,
                  isTV: isTV,
                ),
              ],
            ),
          ),
          Positioned(
            left: picture.right + 48 * s,
            right: math.max(24, 48 * s),
            top: 0,
            bottom: 0,
            child: _Middle(
              children: [
                _Head(info.title, kanji: '完', note: info.tracker, scale: s),
                SizedBox(height: 14 * s),
                _Stats(
                  info: info,
                  // Half a screen wide, so a TV shows it a little smaller.
                  scale: math.min(s, .5 + s * .35),
                  isTV: isTV,
                  score: score,
                  onStep: onStep,
                  scoreNote: scoreNote,
                  scoreShown: scoreShown,
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// The stats on their own, for a finish without credits times.
class EndStatsView extends StatelessWidget {
  const EndStatsView({
    super.key,
    required this.info,
    required this.isTV,
    required this.score,
    required this.onStep,
    this.scoreNote,
    this.scoreShown = true,
    required this.onNext,
    required this.onBack,
  });
  final EndingInfo info;
  final bool isTV;
  final int score;
  final ValueChanged<int> onStep;

  /// Said in place of the score, such as while a phone remote asks for it.
  final String? scoreNote;

  /// False leaves the score out, once a phone skipped it.
  final bool scoreShown;

  /// On to what to watch next, or null when there is nothing to offer.
  final VoidCallback? onNext;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) => _LastPage(
    key: const Key('end-stats'),
    behind: EndBackdrop(art: info.art, shade: .88),
    book: (height) => _Book(info, height: height, land: _Book.done),
    children: (s) => [
      _Head(info.title, kanji: '記', note: info.tracker, scale: s),
      SizedBox(height: 14 * s),
      _Stats(
        info: info,
        scale: s,
        isTV: isTV,
        score: score,
        onStep: onStep,
        scoreNote: scoreNote,
        scoreShown: scoreShown,
      ),
      SizedBox(height: 18 * s),
      _Buttons(
        children: [
          if (onNext != null)
            AppButton(
              key: const Key('end-where-next'),
              label: tr('Where to next'),
              variant: ButtonVariant.primary,
              autofocus: true,
              onPressed: onNext,
              isTV: isTV,
            ),
          AppButton(
            key: const Key('end-back'),
            label: tr('Back'),
            variant: onNext == null
                ? ButtonVariant.primary
                : ButtonVariant.secondary,
            autofocus: onNext == null,
            onPressed: onBack,
            isTV: isTV,
          ),
        ],
      ),
    ],
  );
}

/// Where to next: the sequel first and biggest, then picks.
class EndPicksView extends StatelessWidget {
  const EndPicksView({
    super.key,
    required this.info,
    required this.isTV,
    required this.heading,
    required this.onBack,
    this.onAgain,
  });
  final EndingInfo info;
  final bool isTV;
  final String heading;
  final VoidCallback onBack;
  final VoidCallback? onAgain;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final s = _pageScale(c.biggest), tall = _tall(c.biggest);
      final notch = MediaQuery.viewPaddingOf(context);
      final edge = tall ? 36 * s : math.max(72 * s, notch.left + 8);
      final picks = info.picks;
      final first = !_low(s) && picks.isNotEmpty && picks.first.follows;
      // The covers take what the heading and their own two lines leave, and
      // stay wide enough for a word of the title.
      final double large = MediaQuery.textScalerOf(context).scale(1);
      final double least = 124 * math.max(1.0, large * .85);
      final widest = math.max(
        least * .8,
        ((tall ? c.maxHeight / 2 : c.maxHeight) - large * 170 - 64 * s) / 1.5,
      );
      final head = _Head(
        heading,
        kanji: '次',
        note: info.why.isNotEmpty
            ? info.why
            : '${info.caughtUp ? tr('All caught up with') : tr('You finished')} '
                  '${info.title}',
        scale: s,
      );
      final buttons = _Buttons(
        children: [
          if (info.play case (final label, final play)?)
            AppButton(
              key: const Key('end-play'),
              label: label,
              icon: LucideIcons.play,
              filled: true,
              autofocus: isTV,
              onPressed: play,
              isTV: isTV,
            ),
          if (info.whole case final whole?)
            AppButton(
              key: const Key('end-whole'),
              label: tr('The whole story'),
              variant: ButtonVariant.secondary,
              onPressed: whole,
              isTV: isTV,
            ),
          // A phone has no room for four buttons, and the page
          // of the show can do this too.
          if (onAgain != null && (info.play == null || !_low(s)))
            AppButton(
              label: tr('Watch again'),
              icon: LucideIcons.rotateCcw,
              variant: ButtonVariant.secondary,
              onPressed: onAgain,
              isTV: isTV,
            ),
          AppButton(
            key: const Key('end-back'),
            label: tr('Back'),
            variant: ButtonVariant.secondary,
            onPressed: onBack,
            isTV: isTV,
          ),
        ],
      );
      return Stack(
        key: const Key('end-picks'),
        fit: StackFit.expand,
        children: [
          EndBackdrop(art: info.art, shade: .85),
          _Middle(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: edge),
                child: Flex(
                  direction: tall ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: tall
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    if (tall) head else Expanded(child: head),
                    SizedBox.square(dimension: 28 * s),
                    if (tall)
                      buttons
                    else
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: c.maxWidth * .58),
                        child: buttons,
                      ),
                  ],
                ),
              ),
              SizedBox(height: 24 * s),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: edge),
                clipBehavior: Clip.none,
                child: Row(
                  // A phone breaks long titles, so there the covers line up at
                  // the top.
                  crossAxisAlignment: _low(s)
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.end,
                  children: [
                    for (final (i, pick) in picks.indexed)
                      Padding(
                        padding: EdgeInsets.only(right: 20 * s),
                        child: PosterCard(
                          key: Key('end-pick-$i'),
                          anime: pick.card,
                          name: pick.name,
                          caption: pick.note,
                          onOpen: pick.open,
                          isTV: isTV,
                          autofocus: i == 0 && info.play == null,
                          width: math.min(
                            widest,
                            i == 0 && first
                                ? 230 * s
                                : math.max(least, 160 * s),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}

/// The newest episode out was watched: when the next one comes.
class EndCaughtUpView extends StatefulWidget {
  const EndCaughtUpView({
    super.key,
    required this.info,
    required this.isTV,
    required this.alertsOn,
    required this.onAlerts,
    required this.onWait,
    required this.onBack,
    this.now = DateTime.now,
  });
  final EndingInfo info;
  final bool isTV;

  /// Whether new episode alerts are on; [onAlerts] turns them on, null
  /// where this device has none.
  final bool alertsOn;
  final VoidCallback? onAlerts;

  /// Shows picks while the next episode is not out, or null without any.
  final VoidCallback? onWait;
  final VoidCallback onBack;
  final DateTime Function() now;
  @override
  State<EndCaughtUpView> createState() => _EndCaughtUpViewState();
}

class _EndCaughtUpViewState extends State<EndCaughtUpView> {
  Timer? tick;

  @override
  void initState() {
    super.initState();
    if (widget.info.nextAt != null) {
      tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    }
  }

  @override
  void dispose() {
    tick?.cancel();
    super.dispose();
  }

  List<Widget> next(BuildContext context, double s) {
    final info = widget.info, at = info.nextAt;
    final left = at?.difference(widget.now());
    if (at == null || left == null || left.isNegative) {
      return [
        Text(
          at == null
              ? tr('The next episode has no date yet.')
              : tr('Episode {episode} should be out now.', {
                  'episode': info.nextEpisode,
                }),
          style: _words(context, 24 * s),
        ),
      ];
    }
    final (short, spoken) = timeLeft(left);
    return [
      Text(
        tr('Episode {episode} comes in', {'episode': info.nextEpisode}),
        style: _words(context, 24 * s),
      ),
      SizedBox(height: 4 * s),
      Semantics(
        label: spoken,
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: MoltenMark(
            short,
            style: display.copyWith(fontSize: 128 * s, height: 1.02),
            lasting: true,
          ),
        ),
      ),
      SizedBox(height: 8 * s),
      Text(
        airingLine(at),
        style: _words(
          context,
          24 * s,
          color: fgBright,
          weight: FontWeight.w600,
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    return _LastPage(
      key: const Key('end-caught-up'),
      behind: EndBackdrop(art: info.art, shade: .88),
      book: (height) => _Book(info, height: height),
      children: (s) => [
        _Head(
          info.title,
          kanji: '次',
          note: info.total > 0
              ? tr('All caught up, {aired} of {total} episodes are out', {
                  'aired': info.aired,
                  'total': info.total,
                })
              : tr('All caught up'),
          scale: s,
        ),
        SizedBox(height: 26 * s),
        ...next(context, s),
        if (info.total > 0) ...[
          SizedBox(height: 22 * s),
          GoldBar(
            info.aired / info.total,
            height: math.max(5, 8 * s),
            burning: true,
            lasting: true,
          ),
        ],
        if (widget.alertsOn) ...[
          SizedBox(height: 18 * s),
          Text(
            tr('You get an alert when it is out.'),
            style: _words(context, 20 * s),
          ),
        ],
        SizedBox(height: 24 * s),
        _Buttons(
          children: [
            if (widget.onWait != null)
              AppButton(
                key: const Key('end-wait'),
                label: tr('While you wait'),
                variant: ButtonVariant.primary,
                autofocus: true,
                onPressed: widget.onWait,
                isTV: widget.isTV,
              ),
            if (!widget.alertsOn && widget.onAlerts != null)
              AppButton(
                key: const Key('end-alerts'),
                label: tr('Alert me'),
                icon: LucideIcons.bell,
                variant: ButtonVariant.secondary,
                autofocus: widget.onWait == null,
                onPressed: widget.onAlerts,
                isTV: widget.isTV,
              ),
            AppButton(
              key: const Key('end-back'),
              label: tr('Back'),
              variant: ButtonVariant.secondary,
              autofocus:
                  widget.onWait == null &&
                  (widget.alertsOn || widget.onAlerts == null),
              onPressed: widget.onBack,
              isTV: widget.isTV,
            ),
          ],
        ),
      ],
    );
  }
}

/// How long until the next episode in its two largest units, to show and to
/// read out: "3d 4h" and "3 days 4 hours".
(String, String) timeLeft(Duration left) {
  final days = left.inDays, hours = left.inHours % 24;
  final minutes = left.inMinutes % 60, seconds = left.inSeconds % 60;
  final units = [
    (days, tr('{n}d', {'n': days}), trn(days, '{n} day', '{n} days')),
    (hours, tr('{n}h', {'n': hours}), trn(hours, '{n} hour', '{n} hours')),
    (
      minutes,
      tr('{n}m', {'n': minutes}),
      trn(minutes, '{n} minute', '{n} minutes'),
    ),
    (
      seconds,
      tr('{n}s', {'n': seconds}),
      trn(seconds, '{n} second', '{n} seconds'),
    ),
  ];
  final from = units.indexWhere((unit) => unit.$1 > 0).clamp(0, 2);
  final two = units.sublist(from, from + 2);
  return (
    [for (final (_, short, _) in two) short].join(' '),
    [for (final (_, _, long) in two) long].join(' '),
  );
}

/// "Thu 2 Dec at 18:00" in the viewer's own time.
String airingLine(DateTime at) {
  final l = at.toLocal();
  return tr('{weekday} {day} at {time}', {
    'weekday': shortDayName(l.weekday),
    'day': shortDayAndMonth(l),
    'time': clockTime(l),
  });
}

/// Nothing to offer: the title, a thin line running out, then back to the
/// page. Stay keeps the screen.
class EndQuietView extends StatefulWidget {
  const EndQuietView({
    super.key,
    required this.title,
    required this.isTV,
    required this.onDone,
  });
  final String title;
  final bool isTV;
  final VoidCallback onDone;
  @override
  State<EndQuietView> createState() => _EndQuietViewState();
}

class _EndQuietViewState extends State<EndQuietView>
    with SingleTickerProviderStateMixin {
  // A wait, not a decoration: it keeps its length with animations off.
  late final run =
      AnimationController(
          vsync: this,
          duration: KageMotion.quietEnd,
          animationBehavior: AnimationBehavior.preserve,
        )
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDone();
        })
        ..forward();
  bool stayed = false;

  @override
  void dispose() {
    run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final s = _pageScale(c.biggest);
      return ColoredBox(
        key: const Key('end-quiet'),
        color: bgDeep,
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 72 * s),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MoltenMark(
                  '完',
                  style: TextStyle(
                    fontFamily: 'NotoSerifJPStamp',
                    fontFamilyFallback: const ['NotoSansJP'],
                    fontWeight: FontWeight.w700,
                    fontSize: 120 * s,
                    height: 1,
                  ),
                  lasting: true,
                ),
                SizedBox(height: 18 * s),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: uiStyle(
                    context,
                    size: math.max(20, 38 * s),
                    weight: FontWeight.w700,
                    color: fgBright,
                    height: 1.15,
                  ),
                ),
                SizedBox(height: 18 * s),
                if (!stayed)
                  AnimatedBuilder(
                    animation: run,
                    builder: (context, _) {
                      final left =
                          (KageMotion.quietEnd.inSeconds * (1 - run.value))
                              .ceil();
                      return Column(
                        children: [
                          SizedBox(
                            width: math.max(160, 280 * s),
                            child: GoldBar(run.value, height: 4),
                          ),
                          SizedBox(height: 12 * s),
                          Text(
                            tr('Back to the page in {left}', {'left': left}),
                            style: _words(context, 20 * s),
                          ),
                        ],
                      );
                    },
                  ),
                SizedBox(height: 26 * s),
                _Buttons(
                  children: [
                    AppButton(
                      key: const Key('end-back'),
                      label: tr('Back'),
                      variant: ButtonVariant.primary,
                      autofocus: true,
                      onPressed: widget.onDone,
                      isTV: widget.isTV,
                    ),
                    if (!stayed)
                      AppButton(
                        key: const Key('end-stay'),
                        label: tr('Stay'),
                        variant: ButtonVariant.secondary,
                        onPressed: () {
                          run.stop();
                          setState(() => stayed = true);
                        },
                        isTV: widget.isTV,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
