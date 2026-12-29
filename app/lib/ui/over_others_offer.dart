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
