import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/lit_windows.dart';
import '../player/openings.dart';
import 'components.dart';
import 'gold.dart';
import '../words/words.dart';

/// Says that a show's opening was left out and why, with a way to hear it
/// after all.
class OpeningNote extends StatelessWidget {
  const OpeningNote({
    super.key,
    required this.known,
    required this.isTV,
    required this.onPlay,
    this.focusNode,
  });
  final KnownOpening known;
  final bool isTV;
  final VoidCallback onPlay;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => PlayerSideNote(
    key: const Key('opening-note'),
    kanji: '歌',
    text: known.heard
        ? tr('Opening skipped, you heard it in episode {episode}', {
            'episode': known.episode,
          })
        : tr('Opening skipped, like in episode {episode}', {
            'episode': known.episode,
          }),
    button: tr('Play it'),
    onPressed: onPlay,
    focusNode: focusNode,
    isTV: isTV,
  );
}

/// What a friend at the window did: they knock, sat down or got up.
class WindowNoteCard extends StatelessWidget {
  const WindowNoteCard({
    super.key,
    required this.note,
    required this.isTV,
    required this.onWave,
    this.focusNode,
  });
  final WindowNote note;
  final bool isTV;
  final VoidCallback onWave;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final knocks = note.news == WindowNews.knock;
    return PlayerSideNote(
      key: const Key('window-note'),
      kanji: '灯',
      text: note.text,
      isTV: isTV,
      button: knocks ? tr('Wave back') : null,
      focusNode: focusNode,
      onPressed: onWave,
    );
  }
}

/// A line at the side of the picture, mostly with one thing to do about it.
class PlayerSideNote extends StatelessWidget {
  const PlayerSideNote({
    super.key,
    required this.kanji,
    required this.text,
    required this.button,
    required this.onPressed,
    required this.isTV,
    this.focusNode,
  });
  final String kanji, text;
  final String? button;
  final VoidCallback onPressed;
  final bool isTV;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 620),
      padding: EdgeInsets.fromLTRB(
        isTV ? 20 : 14,
        8,
        button == null ? (isTV ? 20 : 14) : 8,
        8,
      ),
      decoration: BoxDecoration(
        color: panel90,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(KageRadius.md),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KanjiMark(kanji, size: isTV ? 34 : 26),
          SizedBox(width: isTV ? 18 : 12),
          Flexible(
            child: Text(
              text,
              style: uiStyle(context, weight: FontWeight.w600, color: fgBright),
            ),
          ),
          if (button case final label?) ...[
            SizedBox(width: isTV ? 18 : 12),
            AppButton(
              label: label,
              variant: ButtonVariant.secondary,
              size: isTV ? ButtonSize.md : ButtonSize.sm,
              focusNode: focusNode,
              onPressed: onPressed,
              isTV: isTV,
            ),
          ],
        ],
      ),
    ),
  );
}

/// How fast it runs while the picture or OK is held.
class HeldSpeed extends StatelessWidget {
  const HeldSpeed(this.rate, {super.key, required this.isTV});
  final double rate;
  final bool isTV;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          key: const Key('held-speed'),
          margin: EdgeInsets.only(top: isTV ? 32 : 16),
          padding: EdgeInsets.symmetric(
            horizontal: isTV ? 20 : 16,
            vertical: isTV ? 10 : 7,
          ),
          decoration: BoxDecoration(
            color: panel90,
            borderRadius: BorderRadius.circular(KageRadius.md),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoltenMark(
                '${rate.toStringAsFixed(rate % 1 == 0 ? 0 : 2)}×',
                style: uiStyle(
                  context,
                  size: isTV ? 27 : 22,
                  weight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                tr('while you hold'),
                style: uiStyle(
                  context,
                  weight: FontWeight.w600,
                  color: fgBright,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The second subtitles: small and gold, right over the first ones, which
/// the player draws into the picture itself.
class SecondSubtitleLine extends StatelessWidget {
  const SecondSubtitleLine({
    super.key,
    required this.first,
    required this.second,
    required this.picture,
    required this.size,
    this.lift = 0,
    this.styled = false,
    this.alone = false,
  });

  /// What both say now.
  final String first, second;

  /// The video's own size, which the picture keeps on any screen.
  final Size picture;

  /// The size setting of the first subtitles, for a picture 720 high.
  final int size;

  /// How far the first ones are moved up, as a share of the picture.
  final double lift;

  /// The first ones keep the look of their file, which only they know, so
  /// their size is a usual one.
  final bool styled;

  /// The first ones are off, so the second take their place.
  final bool alone;

  /// The player leaves this much under the first subtitles, and a styled
  /// file usually writes this big, for a picture 720 high.
  static const _under = 34.0, _styledSize = 50.0;

  /// The player counts the room above and below the letters into a size.
  static const _letters = 1 / 1.448;

  /// The lines [first] takes: its own, and more when one is too wide.
  static int rows(String first, double size, double width) {
    var rows = 0;
    for (final line in first.trim().split('\n')) {
      final wide = line.runes.fold(
        0.0,
        (sum, rune) => sum + (rune > 0x2e80 ? 1 : .53),
      );
      rows += math.max(1, (wide * size * _letters / width).ceil());
    }
    return rows.clamp(1, 3);
  }

  @override
  Widget build(BuildContext context) => second.trim().isEmpty
      ? const SizedBox.shrink()
      : LayoutBuilder(
          builder: (context, box) {
            final shown = applyBoxFit(
              BoxFit.contain,
              picture.isEmpty ? const Size(16, 9) : picture,
              box.biggest,
            ).destination;
            final unit = shown.height / 720;
            final firstSize = (styled ? _styledSize : size.toDouble()) * unit;
            final own = math.max(13.0, size * _letters * .72 * unit);
            final under = alone
                ? 0.0
                : rows(first, firstSize, shown.width * .9) * firstSize;
            return Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  0,
                  16,
                  (box.maxHeight - shown.height) / 2 +
                      (styled ? 0 : lift * shown.height) +
                      _under * unit +
                      under +
                      6 * unit,
                ),
                child: Text(
                  second.trim(),
                  key: const Key('second-subtitles'),
                  textAlign: TextAlign.center,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontFamilyFallback: const ['NotoSansJP'],
                    fontSize: own,
                    height: 1.25,
                    fontWeight: FontWeight.w500,
                    color: subtitleGold,
                    shadows: [
                      for (final blur in [1.0, 2.0, 5.0])
                        Shadow(color: bgDeep, blurRadius: blur),
                    ],
                  ),
                ),
              ),
            );
          },
        );
}
