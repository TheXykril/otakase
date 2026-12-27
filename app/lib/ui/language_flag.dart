import 'package:flutter/material.dart';

import '../words/words.dart';
import 'tokens.dart';

/// The flag of the country a language is from, as small as a logo.
class LanguageFlag extends StatelessWidget {
  const LanguageFlag(this.language, {super.key, this.height = 18});
  final AppLanguage language;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(KageRadius.tag),
      child: CustomPaint(
        size: Size(height * 1.5, height),
        painter: _FlagPainter(language),
      ),
    ),
  );
}

class _FlagPainter extends CustomPainter {
  const _FlagPainter(this.language);
  final AppLanguage language;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    switch (language) {
      case AppLanguage.english:
        _unionJack(canvas, size);
      case AppLanguage.lithuanian:
        final band = size.height / flagOfLithuania.length;
        for (final (i, colour) in flagOfLithuania.indexed) {
          canvas.drawRect(
            Rect.fromLTWH(0, band * i, size.width, band + 1),
            Paint()..color = colour,
          );
        }
    }
  }

  /// Drawn at 60 by 30, its own shape, with the ends cut off.
  void _unionJack(Canvas canvas, Size size) {
    final (:blue, :white, :red) = flagOfBritain;
    void line(Offset from, Offset to, double width, Color colour) =>
        canvas.drawLine(
          from,
          to,
          Paint()
            ..color = colour
            ..strokeWidth = width,
        );
    final scale = size.height / 30;
    canvas
      ..translate(size.width / 2 - 30 * scale, 0)
      ..scale(scale)
      ..drawRect(const Rect.fromLTWH(0, 0, 60, 30), Paint()..color = blue);
    const corners = [
      (Offset.zero, Offset(60, 30)),
      (Offset(60, 0), Offset(0, 30)),
    ];
    for (final (from, to) in corners) {
      line(from, to, 6, white);
    }
    // The red of a diagonal lies on one side of it and changes over in the
    // middle.
    final sides = Path();
    for (final corner in const [
      [Offset(60, 15), Offset(60, 30)],
      [Offset(30, 30), Offset(0, 30)],
      [Offset(0, 15), Offset.zero],
      [Offset(30, 0), Offset(60, 0)],
    ]) {
      sides.addPolygon([const Offset(30, 15), ...corner], true);
    }
    canvas
      ..save()
      ..clipPath(sides);
    for (final (from, to) in corners) {
      line(from, to, 4, red);
    }
    canvas.restore();
    for (final (width, colour) in [(10.0, white), (6.0, red)]) {
      line(const Offset(30, 0), const Offset(30, 30), width, colour);
      line(const Offset(0, 15), const Offset(60, 15), width, colour);
    }
  }

  @override
  bool shouldRepaint(_FlagPainter old) => old.language != language;
}
