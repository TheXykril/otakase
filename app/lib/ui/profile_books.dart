import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/profiles.dart';
import '../desktop/desktop_core.dart';
import '../desktop/window_frame.dart';
import 'app_shell.dart';
import 'components.dart';
import 'device_status.dart';
import 'paper_seal.dart';
import 'profiles_page.dart';

/// How the shelf fills the screen. Null from [of] when the window is too
/// small for one, such as the launcher.
class ShelfFit {
  const ShelfFit._({
    required this.beside,
    required this.margin,
    required this.question,
    required this.above,
    required this.kanji,
    required this.floor,
    required this.tallest,
    required this.spine,
    required this.cover,
  });

  /// Books of one shelf are never quite the same height.
  static const heights = [1.0, .926, .97, .896, .948, .915];

  /// The board is as thick as the focus frame around a book, so the frame
  /// lies on the board and the book itself stands on it.
  static const board = 4.0;

  /// The question stands left of the books, else in a row [above] them.
  final bool beside;
  final double margin, question, above, kanji, floor, tallest, spine, cover;

  static ShelfFit? of(BuildContext context, Size size, int people) {
    final tv = AppLayout.screenOf(context) == TypeScreen.tv;
    final padding = MediaQuery.paddingOf(context);
    final margin = math.max(48.0, math.max(padding.left, padding.right));
    final floor = size.height * .14;
    final question = _widthOf(context, 'watching?', shelfQuestion(context)) + 2;
    ShelfFit? fit({required bool beside}) {
      // Five and more share the shelf with the question on thinner books.
      final thin = beside && people > 4;
      final spine = tv ? (thin ? 136.0 : 148.0) : (thin ? 152.0 : 168.0);
      final cover = tv ? (thin ? 340.0 : 380.0) : (thin ? 420.0 : 462.0);
      final free = size.height - floor - board;
      final tallest = math.min(
        tv ? 540.0 : 660.0,
        free -
            (beside
                ? 16
                : math.max(96, shelfQuestion(context).fontSize! * 1.5)),
      );
      if (tallest < 340) return null;
      final open = math.min(cover, tallest * .7);
      final room =
          size.width -
          margin * 2 -
          (beside ? question + margin : 0) -
          people * board * 2;
      final squeeze = math.min(1.0, room / (open + (people - 1) * spine));
      if (squeeze < (beside ? .9 : .68)) return null;
      return ShelfFit._(
        beside: beside,
        margin: margin,
        question: question,
        above: free - tallest,
        kanji: beside ? (tv ? 128 : 150) : 64,
        floor: floor,
        tallest: tallest,
        spine: (spine * squeeze).floorToDouble(),
        cover: (open * squeeze).floorToDouble(),
      );
    }

    return fit(beside: true) ?? fit(beside: false);
  }
}

/// The books standing on their board, with [lead] left of them or, where the
/// books need the room, [above] them.
class BookShelf extends StatelessWidget {
  const BookShelf({
    super.key,
    required this.fit,
    required this.books,
    required this.lead,
    required this.above,
    this.busy = false,
  });
  final ShelfFit fit;
  final List<Widget> books;
  final Widget lead, above;
  final bool busy;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        left: 0,
        right: 0,
        bottom: fit.floor,
        child: BookBoard(height: ShelfFit.board, busy: busy),
      ),
      Positioned(
        left: fit.beside ? fit.margin * 2 + fit.question : fit.margin,
        right: fit.margin,
        bottom: fit.floor,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: books,
        ),
      ),
      if (fit.beside)
        Positioned(
          left: fit.margin,
          width: fit.question,
          bottom: fit.floor + 56,
          child: lead,
        )
      else
        Positioned(
          left: fit.margin,
          right: fit.margin,
          top: 0,
          height: fit.above,
          child: above,
        ),
    ],
  );
}

/// The board the books stand on; it fills up while something loads.
class BookBoard extends StatelessWidget {
  const BookBoard({super.key, required this.height, this.busy = false});
  final double height;
  final bool busy;
  @override
  Widget build(BuildContext context) => busy
      ? LinearProgressIndicator(
          minHeight: height,
          color: shu,
          backgroundColor: lineStrong,
        )
      : ColoredBox(
          color: lineStrong,
          child: SizedBox(height: height, width: double.infinity),
        );
}

