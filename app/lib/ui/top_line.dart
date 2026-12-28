import 'dart:math' as math;
import 'dart:ui' show DisplayFeatureType;

import 'package:flutter/material.dart';

import '../desktop/desktop_core.dart';
import '../desktop/window_frame.dart';
import 'components.dart';
import 'device_status.dart';

/// Where the top line of a phone's page goes: beside the camera, as high as it
/// is, so that nothing is hidden by it and no room above is lost.
class TopSpace {
  const TopSpace._(this.center, {this.from = 0, this.to = 0, this.hole});

  factory TopSpace.of(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final inset = MediaQuery.viewPaddingOf(context).top;
    if (isDesktop || screen.width > screen.height) {
      return TopSpace._(inset + _least);
    }
    final camera = MediaQuery.displayFeaturesOf(context)
        .where(
          (f) =>
              f.type == DisplayFeatureType.cutout &&
              !f.bounds.isEmpty &&
              f.bounds.top < 60 &&
              f.bounds.bottom < 120,
        )
        .map((f) => f.bounds)
        .fold<Rect?>(null, (all, one) => all?.expandToInclude(one) ?? one);
    if (camera == null) return TopSpace._(inset + _least);
    final left = camera.left, right = screen.width - camera.right;
    // Android's box round a camera reaches up to the edge of the screen, so
    // only its lower end says where the lens is.
    final lens = math.max(
      _least,
      camera.bottom - math.min(camera.width, camera.height) / 2,
    );
    if (left >= _side && right >= _side) {
      return TopSpace._(lens, hole: (camera.left, camera.right));
    }
    if (right >= 2 * _side) return TopSpace._(lens, from: camera.right);
    if (left >= 2 * _side) return TopSpace._(lens, to: right + camera.width);
    // A notch as wide as this leaves no room beside it.
    return TopSpace._(camera.bottom + _least);
  }

  /// The logo's half and a little air.
  static const _least = 26.0;

  /// What the logo or the clock needs at the least.
  static const _side = 130.0;

  /// The middle of the line, from the top of the screen.
  final double center;

  /// What a camera in a corner takes from the left or the right.
  final double from, to;

  /// Where a camera between the two ends begins and stops.
  final (double, double)? hole;

  /// The line's height, with buttons that are easy to press.
  double get height => center + 24;

  static const _gap = 8.0;
}

/// The top line of a phone's page: the logo, which is the way back on every
/// page but the main ones, and the clock.
class TopLine extends StatelessWidget {
  const TopLine({
    super.key,
    this.leading = const AppBackButton(),
    this.end = const TopBarEnd(),
  });
  final Widget leading, end;

  static const side = 20.0;

  @override
  Widget build(BuildContext context) {
    final space = TopSpace.of(context);
    // A button's own edge is outside the line of the page.
    final left =
        (leading is AppBackButton ? side - AppBackButton.edge : side) +
        space.from +
        windowButtonsLeading;
    // Large text gets smaller before the two ends meet.
    final end = Align(
      alignment: Alignment.centerRight,
      child: FittedBox(fit: BoxFit.scaleDown, child: this.end),
    );
    return WindowDragArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: left,
          top: space.center - 24,
          right: side + space.to,
        ),
        child: SizedBox(
          height: 48,
          child: switch (space.hole) {
            (final from, final to) => Row(
              children: [
                SizedBox(
                  width: math.max(0, from - TopSpace._gap - left),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(fit: BoxFit.scaleDown, child: leading),
                  ),
                ),
                SizedBox(width: to - from + 2 * TopSpace._gap),
                Expanded(child: end),
              ],
            ),
            null => Row(
              children: [
                leading,
                const SizedBox(width: TopSpace._gap),
                Expanded(child: end),
              ],
            ),
          },
        ),
      ),
    );
  }
}

/// The bar over a page: the way back and the clock, and its [title] where the
/// page does not say it itself. On a phone the title has a line of its own.
class PageBar extends StatelessWidget implements PreferredSizeWidget {
  const PageBar({
    super.key,
    required this.isTV,
    this.leading = const AppBackButton(),
    this.title,
    this.color,
  });
  final bool isTV;
  final Widget leading;
  final Widget? title;
  final Color? color;

  bool get _wide => isTV || isDesktop;

  /// The most it can take. A phone's bar is as tall as its camera asks for.
  @override
  Size get preferredSize => Size.fromHeight(_wide ? kToolbarHeight : 200);

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    if (_wide) {
      return AppBar(
        backgroundColor: color,
        leadingWidth: SubPanelScope.of(context) ? 60 : 240,
        leading: Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: KageSpace.s2),
            child: FittedBox(fit: BoxFit.scaleDown, child: leading),
          ),
        ),
        title: title,
        actions: [
          TopBarEnd(isTV: isTV),
          const SizedBox(width: 24),
        ],
      );
    }
    return Material(
      color:
          color ??
          Theme.of(context).appBarTheme.backgroundColor ??
          Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TopLine(leading: leading),
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(TopLine.side, 8, 20, 8),
              child: DefaultTextStyle.merge(
                style: Theme.of(context).appBarTheme.titleTextStyle,
                child: Heading(child: title),
              ),
            ),
        ],
      ),
    );
  }
}
