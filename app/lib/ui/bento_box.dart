import 'package:flutter/material.dart';

import '../data/bento.dart';
import '../data/bento_kitchen.dart';
import '../data/evening.dart' show runningTime;
import 'components.dart';
import 'gold.dart';
import '../words/words.dart';

/// Where [count] compartments go in a tray that is [width] wide, and how tall
/// it gets. A [film] at the front gets a row of its own on a phone, and the
/// last one is small there when it is the [paper] with the free time.
({List<Rect> cells, double height}) bentoLayout(
  int count,
  double width, {
  required bool wide,
  bool film = false,
  bool paper = false,
}) {
  const gap = 6.0;
  final cells = <Rect>[];
  var top = 0.0;

  void row(List<int> parts, double height) {
    final total = parts.fold(0, (sum, p) => sum + p);
    final room = width - gap * (parts.length - 1);
    var left = 0.0;
    for (final part in parts) {
      final each = room * part / total;
      cells.add(Rect.fromLTWH(left, top, each, height));
      left += each + gap;
    }
    top += height + gap;
  }

  /// [left] more in even rows of at most [per].
  void rows(int left, int per, double height) {
    for (var open = (left / per).ceil(); open > 0; open--) {
      final here = (left / open).ceil();
      row(List.filled(here, 1), height);
      left -= here;
    }
  }

  if (count == 0) return (cells: cells, height: width * (wide ? .3 : .5));
  if (wide) {
    final tall = width * .395, first = (width - gap) * .605;
    if (count == 1) {
      row([1], tall);
    } else if (count == 2) {
      row([605, 395], tall);
    } else {
      cells.add(Rect.fromLTWH(0, 0, first, tall));
      final half = (tall - gap) / 2, left = first + gap, side = width - left;
      cells.add(Rect.fromLTWH(left, 0, side, half));
      // A fourth one would have a whole row to itself.
      final below = count == 4 ? 2 : 1,
          each = (side - gap * (below - 1)) / below;
      for (var i = 0; i < below; i++) {
        cells.add(
          Rect.fromLTWH(left + i * (each + gap), half + gap, each, half),
        );
      }
      top = tall + gap;
      final rest = count - cells.length;
      final per = rest <= 4
          ? 4
          : rest <= 9
          ? 3
          : rest <= 12
          ? 4
          : 5;
      rows(rest, per, width * (rest <= 9 ? .214 : .17));
    }
  } else {
    var rest = count;
    if (film || count == 1) {
      row([1], width * .5);
      rest--;
    }
    if (count > 8) {
      rows(rest, 3, width * .26);
    } else {
      final height = width * .315;
      while (rest > 3 || rest == 2) {
        row([1, 1], height);
        rest -= 2;
      }
      if (rest == 3) row(paper ? [2, 1, 1] : [1, 1, 1], height);
      if (rest == 1) row([1], height);
    }
  }
  return (cells: cells, height: top - gap);
}

