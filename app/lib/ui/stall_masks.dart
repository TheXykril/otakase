import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/festival.dart';
import '../data/profiles.dart';
import '../data/sounds.dart';
import 'components.dart';
import 'festival_art.dart';
import 'gold.dart' show GoldFrame;
import 'profile_books.dart';
import 'stalls.dart';
import '../words/words.dart';

/// Masks to try on. The one that is worn stays on the person's book after
/// the street is gone.
class MasksPage extends StatefulWidget {
  const MasksPage(this.visit, {super.key});
  final Visit visit;
  @override
  State<MasksPage> createState() => _MasksPageState();
}

class _MasksPageState extends State<MasksPage> {
  ProfileManager get profiles => widget.visit.profiles!;
  late Mask? worn = Mask.named(profiles.active.mask);
  late Mask tried = worn ?? Mask.fox;

  void wear(Mask? mask) {
    unawaited(HapticFeedback.mediumImpact());
    Sounds.instance.play(Sound.away);
    unawaited(profiles.wear(profiles.active.id, mask));
    setState(() => worn = mask);
  }

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context), on = worn == tried;
    return StallPage(
      stall: Stall.masks,
      words: StallWords(
        on
            ? tr('You wear the {label}', {'label': tried.label.toLowerCase()})
            : tried.label,
        on
            ? tr('It stays on your book when the street is gone.')
            : tr(
                'Try one on. It goes on your book, wherever your profile shows.',
              ),
        buttons: [
          AppButton(
            key: const Key('stall-wear'),
            label: on ? tr('Take it off') : tr('Wear it'),
            filled: !on,
            isTV: wide,
            onPressed: () => wear(on ? null : tried),
          ),
          if (on)
            AppButton(
              key: const Key('stall-leave'),
              label: tr('Back to the street'),
              isTV: wide,
              onPressed: () => Navigator.maybePop(context),
            ),
        ],
      ),
      board: (context, room) => Stack(
        children: [
          Positioned.fromRect(rect: room, child: _stall(context, room, wide)),
        ],
      ),
    );
  }

  Widget _stall(BuildContext context, Rect room, bool wide) {
    final tile = math.min((room.width - 5 * 14) / 5, wide ? 104.0 : 62.0);
    final high = math.min(room.height - tile - 14 - 28, room.width * 1.2);
    final book = Size(high / 1.36, high);
    Widget cover = ClipRRect(
      borderRadius: bookCorners,
      child: _Cover(
        profile: profiles.active.copyWith(mask: tried.name),
        mask: tried,
        width: book.width,
      ),
    );
    if (profiles.golden(profiles.active)) {
      cover = BoundInGold(
        true,
        child: GoldFrame(corners: bookCorners, child: cover),
      );
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ExcludeSemantics(
          child: SizedBox.fromSize(size: book, child: cover),
        ),
        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final mask in Mask.values)
              FocusBox(
                key: ValueKey('mask-${mask.name}'),
                isTV: wide,
                autofocus: mask == tried,
                radius: KageRadius.tile,
                selected: mask == tried,
                semanticLabel: mask.label,
                onPressed: () => setState(() => tried = mask),
                child: AnimatedContainer(
                  duration: KageMotion.fast,
                  width: tile,
                  height: tile,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: mask == tried
                        ? MarketColors.stallLight
                        : MarketColors.wood,
                    borderRadius: BorderRadius.circular(KageRadius.tile),
                  ),
                  child: MaskFace(mask, size: tile * .8),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// The person's book with the mask on it, whatever they watched last.
class _Cover extends StatelessWidget {
  const _Cover({
    required this.profile,
    required this.mask,
    required this.width,
  });
  final Profile profile;
  final Mask mask;
  final double width;

  @override
  Widget build(BuildContext context) {
    final band = bandOf(width), inset = width * .06;
    final name = display.copyWith(fontSize: width * .115, height: 1.1);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CoverBand(profile: profile, width: band),
        Expanded(
          child: ColoredBox(
            color: panelRaised,
            child: Padding(
              padding: EdgeInsets.all(inset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Center(child: MaskFace(mask, size: width * .56)),
                  ),
                  Text(
                    profile.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.noScaling,
                    style: wholeWords(
                      context,
                      profile.name,
                      name,
                      width - band - inset * 2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
