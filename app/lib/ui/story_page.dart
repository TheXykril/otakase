// Story so far: one manga page of the episodes someone has seen, for when
// they come back to a show after weeks.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/story.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import 'components.dart';
import 'profile_books.dart' show BooksHeader;
import '../words/words.dart';

/// What the page needs from the page of the show it belongs to.
class StoryDetails {
  const StoryDetails({
    required this.story,
    required this.title,
    required this.last,
    this.unfinished = '',
    required this.play,
    required this.onPlay,
    required this.again,
    required this.onAgain,
    required this.onScene,
  });
  final StorySoFar story;
  final String title;

  /// The last episode seen to its end, as in "episode 8", and the one left in
  /// the middle after it.
  final String last, unfinished;

  /// "Play episode 9", and what starts over.
  final String play, again;
  final VoidCallback onPlay, onAgain;

  /// Everything about an episode of the page.
  final void Function(Scene) onScene;

  bool get seasons =>
      story.scenes.any((s) => s.season != story.scenes.first.season);
}

class StoryPage extends StatelessWidget {
  const StoryPage(this.details, {super.key, required this.isTV});
  final StoryDetails details;
  final bool isTV;

  String get stopped {
    final d = details;
    final where = d.unfinished.isEmpty
        ? tr('after {last}', {'last': d.last})
        : tr('in the middle of {unfinished}', {'unfinished': d.unfinished});
    return tr(
      'You stopped {away} ago, {where}. Only what you have seen is on this page.',
      {'away': d.story.away, 'where': where},
    );
  }

  List<Widget> buttons() => [
    AppButton(
      key: const Key('story-play'),
      label: details.play,
      icon: LucideIcons.play,
      filled: true,
      isTV: isTV,
      autofocus: isTV,
      onPressed: details.onPlay,
    ),
    AppButton(
      key: const Key('story-again'),
      label: details.again,
      variant: ButtonVariant.secondary,
      isTV: isTV,
      onPressed: details.onAgain,
    ),
  ];

