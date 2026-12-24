import 'package:flutter/material.dart';

import 'components.dart';

/// The edge of a [PaperNote] its pointer sits on.
enum NoteSide { top, bottom, right }

/// A paper note that points at something: a red kanji, what the thing is
/// called and what it does, and [footer] with what can be pressed.
class PaperNote extends StatelessWidget {
  const PaperNote({
    super.key,
    required this.kanji,
    required this.title,
    required this.text,
    required this.footer,
    this.side,
    this.pointer,
  });
  final String kanji, title, text;
  final Widget footer;

  /// The edge with the pointer, and how far along it: in the middle unless
  /// given. No pointer without a side.
  final NoteSide? side;
  final double? pointer;

  /// How far the pointer reaches out of the paper.
  static const reach = 14.0;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    final edge = wide ? 26.0 : 20.0;
    return CustomPaint(
      painter: _Paper(side, pointer),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          edge,
          edge + (side == NoteSide.top ? reach : 0),
          edge + (side == NoteSide.right ? reach : 0),
          edge + (side == NoteSide.bottom ? reach : 0),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KanjiMark(kanji, size: wide ? 56 : 40, color: sealRed),
                  SizedBox(width: wide ? 20 : 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Heading(
                          child: Text(
                            title,
                            style: roleStyle(
                              context,
                              TextRole.label,
                              color: paperInk,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: KageSpace.s1),
                        Text(
                          text,
                          style: roleStyle(
                            context,
                            TextRole.body,
                            color: paperInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: wide ? KageSpace.s4 : KageSpace.s2),
              footer,
            ],
          ),
        ),
      ),
    );
  }
}

/// A button on paper: dark ink filled in, or only its words.
class PaperButton extends StatelessWidget {
  const PaperButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.filled = false,
    this.autofocus = false,
  });
  final String label;
  final VoidCallback onPressed;
  final bool filled, autofocus;
  @override
  Widget build(BuildContext context) => FocusBox(
    isTV: AppLayout.tvOf(context),
    radius: KageRadius.button,
    ringColor: paperInk,
    hoverColor: paperInk.withValues(alpha: .08),
    autofocus: autofocus,
    onPressed: onPressed,
    child: Container(
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      decoration: BoxDecoration(
        color: filled ? paperInk : null,
        borderRadius: BorderRadius.circular(KageRadius.button),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          label,
          style: uiStyle(
            context,
            weight: FontWeight.w600,
            color: filled ? fgBright : paperMuted,
          ),
        ),
      ),
    ),
  );
}

/// A key of the remote on paper, and what it does here.
class PaperKey extends StatelessWidget {
  const PaperKey(this.name, this.does, {super.key, required this.onTap});
  final String name, does;

  /// What a screen reader does with it; the remote has the key itself.
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(button: true, onTap: onTap, child: _keyAndWords(context)),
  );

  Widget _keyAndWords(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(KageRadius.tag),
          border: Border.all(width: 2, color: paperMuted),
        ),
        child: Text(
          name,
          style: roleStyle(
            context,
            TextRole.meta,
            color: paperInk,
            weight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(width: 10),
      Text(does, style: roleStyle(context, TextRole.meta, color: paperInk)),
    ],
  );
}

class _Paper extends CustomPainter {
  const _Paper(this.side, this.at);
  final NoteSide? side;
  final double? at;

  @override
  void paint(Canvas canvas, Size size) {
    const out = PaperNote.reach;
    final paper = Rect.fromLTRB(
      0,
      side == NoteSide.top ? out : 0,
      size.width - (side == NoteSide.right ? out : 0),
      size.height - (side == NoteSide.bottom ? out : 0),
    );
    final shape = Path()..addRect(paper);
    final pointer =
        at ?? (side == NoteSide.right ? size.height : size.width) / 2;
    // The pointer starts inside the paper, so no seam shows between them. It
    // runs clockwise like the paper, or where they overlap would be a hole.
    switch (side) {
      case NoteSide.top:
        shape.addPolygon([
          Offset(pointer - out, out + 1),
          Offset(pointer, 0),
          Offset(pointer + out, out + 1),
        ], true);
      case NoteSide.bottom:
        shape.addPolygon([
          Offset(pointer + out, size.height - out - 1),
          Offset(pointer, size.height),
          Offset(pointer - out, size.height - out - 1),
        ], true);
      case NoteSide.right:
        shape.addPolygon([
          Offset(size.width - out - 1, pointer - out),
          Offset(size.width, pointer),
          Offset(size.width - out - 1, pointer + out),
        ], true);
      case null:
    }
    canvas
      ..drawShadow(shape, bgDeep, 12, false)
      ..drawPath(shape, Paint()..color = sealPaper)
      ..drawRect(
        paper.deflate(8),
        Paint()
          ..color = sealRed
          ..style = PaintingStyle.stroke,
      );
  }

  @override
  bool shouldRepaint(_Paper old) => old.side != side || old.at != at;
}
