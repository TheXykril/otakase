import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/movies.dart' show genreTitle;
import '../ui/components.dart';
import '../ui/gold.dart';
import '../ui/summoned.dart';
import '../words/words.dart';

/// Side margin of desktop pages, lined up with the logo in the top bar.
const desktopSide = 48.0;

/// One slide of the desktop home hero.
class HeroPick {
  const HeroPick({
    required this.anime,
    required this.kicker,
    required this.action,
    required this.onPlay,
    required this.onDetails,
    this.entry,
    this.onMenu,
    this.summoned = false,
  });
  final Anime anime;
  final String kicker, action;

  /// Null while it can only be read about.
  final VoidCallback? onPlay;
  final VoidCallback onDetails;

  /// Whether the ruler put it here.
  final bool summoned;

  /// More for it, such as taking it off Continue watching.
  final VoidCallback? onMenu;

  /// Where you left off, for a pick from Continue watching.
  final WatchEntry? entry;
}

/// A banner of the ruler's, as high as the hero and below what is at the top
/// of the page. [playFocus] is for its first button, [dots] lead to the other
/// banners.
typedef RulerBanner = Widget Function({
  required double height,
  required double topInset,
  FocusNode? playFocus,
  Widget? dots,
});

/// The big banner at the top of the desktop home: the shows you are watching,
/// or trending ones when there are none. It changes only when the viewer
/// picks a dot.
class DesktopHero extends StatelessWidget {
  const DesktopHero({
    super.key,
    required this.picks,
    this.topInset = 0,
    this.remote = false,
    this.index = 0,
    this.onPick,
    this.playFocus,
    this.onSummoned,
    this.fronts = const [],
  });
  final List<HeroPick> picks;

  /// What the ruler put before the picks.
  final List<RulerBanner> fronts;
  final double topInset;

  /// On a TV the first pick is what the remote last rested on, so there are
  /// no dots to pick from and the play button takes focus first.
  final bool remote;

  /// The pick that shows, and what its dots change.
  final int index;
  final ValueChanged<int>? onPick;

  /// The first button's.
  final FocusNode? playFocus;

  /// A TV screen is short in logical pixels, so its hero leaves room for a
  /// full row of Continue watching below it. Larger text needs a taller one.
  static double heightOf(BuildContext context, {required bool remote}) =>
      (MediaQuery.sizeOf(context).height * .6).clamp(
        remote ? 380.0 : 520.0,
        720.0,
      ) +
      roomForText(context, 260);

  /// Goes back to the title the ruler put on Home, on a TV whose hero moved
  /// on with the remote.
  final VoidCallback? onSummoned;

