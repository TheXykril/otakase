// Where the ruler opens the night market: the street as everybody will see
// it, with a shutter on every stall.
import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import '../data/festival.dart';
import '../data/finish.dart';
import '../data/world.dart';
import 'components.dart';
import 'festival_art.dart';
import 'finish.dart';
import 'market.dart';
import 'ruler_parts.dart';
import '../words/words.dart';

class MarketPage extends StatefulWidget {
  const MarketPage(this.reign, {super.key});
  final Reign reign;
  @override
  State<MarketPage> createState() => _MarketPageState();
}

class _MarketPageState extends State<MarketPage> {
  Reign get reign => widget.reign;
  final goods = Covers();

  /// What was changed here, over what stands in every app.
  Set<Stall>? picked;
  int? nights;
  Finish? dressed;
  Finish get finish => dressed ?? standing?.finish ?? Finish.plain;

  int get now => DateTime.now().millisecondsSinceEpoch;
  LookDays? get standing => reign.world?.market.streetAt(now);
  Set<Stall> get open => reign.world?.market.stallsAt(now).toSet() ?? const {};

  Set<Stall> get stalls =>
      picked ?? (standing == null ? Stall.values.toSet() : open);

  int get until => switch (standing) {
    final street? when nights == null => street.until,
    _ => afterNights(DateTime.now(), nights ?? 3).millisecondsSinceEpoch,
  };

  @override
  void dispose() {
    goods.dispose();
    super.dispose();
  }

  void toggle(Stall stall) => setState(() {
    final now = {...stalls};
    if (!now.remove(stall)) now.add(stall);
    picked = now;
  });

  Future<void> send() async {
    final stalls = this.stalls;
    // A street that stands keeps its first night, and people their slips.
    late LookDays street;
    if (!await reign.ask(() async {
      street = LookDays(
        festivalName,
        from: standing?.from ?? now,
        until: until,
        finish: await reign.said(finish),
      );
      return reign.throne.openStreet(stalls, street);
    })) {
      return;
    }
    if (mounted && ModalRoute.of(context)!.isCurrent) {
      Navigator.pop(context, Decree(dressed: street, stalls: stalls));
    }
  }

  Future<void> takeBack() async {
    if (!await reign.ask(reign.throne.closeStreet) || !mounted) return;
    setState(() {
      picked = null;
      nights = null;
      dressed = null;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reign,
    builder: (context, _) => page(context),
  );

  Widget page(BuildContext context) {
    final isTV = AppLayout.tvOf(context), busy = reign.busy;
    final standing = this.standing, stalls = this.stalls;
    final left = nightsLeft(DateTime.now(), until);
    final done =
        standing != null &&
        standing.until == until &&
        dressed == null &&
        setEquals(stalls, open);
    return RulerFrame(
      name: tr('Festival'),
      ground: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: AppLook.market.sky,
          ),
        ),
      ),
      above: [
        Text(
          tr(
            'Every Home becomes this street at once. Press a stall to open or '
            'close it.',
          ),
          style: uiStyle(context, color: fg),
        ),
      ],
      stage: _Stage(
        front: (stall) => StallFront(
          stall,
          what: Street(
            stalls: const [],
            nights: left,
            now: DateTime.now(),
          ).what(stall),
          goods: goods,
          covers: const [],
          open: stalls.contains(stall),
          toggled: stalls.contains(stall),
          onPressed: () => toggle(stall),
        ),
      ),
      below: [
        Text(tr('How long it stands'), style: uiStyle(context, color: muted)),
        const SizedBox(height: KageSpace.s2),
        AppSegmented<int>(
          options: [
            (1, tr('Tonight')),
            (3, tr('3 nights')),
            (7, tr('7 nights')),
          ],
          keyOf: (nights) => Key('market-nights-$nights'),
          selected: left,
          isTV: isTV,
          expand: true,
          onChanged: (nights) => setState(() => this.nights = nights),
        ),
        const SizedBox(height: KageSpace.s2),
        Text(
          tr('It closes {time}.', {'time': untilLabel(until)}),
          style: uiStyle(context, color: muted),
        ),
        const SizedBox(height: KageSpace.s3),
        FinishFields(
          finish,
          parts: const {FinishPart.words, FinishPart.ink, FinishPart.effect},
          tongues: reign.tongues,
          ink: tr('Lanterns'),
          usualInk: MarketColors.lantern.first,
          onChanged: (value) => setState(() => dressed = value),
        ),
        const SizedBox(height: KageSpace.s4),
        if (reign.failure case final failure?) ...[
          Semantics(
            liveRegion: true,
            child: Text(failure, style: uiStyle(context, color: danger)),
          ),
          const SizedBox(height: KageSpace.s3),
        ],
        if (standing != null)
          StandsNow(
            tr('The market is open'),
            detail: tr('Until {time}', {'time': untilLabel(standing.until)}),
            isTV: isTV,
            onTakeBack: busy ? null : () => unawaited(takeBack()),
          ),
        if (standing != null && !done) const SizedBox(height: KageSpace.s2),
        if (!done)
          HoldButton(
            key: const Key('market-hold'),
            label: stalls.isEmpty
                ? tr('Open at least one stall')
                : standing == null
                ? tr('Hold to open it for everybody')
                : tr('Hold to change it for everybody'),
            busyLabel: tr('Opening it…'),
            isTV: isTV,
            busy: busy,
            onHeld: busy || stalls.isEmpty ? null : () => unawaited(send()),
          ),
      ],
    );
  }
}

/// The street with all four stalls, as big as the page has room for.
class _Stage extends StatelessWidget {
  const _Stage({required this.front});
  final Widget Function(Stall stall) front;

  @override
  Widget build(BuildContext context) {
    final page = MediaQuery.sizeOf(context).width;
    if (page < 900) return StallRows(stalls: Stall.values, front: front);
    // In a small window the lanterns make way for the stalls.
    final long = page >= 1200;
    final width = long ? page - 96 - KageSpace.s6 - 420 : 412.0;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: width,
        child: long
            ? Column(
                children: [
                  SizedBox(
                    height: LanternRope.heightOf(width),
                    child: const LanternRope(),
                  ),
                  const SizedBox(height: KageSpace.s5),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final stall in Stall.values)
                          Expanded(child: front(stall)),
                      ],
                    ),
                  ),
                ],
              )
            : StallRows(stalls: Stall.values, front: front),
      ),
    );
  }
}
