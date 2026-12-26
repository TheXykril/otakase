// The whole story: the seasons, films and side stories of one anime on one
// shelf, in the order to watch them, with what was seen already.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;

import '../data/models.dart';
import '../data/whole_story.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import '../player.dart';
import '../services.dart';
import 'components.dart';
import 'open_book.dart' show lengthText;
import 'profile_books.dart' show BooksHeader;

/// How far this profile is with [anime], from the device and its lists.
Seen seenOf(AppServices services, Anime anime) {
  final listed = services.tracking.mergedCached(anime);
  final episodes = math.max(
    services.store.entry(anime)?.watched.length ?? 0,
    listed?.progress ?? 0,
  );
  return (
    episodes: episodes,
    done:
        const {'COMPLETED', 'REPEATING'}.contains(listed?.status) ||
        services.store.text('LocalStatus.${anime.key}') == 'COMPLETED' ||
        anime.episodes > 0 && episodes >= anime.episodes,
  );
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

String _count(int n, String one, [String? more]) =>
    n == 1 ? '1 $one' : '$n ${more ?? '${one}s'}';

/// "TV, 26 episodes", "Film, 1 h 57 min", or when it comes out. Under a book
/// it is [short].
String partFacts(StoryPart part, {bool short = false}) {
  final (y, month, day) = part.released;
  if (!part.out) {
    if (y == 0) return 'No date yet';
    if (month == 0) return short ? '$y' : 'Comes in $y';
    final name = _months[month - 1];
    if (short) return [if (day > 0) day, name.substring(0, 3), y].join(' ');
    return day == 0 ? 'Comes in $name $y' : 'Comes on $day $name $y';
  }
  final anime = part.anime;
  final kind = part.film ? 'Film' : anime.formatLabel;
  final count = anime.episodes > 0 ? anime.episodes : anime.airedEpisodes;
  return [
    kind,
    if (count == 1 && anime.duration > 0)
      lengthText(anime.duration)
    else if (count > 0)
      _count(count, 'episode'),
    if (!short && y > 0) '$y',
  ].join(', ');
}

/// "30 episodes and one film".
String partsLeft(int episodes, int films) => [
  if (episodes > 0) _count(episodes, 'episode'),
  if (films == 1) 'one film' else if (films > 1) '$films films',
].join(' and ');

class WholeStoryPage extends StatefulWidget {
  const WholeStoryPage({
    super.key,
    required this.services,
    required this.story,
    required this.from,
    required this.isTV,
    required this.onOpen,
  });
  final AppServices services;
  final WholeStory story;

  /// The part that led here.
  final Anime from;
  final bool isTV;
  final void Function(Anime) onOpen;

  @override
  State<WholeStoryPage> createState() => _WholeStoryPageState();
}

class _WholeStoryPageState extends State<WholeStoryPage> {
  WholeStory get story => widget.story;
  AppServices get services => widget.services;
  bool get wide => widget.isTV || isDesktop;

  /// More side stories than parts would bury the story, so those wait until
  /// they are asked for.
  late bool sides =
      story.parts.length - story.main.length <=
          math.max(4, story.main.length) ||
      (story.part(widget.from)?.side ?? false);

  List<StoryPart> get shown => sides ? story.parts : story.main;

  final scroll = ScrollController();

  /// Around the part to play next, which a long story opens at.
  final nextKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => showNext());
  }

  void showNext() {
    final target = nextKey.currentContext?.findRenderObject();
    if (target == null || !scroll.hasClients) return;
    final end = RenderAbstractViewport.of(target).getOffsetToReveal(target, 1);
    if (end.offset <= scroll.offset) return;
    unawaited(scroll.position.ensureVisible(target, alignment: .5));
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void open(StoryPart part) => widget.onOpen(part.anime);

  void play(StoryPart part, int episode) => unawaited(
    Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => PlayerPage(
          services: services,
          anime: part.anime,
          episode: episode,
          isTV: widget.isTV,
          mode: services.store.text('SubOrDub'),
        ),
      ),
    ),
  );

  String placeOf(StoryPlace place) {
    final here = place.next ?? story.main.lastWhere(place.begun);
    return 'part ${here.number} of ${story.main.length}';
  }

  String same(StoryPart part, StoryPart other, StoryPlace place) {
    final what = other.film ? 'the film' : other.name;
    return place.done(other)
        ? 'Same story, you saw $what'
        : 'Same story as $what';
  }

  /// The words under two books, which have no room for a long name.
  String tie(StoryPart part, StoryPart other, StoryPlace place) {
    if (other.film || other.name.length <= 12) return same(part, other, place);
    return place.done(other)
        ? 'Same story, you saw it already'
        : 'Both tell the same story';
  }

  /// What a screen reader says for [part].
  String said(StoryPart part, StoryPlace place) => [
    part.side ? 'Side story' : 'Part ${part.number}',
    part.name,
    if (place.sameAs(part) case final other?)
      same(part, other, place)
    else
      partFacts(part),
    if (place.done(part)) 'Watched',
  ].join('. ');

  Widget? playButton(StoryPlace place) {
    final next = place.next;
    if (next == null) return null;
    final episode = place.episode(next);
    return AppButton(
      key: const Key('whole-story-play'),
      label: next.anime.episodes == 1
          ? 'Play part ${next.number}'
          : 'Play part ${next.number}, episode $episode',
      icon: LucideIcons.play,
      filled: true,
      isTV: widget.isTV,
      autofocus: widget.isTV,
      onPressed: () => play(next, episode),
    );
  }

  Widget remaining(StoryPlace place) {
    final left = place.left;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          place.next == null
              ? 'You have seen all of it that is out'
              : '${lengthText(left.minutes)} to the end of what is out',
          style: roleStyle(
            context,
            TextRole.body,
            color: fgBright,
            weight: FontWeight.w600,
          ),
        ),
        if (place.next != null)
          Text(
            partsLeft(left.episodes, left.films),
            style: roleStyle(context, TextRole.meta),
          ),
      ],
    );
  }

  Widget? sidesChip() => !story.hasSides
      ? null
      : AppChip(
          key: const Key('whole-story-sides'),
          label: 'Side stories',
          selected: sides,
          isTV: widget.isTV,
          onPressed: () => setState(() => sides = !sides),
        );

  /// How much of a part is left to see through: what can be left out and what
  /// is not out yet stand back.
  bool faint(StoryPart part, StoryPlace place) =>
      !part.out || place.sameAs(part) != null;

  Widget words(StoryPart part, StoryPlace place) {
    final other = place.sameAs(part);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          part.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: roleStyle(
            context,
            TextRole.body,
            color: faint(part, place) ? muted : fgBright,
            weight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          other == null || wide && beside(part, other)
              ? partFacts(part, short: wide)
              : 'Same story as ${other.film ? 'the film' : other.name}',
          maxLines: wide ? 1 : 3,
          overflow: TextOverflow.ellipsis,
          style: roleStyle(context, TextRole.meta),
        ),
      ],
    );
  }

  bool beside(StoryPart a, StoryPart b) =>
      (shown.indexOf(a) - shown.indexOf(b)).abs() == 1;

  double lines(TextRole role, int count) {
    final style = roleStyle(context, role);
    return MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        style.height! *
        count;
  }

  /// So that no name breaks inside a word.
  double widestWord(List<StoryPart> parts) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    );
    final style = roleStyle(context, TextRole.body, weight: FontWeight.w600);
    var widest = 0.0;
    for (final word in {for (final p in parts) ...p.name.split(' ')}) {
      painter
        ..text = TextSpan(text: word, style: style)
        ..layout();
      widest = math.max(widest, painter.width);
    }
    painter.dispose();
    return widest.ceilToDouble() + 1;
  }

  /// [room] is what the page leaves for the shelf.
  Widget shelf(StoryPlace place, Size room) {
    final parts = shown;
    const gap = 20.0, lift = 22.0;
    final text = MediaQuery.textScalerOf(context).scale(1);
    final same = [
      for (final (i, part) in parts.indexed)
        if (place.sameAs(part) case final other? when beside(part, other))
          (math.min(i, parts.indexOf(other)), part, other),
    ];
    // The frame around a book, the space under it, and its words.
    final under = 26 + lines(TextRole.body, 2) + lines(TextRole.meta, 1);
    final rest =
        lift + under + (same.isEmpty ? 0 : 18 + lines(TextRole.meta, 1));
    // All of it in view when that leaves the names room, else books as big as
    // the page has room for.
    final double least = math.max(
      (isDesktop ? 148 : 172) * text.clamp(1.0, 1.3),
      math.min(widestWord(parts), 230),
    );
    final all = (room.width - gap * (parts.length - 1)) / parts.length;
    final tall = (room.height - rest) / (.8 * 1.43);
    final double each = math.max(
      least,
      math.min(tall, all >= least ? math.min(all, 250) : 220),
    );
    final spine = each * .2, height = (each - spine) * 1.43;
    final extent = each + gap, total = rest + height;
    return RemoteFocusRow(
      isTV: widget.isTV,
      controller: scroll,
      itemCount: parts.length,
      place: (i) => (
        desktopSide + i * extent - gap,
        desktopSide + i * extent + each + gap,
      ),
      child: SingleChildScrollView(
        controller: scroll,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: desktopSide * 2 + extent * parts.length - gap,
          height: total,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (i, part) in parts.indexed)
                Positioned(
                  left: desktopSide + i * extent,
                  top: identical(part, place.next) ? 0 : lift,
                  width: each,
                  child: RemoteFocusItem(
                    key: identical(part, place.next) ? nextKey : null,
                    index: i,
                    child: RevealArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FrameOutdent(
                            child: FocusBox(
                              key: Key('part-${part.anime.id}'),
                              isTV: true,
                              radius: KageRadius.thumb,
                              semanticLabel: said(part, place),
                              onPressed: () => open(part),
                              child: PartBook(
                                part,
                                width: each,
                                height: height,
                                spine: spine,
                                done: place.done(part),
                                faint: faint(part, place),
                                now: identical(part, place.next),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          ExcludeSemantics(child: words(part, place)),
                        ],
                      ),
                    ),
                  ),
                ),
              for (final (at, part, other) in same)
                Positioned(
                  left: desktopSide + at * extent,
                  top: lift + height + under,
                  width: extent + each,
                  child: ExcludeSemantics(
                    child: _Bracket(tie(part, other, place), inset: each * .2),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget widePage(StoryPlace place) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: desktopSide),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PageHeading('The whole story', '巻'),
                Text(
                  '${story.title}, ${placeOf(place)}',
                  style: roleStyle(context, TextRole.body),
                ),
              ],
            ),
          ),
          const SizedBox(height: KageSpace.s5),
          shelf(
            place,
            Size(
              box.maxWidth - desktopSide * 2,
              box.maxHeight - (isDesktop ? 250 : 262),
            ),
          ),
          const SizedBox(height: KageSpace.s5),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: desktopSide),
            child: Wrap(
              spacing: 28,
              runSpacing: 16,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (playButton(place) case final button?)
                  FrameOutdent(child: button),
                remaining(place),
                ?sidesChip(),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget row(StoryPart part, StoryPlace place) {
    final now = identical(part, place.next), dim = faint(part, place);
    final mark = part.side ? '' : kanjiNumber(part.number);
    return Padding(
      key: now ? nextKey : null,
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: ExcludeSemantics(
              child: Opacity(
                opacity: dim ? .5 : 1,
                child: Column(
                  children: [
                    for (final letter in mark.split(''))
                      KanjiMark(letter, size: mark.length > 1 ? 20 : 26),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: FrameOutdent(
              child: FocusBox(
                key: Key('part-${part.anime.id}'),
                radius: KageRadius.md,
                semanticLabel: said(part, place),
                onPressed: () => open(part),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 82),
                  decoration: BoxDecoration(
                    color: now ? selectedPanel : panel,
                    border: Border.all(color: now ? sealGold : line),
                    borderRadius: BorderRadius.circular(KageRadius.md),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: 58,
                        child: LayoutBuilder(
                          builder: (context, box) => _Cover(
                            part,
                            width: 58,
                            height: box.maxHeight,
                            faint: dim,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(72, 12, 12, 12),
                        child: Row(
                          children: [
                            Expanded(child: words(part, place)),
                            if (place.done(part)) ...[
                              const SizedBox(width: KageSpace.s2),
                              const WatchedStamp(size: 32),
                            ] else if (now) ...[
                              const SizedBox(width: KageSpace.s2),
                              Icon(LucideIcons.play, color: context.accent),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget phonePage(StoryPlace place) => Column(
    children: [
      Expanded(
        child: SingleChildScrollView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PageHeading('The whole story', '巻'),
              Text(
                '${story.title}, ${placeOf(place)}',
                style: roleStyle(context, TextRole.body),
              ),
              const SizedBox(height: KageSpace.s3),
              remaining(place),
              const SizedBox(height: KageSpace.s4),
              if (sidesChip() case final chip?) ...[
                chip,
                const SizedBox(height: KageSpace.s4),
              ],
              for (final part in shown) row(part, place),
            ],
          ),
        ),
      ),
      if (playButton(place) case final button?)
        SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: SizedBox(
            width: double.infinity,
            child: FrameOutdent(child: button),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: bgDeep,
    body: ListenableBuilder(
      listenable: Listenable.merge([services.store, services.tracking]),
      builder: (context, _) {
        final place = StoryPlace(story, (a) => seenOf(services, a));
        return Column(
          children: [
            BooksHeader(isTV: wide, back: true),
            Expanded(child: wide ? widePage(place) : phonePage(place)),
          ],
        );
      },
    ),
  );
}

class _Cover extends StatelessWidget {
  const _Cover(
    this.part, {
    required this.width,
    required this.height,
    this.faint = false,
  });
  final StoryPart part;
  final double width, height;
  final bool faint;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      CoverImage(
        part.anime.coverLarge.isNotEmpty
            ? part.anime.coverLarge
            : part.anime.cover,
        width: width,
        height: height,
      ),
      if (faint) ColoredBox(color: bgDeep.withValues(alpha: .6)),
    ],
  );
}

/// One part as a book: its number on the spine, its cover, and a stamp once
/// it was seen.
class PartBook extends StatelessWidget {
  const PartBook(
    this.part, {
    super.key,
    required this.width,
    required this.height,
    required this.spine,
    this.done = false,
    this.faint = false,
    this.now = false,
  });
  final StoryPart part;
  final double width, height, spine;
  final bool done, faint, now;

  @override
  Widget build(BuildContext context) {
    final mark = part.side ? '' : kanjiNumber(part.number);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: sealPaper,
        borderRadius: BorderRadius.circular(KageRadius.thumb),
      ),
      foregroundDecoration: now
          ? BoxDecoration(
              border: Border.all(color: sealGold, width: 2),
              borderRadius: BorderRadius.circular(KageRadius.thumb),
            )
          : null,
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: spine,
            child: Opacity(
              opacity: faint ? .5 : 1,
              child: Column(
                children: [
                  SizedBox(height: spine * .3),
                  for (final letter in mark.split(''))
                    KanjiMark(letter, size: spine * .62),
                ],
              ),
            ),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _Cover(
                  part,
                  width: width - spine,
                  height: height,
                  faint: faint,
                ),
                if (done)
                  const Positioned(
                    top: 10,
                    right: 10,
                    child: WatchedStamp(size: 40),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ties two books together that tell the same.
class _Bracket extends StatelessWidget {
  const _Bracket(this.words, {required this.inset});
  final String words;
  final double inset;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        height: 12,
        margin: EdgeInsets.symmetric(horizontal: inset),
        decoration: const BoxDecoration(
          border: Border(
            left: BorderSide(color: sealGold, width: 2),
            right: BorderSide(color: sealGold, width: 2),
            bottom: BorderSide(color: sealGold, width: 2),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        words,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: roleStyle(context, TextRole.meta, color: sealGold),
      ),
    ],
  );
}

/// The way to the page, on the page of a part.
class WholeStoryStrip extends StatelessWidget {
  const WholeStoryStrip({
    super.key,
    required this.story,
    required this.from,
    required this.onOpen,
  });
  final WholeStory story;
  final Anime from;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    final part = story.part(from), main = story.main;
    final sides = story.parts.length - main.length;
    return LayoutBuilder(
      builder: (context, box) {
        const height = 76.0, slice = 40.0;
        final parts = part?.side ?? false ? story.parts : main;
        final most = math.max(3, ((box.maxWidth * .42) / slice).floor());
        final here = part == null ? 0 : parts.indexOf(part);
        final first = math.max(
          0,
          math.min(here - most ~/ 2, parts.length - most),
        );
        final near = parts.skip(first).take(most).toList();
        return FrameOutdent(
          child: FocusBox(
            key: const Key('whole-story'),
            isTV: wide,
            radius: KageRadius.md,
            onPressed: onOpen,
            child: Container(
              constraints: const BoxConstraints(minHeight: height),
              decoration: BoxDecoration(
                color: panel,
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(KageRadius.md),
              ),
              clipBehavior: Clip.antiAlias,
              child: Row(
                children: [
                  for (final p in near)
                    Container(
                      width: slice,
                      height: height,
                      padding: const EdgeInsets.only(right: 2),
                      child: _Cover(
                        p,
                        width: slice,
                        height: height,
                        faint: !identical(p, part),
                      ),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'The whole story',
                            style: roleStyle(
                              context,
                              TextRole.body,
                              color: fgBright,
                              weight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            part == null || part.side
                                ? 'Side story of ${story.title}'
                                : main.length == 1
                                ? _count(sides, 'side story', 'side stories')
                                : 'Part ${part.number} of ${main.length}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: roleStyle(context, TextRole.meta),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: KageSpace.s2),
                  const KanjiMark('巻', size: 30),
                  const SizedBox(width: 16),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