TextStyle shelfQuestion(BuildContext context) => display.copyWith(
  fontSize: AppLayout.screenOf(context) == TypeScreen.tv ? 60 : 68,
  height: 1,
);

double _widthOf(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// [style], made smaller when the longest word of [text] would break in
/// [width], but never under the screen's smallest text.
TextStyle wholeWords(
  BuildContext context,
  String text,
  TextStyle style,
  double width,
) {
  final widest = text
      .split(RegExp(r'\s+'))
      .map((word) => _widthOf(context, word, style))
      .reduce(math.max);
  if (widest <= width) return style;
  return style.copyWith(
    letterSpacing: 0,
    fontSize: math.max(
      AppLayout.minTextOf(context),
      (style.fontSize! * width / widest).floorToDouble(),
    ),
  );
}

class BooksHeader extends StatelessWidget {
  const BooksHeader({super.key, required this.isTV, required this.back});
  final bool isTV, back;
  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    final row = Row(
      children: [
        if (back) ...[const AppBackButton(), const SizedBox(width: 8)],
        // Apple's own window buttons are in this corner.
        if (isDesktop && macWindowLayout)
          SizedBox(width: windowButtonsLeading)
        else
          MediaQuery.withNoTextScaling(child: const Brand()),
        const SizedBox(width: 16),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: TopBarEnd(isTV: isTV),
            ),
          ),
        ),
      ],
    );
    return WindowDragArea(
      child: Padding(
        padding: isTV
            ? EdgeInsets.fromLTRB(
                math.max(back ? 32 : 48, safe.left),
                math.max(16, safe.top),
                math.max(isDesktop ? 24 : 48, safe.right),
                0,
              )
            : EdgeInsets.fromLTRB(
                back ? 8 : 20,
                math.max(safe.top, 25),
                20,
                12,
              ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: isTV ? 56 : 38),
          child: row,
        ),
      ),
    );
  }
}

const bookCorners = BorderRadius.horizontal(
  left: Radius.circular(KageRadius.spine),
  right: Radius.circular(KageRadius.thumb),
);

/// A book on the shelf: its spine, or its cover while [open].
class StandingBook extends StatelessWidget {
  const StandingBook({
    super.key,
    required this.profile,
    required this.last,
    required this.sealed,
    required this.open,
    required this.height,
    required this.spine,
    required this.cover,
  });
  final Profile profile;
  final LastWatched? last;
  final bool sealed, open;
  final double height, spine, cover;

  @override
  Widget build(BuildContext context) {
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KageMotion.base;
    // Both sides keep their own width while the book turns, so nothing
    // inside reflows or loads its picture again on the way.
    Widget side({
      required bool shown,
      required double width,
      required Widget child,
    }) => Positioned.fill(
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minWidth: width,
        maxWidth: width,
        child: IgnorePointer(
          ignoring: !shown,
          child: AnimatedOpacity(
            duration: motion,
            curve: KageMotion.enter,
            opacity: shown ? 1 : 0,
            child: child,
          ),
        ),
      ),
    );
    return AnimatedContainer(
      duration: motion,
      curve: KageMotion.enter,
      width: open ? cover : spine,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(color: panel, borderRadius: bookCorners),
      child: Stack(
        children: [
          side(
            shown: !open,
            width: spine,
            child: _Spine(profile: profile, width: spine, sealed: sealed),
          ),
          side(
            shown: open,
            width: cover,
            child: sealed
                ? SealedCover(
                    profile: profile,
                    width: cover,
                    band: bandOf(cover),
                  )
                : BookCover(
                    profile: profile,
                    last: last,
                    width: cover,
                    band: bandOf(cover),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Spine extends StatelessWidget {
  const _Spine({
    required this.profile,
    required this.width,
    required this.sealed,
  });
  final Profile profile;
  final double width;
  final bool sealed;
  @override
  Widget build(BuildContext context) {
    final tv = AppLayout.screenOf(context) == TypeScreen.tv;
    return Container(
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: bookCorners,
      ),
      child: Column(
        children: [
          ProfileMark(profile, size: width),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 0),
              child: Text(
                profile.name,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: wholeWords(
                  context,
                  profile.name,
                  uiStyle(
                    context,
                    size: tv ? 25 : 26,
                    weight: FontWeight.w700,
                    color: fgBright,
                    height: 1.2,
                  ),
                  width - 8,
                ),
              ),
            ),
          ),
          if (sealed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: PaperSeal(width: width * .44, height: width * .74),
            ),
          ColoredBox(
            color: Color(profile.color),
            child: SizedBox(width: width, height: 8),
          ),
        ],
      ),
    );
  }
}

/// A book lying in the phone's stack.
class LyingBook extends StatelessWidget {
  const LyingBook({
    super.key,
    required this.profile,
    required this.last,
    required this.sealed,
    required this.height,
  });
  final Profile profile;
  final LastWatched? last;
  final bool sealed;
  final double height;
  @override
  Widget build(BuildContext context) {
    // Larger text makes a thicker book.
    final tall = math.max(
      height,
      MediaQuery.textScalerOf(context).scale(44) + 16,
    );
    return Container(
      height: tall,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(KageRadius.spine),
      ),
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(KageRadius.spine),
      ),
      child: Row(
        children: [
          ProfileMark(profile, size: tall),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: uiStyle(
                      context,
                      size: 19,
                      weight: FontWeight.w700,
                      color: fgBright,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _Caption(sealed: sealed, last: last, color: muted),
                ],
              ),
            ),
          ),
          if (sealed)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: PaperSeal(width: tall * .42, height: tall * .68),
            ),
          ColoredBox(
            color: Color(profile.color),
            child: SizedBox(width: 3, height: tall),
          ),
          const SizedBox(width: 9),
        ],
      ),
    );
  }
}