  Widget wide(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final small = box.maxWidth < 1100;
      final left = small ? 262.0 : 320.0, between = small ? 28.0 : 40.0;
      final width = box.maxWidth - 2 * desktopSide - left - between;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(desktopSide, 20, desktopSide, 32),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: left,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PageHeading(tr('Story so far'), '前'),
                  const SizedBox(height: KageSpace.s5),
                  Text(
                    details.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: roleStyle(context, TextRole.title, color: fgBright),
                  ),
                  const SizedBox(height: KageSpace.s3),
                  Text(stopped, style: roleStyle(context, TextRole.meta)),
                  const SizedBox(height: KageSpace.s5),
                  for (final button in buttons())
                    Padding(
                      padding: const EdgeInsets.only(bottom: KageSpace.s2),
                      child: FrameOutdent(
                        child: SizedBox(width: double.infinity, child: button),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(width: between),
            Expanded(
              child: MangaPage(
                details,
                size: Size(
                  width,
                  math.max(460, math.min(box.maxHeight - 52, width * .72)),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget phone(BuildContext context) => Column(
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: PageHeading(tr('Story so far'), '前'),
                ),
                const SizedBox(height: KageSpace.s3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: MangaPage(details, size: Size(box.maxWidth - 24, 590)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Text(
                    stopped,
                    style: roleStyle(context, TextRole.meta),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, button) in buttons().indexed) ...[
              if (i > 0) const SizedBox(height: KageSpace.s2),
              FrameOutdent(child: button),
            ],
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: bgDeep,
    body: Column(
      children: [
        BooksHeader(isTV: isTV, back: true),
        Expanded(child: isTV || isDesktop ? wide(context) : phone(context)),
      ],
    ),
  );
}

/// The corners of a panel, clockwise from the top left.
typedef Corners = (Offset, Offset, Offset, Offset);

/// The panels of a page: [rows] as parts of its height, each with the places
/// of its cuts as parts of its width. Cuts [lean] to the right at the top, and
/// the lines between rows rise by [tilt].
List<List<Corners>> panelsOf(
  Size size,
  List<(double, List<double>)> rows, {
  double gutter = 10,
  double lean = 0,
  double tilt = 0,
}) {
  final whole = rows.fold(0.0, (sum, row) => sum + row.$1);
  final page = <List<Corners>>[];
  var from = 0.0;
  for (final (i, (part, cuts)) in rows.indexed) {
    final to = from + part / whole;
    double line(double at, double x, double side) =>
        at * size.height + tilt * (.5 - x / size.width) + side * gutter / 2;
    double top(double x) => i == 0 ? 0 : line(from, x, 1);
    double bottom(double x) =>
        i == rows.length - 1 ? size.height : line(to, x, -1);
    final edges = [0.0, ...cuts, 1.0];
    page.add([
      for (var p = 0; p + 1 < edges.length; p++)
        () {
          final first = p == 0, last = p + 2 == edges.length;
          final a = edges[p] * size.width + (first ? 0 : gutter / 2);
          final b = edges[p + 1] * size.width - (last ? 0 : gutter / 2);
          final (al, bl) = (first ? 0.0 : lean / 2, last ? 0.0 : lean / 2);
          Offset at(double x, double Function(double) y) => Offset(x, y(x));
          return (
            at(a + al, top),
            at(b + bl, top),
            at(b - bl, bottom),
            at(a - al, bottom),
          );
        }(),
    ]);
    from = to;
  }
  return page;
}

class MangaPage extends StatelessWidget {
  const MangaPage(this.details, {super.key, required this.size});
  final StoryDetails details;

  /// Its width, and the height it has with normal text.
  final Size size;

  @override
  Widget build(BuildContext context) {
    final isTV = AppLayout.tvOf(context);
    final text = MediaQuery.textScalerOf(context).scale(1);
    // Captions in large text need a panel of their own.
    final large = text > 1.25;
    final scenes = details.story.pick(
      isTV && !large && size.width > 640 ? 5 : 4,
    );
    final rows = large
        ? [for (final _ in scenes) (1.0, const <double>[])]
        : switch ((isTV, scenes.length)) {
            (true, 5) => const [
              (.49, [.56]),
              (.51, [.31, .645]),
            ],
            (true, 4) => const [
              (.5, [.56]),
              (.5, [.42]),
            ],
            (_, 3) => const [
              (.46, <double>[]),
              (.54, [.52]),
            ],
            _ => const [
              (.31, <double>[]),
              (.37, [.52]),
              (.32, <double>[]),
            ],
          };
    final page = Size(
      size.width,
      large
          ? scenes.length * math.max(200, 170 * text)
          : scenes.length == 3 && !isTV
          ? size.height * .7
          : size.height,
    );
    final panels = panelsOf(
      page,
      rows,
      gutter: isTV ? 12 : 10,
      lean: isTV ? 36 : 22,
      tilt: isTV ? 0 : 18,
    );
    var next = 0;
    return SizedBox.fromSize(
      size: page,
      child: Stack(
        children: [
          for (final row in panels)
            for (final (i, corners) in row.indexed)
              _Panel(
                key: ValueKey('scene-$next'),
                scene: scenes[next++],
                corners: corners,
                place: row.length == 1
                    ? _Place.alone
                    : i == 0
                    ? _Place.first
                    : i == row.length - 1
                    ? _Place.last
                    : _Place.middle,
                seasons: details.seasons,
                onOpen: details.onScene,
              ),
        ],
      ),
    );
  }
}

enum _Place { alone, first, middle, last }

class _Panel extends StatefulWidget {
  const _Panel({
    super.key,
    required this.scene,
    required this.corners,
    required this.place,
    required this.seasons,
    required this.onOpen,
  });
  final Scene scene;
  final Corners corners;
  final _Place place;

  /// Whether the page has episodes of more than one season.
  final bool seasons;
  final void Function(Scene) onOpen;

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  bool focused = false;

  @override
  Widget build(BuildContext context) {
    final isTV = AppLayout.tvOf(context);
    final scene = widget.scene, place = widget.place;
    final (a, b, c, d) = widget.corners;
    final box = Rect.fromLTRB(
      math.min(a.dx, d.dx),
      math.min(a.dy, b.dy),
      math.max(b.dx, c.dx),
      math.max(c.dy, d.dy),
    );
    final shape = [
      for (final p in [a, b, c, d]) p - box.topLeft,
    ];
    final inset = isTV ? 14.0 : 10.0;
    // How far a leaning side comes in where the number and the caption are.
    final comesIn = (a.dx - d.dx).abs(), goesIn = (b.dx - c.dx).abs();
    final narrow = box.width < (isTV ? 420 : 280);
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.25;
    final words = storyLine(scene.words, most: narrow || large ? 78 : 125);
    final mark = isTV ? 26.0 : 22.0;
    final where = widget.seasons
        ? 'S${scene.season}E${scene.episode}'
        : tr('Episode {episode}', {'episode': scene.episode});
    return Positioned.fromRect(
      rect: box,
      child: CustomPaint(
        foregroundPainter: focused ? _Ring(shape) : null,
        child: ClipPath(
          clipper: _Cut(shape),
          child: FocusBox(
            isTV: isTV,
            frameGap: 0,
            showFocusBorder: false,
            semanticLabel: '$where. $words',
            onFocusChanged: (on) =>
                setState(() => focused = on && FocusRings.show),
            onPressed: () => widget.onOpen(scene),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(
                  scene.still,
                  width: box.width,
                  height: box.height,
                  banner: box.width > 300,
                ),
                Positioned(
                  top: math.max(shape[0].dy, shape[1].dy) + inset - 2,
                  left: place == _Place.first ? inset - 2 : null,
                  right: place == _Place.first
                      ? null
                      : inset - 2 + (place == _Place.middle ? goesIn * .3 : 0),
                  child: _Number(scene, season: widget.seasons, size: mark),
                ),
                Positioned(
                  left: place == _Place.last ? null : inset + comesIn * .45,
                  right: place == _Place.last ? inset : null,
                  bottom: inset,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth:
                          (box.width - comesIn - goesIn - 2 * inset) *
                          (narrow || large ? 1 : .74),
                      maxHeight: math.max(
                        40,
                        box.height - 2 * inset - mark * 1.5 - 8,
                      ),
                    ),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: isTV ? 14 : 10,
                        vertical: isTV ? 9 : 7,
                      ),
                      decoration: BoxDecoration(
                        color: bg85,
                        border: Border.all(color: fgBright, width: 1.5),
                      ),
                      child: Text(
                        words,
                        overflow: TextOverflow.fade,
                        style: roleStyle(
                          context,
                          TextRole.meta,
                          color: fgBright,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The episode in the corner of its panel: 八, 十二, or in plain figures from
/// a hundred on and where seasons mix.
class _Number extends StatelessWidget {
  const _Number(this.scene, {required this.season, required this.size});
  final Scene scene;
  final bool season;
  final double size;

  @override
  Widget build(BuildContext context) {
    final kanji = season ? '' : kanjiNumber(scene.episode);
    return Container(
      color: bgDeep,
      constraints: BoxConstraints(minWidth: size * 1.5, minHeight: size * 1.5),
      padding: EdgeInsets.symmetric(
        horizontal: kanji.isEmpty ? 8 : 4,
        vertical: 4,
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: kanji.isEmpty
            ? Text(
                season
                    ? 'S${scene.season}E${scene.episode}'
                    : '${scene.episode}',
                textScaler: TextScaler.noScaling,
                style: mono.copyWith(
                  fontSize: size * .7,
                  fontWeight: FontWeight.w700,
                  color: context.accent,
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final letter in kanji.split(''))
                    KanjiMark(letter, size: size),
                ],
              ),
      ),
    );
  }
}

Path _outline(List<Offset> shape) => Path()..addPolygon(shape, true);

class _Cut extends CustomClipper<Path> {
  const _Cut(this.shape);
  final List<Offset> shape;
  @override
  Path getClip(Size size) => _outline(shape);
  @override
  bool shouldReclip(_Cut old) => old.shape != shape;
}

/// The focus ring along the sides of a panel.
class _Ring extends CustomPainter {
  const _Ring(this.shape);
  final List<Offset> shape;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    _outline(shape),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = fgBright,
  );
  @override
  bool shouldRepaint(_Ring old) => old.shape != shape;
}

/// The way to the page, on the page of the show.
class StoryStrip extends StatelessWidget {
  const StoryStrip(this.details, {super.key});
  final StoryDetails details;

  @override
  Widget build(BuildContext context) {
    final isTV = AppLayout.tvOf(context);
    final scenes = details.story.scenes;
    const height = 76.0, width = 104.0;
    final panels = panelsOf(
      const Size(width, height),
      const [
        (1, [.5]),
      ],
      gutter: 3,
      lean: 12,
    ).single;
    return FrameOutdent(
      child: FocusBox(
        key: const Key('story-so-far'),
        isTV: isTV,
        radius: KageRadius.md,
        onPressed: () => Navigator.push(
          context,
          OtakaseRoute<void>(builder: (_) => StoryPage(details, isTV: isTV)),
        ),
        child: Container(
          decoration: BoxDecoration(
            color: panel,
            border: Border.all(color: goldRest),
            borderRadius: BorderRadius.circular(KageRadius.md),
          ),
          clipBehavior: Clip.antiAlias,
          constraints: const BoxConstraints(minHeight: height),
          child: Row(
            children: [
              SizedBox(
                width: width,
                height: height,
                child: Stack(
                  children: [
                    for (final (i, (a, b, c, d)) in panels.indexed)
                      Positioned.fill(
                        child: ClipPath(
                          clipper: _Cut([a, b, c, d]),
                          child: Align(
                            alignment: i == 0
                                ? Alignment.centerLeft
                                : Alignment.centerRight,
                            child: CoverImage(
                              (i == 0 ? scenes.first : scenes.last).still,
                              width: width * .58,
                              height: height,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tr('Story so far'),
                        style: roleStyle(
                          context,
                          TextRole.body,
                          color: fgBright,
                          weight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        tr('{capital} since {last}', {
                          'capital': _capital(details.story.away),
                          'last': details.last,
                        }),
                        style: roleStyle(context, TextRole.meta),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: KageSpace.s2),
              const KanjiMark('前', size: 30),
              const SizedBox(width: 16),
            ],
          ),
        ),
      ),
    );
  }

  static String _capital(String words) =>
      '${words[0].toUpperCase()}${words.substring(1)}';
}
