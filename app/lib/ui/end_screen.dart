import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/trakt.dart' show MediaTitle;
import 'components.dart';
import 'gold.dart';

/// What the player shows once a film, a show's last episode or the newest
/// episode out has been watched.
enum EndStage {
  /// 完 lands on the picture: the show or film is complete.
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
  });
  final Anime card;

  /// The film or show behind [card], for a pick that is no anime.
  final MediaTitle? title;

  /// What a phone remote needs to list this pick and open it there.
  Json get remote => {
    'name': card.title,
    'note': note,
    'cover': card.coverLarge.isNotEmpty ? card.coverLarge : card.cover,
    if (title case final t?) 'title': t.remote else 'anilist_id': card.id,
  };

  /// Why it is offered: Sequel, Similar.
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
  });
  final String title;

  /// The newest episode out was watched; more are coming.
  final bool caughtUp;

  /// The line above the title, such as "Series complete · 24 / 24".
  final String kicker;

  /// Where the finish was recorded, such as "Marked completed on AniList".
  final String tracker;

  /// A wide picture for the background, and the cover, or ''.
  final String art, cover;
  final List<EndPick> picks;

  /// When the next episode airs, when known.
  final DateTime? nextAt;
  final int nextEpisode, aired, total;

  /// The big number of the stats, and the rest.
  final EndStat? hero;
  final List<EndStat> stats;

  /// Whether a score can be given here.
  final bool canScore;

  bool get hasStats => hero != null || stats.isNotEmpty;
}

/// Text sizes scale with the screen, so one layout fits a phone held
/// sideways, a computer and a TV.
double _scale(BoxConstraints c) =>
    (math.min(c.maxWidth / 1280, c.maxHeight / 720)).clamp(.5, 1.6);

TextStyle _kicker(BuildContext context, double s) => mono.copyWith(
  fontSize: math.max(12, 13 * s),
  letterSpacing: 2,
  color: context.accentText,
);

TextStyle _label(BuildContext context, double s) =>
    mono.copyWith(fontSize: math.max(11, 12 * s), letterSpacing: 1.6);

TextStyle _heading(BuildContext context, double s, double size) => uiStyle(
  context,
  size: size * s,
  weight: FontWeight.w700,
  color: fgBright,
  height: 1.15,
);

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

/// Over the last frame gold mends the cover and 完 lands on it: the show or
/// film is complete.
class EndStamp extends StatefulWidget {
  const EndStamp({super.key, required this.info});
  final EndingInfo info;
  @override
  State<EndStamp> createState() => _EndStampState();
}

