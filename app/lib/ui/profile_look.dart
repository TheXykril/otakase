import 'package:flutter/material.dart';

import '../data/profiles.dart';
import 'components.dart';
import 'profiles_page.dart';
import '../words/words.dart';

/// The colour and the kanji of a profile's book, to pick from.
class ProfileLook extends StatelessWidget {
  const ProfileLook({
    super.key,
    required this.color,
    required this.mark,
    required this.onColor,
    required this.onMark,
    required this.isTV,
    this.picture = '',
    this.pictured = false,
    this.onPicture,
    this.note,
    this.alignment = WrapAlignment.start,
  });
  final int color;
  final String mark;
  final ValueChanged<int> onColor;
  final ValueChanged<String> onMark;
  final bool isTV;

  /// The picture of the profile's account, offered before the kanji, and
  /// whether it is the one shown.
  final String picture;
  final bool pictured;
  final VoidCallback? onPicture;

  /// Said over the kanji instead of what the picked one means.
  final String? note;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) {
    final offered = picture.isNotEmpty;
    final kanjiChosen = !(offered && pictured);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignment == WrapAlignment.center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          alignment: alignment,
          children: [
            for (final (i, value) in profileColors.indexed)
              FocusBox(
                isTV: isTV,
                onPressed: () => onColor(value),
                radius: KageRadius.full,
                selected: color == value,
                semanticLabel: tr('Profile colour {number}', {'number': i + 1}),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(value),
                    border: Border.all(
                      color: color == value ? fgBright : Colors.transparent,
                      width: 3,
                    ),
                  ),
                  child: color == value
                      ? const Icon(LucideIcons.check, color: bgDeep)
                      : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          note ??
              (kanjiChosen
                  ? tr('Kanji: {word}', {'word': tr(profileMarks[mark] ?? '')})
                  : tr('Your account picture')),
          textAlign: alignment == WrapAlignment.center
              ? TextAlign.center
              : TextAlign.start,
          style: uiStyle(context, color: muted),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: alignment,
          children: [
            if (offered)
              _tile(
                key: const Key('account-picture'),
                label: tr('Your account picture'),
                chosen: pictured,
                onPressed: onPicture,
                child: Container(
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(KageRadius.tag),
                    border: Border.all(
                      width: 3,
                      color: pictured ? Color(color) : Colors.transparent,
                    ),
                  ),
                  child: CoverImage(picture, width: 48, height: 48),
                ),
              ),
            for (final MapEntry(key: kanji, value: meaning)
                in profileMarks.entries)
              _tile(
                key: ValueKey('mark-$kanji'),
                label: tr(meaning),
                chosen: kanjiChosen && kanji == mark,
                onPressed: () => onMark(kanji),
                child: Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  color: kanjiChosen && kanji == mark
                      ? Color(color)
                      : panelRaised,
                  child: ProfileKanji(
                    kanji,
                    size: 28,
                    color: kanjiChosen && kanji == mark ? bgDeep : fg,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _tile({
    required Key key,
    required String label,
    required bool chosen,
    required VoidCallback? onPressed,
    required Widget child,
  }) => FocusBox(
    key: key,
    isTV: isTV,
    radius: KageRadius.tag,
    frameGap: 1,
    onPressed: onPressed,
    selected: chosen,
    semanticLabel: label,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(KageRadius.tag),
      child: child,
    ),
  );
}