  @override
  Widget build(BuildContext context) {
    final asks = fronts.length, count = picks.length + asks;
    if (count == 0) return SizedBox(height: topInset);
    final height = heightOf(context, remote: remote);
    final at = index % count;
    final dots = count < 2 || remote || onPick == null
        ? null
        : _Dots(
            count: count,
            at: at,
            gold: (i) => i < asks || picks[i - asks].summoned,
            onPick: onPick!,
          );
    if (at < asks) {
      return fronts[at](
        height: height,
        topInset: topInset,
        playFocus: playFocus,
        dots: dots,
      );
    }
    final pick = picks[at - asks], a = pick.anime;
    final facts = [
      if (a.score > 0) '★ ${a.score.toStringAsFixed(1)}',
      ...a.genres.take(3).map(genreTitle),
      a.studio,
    ];
    return CardMenu(
      onMenu: pick.onMenu,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: SizedBox(
          key: const Key('desktop-hero'),
          height: height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // The Details button does the same for a screen reader.
            excludeFromSemantics: true,
            onTap: pick.onDetails,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(
                  duration: KageMotion.hero,
                  child: KeyedSubtree(
                    key: ValueKey(a.key),
                    child: HeroArt(
                      a,
                      height: height,
                      melts: true,
                      posterPadding: EdgeInsets.fromLTRB(
                        0,
                        topInset + 12,
                        desktopSide + 220,
                        48,
                      ),
                    ),
                  ),
                ),
                if (pick.summoned)
                  const Align(
                    alignment: Alignment.bottomCenter,
                    child: GoldHorizon(),
                  ),
                Positioned(
                  left: desktopSide,
                  right: desktopSide,
                  top: topInset,
                  bottom: 36,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (pick.summoned)
                                const SummonedLine(size: 20)
                              else
                                Text(
                                  pick.kicker.toUpperCase(),
                                  style: mono.copyWith(
                                    fontSize: 17,
                                    color: context.accentText,
                                    letterSpacing: 3,
                                  ),
                                ),
                              const SizedBox(height: 10),
                              Heading(
                                child: Text(
                                  a.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: display.copyWith(fontSize: 60),
                                ),
                              ),
                              const SizedBox(height: 14),
                              MetaText(facts, size: 17, color: fg, maxLines: 1),
                              if (a.description.isNotEmpty) ...[
                                const SizedBox(height: 18),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 760,
                                  ),
                                  child: Text(
                                    a.description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: uiStyle(context, color: muted),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 26),
                              FrameOutdent(
                                child: Wrap(
                                  spacing: 14,
                                  runSpacing: 10,
                                  children: [
                                    if (pick.onPlay case final play?)
                                      NoteSpot(
                                        pick.entry == null || pick.summoned
                                            ? 'covers'
                                            : 'continue',
                                        child: AppButton(
                                          key: const Key('desktop-hero-play'),
                                          label: pick.action,
                                          icon: LucideIcons.play,
                                          filled: true,
                                          isTV: true,
                                          autofocus: remote,
                                          focusNode: playFocus,
                                          onPressed: play,
                                        ),
                                      ),
                                    AppButton(
                                      key: const Key('desktop-hero-details'),
                                      label: tr('Details'),
                                      icon: LucideIcons.info,
                                      filled: pick.onPlay == null,
                                      isTV: true,
                                      autofocus: remote && pick.onPlay == null,
                                      focusNode: pick.onPlay == null
                                          ? playFocus
                                          : null,
                                      onPressed: pick.onDetails,
                                    ),
                                    if (onSummoned != null)
                                      AppButton(
                                        key: const Key('desktop-hero-summoned'),
                                        label: tr('From the Shihaisha'),
                                        isTV: true,
                                        onPressed: onSummoned,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ?dots,
                    ],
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

/// A dot for every banner.
class _Dots extends StatelessWidget {
  const _Dots({
    required this.count,
    required this.at,
    required this.gold,
    required this.onPick,
  });
  final int count, at;

  /// Whether the ruler put the banner there.
  final bool Function(int i) gold;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < count; i++)
        FocusBox(
          key: ValueKey('desktop-hero-dot-$i'),
          isTV: true,
          radius: KageRadius.full,
          semanticLabel: tr('Pick {number} of {count}', {
            'number': i + 1,
            'count': count,
          }),
          selected: i == at,
          onPressed: () => onPick(i),
          child: Padding(
            // Room around the dot takes the click too.
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 10),
            child: AnimatedContainer(
              duration: KageMotion.slow,
              width: i == at ? 30 : 10,
              height: 10,
              decoration: BoxDecoration(
                color: i != at
                    ? fgBright.withValues(alpha: .3)
                    : gold(i)
                    ? sealGold
                    : context.accent,
                borderRadius: BorderRadius.circular(KageRadius.full),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Wide Continue watching cards that always fill the row, scrolling sideways
/// when there are more than fit.
class DesktopContinueRow extends StatefulWidget {
  const DesktopContinueRow({
    super.key,
    required this.entries,
    required this.onResume,
    required this.label,
    this.onMenu,
    this.onFocused,
    this.minCard = 380,
    this.beside = false,
  });
  final List<WatchEntry> entries;

  /// Another column stands right of the row, so it ends without the page
  /// margin and hides the cards that do not fit.
  final bool beside;

  /// The narrowest a card may get before fewer fit across.
  final double minCard;
  final ValueChanged<WatchEntry> onResume;

  /// A TV remote resting on a card, so the hero can follow it.
  final ValueChanged<WatchEntry>? onFocused;

  /// Right click or long press on a card: more for it.
  final ValueChanged<WatchEntry>? onMenu;

  /// Where you are in it, the line under a card's title.
  final String Function(WatchEntry) label;

  /// The same row with another column to its right. Its cards may be
  /// narrower, as that column takes a card's worth of room.
  DesktopContinueRow besideColumn() => DesktopContinueRow(
    key: key,
    entries: entries,
    onResume: onResume,
    label: label,
    onMenu: onMenu,
    onFocused: onFocused,
    minCard: math.min(minCard, 300),
    beside: true,
  );
  @override
  State<DesktopContinueRow> createState() => _DesktopContinueRowState();
}

class _DesktopContinueRowState extends State<DesktopContinueRow> {
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty) return const SizedBox.shrink();
    const gap = 22.0;
    final end = widget.beside ? 0.0 : desktopSide;
    return Padding(
      key: const ValueKey('section-Continue watching'),
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: desktopSide),
            child: SectionLabel(tr('Continue watching'), kanji: '続'),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, box) {
              // Fewer shows than fit stretch to fill the row instead of
              // leaving a gap at the end; never more than four across, and
              // one or two shows stay a third wide instead of a giant card.
              final room = box.maxWidth - desktopSide - end;
              final fits = ((room + gap) / (widget.minCard + gap))
                  .floor()
                  .clamp(1, 4);
              final count = math.max(
                math.min(fits, widget.entries.length),
                math.min(fits, 3),
              );
              final width = (room - gap * (count - 1)) / count;
              final art = width * 9 / 16;
              final row = SizedBox(
                height:
                    art + 40 + 46 * MediaQuery.textScalerOf(context).scale(1),
                child: RemoteFocusRow(
                  isTV: true,
                  controller: scroll,
                  itemCount: widget.entries.length,
                  itemWidth: width,
                  spacing: gap,
                  padding: desktopSide,
                  openEnd: widget.beside,
                  child: ListView.separated(
                    controller: scroll,
                    key: const PageStorageKey('desktop-continue'),
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    padding: EdgeInsets.only(left: desktopSide, right: end),
                    itemCount: widget.entries.length,
                    separatorBuilder: (_, _) => const SizedBox(width: gap),
                    itemBuilder: (context, i) => RemoteFocusItem(
                      index: i,
                      child: _ContinueCard(
                        first: i == 0,
                        key: ValueKey(
                          'desktop-continue-${widget.entries[i].anime.key}',
                        ),
                        entry: widget.entries[i],
                        label: widget.label(widget.entries[i]),
                        width: width,
                        onPressed: () => widget.onResume(widget.entries[i]),
                        onFocused: widget.onFocused == null
                            ? null
                            : () => widget.onFocused!(widget.entries[i]),
                        onMenu: widget.onMenu == null
                            ? null
                            : () => widget.onMenu!(widget.entries[i]),
                      ),
                    ),
                  ),
                ),
              );
              return widget.beside
                  ? ClipRect(clipper: const _RowEnd(), child: row)
                  : row;
            },
          ),
        ],
      ),
    );
  }
}

/// Cuts a row where the next column starts, leaving room for the focus frame.
class _RowEnd extends CustomClipper<Rect> {
  const _RowEnd();
  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-40, -40, size.width + 12, size.height + 40);
  @override
  bool shouldReclip(_RowEnd old) => false;
}

class _ContinueCard extends StatefulWidget {
  const _ContinueCard({
    super.key,
    required this.entry,
    required this.width,
    required this.onPressed,
    this.onFocused,
    required this.label,
    required this.first,
    this.onMenu,
  });
  final WatchEntry entry;

  /// What was watched last.
  final bool first;
  final String label;
  final double width;
  final VoidCallback? onFocused;
  final VoidCallback onPressed;
  final VoidCallback? onMenu;
  @override
  State<_ContinueCard> createState() => _ContinueCardState();
}

class _ContinueCardState extends State<_ContinueCard> {
  bool hovered = false;
  @override
  Widget build(BuildContext context) {
    final e = widget.entry, a = e.anime;
    final height = widget.width * 9 / 16;
    final progress = e.duration > 0
        ? (e.position / e.duration).clamp(0.0, 1.0)
        : 0.0;
    return SizedBox(
      width: widget.width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardMenu(
            onMenu: widget.onMenu,
            child: FocusBox(
              semanticLabel: '${a.title}\n${widget.label}',
              isTV: true,
              outsideFrame: true,
              lift: true,
              radius: KageRadius.md,
              onPressed: widget.onPressed,
              onFocused: widget.onFocused,
              onLongPress: widget.onMenu,
              onHover: (value) => setState(() => hovered = value),
              child: LookLies(
                deep: 13,
                seed: a.id + a.title.length,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(KageRadius.md),
                  child: SizedBox(
                    width: widget.width,
                    height: height,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (a.banner.isNotEmpty)
                          CoverImage(
                            a.banner,
                            width: widget.width,
                            height: height,
                            banner: true,
                          )
                        else
                          WideCoverArt(
                            a.coverLarge.isNotEmpty ? a.coverLarge : a.cover,
                            width: widget.width,
                            height: height,
                          ),
                        AnimatedOpacity(
                          opacity: hovered ? 1 : 0,
                          duration: KageMotion.base,
                          child: Center(
                            child: Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                color: context.accent,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                LucideIcons.play,
                                color: bgDeep,
                                size: 28,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: GoldBar(
                            progress,
                            height: 4,
                            track: fgBright.withValues(alpha: .18),
                            burning: widget.first,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // The card's own name already has both.
          ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: uiStyle(
                    context,
                    weight: FontWeight.w600,
                    color: hovered ? fgBright : fg,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mono.copyWith(
                    fontSize: uiStyle(context, size: 15).fontSize,
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