/// What a book says under the name: the show, or why there is none.
class _Caption extends StatelessWidget {
  const _Caption({
    required this.sealed,
    required this.last,
    this.color = fg,
    this.weight = FontWeight.w400,
    this.lines = 1,
    this.size = 15,
  });
  final bool sealed;
  final LastWatched? last;
  final Color color;
  final FontWeight weight;
  final int lines;
  final double size;
  @override
  Widget build(BuildContext context) => Text(
    sealed ? 'Locked' : last?.title ?? 'Nothing watched yet',
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: uiStyle(
      context,
      size: size,
      color: color,
      weight: weight,
      height: 1.3,
    ),
  );
}

/// How wide the cloth band along a cover of [width] is.
double bandOf(double width) => (width * .185).roundToDouble();

/// The cloth a locked book is bound in: a dark shade of the person's colour.
Color clothOf(Profile profile) => Color.lerp(bg, Color(profile.color), .26)!;

/// The band in the person's colour along a cover, with their mark.
class CoverBand extends StatelessWidget {
  const CoverBand({super.key, required this.profile, required this.width});
  final Profile profile;
  final double width;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: ColoredBox(
      color: Color(profile.color),
      child: Align(
        alignment: Alignment.topCenter,
        child: profile.avatar.isNotEmpty
            ? ProfileMark(profile, size: width)
            : Padding(
                padding: EdgeInsets.only(top: width * .22),
                child: ProfileKanji(
                  profile.mark,
                  size: width * .7,
                  color: bgDeep,
                ),
              ),
      ),
    ),
  );
}

/// The words at the foot of a cover.
class _CoverWords extends StatelessWidget {
  const _CoverWords({
    required this.profile,
    required this.last,
    required this.width,
    this.sealed = false,
  });
  final Profile profile;
  final LastWatched? last;
  final double width;
  final bool sealed;
  @override
  Widget build(BuildContext context) {
    final screen = AppLayout.screenOf(context);
    final phone = screen == TypeScreen.phone;
    final progress = last?.progress ?? '';
    final name = roleStyle(context, TextRole.display).copyWith(
      fontSize: switch (screen) {
        TypeScreen.phone => 30,
        TypeScreen.desktop => 52,
        TypeScreen.tv => 44,
      },
    );
    final kicker = roleStyle(context, TextRole.kicker);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          profile.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: wholeWords(context, profile.name, name, width),
        ),
        SizedBox(height: phone ? 7 : 12),
        _Caption(
          sealed: sealed,
          last: last,
          weight: FontWeight.w600,
          lines: 2,
          size: phone ? 16 : 23,
        ),
        if (progress.isNotEmpty) ...[
          SizedBox(height: phone ? 4 : 8),
          Text(
            // Episode and time left go on two lines when narrow.
            _widthOf(context, progress.toUpperCase(), kicker) <= width
                ? progress.toUpperCase()
                : progress.toUpperCase().replaceAll(' · ', '\n'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: kicker,
          ),
        ],
      ],
    );
  }
}

