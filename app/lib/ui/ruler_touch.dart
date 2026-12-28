// The page under the ruler's hands. While the editor is on, a press on a part
// opens its book, a hold lifts it, and the page pulled down goes to everybody.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/blocks.dart';
import 'components.dart';
import 'ruler_editor.dart';
import '../words/words.dart';

/// Hands the editor to the pages under it.
class EditScope extends InheritedNotifier<RulerEditor> {
  const EditScope({super.key, required RulerEditor edit, required super.child})
    : super(notifier: edit);

  /// The editor while it is on, or null.
  static RulerEditor? of(BuildContext context) {
    final edit = context
        .dependOnInheritedWidgetOfExactType<EditScope>()
        ?.notifier;
    return edit != null && edit.editing ? edit : null;
  }
}

/// Around one part of Home. What is in it stays the same widget whether the
/// editor is on or not, so that nothing in it starts anew.
class EditSpot extends StatefulWidget {
  const EditSpot(this.block, {super.key, required this.child});
  final Block block;
  final Widget child;
  @override
  State<EditSpot> createState() => _EditSpotState();
}

class _EditSpotState extends State<EditSpot> {
  bool focused = false, shown = false;
  String get id => widget.block.id;

  /// Comes out from under the book that has just opened about it.
  void show() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    unawaited(
      Scrollable.ensureVisible(
        context,
        alignment: .04,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : KageMotion.slow,
        curve: KageMotion.move,
      ),
    );
  });

  @override
  Widget build(BuildContext context) {
    final edit = EditScope.of(context);
    final chosen = switch (edit?.opened) {
      OpenBlock(id: final open) => open == id,
      _ => false,
    };
    if (chosen && !shown) show();
    shown = chosen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (edit == null)
          const SizedBox.shrink()
        else
          _Seam(edit, widget.block),
        Stack(
          fit: StackFit.passthrough,
          children: [
            ExcludeFocus(
              excluding: edit != null,
              child: ExcludeSemantics(
                excluding: edit != null,
                child: widget.child,
              ),
            ),
            if (edit != null) Positioned.fill(child: over(edit, chosen)),
          ],
        ),
      ],
    );
  }

  Widget over(RulerEditor edit, bool chosen) => Focus(
    onFocusChange: (on) => setState(() => focused = on),
    onKeyEvent: (_, event) {
      if (event is KeyUpEvent) return KeyEventResult.ignored;
      final alt = HardwareKeyboard.instance.isAltPressed;
      switch (event.logicalKey) {
        case LogicalKeyboardKey.enter || LogicalKeyboardKey.select:
          edit.open(OpenBlock(id));
        case LogicalKeyboardKey.arrowUp when alt:
          edit.shift(id, -1);
        case LogicalKeyboardKey.arrowDown when alt:
          edit.shift(id, 1);
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    },
    child: Semantics(
      button: true,
      label: tr(widget.block.what?.label ?? ''),
      onTap: () => edit.open(OpenBlock(id)),
      child: RawGestureDetector(
        key: Key('spot-$id'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (tap) => tap.onTap = () => edit.open(OpenBlock(id)),
              ),
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(duration: KageMotion.lift),
                (hold) => hold
                  ..onLongPressStart = ((at) {
                    unawaited(HapticFeedback.mediumImpact());
                    edit.lift(id, at.globalPosition);
                  })
                  ..onLongPressMoveUpdate = ((at) =>
                      edit.finger.value = at.globalPosition)
                  ..onLongPressEnd = ((_) => edit.finger.value = null)
                  ..onLongPressCancel = () => edit.finger.value = null,
              ),
        },
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KageRadius.sm),
              border: chosen || focused
                  ? Border.all(
                      color: focused ? fgBright : context.accent,
                      width: 2,
                    )
                  : null,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Over a part: what it is, dots to drag it by, and a place for a new one.
class _Seam extends StatelessWidget {
  const _Seam(this.edit, this.block);
  final RulerEditor edit;
  final Block block;

  static const height = 48.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppLayout.tvOf(context) ? 24 : 8,
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              key: Key('grip-${block.id}'),
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              dragStartBehavior: DragStartBehavior.down,
              onTap: () => edit.open(OpenBlock(block.id)),
              onVerticalDragStart: (at) =>
                  edit.lift(block.id, at.globalPosition),
              onVerticalDragUpdate: (at) =>
                  edit.finger.value = at.globalPosition,
              onVerticalDragEnd: (_) => edit.finger.value = null,
              onVerticalDragCancel: () => edit.finger.value = null,
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Icon(LucideIcons.gripVertical, size: 18, color: muted),
                  const SizedBox(width: KageSpace.s2),
                  Flexible(
                    child: Text(
                      tr(block.what?.label ?? ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: uiStyle(context, size: 14, color: muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
          FocusBox(
            key: Key('add-before-${block.id}'),
            semanticLabel: tr('Add a part'),
            radius: KageRadius.sm,
            frameGap: 0,
            onPressed: () => edit.open(
              OpenNew(edit.blocks.indexWhere((each) => each.id == block.id)),
            ),
            child: Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Icon(LucideIcons.plus, size: 18, color: sealGold),
                  const SizedBox(width: 4),
                  Text(
                    tr('Add'),
                    style: uiStyle(
                      context,
                      size: 14,
                      weight: FontWeight.w600,
                      color: sealGold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Around what the editor does not change: it is only looked at.
class EditStill extends StatelessWidget {
  const EditStill({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final still = EditScope.of(context) != null;
    return ExcludeFocus(
      excluding: still,
      child: IgnorePointer(ignoring: still, child: child),
    );
  }
}

/// Around Home. A press beside the parts opens the book of the whole app, and
/// the page pulled down far enough goes to everybody.
class EditGround extends StatefulWidget {
  const EditGround({super.key, required this.onSend, required this.child});
  final VoidCallback onSend;
  final Widget child;
  @override
  State<EditGround> createState() => _EditGroundState();
}

class _EditGroundState extends State<EditGround>
    with SingleTickerProviderStateMixin {
  late final AnimationController back = AnimationController(
    vsync: this,
    duration: KageMotion.slow,
  )..addListener(() => edit?.pull.value = from * (1 - back.value));
  double from = 0;
  RulerEditor? edit;
  int? finger;

  @override
  void dispose() {
    back.dispose();
    super.dispose();
  }

  void pulled(double by) {
    final edit = this.edit!, was = edit.pull.value;
    final now = math.max(0.0, was + by);
    if (was < RulerEditor.enough && now >= RulerEditor.enough) {
      unawaited(HapticFeedback.mediumImpact());
    }
    edit.pull.value = now;
  }

  bool scrolled(ScrollNotification scroll) {
    if (edit == null || finger == null || scroll.depth != 0) return false;
    if (scroll.metrics.axis != Axis.vertical) return false;
    if (scroll is OverscrollNotification && scroll.overscroll < 0) {
      if (edit!.changed) pulled(-scroll.overscroll);
    } else if (scroll is ScrollUpdateNotification && edit!.pull.value > 0) {
      pulled(-(scroll.scrollDelta ?? 0));
    }
    return false;
  }

  void letGo() {
    finger = null;
    final edit = this.edit;
    if (edit == null || edit.pull.value == 0) return;
    if (edit.pull.value >= RulerEditor.enough) return widget.onSend();
    from = edit.pull.value;
    if (MediaQuery.disableAnimationsOf(context)) {
      edit.pull.value = 0;
    } else {
      unawaited(
        back.animateTo(1, curve: KageMotion.enter).then((_) => back.reset()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    edit = EditScope.of(context);
    return Listener(
      onPointerDown: (down) {
        if (edit == null || finger != null) return;
        finger = down.pointer;
      },
      onPointerUp: (up) {
        if (up.pointer == finger) letGo();
      },
      onPointerCancel: (up) {
        if (up.pointer == finger) letGo();
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: scrolled,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          onTap: edit == null ? null : () => edit?.open(const OpenWhole()),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Over a page the editor changes as a whole: it scrolls, and a press
/// anywhere opens the book.
class EditCover extends StatelessWidget {
  const EditCover({super.key, this.leaf = 0, required this.child});

  /// The page of the book that opens.
  final int leaf;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final edit = EditScope.of(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        ExcludeFocus(excluding: edit != null, child: child),
        if (edit != null)
          Positioned.fill(
            child: GestureDetector(
              key: const Key('edit-cover'),
              behavior: HitTestBehavior.translucent,
              onTap: () => edit.open(const OpenWhole(), leaf: leaf),
              // Rows that open by a hold stay shut too.
              onLongPress: () => edit.open(const OpenWhole(), leaf: leaf),
            ),
          ),
      ],
    );
  }
}

/// The page as far down as it is pulled.
class EditPulled extends StatelessWidget {
  const EditPulled(this.pull, {super.key, required this.child});
  final ValueNotifier<double> pull;
  final Widget child;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: pull,
    child: child,
    builder: (context, pulled, child) => Transform.translate(
      offset: Offset(0, math.min(pulled, RulerEditor.enough * 1.2) * .55),
      child: child,
    ),
  );
}

/// What comes out over a page that is pulled down.
class SendGround extends StatelessWidget {
  const SendGround(this.edit, {super.key});
  final RulerEditor edit;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([edit, edit.pull]),
    builder: (context, _) {
      final pulled = edit.pull.value;
      if (pulled == 0) return const SizedBox.shrink();
      final full = (pulled / RulerEditor.enough).clamp(0.0, 1.0);
      return Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(
            top: math.max(MediaQuery.viewPaddingOf(context).top, 25) + 10,
          ),
          child: Semantics(
            liveRegion: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: ShaderMask(
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (box) => LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [sealGold, sealGlint, lineStrong, lineStrong],
                      stops: [0, full, full, 1],
                    ).createShader(box),
                    child: KanjiMark('届', size: 48, color: fgBright),
                  ),
                ),
                const SizedBox(width: KageSpace.s3),
                Text(
                  edit.sending
                      ? tr('Sending…')
                      : full < 1
                      ? tr('Pull to send')
                      : tr('Let go to send'),
                  style: uiStyle(
                    context,
                    weight: FontWeight.w600,
                    color: full < 1 ? muted : fgBright,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
