import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../desktop/desktop_core.dart';
import '../desktop/top_bar.dart';
import '../desktop/window_frame.dart';
import '../services.dart';
import 'app_shell.dart' show Brand, TVTopBar, rootTabs;
import 'book_spine.dart';
import 'components.dart';
import 'device_status.dart';
import 'episode_controls.dart';
import 'glide.dart';
import 'gold.dart';
import '../words/words.dart';

/// A length in minutes, as "2 h 49 min".
String lengthText(int minutes) {
  final hours = minutes ~/ 60, rest = minutes % 60;
  return hours == 0
      ? tr('{minutes} min', {'minutes': minutes})
      : rest == 0
      ? tr('{hours} h', {'hours': hours})
      : tr('{hours} h {minutes} min', {'hours': hours, 'minutes': rest});
}

/// What the head of an [OpenBookPage] shows while it plays on another screen.
class BookPlaying {
  const BookPlaying({
    required this.screen,
    required this.controls,
    this.episode,
    this.still = '',
  });

  /// Which screen, in place of the facts.
  final Widget screen;

  /// Which episode, under the title; null for a film.
  final Widget? episode;

  /// In place of the buttons.
  final Widget controls;

  /// The picture of the episode behind the book, empty while it has none.
  final String still;
}

/// The page of one anime, series or film: it stands there as a book, like on
/// Home and in "Who's watching?", with what it is about and what to do with
/// it beside the cover, and [sections] such as its episodes below.
class OpenBookPage extends StatelessWidget {
  const OpenBookPage({
    super.key,
    required this.services,
    required this.isTV,
    required this.backKey,
    required this.title,
    required this.cover,
    required this.banner,
    required this.actions,
    required this.sections,
    this.nativeTitle = '',
    this.facts = const [],
    this.overview = '',
    this.state = '',
    this.story,
    this.heroTag,
    this.playing,
  });
  final AppServices services;
  final bool isTV;
  final Key backKey;
  final String title, nativeTitle, cover, banner, overview;

  /// Year, length, studio and score.
  final List<String> facts;

  /// How far a film was watched, in gold after the facts.
  final String state;

  /// The cover a card on the page before turns into.
  final Object? heroTag;
  final Widget actions;

  /// Set while it plays on another screen.
  final BookPlaying? playing;

  /// The way to what happened so far, for someone who comes back. It stands
  /// in place of the overview, or under the actions on a phone.
  final Widget? story;
  final List<Widget> sections;

