// A friend's code: one kanji and four digits, how it is shown and typed.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart' show errorMessage;
import '../data/app_log.dart';
import '../data/lit_windows.dart';
import '../data/profiles.dart' show profileMarks;
import 'components.dart';
import 'gold.dart';
import 'profiles_page.dart' show ProfileKanji;
import '../words/words.dart';

/// Sends [code] and says what came of it.
Future<String> sendCode(LitWindows windows, String code) async {
  final before = {...?windows.street?.friends.map((f) => f.id)};
  await windows.ask(code);
  final now = windows.street!.friends.where((f) => !before.contains(f.id));
  return now.isEmpty
      ? tr('Asked. Their window comes to your street once they say yes.')
      : tr('{name} is on your street now.', {'name': now.first.name});
}

/// The code in moving gold.
class FriendCodeMark extends StatelessWidget {
  const FriendCodeMark(this.code, {super.key, required this.size});
  final String code;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (code.isNotEmpty) ...[
        MoltenMark(
          code[0],
          style: TextStyle(
            fontFamily: 'NotoSerifJPMarks',
            fontWeight: FontWeight.w900,
            fontSize: size * 1.1,
            height: 1,
          ),
        ),
        SizedBox(width: size * .55),
        MoltenMark(
          code.substring(1),
          style: display.copyWith(
            fontSize: size,
            height: 1,
            letterSpacing: size * .1,
          ),
        ),
      ],
    ],
  );
}

/// Types a friend's code: its kanji is picked, then its digits. Closes with
/// what to tell the person.
class FriendCodeDialog extends StatefulWidget {
  const FriendCodeDialog({
    super.key,
    required this.windows,
    required this.isTV,
  });
  final LitWindows windows;
  final bool isTV;

  @override
  State<FriendCodeDialog> createState() => _FriendCodeDialogState();
}

class _FriendCodeDialogState extends State<FriendCodeDialog> {
  String mark = '', digits = '';
  String? problem;
  bool busy = false;

  void pick(String kanji) => setState(() {
    mark = kanji;
    problem = null;
  });

  void add(int digit) {
    if (busy || digits.length == 4) return;
    setState(() {
      digits += '$digit';
      problem = null;
    });
    if (digits.length == 4) unawaited(send());
  }

  void back() {
    if (busy) return;
    setState(() {
      if (digits.isEmpty) {
        mark = '';
      } else {
        digits = digits.substring(0, digits.length - 1);
      }
      problem = null;
    });
  }

  Future<void> send() async {
    setState(() => busy = true);
    try {
      final said = await sendCode(widget.windows, '$mark$digits');
      if (mounted) Navigator.pop(context, said);
    } catch (e) {
      logCaught('lit_windows', e);
      if (!mounted) return;
      setState(() {
        busy = false;
        digits = '';
        problem = errorMessage(e);
      });
    }
  }

  KeyEventResult key(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent || mark.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      back();
      return KeyEventResult.handled;
    }
    final digit = int.tryParse(event.character ?? '');
    if (digit == null) return KeyEventResult.ignored;
    add(digit);
    return KeyEventResult.handled;
  }

  Widget slot(Widget? child, {required bool next}) => Container(
    width: 46,
    height: 56,
    margin: const EdgeInsets.symmetric(horizontal: 4),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: bgDeep,
      border: Border.all(
        color: next ? StreetColors.light : line,
        width: next ? 2 : 1,
      ),
      borderRadius: BorderRadius.circular(KageRadius.thumb),
    ),
    child: child,
  );

  Widget slots() => Semantics(
    liveRegion: true,
    label: mark.isEmpty
        ? tr('Nothing typed yet')
        : tr('Typed: {kanji} {digits}', {
            'kanji': tr(profileMarks[mark] ?? ''),
            'digits': digits.split('').join(' '),
          }),
    child: ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            slot(
              mark.isEmpty
                  ? null
                  : ProfileKanji(mark, size: 32, color: context.accent),
              next: mark.isEmpty,
            ),
            const SizedBox(width: 10),
            for (var i = 0; i < 4; i++)
              slot(
                i < digits.length
                    ? Text(
                        digits[i],
                        textScaler: TextScaler.noScaling,
                        style: display.copyWith(fontSize: 28, height: 1),
                      )
                    : null,
                next: mark.isNotEmpty && i == digits.length,
              ),
          ],
        ),
      ),
    ),
  );

  Widget cell({
    required Key key,
    required String label,
    required VoidCallback onPressed,
    required Widget child,
    bool autofocus = false,
  }) => FocusBox(
    key: key,
    isTV: widget.isTV,
    autofocus: autofocus && widget.isTV,
    radius: KageRadius.thumb,
    frameGap: 3,
    semanticLabel: label,
    onPressed: onPressed,
    child: ExcludeSemantics(
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: panelRaised,
          borderRadius: BorderRadius.circular(KageRadius.thumb),
        ),
        child: child,
      ),
    ),
  );

  Widget grid(int columns, List<Widget> cells) => Column(
    children: [
      for (var i = 0; i < cells.length; i += columns)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var n = i; n < i + columns; n++)
              Expanded(
                child: n < cells.length ? cells[n] : const SizedBox.shrink(),
              ),
          ],
        ),
    ],
  );

  Widget marks(int columns) => grid(columns, [
    for (final (i, MapEntry(key: kanji, value: name))
        in profileMarks.entries.indexed)
      cell(
        key: ValueKey('mark-$kanji'),
        label: tr(name),
        autofocus: i == 0,
        onPressed: () => pick(kanji),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ProfileKanji(kanji, size: 28, color: fgBright),
            const SizedBox(height: 6),
            // Everyone finds it by its name, also without Japanese.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                tr(name).split(' ').first,
                maxLines: 1,
                style: roleStyle(context, TextRole.meta),
              ),
            ),
          ],
        ),
      ),
  ]);

  Widget numbers() => grid(3, [
    for (final digit in const [1, 2, 3, 4, 5, 6, 7, 8, 9])
      _number(digit, first: digit == 1),
    const SizedBox.shrink(),
    _number(0),
    cell(
      key: const Key('digit-back'),
      label: tr('Delete'),
      onPressed: back,
      child: const Icon(LucideIcons.delete, color: fgBright),
    ),
  ]);

  Widget _number(int digit, {bool first = false}) => cell(
    key: ValueKey('digit-$digit'),
    label: '$digit',
    autofocus: first,
    onPressed: () => add(digit),
    child: Text(
      '$digit',
      style: roleStyle(context, TextRole.title, color: fgBright),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: key,
      child: AlertDialog(
        title: Text(tr('Type a friend’s code')),
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        content: SizedBox(
          width: wide ? 620 : 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              slots(),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  problem ??
                      (busy
                          ? tr('Asking')
                          : mark.isEmpty
                          ? tr('First its kanji')
                          : tr('Then its four digits')),
                  textAlign: TextAlign.center,
                  style: roleStyle(
                    context,
                    TextRole.body,
                    color: problem == null ? muted : warn,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (mark.isEmpty)
                KeyedSubtree(
                  key: const ValueKey('marks'),
                  child: marks(wide ? 8 : 4),
                )
              else
                Center(
                  key: const ValueKey('numbers'),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: numbers(),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Close')),
          ),
        ],
      ),
    );
  }
}
