// The button under Play that says which screen things play on, and the menu
// of screens it opens.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../cast/screens.dart';
import '../data/tv_remote.dart' show TVDevice;
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'book_spine.dart' show placeOf;
import 'components.dart';
import 'add_tv_page.dart';
import '../words/words.dart';

String get _hereName => isDesktop ? tr('This computer') : tr('This phone');
IconData get _hereIcon =>
    isDesktop ? LucideIcons.monitor : LucideIcons.smartphone;

/// How a screen is shown where one is picked.
extension ScreenLook on PlayTarget {
  String get name => switch (this) {
    PlayHere() => _hereName,
    PlayOnTV(:final tv) => tv.name,
    PlayOnCast(:final device) => device.screenName,
  };
  String get kind => switch (this) {
    PlayHere() => '',
    PlayOnTV() => 'Otakase',
    PlayOnCast(:final device) => device.screenKind,
  };
  IconData get icon => switch (this) {
    PlayHere() => _hereIcon,
    PlayOnTV() => LucideIcons.tv,
    PlayOnCast(:final device) => device.screenIcon,
  };

  /// One key for the same screen, however it was found.
  String get key => switch (this) {
    PlayHere() => 'here',
    PlayOnTV(:final tv) => 'tv-${tv.id}',
    PlayOnCast(:final device) => 'cast-${device.id}',
  };
}

/// What the button that plays says for the chosen screen: its name, or
/// [here] for this one.
String playLabelOn(
  AppServices services, {
  required bool resume,
  required String here,
}) => switch (services.screens.chosen) {
  PlayHere() => here,
  PlayOnCast(:final device) when device.isBrowser =>
    resume ? tr('Resume in a browser') : tr('Play in a browser'),
  final screen =>
    resume
        ? tr('Resume on {name}', {'name': screen.name})
        : tr('Play on {name}', {'name': screen.name}),
};

/// Says which screen things play on. Pressing it chooses another one, which
/// then holds for everything played from this device.
class ScreenButton extends StatefulWidget {
  const ScreenButton({
    super.key,
    required this.services,
    this.isTV = false,
    this.inRow = false,
  });
  final AppServices services;
  final bool isTV;

  /// In an [ActionRow]. The name of the screen is left out where there is no
  /// room for enough of it, as the button above it says the name too.
  final bool inRow;
  @override
  State<ScreenButton> createState() => _ScreenButtonState();
}

class _ScreenButtonState extends State<ScreenButton> {
  final place = GlobalKey();
  final focus = FocusNode(debugLabel: 'Screen');

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Future<void> choose() async {
    final screens = widget.services.screens;
    final picked = await openScreenMenu(
      context,
      widget.services,
      under: place,
      selected: screens.chosen,
    );
    if (picked != null) screens.choose(picked);
    // The page behind a menu takes no focus until the frame after it closes.
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.services.screens,
    builder: (context, _) {
      final chosen = widget.services.screens.chosen;
      Widget button({bool iconOnly = false}) => Semantics(
        hint: tr('Choose where it plays'),
        child: AppButton(
          key: place,
          focusNode: focus,
          label: chosen.name,
          icon: chosen.icon,
          iconOnly: iconOnly,
          trailingIcon: LucideIcons.chevronDown,
          gold: chosen is! PlayHere,
          size: widget.inRow ? ButtonSize.sm : ButtonSize.md,
          frameGap: widget.inRow ? ActionRow.frameGap : 5,
          isTV: widget.isTV,
          onPressed: () => unawaited(choose()),
        ),
      );
      if (!widget.inRow) return button();
      return LayoutBuilder(
        builder: (context, box) =>
            button(iconOnly: !namesFit(context, chosen, box.maxWidth)),
      );
    },
  );