  bool get wide => isTV || isDesktop;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: ScrollClearance(
          top: !wide
              ? 0
              : isDesktop
              ? DesktopTopBar.extent(context)
              : tvHeaderExtent(context) + 12,
          child: ListView(
            padding: EdgeInsets.only(bottom: contentBottom(context)),
            children: [
              if (wide) wideHeader(context) else phoneHeader(context),
              ...sections,
            ],
          ),
        ),
      ),
      if (wide) Positioned(top: 0, left: 0, right: 0, child: topBar(context)),
    ],
  );

  Widget back(BuildContext context) => IconButton(
    key: backKey,
    tooltip: tr('Back'),
    onPressed: () => Navigator.pop(context),
    icon: const Icon(LucideIcons.arrowLeft, color: fgBright),
  );

  /// The main tabs; picking one leaves the page for it.
  Widget topBar(BuildContext context) {
    final tabs = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rootTabs.length; i++) ...[
          DesktopTab(
            key: ValueKey('show-nav-${rootTabs[i]}'),
            label: tr(rootTabs[i]),
            selected: services.root == i,
            onPressed: () {
              Navigator.popUntil(context, (r) => r.isFirst);
              services.selectRoot?.call(i);
            },
          ),
          if (i < rootTabs.length - 1) const SizedBox(width: 14),
        ],
      ],
    );
    return isDesktop
        ? WindowDragArea(
            child: DesktopTopBar(
              leading: back(context),
              brand: const Brand(),
              tabs: tabs,
            ),
          )
        : TVTopBar(leading: back(context), tabs: tabs);
  }

  Widget heading(BuildContext context, double size) => Heading(
    child: Text(
      title,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: display.copyWith(
        fontSize: title.length > 38
            ? size * .66
            : title.length > 20
            ? size * .82
            : size,
        height: 1.08,
      ),
    ),
  );

  Widget book(double height) => OpenBook(
    title: title,
    nativeTitle: nativeTitle,
    cover: cover,
    height: height,
    heroTag: heroTag,
  );

  /// The buttons, or the controls in their place.
  Widget controls(BuildContext context) {
    final child = playing?.controls ?? actions;
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: KageMotion.base,
      curve: KageMotion.enter,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.none,
      child: child,
    );
  }

  Widget backdrop({required bool wide}) => switch (playing?.still) {
    final still? when still.isNotEmpty => _Backdrop(
      banner: still,
      cover: cover,
      wide: wide,
    ),
    _ => _Backdrop(banner: banner, cover: cover, wide: wide),
  };

  Widget phoneHeader(BuildContext context) {
    final top = math.max(25.0, MediaQuery.viewPaddingOf(context).top);
    final width = MediaQuery.sizeOf(context).width;
    // The facts keep room for "12 episodes" beside the book, or go under the
    // title where large text needs more.
    final beside = MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    final height = math.min(
      264.0,
      (width - 40 - 16 - (beside ? 104 : 0)) / OpenBook.aspect,
    );
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: top + 56 + height + 60,
          child: backdrop(wide: false),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, top + 56, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  book(height),
                  if (beside) ...[
                    const SizedBox(width: 16),
                    Expanded(
                      child:
                          playing?.screen ??
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final fact in facts)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: _Facts([fact]),
                                ),
                              if (state.isNotEmpty)
                                _Facts(const [], state: state),
                            ],
                          ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),
              heading(context, 36),
              if (!beside) ...[
                const SizedBox(height: 8),
                playing?.screen ?? _Facts(facts, state: state, maxLines: 4),
              ],
              if (playing?.episode case final episode?) ...[
                const SizedBox(height: 6),
                episode,
              ],
              SizedBox(height: playing == null ? 16 : 6),
              controls(context),
              if (story case final story? when playing == null) ...[
                const SizedBox(height: KageSpace.s2),
                story,
              ],
            ],
          ),
        ),
        Positioned(top: top, left: 8, child: back(context)),
        Positioned(
          top: top,
          right: 20,
          // As tall as the back button, so both are in line.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: const Center(widthFactor: 1, child: TopBarEnd()),
          ),
        ),
      ],
    );
  }

  Widget wideHeader(BuildContext context) {
    final height = isDesktop ? 450.0 : 380.0;
    return Stack(
      children: [
        Positioned.fill(child: backdrop(wide: true)),
        Padding(
          padding: EdgeInsets.fromLTRB(
            48,
            isDesktop
                ? DesktopTopBar.extent(context) + 32
                : tvHeaderExtent(context) + 8,
            48,
            0,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              book(height),
              const SizedBox(width: 48),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (playing case final playing?) ...[
                      playing.screen,
                      const SizedBox(height: 6),
                    ],
                    // Over the dark part of the picture only.
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: heading(context, isDesktop ? 68 : 60),
                    ),
                    if (playing?.episode case final episode?) ...[
                      const SizedBox(height: 10),
                      episode,
                    ],
                    if (playing == null) ...[
                      const SizedBox(height: 14),
                      _Facts(facts, state: state),
                    ],
                    if (playing != null)
                      const SizedBox.shrink()
                    else if (story case final story?) ...[
                      const SizedBox(height: 14),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: story,
                      ),
                    ] else if (overview.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 860),
                        child: Text(
                          overview,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: uiStyle(context, size: 18, height: 1.45),
                        ),
                      ),
                    ],
                    SizedBox(height: playing == null ? 22 : 12),
                    controls(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A book standing open at its cover: the title down its spine, and the mark
/// of the app at the foot of it.
class OpenBook extends StatelessWidget {
  const OpenBook({
    super.key,
    required this.title,
    required this.cover,
    required this.height,
    this.nativeTitle = '',
    this.heroTag,
  });
  final String title, nativeTitle, cover;
  final double height;
  final Object? heroTag;

  static const _spine = .17, _cover = .67;

  /// How wide it is for its height.
  static const aspect = _spine + _cover;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    width: height * aspect,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: bgDeep,
      borderRadius: BorderRadius.circular(KageRadius.spine),
      boxShadow: const [
        BoxShadow(color: scrim, blurRadius: 34, offset: Offset(14, 16)),
      ],
    ),
    child: Row(
      children: [
        Container(
          width: height * _spine,
          decoration: const BoxDecoration(
            border: Border(right: BorderSide(color: hairline)),
            gradient: LinearGradient(
              colors: [bgDeep, panel, bgDeep],
              stops: [0, .55, 1],
            ),
          ),
          padding: EdgeInsets.symmetric(vertical: height * .05),
          child: Column(
            children: [
              Expanded(child: LayoutBuilder(builder: name)),
              SizedBox(height: height * .03),
              MediaQuery.withNoTextScaling(
                child: KanjiMark('任', size: height * .08),
              ),
            ],
          ),
        ),
        Expanded(
          child: HeroMode(
            enabled: heroTag != null,
            child: Hero(
              tag: heroTag ?? this,
              child: CoverImage(cover, width: height * _cover, height: height),
            ),
          ),
        ),
      ],
    ),
  );

  Widget name(BuildContext context, BoxConstraints box) {
    if (nativeTitle.trim().isNotEmpty) {
      final letters = nativeTitle.trim().characters;
      final size = (box.maxHeight / letters.length / 1.2).clamp(
        height * .045,
        height * .065,
      );
      final fits = (box.maxHeight / (size * 1.2)).floor();
      return ExcludeSemantics(
        child: Text(
          letters.take(fits).join('\n'),
          textAlign: TextAlign.center,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: 'NotoSansJP',
            fontSize: size,
            height: 1.2,
            color: fgBright,
          ),
        ),
      );
    }
    // The letters are as large as the name lets them, and a long name stops
    // after a whole word.
    final most = height * .07, least = height * .052;
    final words = title.split(':').first.trim().split(' ');
    while (words.length > 1 && words.join(' ').length * least > box.maxHeight) {
      words.removeLast();
    }
    final word = words.join(' ').characters;
    final step = (box.maxHeight / math.max(1, word.length)).clamp(least, most);
    return Align(
      alignment: Alignment.topCenter,
      child: SpineLetters(
        word.take((box.maxHeight / step).floor()).string,
        step: step,
      ),
    );
  }
}

