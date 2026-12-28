// The night market on Home: a street of stalls that the ruler opened, for as
// many nights as they chose.
import 'package:flutter/material.dart';

import '../data/festival.dart';
import '../data/finish.dart';
import '../desktop/desktop_home.dart' show desktopSide;
import 'components.dart';
import 'festival_art.dart';
import 'finish.dart';
import 'gold.dart';
import 'ruler_parts.dart' show skyLabel;
import '../words/words.dart';

/// What the street shows now.
class Street {
  const Street({
    required this.stalls,
    required this.nights,
    required this.now,
    this.fireworks,
    this.covers = const [],
    this.finish = Finish.plain,
  });

  /// How the ruler dressed it.
  final Finish finish;

  /// The open ones.
  final List<Stall> stalls;

  /// How many are left, with this one.
  final int nights;
  final DateTime now;

  /// When fireworks begin that are still to come, in milliseconds.
  final int? fireworks;

  /// The covers of the shows that are in the stalls.
  final List<String> covers;

  /// A line of the ruler's own, and how long it stands.
  String get tells =>
      [if (!finish.words.empty) finish.words.now, lasts].join('\n');

  String get lasts => switch (nights) {
    < 2 => tr('Tonight only, then the street is gone.'),
    2 => tr('Two nights, then the street is gone.'),
    3 => tr('Three nights, then the street is gone.'),
    4 => tr('Four nights, then the street is gone.'),
    5 => tr('Five nights, then the street is gone.'),
    6 => tr('Six nights, then the street is gone.'),
    7 => tr('Seven nights, then the street is gone.'),
    _ => trn(
      nights,
      '{n} night, then the street is gone.',
      '{n} nights, then the street is gone.',
    ),
  };

  String what(Stall stall) => stall == Stall.fortune
      ? tr('Your show for {year}', {'year': fortuneYear(now)})
      : stall.what;
}

/// A stall on the street, which opens its page.
class StallFront extends StatelessWidget {
  const StallFront(
    this.stall, {
    super.key,
    required this.what,
    required this.goods,
    required this.covers,
    required this.onPressed,
    this.open = true,
    this.focusNode,
    this.hint,
    this.toggled,
  });
  final Stall stall;

  /// What there is to do at it.
  final String what;
  final Covers goods;
  final List<String> covers;
  final VoidCallback onPressed;

  /// Whether it is one of the open ones.
  final bool open;

  /// A TV's, on the stall that takes the remote first.
  final FocusNode? focusNode;

  /// For screen readers: what pressing it does, and whether it is a switch
  /// that is on.
  final String? hint;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    const corners = BorderRadius.vertical(
      bottom: Radius.circular(KageRadius.thumb),
    );
    return FocusBox(
      key: ValueKey('stall-${stall.name}'),
      isTV: wide,
      radius: KageRadius.thumb,
      autofocus: focusNode != null,
      focusNode: focusNode,
      semanticHint: hint,
      toggled: toggled,
      onPressed: onPressed,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 20, 8, 0),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: corners,
                boxShadow: [
                  BoxShadow(
                    color: bgDeep.withValues(alpha: .9),
                    blurRadius: 30,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: corners,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(
                      aspectRatio: 166 / 142,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: StallGoods(stall, goods, covers, open: open),
                        ),
                      ),
                    ),
                    Expanded(
                      child: CustomPaint(
                        painter: const Boards(),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            wide ? 14 : 10,
                            wide ? 14 : 12,
                            8,
                            wide ? 16 : 12,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                stall.label,
                                style: uiStyle(
                                  context,
                                  size: wide ? 20 : 17,
                                  weight: FontWeight.w700,
                                  height: 1.25,
                                  color: open ? fgBright : muted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                open ? what : tr('Closed'),
                                style: uiStyle(
                                  context,
                                  size: 15,
                                  height: 1.3,
                                  color: open ? MarketColors.words : muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: AspectRatio(
              aspectRatio: 182 / 54,
              child: CustomPaint(painter: Awning(open: open)),
            ),
          ),
        ],
      ),
    );
  }
}

/// The stalls two by two, an odd one out over the whole street.
class StallRows extends StatelessWidget {
  const StallRows({super.key, required this.stalls, required this.front});
  final List<Stall> stalls;
  final Widget Function(Stall stall) front;

