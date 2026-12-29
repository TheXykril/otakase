import 'dart:async';

import 'package:flutter/material.dart';

import '../data/over_others.dart';
import '../words/words.dart';
import 'components.dart';

/// Asks for "Display over other apps" where something needs it, and says what
/// for. Gone once it is given, or where Android does not give it.
class OverOthersOffer extends StatefulWidget {
  const OverOthersOffer({
    super.key,
    required this.title,
    required this.text,
    required this.isTV,
    this.card = false,
    this.padding = EdgeInsets.zero,
    this.over,
  });
  final String title, text;
  final bool isTV;

  /// For the card over other apps, not for opening the app.
  final bool card;
  final EdgeInsets padding;
  final OverOthers? over;
  @override
  State<OverOthersOffer> createState() => _OverOthersOfferState();
}

class _OverOthersOfferState extends State<OverOthersOffer> {
  late final over = widget.over ?? OverOthers.instance;

  @override
  void initState() {
    super.initState();
    unawaited(over.look());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: over,
    builder: (context, _) {
      if ((widget.card ? over.draws : over.opens) != Allowed.ask) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: widget.padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GroupHeading(
              widget.title,
              padding: const EdgeInsets.only(bottom: KageSpace.s2),
            ),
            Text(
              over.refused
                  ? tr(
                      'Still off. If Android said the setting is restricted: '
                      'press App info, then ⋮ at the top, then Allow '
                      'restricted settings. Come back and press Allow again.',
                    )
                  : '${widget.text} ${tr('Press Allow, find Otakase in the list and switch it on. Android calls this "Display over other apps" or "Appear on top".')}',
              style: uiStyle(context, color: muted),
            ),
            const SizedBox(height: KageSpace.s4),
            FrameOutdent(
              child: Wrap(
                spacing: KageSpace.s3,
                runSpacing: KageSpace.s3,
                children: [
                  AppButton(
                    key: const Key('allow-over-others'),
                    label: tr('Allow'),
                    isTV: widget.isTV,
                    onPressed: () => unawaited(over.allow()),
                  ),
                  if (over.refused)
                    AppButton(
                      key: const Key('app-info'),
                      label: tr('App info'),
                      icon: LucideIcons.externalLink,
                      isTV: widget.isTV,
                      onPressed: () => unawaited(over.appInfo()),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The same permission as a switch in Settings. It is always there, and says
/// so when this device cannot have it.
class OverOthersSwitch extends StatefulWidget {
  const OverOthersSwitch({
    super.key,
    required this.isTV,
    this.padding = EdgeInsets.zero,
    this.over,
  });
  final bool isTV;
  final EdgeInsets padding;
  final OverOthers? over;
  @override
  State<OverOthersSwitch> createState() => _OverOthersSwitchState();
}

class _OverOthersSwitchState extends State<OverOthersSwitch> {
  late final over = widget.over ?? OverOthers.instance;

  @override
  void initState() {
    super.initState();
    unawaited(over.look());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: over,
    builder: (context, _) {
      if (!over.known) return const SizedBox.shrink();
      final on = over.draws == Allowed.yes;
      final use = widget.isTV
          ? tr(
              'Otakase opens again after an update and when you press play on '
              'your phone, and shows new episodes while something else is on.',
            )
          : tr('Otakase opens again by itself after an update.');
      final useless = !on && !widget.isTV && over.opens == Allowed.yes;
      if (useless || over.draws == Allowed.never) {
        return Padding(
          padding: widget.padding,
          child: AppRow(
            key: const Key('over-others'),
            isTV: widget.isTV,
            title: tr('Display over other apps'),
            subtitle: useless
                ? tr(
                    'Not needed here: this Android lets Otakase open again '
                    'after an update without it.',
                  )
                : over.noPage
                ? tr(
                    "Not possible here: this device's settings have no such switch.",
                  )
                : tr(
                    'Not possible here: Android turns this off on devices with '
                    'little memory.',
                  ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: widget.padding,
            child: AppRow(
              key: const Key('over-others'),
              isTV: widget.isTV,
              title: tr('Display over other apps'),
              subtitle: on
                  ? use
                  : '$use ${tr("Opens Android's settings: find Otakase in the list and switch it on.")}',
              toggle: on,
              onTap: () => unawaited(over.allow()),
            ),
          ),
          if (over.refused)
            OverOthersOffer(
              title: tr('Display over other apps'),
              text: use,
              isTV: widget.isTV,
              card: true,
              padding: widget.padding,
              over: over,
            ),
        ],
      );
    },
  );
}
