// All parts of Home as slips of paper that are pulled into another order. The
// one that is held long enough on the page lies under the finger already.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';

import '../data/blocks.dart';
import '../data/sounds.dart';
import 'components.dart';
import 'gold.dart' show MoltenMark;
import 'ruler_editor.dart';
import 'ruler_fields.dart' show WordButton;
import '../words/words.dart';

class RulerPile extends StatefulWidget {
  const RulerPile(this.edit, {super.key, required this.onBurn});
  final RulerEditor edit;
  final ValueChanged<Block> onBurn;
  @override
  State<RulerPile> createState() => _RulerPileState();
}

class _RulerPileState extends State<RulerPile>
    with SingleTickerProviderStateMixin {
  RulerEditor get edit => widget.edit;

  static const tall = 52.0, step = 60.0;

  late List<Block> slips = seen;
  List<Block> get seen => [
    for (final block in edit.blocks)
      if (!block.off && block.what != null) block,
  ];

  /// The one under the finger, and where that is on the screen.
  late String? held = edit.finger.value == null ? null : edit.lifted;
  late Offset? finger = edit.finger.value;
  bool burns = false;

  final list = GlobalKey(), fire = GlobalKey();
  final scroll = ScrollController();
  late final Ticker drift = createTicker((_) => drifts());

  @override
  void initState() {
    super.initState();
    edit.finger.addListener(fromPage);
    if (held case final held?) {
      drift.start();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !scroll.hasClients) return;
        // Its slip starts close to the finger.
        final at = slips.indexWhere((block) => block.id == held);
        final box = list.currentContext!.findRenderObject()! as RenderBox;
        final here = box.globalToLocal(finger ?? Offset.zero).dy;
        scroll.jumpTo(
          (at * step - here + tall / 2).clamp(
            0,
            scroll.position.maxScrollExtent,
          ),
        );
        if (finger case final finger?) move(finger);
      });
    }
  }

  @override
  void didUpdateWidget(RulerPile old) {
    super.didUpdateWidget(old);
    if (held == null) slips = seen;
  }

  @override
  void dispose() {
    edit.finger.removeListener(fromPage);
    drift.dispose();
    scroll.dispose();
    super.dispose();
  }

  void fromPage() {
    if (edit.finger.value case final at?) {
      move(at);
    } else if (held != null) {
      letGo(closes: true);
    }
  }

  void take(String id, Offset at) {
    unawaited(HapticFeedback.selectionClick());
    setState(() => held = id);
    if (!drift.isActive) drift.start();
    move(at);
  }

  void move(Offset at) {
    final box = list.currentContext?.findRenderObject() as RenderBox?;
    if (held == null || box == null) return;
    final flame = fire.currentContext?.findRenderObject() as RenderBox?;
    final hot =
        flame != null &&
        (Offset.zero & flame.size)
            .inflate(12)
            .contains(flame.globalToLocal(at));
    final to = ((box.globalToLocal(at).dy + scroll.offset) / step)
        .floor()
        .clamp(0, slips.length - 1);
    final from = slips.indexWhere((block) => block.id == held);
    if (hot != burns || !hot && to != from) {
      unawaited(HapticFeedback.selectionClick());
    }
    setState(() {
      finger = at;
      burns = hot;
      if (!hot && to != from) slips.insert(to, slips.removeAt(from));
    });
  }

  /// A long pile moves on while a slip is held at its edge.
  void drifts() {
    final box = list.currentContext?.findRenderObject() as RenderBox?;
    if (finger == null || box == null || !scroll.hasClients) return;
    final y = box.globalToLocal(finger!).dy, high = box.size.height;
    final by = y < 50
        ? -(50 - y) / 6
        : y > high - 50 && !burns
        ? (y - high + 50) / 6
        : 0.0;
    final to = (scroll.offset + by).clamp(0.0, scroll.position.maxScrollExtent);
    if (to == scroll.offset) return;
    scroll.jumpTo(to);
    move(finger!);
  }

  void letGo({bool closes = false}) {
    final block = slips.where((block) => block.id == held).firstOrNull;
    final hot = burns;
    drift.stop();
    setState(() {
      held = finger = null;
      burns = false;
    });
    if (block == null) return;
    if (hot) {
      if (closes) edit.put(null);
      return widget.onBurn(block);
    }
    Sounds.instance.play(Sound.card);
    final ids = [for (final slip in slips) slip.id];
    if (closes) {
      edit.put(ids);
    } else {
      edit.order(ids);
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: bgDeep.withValues(alpha: .86),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Heading(
                          child: Text(
                            tr('Order of Home'),
                            style: roleStyle(
                              context,
                              TextRole.heading,
                              color: fgBright,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      WordButton(
                        tr('Done'),
                        key: const Key('pile-done'),
                        icon: LucideIcons.check,
                        onPressed: () => edit.put(null),
                      ),
                    ],
                  ),
                  const SizedBox(height: KageSpace.s2),
                  Expanded(
                    child: SingleChildScrollView(
                      key: list,
                      controller: scroll,
                      child: SizedBox(
                        height: slips.length * step,
                        child: Stack(
                          children: [
                            // The held one lies on top of the others.
                            for (final (i, block) in [
                              ...slips.indexed,
                            ].where((each) => each.$2.id != held))
                              AnimatedPositioned(
                                key: ValueKey(block.id),
                                duration: still
                                    ? Duration.zero
                                    : KageMotion.makeRoom,
                                curve: KageMotion.enter,
                                top: i * step,
                                left: 0,
                                right: 0,
                                child: slip(block),
                              ),
                            if (slips
                                    .where((block) => block.id == held)
                                    .firstOrNull
                                case final block?)
                              Positioned(
                                key: ValueKey(block.id),
                                top: top,
                                left: 0,
                                right: 0,
                                child: slip(block, up: true),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: KageSpace.s2),
                  Row(
                    key: fire,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ExcludeSemantics(
                        child: AnimatedScale(
                          duration: still ? Duration.zero : KageMotion.base,
                          scale: burns ? 1.25 : 1,
                          child: Opacity(
                            opacity: burns ? 1 : .6,
                            child: MoltenMark.kanji('燃', size: 38),
                          ),
                        ),
                      ),
                      const SizedBox(width: KageSpace.s3),
                      Flexible(
                        child: Text(
                          burns
                              ? tr('Let go to burn it')
                              : tr('Drag here to burn'),
                          style: uiStyle(
                            context,
                            size: 15,
                            color: burns ? fgBright : muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Where the held slip is in the pile.
  double get top {
    final box = list.currentContext?.findRenderObject() as RenderBox?;
    final at = slips.indexWhere((block) => block.id == held) * step;
    return finger == null || box == null || !box.hasSize
        ? at
        : box.globalToLocal(finger!).dy +
              (scroll.hasClients ? scroll.offset : 0) -
              tall / 2;
  }

  Widget slip(Block block, {bool up = false}) {
    final kind = block.what!;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
            edit.shift(block.id, -1),
        const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () =>
            edit.shift(block.id, 1),
        const SingleActivator(LogicalKeyboardKey.delete): () =>
            widget.onBurn(block),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onLongPressStart: (at) => take(block.id, at.globalPosition),
        onLongPressMoveUpdate: (at) => move(at.globalPosition),
        onLongPressEnd: (_) => letGo(),
        child: Transform.rotate(
          angle: up ? -.03 : 0,
          child: Container(
            height: tall,
            decoration: BoxDecoration(
              color: up
                  ? Color.lerp(panel, fgBright, .16)
                  : Color.lerp(panel, fgBright, .05),
              borderRadius: BorderRadius.circular(KageRadius.xs),
              boxShadow: [
                if (up)
                  const BoxShadow(
                    color: scrim,
                    offset: Offset(0, 10),
                    blurRadius: 22,
                  ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: FocusBox(
                    key: Key('slip-${block.id}'),
                    radius: KageRadius.xs,
                    frameGap: 0,
                    semanticHint: tr('Alt and an arrow move it'),
                    onPressed: () {
                      edit
                        ..put(null)
                        ..open(OpenBlock(block.id));
                    },
                    child: SizedBox(
                      height: tall,
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          SizedBox(
                            width: 34,
                            child: KanjiMark(kind.kanji, size: 22),
                          ),
                          const SizedBox(width: KageSpace.s2),
                          Expanded(
                            child: Text(
                              tr(kind.label),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: uiStyle(
                                context,
                                weight: FontWeight.w600,
                                color: fgBright,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                GestureDetector(
                  key: Key('slip-grip-${block.id}'),
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  dragStartBehavior: DragStartBehavior.down,
                  onVerticalDragStart: (at) =>
                      take(block.id, at.globalPosition),
                  onVerticalDragUpdate: (at) => move(at.globalPosition),
                  onVerticalDragEnd: (_) => letGo(),
                  child: SizedBox(
                    width: 52,
                    height: tall,
                    child: Icon(
                      LucideIcons.gripVertical,
                      size: 22,
                      color: muted,
                    ),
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