  /// Whether the name of [screen], or enough of a long one to tell which it
  /// is, fits on the button. "This phone" goes on whole or not at all.
  bool namesFit(BuildContext context, PlayTarget screen, double width) {
    final words = TextPainter(
      text: TextSpan(
        text: screen.name,
        style: uiStyle(context, weight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final wanted = words.width;
    words.dispose();
    // The icons, the gaps and the edges take 80.
    final enough = screen is PlayHere
        ? wanted
        : math.min(wanted, wanted * .3 + 60);
    return width - 80 >= enough;
  }
}

/// Lets the viewer pick a screen from a menu under the widget with the key
/// [under]. Null when none was picked.
Future<PlayTarget?> openScreenMenu(
  BuildContext context,
  AppServices services, {
  required GlobalKey under,
  required PlayTarget selected,
}) async {
  final place = placeOf(context, under);
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final navigator = Navigator.of(context);
  final wide = isDesktop;
  final side = wide ? 48.0 : 20.0;
  final width = wide ? 360.0 : overlay.size.width - side * 2;
  final left = (wide ? place.left : side).clamp(
    side,
    overlay.size.width - side - width,
  );
  unawaited(services.screens.search());
  final picked = await showMenu<Object>(
    context: context,
    requestFocus: true,
    color: panelRaised,
    menuPadding: const EdgeInsets.all(6),
    constraints: BoxConstraints.tightFor(width: width),
    position: RelativeRect.fromLTRB(
      left,
      place.bottom + 8,
      overlay.size.width - left - width,
      0,
    ),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: lineStrong),
      borderRadius: BorderRadius.circular(KageRadius.menu),
    ),
    items: [_ScreenList(services, selected)],
  );
  if (picked is PlayTarget) return picked;
  if (picked != _pair) return null;
  final tv = await navigator.push(
    OtakaseRoute<TVDevice>(builder: (_) => AddTVPage(services: services)),
  );
  return tv == null ? null : PlayOnTV(tv);
}

const _pair = 'pair';

/// The menu's rows, one entry as they come and go while screens are found.
class _ScreenList extends PopupMenuEntry<Object> {
  const _ScreenList(this.services, this.selected);
  final AppServices services;
  final PlayTarget selected;

  @override
  double get height => 0;
  @override
  bool represents(Object? value) => false;
  @override
  State<_ScreenList> createState() => _ScreenListState();
}

class _ScreenListState extends State<_ScreenList> {
  /// This screen, the Otakase TVs, then what else is on the network, with
  /// the browser last. The chosen one stays even while it is not found.
  List<PlayTarget> get targets {
    final screens = widget.services.screens;
    final found = <PlayTarget>[
      const PlayHere(),
      for (final tv in screens.tvs) PlayOnTV(tv),
      for (final device in screens.casts)
        if (!device.isBrowser) PlayOnCast(device),
      for (final device in screens.casts)
        if (device.isBrowser) PlayOnCast(device),
    ];
    return [
      ...found,
      if (!found.any((t) => t.key == widget.selected.key)) widget.selected,
    ];
  }

  Widget row({
    required Key key,
    required IconData icon,
    required String title,
    String caption = '',
    bool on = false,
    required Object value,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: FocusBox(
      key: key,
      isTV: isDesktop,
      autofocus: on,
      frameGap: 2,
      radius: KageRadius.spine,
      selected: on,
      onPressed: () => Navigator.pop(context, value),
      child: BookTile(
        height: 52,
        bandWidth: 48,
        band: Icon(icon, size: 22, color: on ? bgDeep : fg),
        bandColor: on ? context.accent : panelRaised,
        edge: on ? sealGold : lineStrong,
        title: title,
        caption: caption,
        trailing: on
            ? Icon(LucideIcons.check, size: 22, color: sealGold)
            : null,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.services.screens,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final target in targets)
          row(
            key: Key('screen-${target.key}'),
            icon: target.icon,
            title: target.name,
            caption: target.kind,
            on: target.key == widget.selected.key,
            value: target,
          ),
        row(
          key: const Key('screen-pair'),
          icon: LucideIcons.plus,
          title: tr('Pair a TV with Otakase'),
          value: _pair,
        ),
        // Kept in place when the search ends, so that no row jumps.
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
          child: SizedBox(
            height: 2,
            child: widget.services.screens.searching
                ? WorkingLine(label: tr('Looking for screens'))
                : null,
          ),
        ),
      ],
    ),
  );
}

/// The row of buttons under Play on a phone: where it plays, the list it is
/// on, and what else there is.
class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.screen,
    required this.list,
    required this.more,
  });
  final Widget screen, list, more;

  /// What its buttons take for [AppButton.frameGap].
  static const frameGap = 2.0;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.3
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            screen,
            Row(
              children: [
                Expanded(child: list),
                more,
              ],
            ),
          ],
        )
      : Padding(
          // In line with the wide button above it.
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                Expanded(child: screen),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    // The other two take this much with only their icons.
                    maxWidth: math.max(0, box.maxWidth - 136),
                  ),
                  child: list,
                ),
                more,
              ],
            ),
          ),
        );
}