class _EndStampState extends State<EndStamp>
    with SingleTickerProviderStateMixin {
  late final land = AnimationController(vsync: this, duration: KageMotion.stamp)
    ..forward();

  @override
  void dispose() {
    land.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final s = _scale(c);
      final cover = widget.info.cover, tall = 420 * s;
      final box = (cover.isEmpty ? 260 : 170) * s;
      return Stack(
        key: const Key('end-stamp'),
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: bg60),
          Positioned(
            left: 80 * s,
            top: 0,
            bottom: 0,
            width: c.maxWidth * .5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.info.kicker.isNotEmpty)
                  Text(
                    widget.info.kicker.toUpperCase(),
                    style: _kicker(context, s),
                  ),
                SizedBox(height: 10 * s),
                Text(
                  widget.info.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _heading(context, s, 50),
                ),
                if (widget.info.tracker.isNotEmpty) ...[
                  SizedBox(height: 10 * s),
                  Text(
                    widget.info.tracker,
                    style: uiStyle(context, size: 18 * s, color: muted),
                  ),
                ],
              ],
            ),
          ),
          if (cover.isNotEmpty)
            Positioned(
              right: c.maxWidth * .12,
              top: (c.maxHeight - tall) / 2,
              child: ExcludeSemantics(
                child: MendedCover(
                  cover,
                  height: tall,
                  mend: land.drive(CurveTween(curve: const Interval(0, .75))),
                ),
              ),
            ),
          Positioned(
            // On the corner of the cover, or alone in its place.
            right:
                c.maxWidth * .12 + (cover.isEmpty ? 0 : tall * 2 / 3 - box / 2),
            top: cover.isEmpty
                ? (c.maxHeight - box) / 2
                : (c.maxHeight + tall) / 2 - box * .8,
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
              child: Container(
                width: box,
                height: box,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bgDeep90,
                  border: Border.all(color: sealGold, width: box * .035),
                  borderRadius: BorderRadius.circular(KageRadius.stamp * s),
                ),
                child: Text(
                  '完',
                  style: TextStyle(
                    fontFamily: 'NotoSerifJPStamp',
                    fontFamilyFallback: const ['NotoSansJP'],
                    fontWeight: FontWeight.w700,
                    fontSize: box * .72,
                    height: 1,
                    color: sealGold,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The score from 1 to 10, one press each.
class EndScoreRow extends StatelessWidget {
  const EndScoreRow({
    super.key,
    required this.score,
    required this.onScore,
    required this.isTV,
    this.scale = 1,
  });
  final int score;
  final ValueChanged<int> onScore;
  final bool isTV;
  final double scale;
  @override
  Widget build(BuildContext context) {
    // With its frame, 48 across on a phone.
    final size = math.max(isTV ? 44.0 : 34.0, 38 * scale);
    return Wrap(
      spacing: 6 * scale,
      runSpacing: 6 * scale,
      children: [
        for (var i = 1; i <= 10; i++)
          FocusBox(
            selected: i == score,
            semanticLabel: 'Score $i of 10',
            key: Key('end-score-$i'),
            isTV: isTV,
            radius: KageRadius.button,
            onPressed: () => onScore(i),
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: i <= score ? context.accent : panel,
                border: Border.all(color: i <= score ? context.accent : line),
                borderRadius: BorderRadius.circular(KageRadius.button),
              ),
              child: Text(
                '$i',
                style: mono.copyWith(
                  fontSize: math.max(12, 14 * scale),
                  color: i <= score ? fgBright : muted,
                ),
              ),
            ),
          ),
      ],
    );
  }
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

/// A line in place of the score buttons, such as "Rate it on your phone".
class EndScoreNote extends StatelessWidget {
  const EndScoreNote(this.text, {super.key, this.scale = 1});
  final String text;
  final double scale;
  @override
  Widget build(BuildContext context) => Row(
    key: const Key('end-score-note'),
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(LucideIcons.smartphone, size: 18 * scale, color: context.accent),
      SizedBox(width: 8 * scale),
      Flexible(
        child: Text(
          text,
          style: uiStyle(
            context,
            size: math.max(13, 15 * scale),
            weight: FontWeight.w600,
            color: fgBright,
          ),
        ),
      ),
    ],
  );
}

/// The stats as tiles: the big number in Shu, the rest beside it.
class EndStatsGrid extends StatelessWidget {
  const EndStatsGrid({
    super.key,
    required this.info,
    required this.scale,
    this.compact = false,
  });
  final EndingInfo info;
  final double scale;

  /// Smaller, beside the credits.
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final s = scale * (compact ? (scale > .8 ? .72 : .9) : 1);
    Widget tile(EndStat stat) => Container(
      constraints: BoxConstraints(minWidth: 150 * s),
      padding: EdgeInsets.all(18 * s),
      decoration: BoxDecoration(
        color: panel,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(KageRadius.tile),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(stat.label.toUpperCase(), style: _label(context, s)),
          SizedBox(height: 4 * s),
          Text(
            stat.value,
            style: display.copyWith(fontSize: 40 * s, color: fgBright),
          ),
          if (stat.note.isNotEmpty)
            Text(
              stat.note,
              style: uiStyle(context, size: 14 * s, color: muted),
            ),
        ],
      ),
    );
    final hero = info.hero;
    return Wrap(
      spacing: 14 * s,
      runSpacing: 14 * s,
      crossAxisAlignment: WrapCrossAlignment.start,
      children: [
        if (hero != null)
          Container(
            key: const Key('end-stats-hero'),
            constraints: BoxConstraints(minWidth: 220 * s),
            padding: EdgeInsets.all(24 * s),
            decoration: BoxDecoration(
              color: context.accent,
              borderRadius: BorderRadius.circular(KageRadius.tile),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hero.label.toUpperCase(),
                  style: _label(context, s).copyWith(color: fgBright),
                ),
                SizedBox(height: 8 * s),
                Text(
                  hero.value,
                  style: display.copyWith(
                    fontSize: 76 * s,
                    height: 1,
                    color: fgBright,
                  ),
                ),
                if (hero.note.isNotEmpty) ...[
                  SizedBox(height: 10 * s),
                  Text(
                    hero.note,
                    style: uiStyle(context, size: 15 * s, color: fgBright),
                  ),
                ],
              ],
            ),
          ),
        for (final stat in info.stats) tile(stat),
      ],
    );
  }
}