/// The front of a book: the last show's art and a cloth band in the person's
/// colour.
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.profile,
    required this.last,
    required this.width,
    required this.band,
  });
  final Profile profile;
  final LastWatched? last;
  final double width, band;

  @override
  Widget build(BuildContext context) {
    final phone = AppLayout.screenOf(context) == TypeScreen.phone;
    final art = last?.art ?? '';
    final inset = phone ? 16.0 : 22.0, fade = phone ? 44.0 : 72.0;
    return Stack(
      alignment: Alignment.bottomLeft,
      children: [
        Positioned(
          left: band,
          top: 0,
          right: 0,
          bottom: 0,
          child: art.isEmpty
              ? ColoredBox(
                  color: panelRaised,
                  child: LayoutBuilder(
                    // Clear of the words, which are at the foot.
                    builder: (context, box) => Align(
                      alignment: box.maxWidth > box.maxHeight
                          ? const Alignment(.8, -.4)
                          : const Alignment(0, -.3),
                      child: ProfileKanji(
                        profile.mark,
                        size: box.biggest.shortestSide * .55,
                        color: Color(profile.color).withValues(alpha: .3),
                      ),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, box) => CoverImage(
                    art,
                    width: box.maxWidth,
                    height: box.maxHeight,
                    alignment: const Alignment(0, -.5),
                  ),
                ),
        ),
        Padding(
          padding: EdgeInsets.only(left: band),
          child: CustomPaint(
            painter: art.isEmpty ? null : _FootShade(fade),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(inset, fade + 4, inset, inset),
              child: _CoverWords(
                profile: profile,
                last: last,
                width: width - band - inset * 2,
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: CoverBand(profile: profile, width: band),
        ),
      ],
    );
  }
}

/// The front of a locked book: plain cloth under a paper seal. [lying] is the
/// phone's cover, wider than tall, with the seal beside the words.
class SealedCover extends StatelessWidget {
  const SealedCover({
    super.key,
    required this.profile,
    required this.width,
    required this.band,
    this.lying = false,
  });
  final Profile profile;
  final double width, band;
  final bool lying;

  @override
  Widget build(BuildContext context) {
    final phone = AppLayout.screenOf(context) == TypeScreen.phone;
    final inset = phone ? 16.0 : 22.0;
    final room = width - band - inset * 2;
    final strip = room * (lying ? .22 : .36);
    Widget words(double width) =>
        _CoverWords(profile: profile, last: null, sealed: true, width: width);
    Widget seal(double most) => LayoutBuilder(
      builder: (context, box) => Align(
        alignment: Alignment.topCenter,
        child: PaperSeal(
          width: strip,
          height: math.min(box.maxHeight * most, strip * PaperSeal.shape),
        ),
      ),
    );
    return Stack(
      alignment: Alignment.bottomLeft,
      children: [
        Positioned.fill(child: ColoredBox(color: clothOf(profile))),
        if (lying)
          Positioned(
            top: 0,
            right: inset + 8,
            bottom: 0,
            width: strip,
            child: seal(.86),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(band + inset, 0, inset, inset),
          child: lying
              ? Padding(
                  padding: EdgeInsets.only(top: 64, right: strip + 24),
                  child: words(room - strip - 24),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Center(child: seal(.92))),
                    words(room),
                  ],
                ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: CoverBand(profile: profile, width: band),
        ),
      ],
    );
  }
}

/// The shade under a cover's words, dark enough to read them over a white
/// picture. It comes in over the first [fade] pixels, above the words.
class _FootShade extends CustomPainter {
  const _FootShade(this.fade);
  final double fade;
  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRect(
      // Past the edges, or a sliver of the picture shows along them when the
      // cover ends between two pixels.
      area.inflate(1),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [bgDeepClear, bgDeep70, bgDeep90],
          stops: [0, math.min(1, fade / size.height), 1],
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_FootShade old) => old.fade != fade;
}