/// The picture behind the book, dark where words stand on it.
class _Backdrop extends StatelessWidget {
  const _Backdrop({
    required this.banner,
    required this.cover,
    required this.wide,
  });
  final String banner, cover;
  final bool wide;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: LayoutBuilder(
      builder: (context, box) => Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: bgDeep),
          // Stops short of the bottom, where a scaled page would show the
          // picture through the edge of what covers it.
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: banner.isNotEmpty
                ? CoverImage(
                    banner,
                    width: box.maxWidth,
                    height: box.maxHeight,
                    banner: true,
                  )
                : Opacity(
                    opacity: .5,
                    child: Transform.scale(
                      scale: 1.2,
                      child: CoverImage(
                        cover,
                        width: box.maxWidth,
                        height: box.maxHeight,
                        alignment: const Alignment(0, -.3),
                        wash: true,
                      ),
                    ),
                  ),
          ),
          if (wide)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: const [bg90, bg85, bg25],
                  // The buttons of a computer can take two rows, which lifts
                  // a long title to where the lower shade does not reach.
                  stops: [.2, isDesktop ? .7 : .55, 1],
                ),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: wide
                    ? const [bgClear, bgClear, bg]
                    : const [bg85, bg60, bg],
                stops: const [0, .5, .98],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Facts extends StatelessWidget {
  const _Facts(this.parts, {this.state = '', this.maxLines = 2});
  final List<String> parts;
  final String state;
  final int maxLines;
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        for (final (i, part) in parts.indexed) ...[
          if (i > 0) const TextSpan(text: ' · '),
          if (part.startsWith('★'))
            TextSpan(
              children: [
                const TextSpan(
                  text: '★',
                  style: TextStyle(color: sealGold),
                ),
                TextSpan(text: part.substring(1)),
              ],
            )
          else
            TextSpan(text: part),
        ],
        if (state.isNotEmpty) ...[
          if (parts.isNotEmpty) const TextSpan(text: ' · '),
          TextSpan(
            text: state,
            style: const TextStyle(
              color: sealGold,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    ),
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: uiStyle(context, size: 15, height: 1.3),
  );
}

/// All that is known about a title: on a phone at the end of its page, on a
/// TV and a computer behind a button.
class TitleAbout extends StatelessWidget {
  const TitleAbout({
    super.key,
    required this.overview,
    required this.facts,
    this.tagline = '',
    this.lines,
  });
  final String overview, tagline;
  final Map<String, String> facts;

  /// Lines of the text before More; null shows all of it.
  final int? lines;

  bool get isEmpty => overview.isEmpty && facts.values.every((v) => v.isEmpty);

  /// The same on a panel of its own.
  Widget page() => Scaffold(
    appBar: AppBar(leading: const AppBackButton(), title: Text(tr('About'))),
    body: ListView(padding: const EdgeInsets.all(24), children: [this]),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (tagline.isNotEmpty) ...[
        Text(
          tagline,
          style: uiStyle(context, weight: FontWeight.w600, color: fgBright),
        ),
        const SizedBox(height: KageSpace.s2),
      ],
      if (lines case final lines?)
        Synopsis(overview, lines: lines)
      else if (overview.isNotEmpty)
        Text(overview, style: uiStyle(context, height: 1.5)),
      const SizedBox(height: KageSpace.s3),
      for (final MapEntry(:key, :value) in facts.entries)
        if (value.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$key  ',
                    style: const TextStyle(color: muted),
                  ),
                  TextSpan(text: value),
                ],
              ),
              style: uiStyle(context, size: 15),
            ),
          ),
    ],
  );
}