/// A lacquer box with a compartment for each of [bites], and one with the
/// free time where [free] is not null.
class BentoBox extends StatelessWidget {
  const BentoBox({
    super.key,
    required this.bites,
    required this.wide,
    required this.tile,
    this.free,
  });
  final List<Bite> bites;
  final bool wide;
  final Widget Function(Bite bite, Size size) tile;
  final Widget Function(Size size)? free;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const rim = 12.0, edge = 5.0, inset = rim + edge;
      final (:cells, :height) = bentoLayout(
        bites.length + (free == null ? 0 : 1),
        box.maxWidth - 2 * inset,
        wide: wide,
        film: bites.firstOrNull?.film ?? false,
        paper: free != null,
      );
      return Container(
        height: height + 2 * inset,
        padding: const EdgeInsets.all(rim),
        decoration: BoxDecoration(
          color: bentoBox,
          borderRadius: BorderRadius.circular(KageRadius.bento),
        ),
        // Painted on top, so it takes no room from the tray.
        foregroundDecoration: BoxDecoration(
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(KageRadius.bento),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bentoRed,
            borderRadius: BorderRadius.circular(KageRadius.bentoTray),
          ),
          child: Padding(
            padding: const EdgeInsets.all(edge),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final (i, cell) in cells.indexed)
                  Positioned.fromRect(
                    rect: cell,
                    child: i < bites.length
                        ? tile(bites[i], cell.size)
                        : free!(cell.size),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// A film or an episode in the box.
class BiteTile extends StatelessWidget {
  const BiteTile(
    this.bite, {
    super.key,
    required this.size,
    required this.wide,
    required this.onPressed,
    this.state,
    this.progress = 0,
    this.current = false,
  });
  final Bite bite;
  final Size size;
  final bool wide;
  final VoidCallback? onPressed;

  /// Null while the box is only planned.
  final Packing? state;

  /// Of the download, or of the [current] one how much of it was seen.
  final double progress;

  /// It is what to go on with.
  final bool current;

  bool get _packing =>
      const {Packing.waiting, Packing.finding, Packing.saving}.contains(state);

  String get _said {
    final what = switch (state) {
      Packing.eaten => tr('Seen'),
      Packing.ready => tr('Saved'),
      Packing.saving => tr('Downloading, {progress}%', {
        'progress': (progress * 100).round(),
      }),
      Packing.finding || Packing.waiting => tr('Waiting'),
      Packing.failed => tr('Not saved'),
      null => runningTime(bite.seconds),
    };
    return '${bite.name}. ${bite.label}. $what';
  }

  Widget _picture() {
    final Size(:width, :height) = size;
    if (bite.picture.isNotEmpty) {
      return CoverImage(
        bite.picture,
        width: width,
        height: height,
        banner: true,
      );
    }
    return bite.film
        ? width / height > 1.4
              ? WideCoverArt(bite.cover, width: width, height: height)
              : CoverImage(bite.cover, width: width, height: height)
        : EpisodeArtFallback(
            bite.cover,
            bite.episode,
            width: width,
            height: height,
          );
  }

  /// The name on a shade, as far as there is room for it.
  Widget _caption(BuildContext context) {
    final big = size.width > 300, narrow = size.width < 130;
    final style = roleStyle(
      context,
      TextRole.meta,
      color: fgBright,
      weight: FontWeight.w600,
    ).copyWith(fontSize: big ? (wide ? 20 : 17) : null, height: 1.25);
    final letters = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    final line = (letters * 1.25).ceilToDouble();
    final side = narrow ? 8.0 : 12.0, below = current || _packing ? 16.0 : 8.0;
    final two = narrow && !bite.film && 2 * line + below < size.height;
    final above = size.height - below - (two ? 2 : 1) * line;
    if (size.width < 88 || above < 0) return const SizedBox();
    return Align(
      alignment: Alignment.bottomLeft,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(side, above.clamp(0, 24), side, below),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bgClear, bg90],
          ),
        ),
        child: _name(style, two: two, big: big),
      ),
    );
  }

  /// Which one it is stands behind the name even where that is cut.
  Widget _name(TextStyle style, {required bool two, required bool big}) {
    final number = !bite.film
        ? bite.season == 0
              ? ' ${bite.episode}'
              : ' S${bite.season}E${bite.episode}'
        : big
        ? ', ${runningTime(bite.length)}'
        : '';
    final name = Text(
      bite.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (two) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          name,
          Text(
            bite.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: fg, fontWeight: FontWeight.w400),
          ),
        ],
      );
    }
    return Row(
      children: [
        Flexible(child: name),
        Text(number, maxLines: 1, style: style),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final eaten = state == Packing.eaten;
    final side = size.width < 130 ? 8.0 : 12.0;
    return FocusBox(
      isTV: wide,
      radius: KageRadius.thumb,
      outsideFrame: true,
      semanticLabel: _said,
      onPressed: onPressed,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KageRadius.thumb),
        child: SizedBox.fromSize(
          size: size,
          child: eaten
              ? const ColoredBox(color: bentoEaten)
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    _picture(),
                    if (_packing || state == Packing.failed)
                      const ColoredBox(color: bg60),
                    _caption(context),
                    if (state == Packing.failed)
                      const Center(
                        child: Icon(LucideIcons.triangleAlert, color: warn),
                      ),
                    if (current)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: bentoGold, width: 3),
                          borderRadius: BorderRadius.circular(KageRadius.thumb),
                        ),
                      ),
                    if (_packing || current && progress > 0)
                      Positioned(
                        left: side,
                        right: side,
                        bottom: 9,
                        child: GoldBar(
                          progress,
                          height: 4,
                          track: shade80,
                          round: KageRadius.mark,
                          burning: state != Packing.waiting,
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The compartment with rice and a plum: the time nothing is packed for.
class FreeTile extends StatelessWidget {
  const FreeTile({
    super.key,
    required this.size,
    required this.wide,
    this.words = '',
    this.onPressed,
  });
  final Size size;
  final bool wide;
  final String words;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final plum = (size.height * .54).clamp(0.0, size.width * .62);
    final face = Container(
      width: size.width,
      height: size.height,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: MarketColors.paper,
        borderRadius: BorderRadius.circular(KageRadius.thumb),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: plum,
              height: plum,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: context.accent,
                shape: BoxShape.circle,
              ),
              child: KanjiMark(
                '任',
                size: plum * .54,
                color: MarketColors.paper,
              ),
            ),
            if (words.isNotEmpty) ...[
              const SizedBox(height: KageSpace.s2),
              Text(
                words,
                style: roleStyle(
                  context,
                  TextRole.meta,
                  color: MarketColors.ink,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    if (onPressed == null) {
      return words.isEmpty ? ExcludeSemantics(child: face) : face;
    }
    return FocusBox(
      isTV: wide,
      radius: KageRadius.thumb,
      outsideFrame: true,
      onPressed: onPressed,
      semanticLabel: words,
      child: face,
    );
  }
}
