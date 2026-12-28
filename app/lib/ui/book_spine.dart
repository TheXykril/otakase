import 'package:flutter/material.dart';

import 'components.dart';

/// A word down the spine of a book, every letter upright under the last.
class SpineLetters extends StatelessWidget {
  const SpineLetters(this.word, {super.key, required this.step, this._color});
  final String word;

  /// From one letter to the next. The letters are sized by it.
  final double step;
  final Color? _color;
  Color get color => _color ?? fgBright;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final letter in word.toUpperCase().characters)
          SizedBox(
            height: step,
            child: Center(
              child: Text(
                letter,
                textScaler: TextScaler.noScaling,
                // Every letter here is about as wide as the next, so none
                // looks thin in the column.
                style: TextStyle(
                  fontFamily: 'RedHatMono',
                  fontFamilyFallback: const ['Inter', 'NotoSansJP'],
                  fontWeight: FontWeight.w700,
                  fontSize: step / 1.22,
                  height: 1,
                  color: color,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The spine at the start of a shelf: a kanji or number over the name of what
/// stands behind it. Everything on it is sized by its height.
class BookSpine extends StatelessWidget {
  const BookSpine({
    super.key,
    required this.kanji,
    required this.name,
    required this.letters,
    required this.height,
    this.menu = false,
    this.current = true,
    this.open = false,
  });
  final String kanji, name;

  /// The longest name of all the spines alike sets the size of the letters.
  final int letters;
  final double height;

  /// The one you are in reads brighter than the others.
  final bool current;

  /// Whether pressing it opens a menu, and whether that is open.
  final bool menu, open;

  static double widthOf(double height) => height * .225;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.only(top: height * .03, bottom: height * .015),
    decoration: BoxDecoration(
      color: open ? selectedPanel : panel,
      border: Border.all(color: open ? lineStrong : line),
      borderRadius: BorderRadius.circular(KageRadius.poster),
    ),
    child: Column(
      children: [
        MediaQuery.withNoTextScaling(
          child: KanjiMark(kanji, size: height * .115),
        ),
        SizedBox(height: height * .03),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => Align(
              alignment: Alignment.topCenter,
              child: SpineLetters(
                name,
                step: box.maxHeight / letters,
                color: current ? fgBright : muted,
              ),
            ),
          ),
        ),
        SizedBox(height: height * .02),
        if (menu)
          Icon(
            LucideIcons.chevronDown,
            size: height * .07,
            color: open ? context.accentText : muted,
          ),
      ],
    ),
  );
}

/// Where the widget with [key] stands on the screen.
Rect placeOf(BuildContext context, GlobalKey key) {
  final overlay = Overlay.of(context).context.findRenderObject()!;
  final box = key.currentContext!.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
}

/// Opens a menu right of the spine that stands at [from].
Future<T?> openSpineMenu<T>(
  BuildContext context,
  List<PopupMenuEntry<T>> items, {
  required Rect from,
  required double gap,
  required double width,
}) {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final left = from.right + gap;
  return showMenu<T>(
    context: context,
    requestFocus: true,
    color: panel,
    constraints: BoxConstraints.tightFor(width: width),
    position: RelativeRect.fromLTRB(
      left,
      from.top,
      overlay.size.width - left - width,
      0,
    ),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: lineStrong),
      borderRadius: BorderRadius.circular(KageRadius.menu),
    ),
    items: items,
  );
}

/// One row of that menu.
class SpineMenuRow extends StatefulWidget {
  const SpineMenuRow({
    super.key,
    required this.name,
    this.kanji,
    this.icon,
    this.count,
    this.selected = false,
  });
  final String name;

  /// What it starts with: the kanji of a spine, or an icon for the rest.
  final String? kanji;
  final IconData? icon;
  final int? count;
  final bool selected;
  @override
  State<SpineMenuRow> createState() => _SpineMenuRowState();
}

class _SpineMenuRowState extends State<SpineMenuRow> {
  @override
  void initState() {
    super.initState();
    if (!widget.selected) return;
    // The remote starts on the one you are in.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Focus.of(context).requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 40),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: widget.selected ? selectedPanel : null,
      borderRadius: BorderRadius.circular(KageRadius.md),
    ),
    child: Row(
      children: [
        if (widget.kanji case final kanji?)
          KanjiMark(
            kanji,
            size: 24,
            color: widget.selected ? context.accent : muted,
          )
        else
          Icon(widget.icon, size: 24, color: muted),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            widget.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: uiStyle(
              context,
              weight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              color: widget.selected ? fgBright : fg,
            ),
          ),
        ),
        if (widget.count case final count?) ...[
          const SizedBox(width: 8),
          Text(
            '$count',
            style: mono.copyWith(
              fontSize: uiStyle(context, size: 15).fontSize,
              color: muted,
            ),
          ),
        ],
      ],
    ),
  );
}