/// That on a phone's page, under a heading of its own.
class AboutSection extends StatelessWidget {
  const AboutSection(this.about, {super.key});
  final TitleAbout about;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(tr('About')),
        const SizedBox(height: KageSpace.s2),
        about,
      ],
    ),
  );
}

/// The heading over the episodes: how many are watched, and [tools].
class EpisodesHeading extends StatelessWidget {
  const EpisodesHeading({
    super.key,
    required this.isTV,
    this.count = '',
    this.tools = const [],
  });
  final bool isTV;
  final String count;
  final List<Widget> tools;
  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    final words = Wrap(
      spacing: 14,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SectionLabel(tr('Episodes')),
        if (count.isNotEmpty)
          Text(count, style: uiStyle(context, size: 15, color: muted)),
      ],
    );
    final text = MediaQuery.textScalerOf(context);
    final under = text.scale(1) > 1.2 && !wide;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: wide ? 48 : 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: LayoutBuilder(
          builder: (context, box) {
            // Long words get smaller before "Episodes" runs out of room.
            final side = ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.max(
                  0,
                  box.maxWidth - (under ? 0 : text.scale(110)),
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isTV && !isDesktop)
                      Text(
                        tr('Hold OK on an episode for more'),
                        style: uiStyle(context, color: muted),
                      ),
                    ...tools,
                  ],
                ),
              ),
            );
            return under
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [words, if (tools.isNotEmpty) side],
                  )
                : Row(
                    children: [
                      Expanded(child: words),
                      side,
                    ],
                  );
          },
        ),
      ),
    );
  }
}

/// The episodes side by side behind a spine that stays while they pass. It
/// opens at the one to watch next, and builds only what is near.
class EpisodeShelf extends StatefulWidget {
  const EpisodeShelf({
    super.key,
    required this.isTV,
    required this.id,
    required this.count,
    required this.start,
    required this.spine,
    required this.still,
    this.spineFocus = false,
  });
  final bool isTV;

  /// Keeps the place of one show's shelf apart from another's.
  final String id;
  final int count;

  /// The place of the episode to open at.
  final int start;
  final Widget Function(double height) spine;
  final Widget Function(int index, double width) still;

  /// The spine can be pressed, so Left from the first episode goes there.
  final bool spineFocus;
  @override
  State<EpisodeShelf> createState() => EpisodeShelfState();
}

class EpisodeShelfState extends State<EpisodeShelf> {
  ScrollController? scroll;
  double extent = 0, room = 0, padding = 0;

  /// Where the shelf was opened, to tell whether the viewer moved it.
  double placed = 0;

  @override
  void dispose() {
    scroll?.dispose();
    super.dispose();
  }

  bool get wide => widget.isTV || isDesktop;

  /// Where the shelf has to be for [index] to stand after the spine. A wide
  /// screen keeps the one before it in sight.
  double offsetOf(int index) {
    final most = padding * 2 + widget.count * extent - gap - room;
    final at = (index - (wide ? 1 : 0)) * extent;
    return at.clamp(0, math.max(0, most)).toDouble();
  }

  double get gap => wide ? 22 : 12;

  /// Brings [index] onto the screen, unless it is there already.
  Future<void> show(int index) async {
    if (scroll case final scroll? when scroll.hasClients) {
      final position = scroll.position;
      final at = padding + index * extent, from = Glide.restOf(position);
      if (at < from || at + extent - gap > from + room) {
        final to = offsetOf(index), way = to - position.pixels;
        final still = MediaQuery.disableAnimationsOf(context);
        // Of a long way only the last screen goes by.
        if (!still && way.abs() > room) position.jumpTo(to - way.sign * room);
        Glide.to(position, to, still: still);
      }
    }
    await WidgetsBinding.instance.endOfFrame;
  }

