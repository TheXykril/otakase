import 'package:flutter/material.dart';

import '../words/words.dart';
import 'components.dart';
import 'first_start_sign_in.dart';
import 'language_flag.dart';

/// The very first page: which language to go on in. Each stands under its
/// own name and flag, the one the device speaks first.
class LanguageStep extends StatelessWidget {
  const LanguageStep({
    super.key,
    required this.languages,
    required this.saying,
    required this.isTV,
    required this.first,
    required this.onFocused,
    required this.onPicked,
  });
  final List<AppLanguage> languages;

  /// The one the page speaks right now.
  final AppLanguage saying;
  final bool isTV;
  final FocusNode first;
  final ValueChanged<AppLanguage> onFocused, onPicked;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: isTV ? 520 : double.infinity),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final language in languages)
          LogoButton(
            key: ValueKey('setup-language-${language.code}'),
            logo: LanguageFlag(language),
            label: language.title,
            fill: language == languages.first ? context.accent : panelRaised,
            ink: language == languages.first ? bgDeep : fg,
            border: language == languages.first ? null : line,
            isTV: isTV,
            focusNode: language == languages.first ? first : null,
            onFocused: () => onFocused(language),
            onPressed: () => onPicked(language),
          ),
        const SizedBox(height: KageSpace.s2),
        SaidAnew(
          language: saying,
          child: Text(
            saying.say('You can change it later in Settings.'),
            style: roleStyle(context, TextRole.meta),
          ),
        ),
      ],
    ),
  );
}

/// Fades to the same words in another [language].
class SaidAnew extends StatelessWidget {
  const SaidAnew({super.key, required this.language, required this.child});
  final AppLanguage language;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: KageMotion.slow,
    layoutBuilder: (now, before) =>
        Stack(alignment: Alignment.topLeft, children: [...before, ?now]),
    child: KeyedSubtree(key: ValueKey(language), child: child),
  );
}