/// A row of buttons the remote moves along.
class _Buttons extends StatelessWidget {
  const _Buttons({required this.isTV, required this.children});
  final bool isTV;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => RemoteButtonRow(
    isTV: isTV,
    child: Wrap(spacing: 12, runSpacing: 12, children: children),
  );
}

/// Beside the credits of a finale: the stats, the score, and a way past
/// the credits. The picture itself sits in [creditsPicture].
class EndCreditsPanel extends StatelessWidget {
  const EndCreditsPanel({
    super.key,
    required this.info,
    required this.isTV,
    required this.score,
    required this.onScore,
    this.scoreNote,
    this.scoreShown = true,
    required this.onSkip,
    required this.onFullScreen,
  });
  final EndingInfo info;
  final bool isTV;
  final int score;
  final ValueChanged<int> onScore;

  /// Said in place of the score buttons, such as while a phone remote
  /// asks for the score.
  final String? scoreNote;

  /// False leaves the score out, once a phone skipped it.
  final bool scoreShown;
  final VoidCallback onSkip, onFullScreen;

  /// Where the picture goes while the credits play: the top left.
  static Rect creditsPicture(Size size) {
    final s = (math.min(size.width / 1280, size.height / 720)).clamp(.5, 1.6);
    final width = size.width * .44;
    return Rect.fromLTWH(48 * s, 56 * s, width, width * 9 / 16);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final s = _scale(c);
      final picture = creditsPicture(c.biggest);
      return Stack(
        key: const Key('end-credits'),
        fit: StackFit.expand,
        children: [
          Positioned(
            left: picture.left,
            top: picture.bottom + 22 * s,
            width: picture.width,
            bottom: 16,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (info.kicker.isEmpty ? 'Finished' : info.kicker)
                        .toUpperCase(),
                    style: _kicker(context, s),
                  ),
                  SizedBox(height: 6 * s),
                  Text(
                    info.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _heading(context, s, 34),
                  ),
                  SizedBox(height: 18 * s),
                  _Buttons(
                    isTV: isTV,
                    children: [
                      AppButton(
                        key: const Key('end-skip-credits'),
                        label: 'Skip credits',
                        icon: LucideIcons.chevronsRight,
                        variant: ButtonVariant.primary,
                        autofocus: true,
                        onPressed: onSkip,
                        isTV: isTV,
                      ),
                      AppButton(
                        label: 'Full screen',
                        icon: LucideIcons.maximize,
                        variant: ButtonVariant.secondary,
                        onPressed: onFullScreen,
                        isTV: isTV,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: picture.right + 40 * s,
            right: 40 * s,
            top: picture.top,
            bottom: 16,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('YOUR STATS', style: _label(context, s)),
                  SizedBox(height: 12 * s),
                  EndStatsGrid(info: info, scale: s, compact: true),
                  if (info.canScore && scoreShown) ...[
                    SizedBox(height: 20 * s),
                    Text('YOUR SCORE', style: _label(context, s)),
                    SizedBox(height: 8 * s),
                    if (scoreNote case final note?)
                      EndScoreNote(note, scale: s)
                    else
                      EndScoreRow(
                        score: score,
                        onScore: onScore,
                        isTV: isTV,
                        scale: s,
                      ),
                  ],
                ],
              ),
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
    required this.onScore,
    this.scoreNote,
    this.scoreShown = true,
    required this.onNext,
    required this.onBack,
  });
  final EndingInfo info;
  final bool isTV;
  final int score;
  final ValueChanged<int> onScore;

  /// Said in place of the score buttons, such as while a phone remote
  /// asks for the score.
  final String? scoreNote;

  /// False leaves the score out, once a phone skipped it.
  final bool scoreShown;

  /// On to what to watch next, or null when there is nothing to offer.
  final VoidCallback? onNext;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final s = _scale(c);
      return Stack(
        key: const Key('end-stats'),
        fit: StackFit.expand,
        children: [
          EndBackdrop(art: info.art, shade: .86),
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(64 * s, 56 * s, 64 * s, 32 * s),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${info.title} · your stats'.toUpperCase(),
                  style: _kicker(context, s),
                ),
                SizedBox(height: 18 * s),
                EndStatsGrid(info: info, scale: s),
                if (info.canScore && scoreShown) ...[
                  SizedBox(height: 26 * s),
                  Text('YOUR SCORE', style: _label(context, s)),
                  SizedBox(height: 8 * s),
                  if (scoreNote case final note?)
                    EndScoreNote(note, scale: s)
                  else
                    EndScoreRow(
                      score: score,
                      onScore: onScore,
                      isTV: isTV,
                      scale: s,
                    ),
                ],
                SizedBox(height: 30 * s),
                _Buttons(
                  isTV: isTV,
                  children: [
                    if (onNext != null)
                      AppButton(
                        key: const Key('end-where-next'),
                        label: 'Where to next',
                        trailingIcon: LucideIcons.arrowRight,
                        variant: ButtonVariant.primary,
                        autofocus: true,
                        onPressed: onNext,
                        isTV: isTV,
                      ),
                    AppButton(
                      key: const Key('end-back'),
                      label: 'Back',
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
            ),
          ),
        ],
      );
    },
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
      final s = _scale(c);
      final picks = info.picks;
      final first = picks.isNotEmpty && picks.first.note == 'Sequel';
      return Stack(
        key: const Key('end-picks'),
        fit: StackFit.expand,
        children: [
          EndBackdrop(art: info.art),
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(64 * s, 52 * s, 0, 24 * s),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(right: 64 * s),
                  child: Wrap(
                    spacing: 24,
                    runSpacing: 16,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${info.caughtUp ? 'Caught up' : 'Finished'} · ${info.title}'
                                .toUpperCase(),
                            style: _kicker(context, s),
                          ),
                          SizedBox(height: 8 * s),
                          Text(heading, style: _heading(context, s, 42)),
                        ],
                      ),
                      _Buttons(
                        isTV: isTV,
                        children: [
                          if (onAgain != null)
                            AppButton(
                              label: 'Watch again',
                              icon: LucideIcons.rotateCcw,
                              variant: ButtonVariant.secondary,
                              onPressed: onAgain,
                              isTV: isTV,
                            ),
                          AppButton(
                            key: const Key('end-back'),
                            label: 'Back',
                            variant: ButtonVariant.secondary,
                            onPressed: onBack,
                            isTV: isTV,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 30 * s),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.only(right: 64 * s, top: 8, bottom: 8),
                  clipBehavior: Clip.none,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < picks.length; i++)
                        Padding(
                          padding: EdgeInsets.only(right: 20 * s),
                          child: PosterCard(
                            key: Key('end-pick-$i'),
                            anime: picks[i].card,
                            caption: picks[i].note,
                            onOpen: picks[i].open,
                            isTV: isTV,
                            autofocus: i == 0,
                            width: i == 0 && first
                                ? math.max(150, 230 * s)
                                : math.max(112, 160 * s),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final s = _scale(c);
      final info = widget.info;
      final at = info.nextAt;
      final left = at?.difference(widget.now());
      Widget box(String value, String unit, {bool accent = false}) => Container(
        padding: EdgeInsets.symmetric(horizontal: 20 * s, vertical: 12 * s),
        decoration: BoxDecoration(
          color: panel,
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(KageRadius.tile),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: display.copyWith(
                fontSize: 50 * s,
                color: accent ? context.accent : fgBright,
              ),
            ),
            Text(unit.toUpperCase(), style: _label(context, s)),
          ],
        ),
      );
      String two(int v) => v.toString().padLeft(2, '0');
      return Stack(
        key: const Key('end-caught-up'),
        fit: StackFit.expand,
        children: [
          EndBackdrop(art: info.art, shade: .8),
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(80 * s, 70 * s, 80 * s, 32 * s),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (info.total > 0
                          ? 'Caught up · ${info.aired} / ${info.total} out'
                          : 'Caught up')
                      .toUpperCase(),
                  style: _kicker(context, s),
                ),
                SizedBox(height: 10 * s),
                Text(info.title, style: _heading(context, s, 46)),
                SizedBox(height: 28 * s),
                if (left != null && !left.isNegative) ...[
                  Text(
                    'EPISODE ${info.nextEpisode} IN',
                    style: _label(context, s),
                  ),
                  SizedBox(height: 10 * s),
                  Wrap(
                    spacing: 12 * s,
                    runSpacing: 12 * s,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      box(two(left.inDays), 'days'),
                      box(two(left.inHours % 24), 'hrs'),
                      box(two(left.inMinutes % 60), 'min'),
                      box(two(left.inSeconds % 60), 'sec', accent: true),
                      Text(
                        airingLine(at!),
                        style: uiStyle(context, size: 18 * s, color: muted),
                      ),
                    ],
                  ),
                ] else
                  Text(
                    left == null
                        ? 'The next episode has no date yet.'
                        : 'Episode ${info.nextEpisode} should be out now.',
                    style: uiStyle(context, size: 20 * s, color: muted),
                  ),
                SizedBox(height: 18 * s),
                if (widget.alertsOn)
                  Text(
                    'You will get an alert when it is out.',
                    style: uiStyle(context, size: 16 * s, color: muted),
                  ),
                SizedBox(height: 22 * s),
                _Buttons(
                  isTV: widget.isTV,
                  children: [
                    if (widget.onWait != null)
                      AppButton(
                        key: const Key('end-wait'),
                        label: 'While you wait',
                        trailingIcon: LucideIcons.arrowRight,
                        variant: ButtonVariant.primary,
                        autofocus: true,
                        onPressed: widget.onWait,
                        isTV: widget.isTV,
                      ),
                    if (!widget.alertsOn && widget.onAlerts != null)
                      AppButton(
                        key: const Key('end-alerts'),
                        label: 'Alert me',
                        icon: LucideIcons.bell,
                        variant: ButtonVariant.secondary,
                        autofocus: widget.onWait == null,
                        onPressed: widget.onAlerts,
                        isTV: widget.isTV,
                      ),
                    AppButton(
                      key: const Key('end-back'),
                      label: 'Back',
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
            ),
          ),
        ],
      );
    },
  );
}