  @override
  void didUpdateWidget(EpisodeShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      // Another season opens at a place of its own.
      final old = this.scroll;
      WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      this.scroll = null;
      return;
    }
    final scroll = this.scroll;
    if (oldWidget.start == widget.start ||
        scroll == null ||
        !scroll.hasClients) {
      return;
    }
    // Follow the episode to watch next, unless the shelf was moved.
    if ((scroll.offset - placed).abs() > 1) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(placed = offsetOf(widget.start));
      }
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = wide ? 48.0 : 20.0;
      final text = MediaQuery.textScalerOf(context).scale(1);
      // Two lines of name and the line under them.
      final words = text * (wide ? (isDesktop ? 84 : 98) : 78);
      double widthFor(double spine) => isDesktop
          ? fittedCardWidth(
              box.maxWidth - side * 2 - spine - gap,
              300,
              padding: 0,
              gap: gap,
            )
          : widget.isTV
          ? 300
          : math.min(232, box.maxWidth * .6);
      // The spine is as tall as a still with its words, and so as wide as
      // that needs; the stills share what is left.
      var spine = 48.0, width = widthFor(spine), height = 0.0;
      for (var i = 0; i < 2; i++) {
        height = width * 9 / 16 + words;
        spine = math.max(48, BookSpine.widthOf(height));
        width = widthFor(spine);
      }
      extent = width + gap;
      // Room for the focus frame, inside the edge the stills pass under.
      padding = 10;
      final left = side + spine + gap - padding;
      room = box.maxWidth - left;
      final first = widget.spineFocus ? 1 : 0;
      final scroll = this.scroll ??= ScrollController(
        initialScrollOffset: placed = offsetOf(widget.start),
      );
      return RemoteFocusRow(
        isTV: widget.isTV,
        controller: scroll,
        itemCount: widget.count + first,
        place: (i) {
          final index = i - first;
          // The spine stays where it is.
          if (index < 0) return null;
          final at = padding + index * extent;
          return (at - padding, at + width);
        },
        child: SizedBox(
          height: height + 26,
          child: Stack(
            children: [
              Positioned(
                left: left,
                right: 0,
                top: 0,
                bottom: 0,
                child: ListView.builder(
                  key: PageStorageKey('episodes-${widget.id}'),
                  controller: scroll,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.fromLTRB(padding, 14, padding, 0),
                  itemCount: widget.count,
                  itemExtent: extent,
                  itemBuilder: (_, i) => Align(
                    alignment: Alignment.topLeft,
                    child: RemoteFocusItem(
                      index: i + first,
                      child: RevealArea(
                        child: SizedBox(
                          width: width,
                          child: widget.still(i, width),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: side,
                top: 14,
                width: spine,
                height: height,
                child: RemoteFocusItem(index: 0, child: widget.spine(height)),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// One episode on the shelf: its still, dark behind a gold 済 once watched,
/// with its number, name and state under it.
class EpisodeStill extends StatelessWidget {
  const EpisodeStill({
    super.key,
    required this.number,
    required this.name,
    required this.state,
    required this.width,
    required this.art,
    required this.isTV,
    required this.focusNode,
    required this.onPlay,
    required this.onMore,
    this.seen = false,
    this.current = false,
    this.resumed = false,
    this.hidden = false,
    this.playing = false,
  });
  final int number;

  /// Empty while it has none, or none to show yet.
  final String name;
  final String state;
  final double width;
  final Widget art;

  /// The one to watch next, and whether it was already started.
  final bool current, resumed;

  /// It plays on another screen now.
  final bool playing;
  final bool seen, hidden, isTV;
  final FocusNode focusNode;
  final VoidCallback onPlay, onMore;

  @override
  Widget build(BuildContext context) {
    final wide = isTV || isDesktop;
    final height = width * 9 / 16;
    final label = name.isEmpty
        ? tr('Episode {number}', {'number': number})
        : '$number. $name';
    final words = uiStyle(
      context,
      weight: FontWeight.w600,
      height: 1.3,
      color: current ? fgBright : fg,
    );
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(KageRadius.md),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            SpoilerArt(hidden: hidden, child: art),
            if (seen && !playing) ...[
              ColoredBox(color: bgDeep.withValues(alpha: .6)),
              Center(child: WatchedStamp(size: height * .36)),
            ],
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            CardMenu(
              onMenu: onMore,
              child: FocusBox(
                focusNode: focusNode,
                isTV: isTV,
                outsideFrame: true,
                lift: true,
                radius: KageRadius.md,
                semanticLabel:
                    '$label\n${seen || resumed || playing ? state : tr('Not watched')}',
                onPressed: onPlay,
                onLongPress: onMore,
                child: GoldFrame(
                  corners: BorderRadius.circular(KageRadius.md),
                  lit: playing,
                  child: picture,
                ),
              ),
            ),
            // A remote and a keyboard have their own keys for this.
            if (!isTV || isDesktop)
              Positioned(
                top: 0,
                right: 0,
                child: ExcludeFocus(
                  excluding: wide,
                  child: IconButton(
                    key: ValueKey('episode-more-$number'),
                    tooltip: tr('More for episode {number}', {
                      'number': number,
                    }),
                    onPressed: onMore,
                    icon: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: bgDeep70,
                        borderRadius: BorderRadius.circular(KageRadius.full),
                      ),
                      child: const Icon(
                        LucideIcons.ellipsis,
                        size: 20,
                        color: fgBright,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: wide ? 14 : 10),
        // The still's own name already has all of this.
        ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (name.isNotEmpty) ...[
                    Text(
                      '$number',
                      style: words.copyWith(
                        color: current ? context.accentText : muted,
                      ),
                    ),
                    const SizedBox(width: 9),
                  ],
                  Expanded(
                    child: Text(
                      name.isEmpty
                          ? tr('Episode {number}', {'number': number})
                          : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: words,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                state,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: uiStyle(
                  context,
                  size: 15,
                  color: resumed || playing ? sealGold : muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The spine before the episodes. Pressing it opens a menu of the [seasons]
/// and what can be done with the one that is open; without either it only
/// says what stands behind it.
class SeasonSpine extends StatefulWidget {
  const SeasonSpine({
    super.key,
    required this.isTV,
    required this.kanji,
    required this.name,
    required this.height,
    this.seasons = const {},
    this.season = 0,
    this.onSeason,
    this.onWatched,
  });
  final bool isTV;
  final String kanji, name;
  final double height;

  /// Every season with its number of episodes.
  final Map<int, int> seasons;
  final int season;
  final ValueChanged<int>? onSeason;

  /// Marks the open season watched; null when it already is.
  final VoidCallback? onWatched;
  bool get menu => seasons.length > 1 || onWatched != null;
  @override
  State<SeasonSpine> createState() => _SeasonSpineState();
}

class _SeasonSpineState extends State<SeasonSpine> {
  final place = GlobalKey();
  final focus = FocusNode(debugLabel: 'Season');
  bool open = false;

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Future<void> choose() async {
    setState(() => open = true);
    PopupMenuItem<int> row(int value, Widget child) => PopupMenuItem(
      key: value < 0 ? const Key('season-watched') : ValueKey('season-$value'),
      value: value,
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: child,
    );
    final picked = await openSpineMenu<int>(
      context,
      [
        for (final MapEntry(:key, :value) in widget.seasons.entries)
          row(
            key,
            SpineMenuRow(
              kanji: '$key',
              name: tr('Season {key}', {'key': key}),
              count: value,
              selected: key == widget.season,
            ),
          ),
        if (widget.onWatched != null)
          row(
            -1,
            SpineMenuRow(
              icon: LucideIcons.checkCheck,
              name: tr('Mark season watched'),
            ),
          ),
      ],
      from: placeOf(context, place),
      gap: widget.isTV ? 22 : 12,
      width: widget.isTV ? 320 : 260,
    );
    if (!mounted) return;
    setState(() => open = false);
    if (picked != null) {
      picked < 0 ? widget.onWatched!() : widget.onSeason?.call(picked);
    }
    // The page behind a menu takes no focus until the frame after it closes.
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final spine = BookSpine(
      key: place,
      kanji: widget.kanji,
      name: widget.name,
      letters: 'episodes'.length,
      height: widget.height,
      menu: widget.menu,
      open: open,
    );
    if (!widget.menu) return ExcludeSemantics(child: spine);
    return FocusBox(
      key: const Key('season-spine'),
      isTV: widget.isTV,
      focusNode: focus,
      outsideFrame: true,
      radius: KageRadius.poster,
      semanticLabel: '${widget.name} ${widget.kanji}',
      semanticHint: tr('Choose a season'),
      onPressed: () => unawaited(choose()),
      child: spine,
    );
  }
}