  @override
  Widget build(BuildContext context) => FrameOutdent(
    child: Column(
      children: [
        for (var i = 0; i < stalls.length; i += 2)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final stall in stalls.skip(i).take(2))
                  Flexible(
                    child: FractionallySizedBox(
                      // One that is alone stays as big as the others.
                      widthFactor: i + 1 < stalls.length ? 1 : .5,
                      child: front(stall),
                    ),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// When the fireworks begin.
class FireworksLine extends StatelessWidget {
  const FireworksLine(this.from, {super.key});

  /// In milliseconds.
  final int from;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context), when = skyLabel(from);
    return MergeSemantics(
      child: Row(
        children: [
          ExcludeSemantics(child: MoltenMark.kanji('花', size: wide ? 50 : 44)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Fireworks {time}', {
                    'time': '${when[0].toLowerCase()}${when.substring(1)}',
                  }),
                  style: uiStyle(
                    context,
                    size: 17,
                    weight: FontWeight.w700,
                    color: fgBright,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('In every app, on the same second'),
                  style: uiStyle(context, size: 15, color: MarketColors.words),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The street on a phone. Folded, only its lanterns and its name stay.
class MarketStreet extends StatefulWidget {
  const MarketStreet({
    super.key,
    required this.street,
    required this.onStall,
    this.folded = false,
    this.onFold,
  });
  final Street street;
  final ValueChanged<Stall> onStall;
  final bool folded;

  /// Folds the street or unfolds it.
  final VoidCallback? onFold;
  @override
  State<MarketStreet> createState() => _MarketStreetState();
}

class _MarketStreetState extends State<MarketStreet> {
  final goods = Covers();

  @override
  void dispose() {
    goods.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final street = widget.street, folded = widget.folded;
    goods.load(context, street.covers);
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Heading(
          child: Text(
            tr('Night market'),
            style: display.copyWith(fontSize: folded ? 26 : 36, height: 1.1),
          ),
        ),
        SizedBox(height: folded ? 4 : 8),
        Text(
          street.tells,
          style: uiStyle(context, size: 16, color: MarketColors.words),
        ),
      ],
    );
    final stalls = folded
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: StallRows(
              stalls: street.stalls,
              front: (stall) => StallFront(
                stall,
                what: street.what(stall),
                goods: goods,
                covers: street.covers,
                onPressed: () => widget.onStall(stall),
              ),
            ),
          );
    return FinishOver(
      street.finish,
      child: Column(
        key: const Key('night-market'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: LanternRope.heightOf(MediaQuery.sizeOf(context).width),
            child: Inked(street.finish.ink, child: const LanternRope()),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, folded ? 8 : 16, 20, 0),
            child: Row(
              crossAxisAlignment: folded
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                Expanded(child: head),
                if (widget.onFold case final fold?)
                  FrameOutdent(
                    child: AppButton(
                      key: const Key('fold-market'),
                      label: folded
                          ? tr('Show the stalls')
                          : tr('Fold the street'),
                      icon: folded
                          ? LucideIcons.chevronDown
                          : LucideIcons.chevronUp,
                      iconOnly: true,
                      onPressed: fold,
                    ),
                  ),
              ],
            ),
          ),
          if (MediaQuery.disableAnimationsOf(context))
            stalls
          else
            AnimatedSize(
              duration: KageMotion.slow,
              curve: KageMotion.enter,
              alignment: Alignment.topCenter,
              child: stalls,
            ),
          if (street.fireworks case final from?)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, KageSpace.s5, 20, 0),
              child: FireworksLine(from),
            ),
        ],
      ),
    );
  }
}

/// The street in the place of the big banner of a computer or TV.
class MarketHero extends StatefulWidget {
  const MarketHero({
    super.key,
    required this.street,
    required this.onStall,
    required this.height,
    required this.topInset,
    this.playFocus,
    this.dots,
  });
  final Street street;
  final ValueChanged<Stall> onStall;

  /// The least it takes.
  final double height;
  final double topInset;

  /// The first stall's on a TV, where it takes the remote first.
  final FocusNode? playFocus;

  /// What moves on to the other banners.
  final Widget? dots;
  @override
  State<MarketHero> createState() => _MarketHeroState();
}

class _MarketHeroState extends State<MarketHero> {
  final goods = Covers();

  @override
  void dispose() {
    goods.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final street = widget.street;
    goods.load(context, street.covers);
    final page = MediaQuery.sizeOf(context).width;
    // Four stalls and their frames take two thirds of the page.
    final front = ((page - desktopSide * 2) * .66 / 4).clamp(150.0, 264.0);
    return FinishOver(
      street.finish,
      child: ConstrainedBox(
        key: const Key('night-market'),
        constraints: BoxConstraints(minHeight: widget.height),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.only(top: widget.topInset),
              child: SizedBox(
                height: LanternRope.heightOf(page),
                child: Inked(street.finish.ink, child: const LanternRope()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                desktopSide,
                0,
                desktopSide,
                KageSpace.s5,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: KageSpace.s5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Heading(
                            child: Text(
                              tr('Night market'),
                              style: display.copyWith(
                                fontSize: page < 1100 ? 40 : 60,
                                height: 1.05,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            street.tells,
                            style: roleStyle(
                              context,
                              TextRole.body,
                              color: MarketColors.words,
                            ),
                          ),
                          if (street.fireworks case final from?)
                            Padding(
                              padding: const EdgeInsets.only(top: KageSpace.s5),
                              child: FireworksLine(from),
                            ),
                          if (widget.dots case final dots?)
                            Padding(
                              padding: const EdgeInsets.only(top: KageSpace.s5),
                              child: dots,
                            ),
                        ],
                      ),
                    ),
                  ),
                  FrameOutdent(
                    child: IntrinsicHeight(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, stall) in street.stalls.indexed)
                            SizedBox(
                              width: front,
                              child: StallFront(
                                stall,
                                what: street.what(stall),
                                goods: goods,
                                covers: street.covers,
                                focusNode: i == 0 ? widget.playFocus : null,
                                onPressed: () => widget.onStall(stall),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
