import 'package:flutter/material.dart';

import '../data/profiles.dart';
import 'components.dart';
import 'profiles_page.dart';

/// Covers side by side in shifted columns, as decoration behind a page.
/// Until there are covers, or without a connection, the tiles hold kanji.
class CoverWall extends StatelessWidget {
  const CoverWall({super.key, required this.covers, required this.columns});
  final List<String> covers;
  final int columns;

  /// How far each column starts above the edge, in tiles.
  static const _shift = [.12, .62, .34, .8, .2];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) {
        const gap = KageSpace.s2;
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        final height = width * 1.45;
        final rows = (box.maxHeight / (height + gap)).ceil() + 1;
        Widget tile(int i) => ClipRRect(
          borderRadius: BorderRadius.circular(KageRadius.thumb),
          child: covers.isEmpty
              ? Container(
                  width: width,
                  height: height,
                  color: panel,
                  alignment: Alignment.center,
                  child: ProfileKanji(
                    profileMarks.keys.elementAt(i * 5 % profileMarks.length),
                    size: width * .5,
                    color: line,
                  ),
                )
              : CoverImage(
                  covers[i % covers.length],
                  width: width,
                  height: height,
                ),
        );
        return ClipRect(
          child: Stack(
            children: [
              for (var column = 0; column < columns; column++)
                for (var row = 0; row < rows; row++)
                  Positioned(
                    left: column * (width + gap),
                    top:
                        (row - _shift[column % _shift.length]) * (height + gap),
                    child: tile(row * columns + column),
                  ),
            ],
          ),
        );
      },
    ),
  );
}