/// "Thu 2 Dec · 18:00" in the viewer's own time.
String airingLine(DateTime at) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final l = at.toLocal();
  return '${days[l.weekday - 1]} ${l.day} ${months[l.month - 1]} · '
      '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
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
      final s = _scale(c);
      return ColoredBox(
        key: const Key('end-quiet'),
        color: bgDeep,
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: uiStyle(
                    context,
                    size: 30 * s,
                    weight: FontWeight.w600,
                    color: fgBright,
                  ),
                ),
                SizedBox(height: 10 * s),
                Text('FINISHED', style: _label(context, s)),
                SizedBox(height: 22 * s),
                if (!stayed)
                  AnimatedBuilder(
                    animation: run,
                    builder: (context, _) => Column(
                      children: [
                        Container(
                          width: 200 * s,
                          height: 3,
                          color: line,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: run.value,
                            child: Container(color: context.accent),
                          ),
                        ),
                        SizedBox(height: 10 * s),
                        Text(
                          'BACK TO THE PAGE IN ${(KageMotion.quietEnd.inSeconds * (1 - run.value)).ceil()}',
                          style: _label(context, s),
                        ),
                      ],
                    ),
                  ),
                SizedBox(height: 34 * s),
                _Buttons(
                  isTV: widget.isTV,
                  children: [
                    AppButton(
                      key: const Key('end-back'),
                      label: 'Back',
                      variant: ButtonVariant.primary,
                      autofocus: true,
                      onPressed: widget.onDone,
                      isTV: widget.isTV,
                    ),
                    if (!stayed)
                      AppButton(
                        key: const Key('end-stay'),
                        label: 'Stay',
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
