// What lies over the page while the ruler changes it: the cracks as it
// begins, the book and the pile of parts.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/blocks.dart';
import '../data/house.dart';
import '../data/sounds.dart';
import '../data/world.dart' show Throne;
import 'components.dart';
import 'look_arrival.dart' show pageNow, showArrival;
import 'ruler_book.dart';
import 'ruler_door.dart';
import 'ruler_editor.dart';
import 'ruler_leaves.dart';
import 'ruler_pile.dart';
import 'ruler_powers.dart' show Power;
import 'tab_note.dart';
import '../words/words.dart';

class EditLayer extends StatefulWidget {
  const EditLayer(
    this.edit, {
    super.key,
    required this.page,
    required this.places,
    required this.room,
    required this.onUse,
    required this.onPlay,
    required this.onLeave,
  });
  final RulerEditor edit;

  /// On the boundary around the page this lies over.
  final GlobalKey page;

  /// What stands at the foot of the page while no book is open.
  final double room;
  final List<String> Function() places;
  final void Function(Power power, AppLook? look) onUse;
  final VoidCallback onPlay, onLeave;

  /// The most of a page of this [height] that the book covers when it opens.
  static double bookHeight(double height) => math.min(height * .58, 500);

  @override
  State<EditLayer> createState() => EditLayerState();
}

class EditLayerState extends State<EditLayer>
    with SingleTickerProviderStateMixin
    implements RulerHands {
  @override
  RulerEditor get edit => widget.edit;
  @override
  List<String> get places => widget.places();
  @override
  void use(Power power, {AppLook? look}) => widget.onUse(power, look);
  @override
  void play() => widget.onPlay();
  @override
  void leave() => widget.onLeave();

  late final crack = AnimationController(
    vsync: this,
    duration: KageMotion.cracks,
  );
  List<Crack>? cracks;
  bool was = false;

  /// Whether the book was pulled up over most of the page, and how far a
  /// finger holds it from where it stands.
  bool tall = false;
  double? pulled;

  void dropped(double speed) {
    final by = pulled ?? 0;
    if (pulled == null) return;
    setState(() => pulled = null);
    if (speed > 500 || by > 90) {
      if (!tall) return edit.close();
      setState(() => tall = false);
    } else if (speed < -500 || by < -60) {
      setState(() => tall = true);
    }
  }

  @override
  void initState() {
    super.initState();
    edit.addListener(changed);
  }

  @override
  void dispose() {
    edit.removeListener(changed);
    crack.dispose();
    super.dispose();
  }

  void changed() {
    final begins = edit.on && !was;
    was = edit.on;
    if (!mounted) return;
    if (edit.opened == null) {
      tall = false;
      pulled = null;
    }
    setState(() {});
    final from = edit.from;
    if (!begins || from == null || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    cracks = Crack.over(MediaQuery.sizeOf(context), from);
    Sounds.instance.play(Sound.gold);
    unawaited(
      crack.forward(from: 0).then((_) {
        if (mounted) setState(() => cracks = null);
      }),
    );
  }

  void note(String text, {String mark = TabNote.usual, SnackBarAction? then}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        TabNote(
          mark: mark,
          content: Text(text),
          action: then,
          duration: Duration(seconds: then == null ? 4 : 7),
        ),
      );
  }

  @override
  void burn(Block block) {
    edit.burn(block);
    Sounds.instance.play(Sound.away);
    note(
      block.own ? tr('Burnt.') : tr('Hidden.'),
      then: SnackBarAction(label: tr('Bring back'), onPressed: edit.undo),
    );
  }

  @override
  Future<void> send() async {
    if (edit.sending) return;
    if (!edit.changed) {
      edit.pull.value = 0;
      return note(tr('Everybody has it already.'));
    }
    edit
      ..close()
      ..sends(true);
    final throne = edit.reign.throne;
    final (:failure, :translated) = await edit.send();
    if (!mounted) return;
    if (failure != null) {
      edit
        ..sends(false)
        ..pull.value = 0;
      return note(failure, mark: TabNote.failed);
    }
    final before = edit.before.first.$2;
    await sent(() => pageWith(before));
    note(
      translated
          ? tr('Everybody has it now.')
          : tr('Everybody has it now, but some words were not translated.'),
      then: SnackBarAction(
        label: tr('Take it back'),
        onPressed: () => unawaited(takeBack(throne, before)),
      ),
    );
  }

  Future<void> takeBack(Throne throne, House older) async {
    final failure = await edit.takeBack(throne, older);
    note(
      failure ?? tr('Everybody has the old one again.'),
      mark: failure == null ? TabNote.usual : TabNote.failed,
    );
  }

  /// The page as it was with [older], taken while something lies over it.
  Future<ui.Image?> pageWith(House older) async {
    final sharp = MediaQuery.devicePixelRatioOf(context);
    edit.lookBack(older);
    // The colours of the app need that long to change.
    await Future<void>.delayed(KageMotion.hero + KageMotion.fast);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !edit.on) return null;
    final page = pageNow(sharp, of: widget.page);
    edit.catchUp();
    return page;
  }

  /// What went to everybody takes the ruler along: they fall through its
  /// kanji, out of the page that [older] brings into the app as everybody has
  /// it, and out of the editor. With changes that are not sent they come out
  /// in the editor again.
  Future<void> sent(Future<ui.Image?> Function() older) async {
    edit
      ..sends(true)
      ..pull.value = 0;
    final navigator = Navigator.of(context);
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    // The page is back in its place on the picture that is taken of it.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await showArrival(
      navigator,
      kanji: '届',
      words: tr('Sent'),
      spoken: tr('Sent'),
      seconds: 3,
      older: older,
      onCovered: () => edit.changed ? edit.sends(false) : edit.leave(),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = AppLayout.tvOf(context);
      final safe = MediaQuery.paddingOf(context);
      final below = MediaQuery.viewInsetsOf(context).bottom > 0
          ? 6.0
          : math.max(10.0, safe.bottom);
      final screen = MediaQuery.sizeOf(context).height;
      final most = box.maxHeight - below - 60;
      final height = math.min(
        (tall ? screen * .88 : EditLayer.bookHeight(screen)) - (pulled ?? 0),
        most,
      );
      final about = edit.opened == null || !edit.editing ? null : bookOf(this);
      return Stack(
        fit: StackFit.expand,
        children: [
          if (about != null)
            AnimatedPositioned(
              duration:
                  pulled != null || MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : KageMotion.base,
              curve: KageMotion.enter,
              key: ValueKey(switch (edit.opened!) {
                OpenBlock(:final id) => id,
                OpenEffect(:final place) => place,
                OpenNew() => 'new',
                OpenWhole() => 'whole',
              }),
              left: wide ? null : 0,
              right: wide ? 32 : 0,
              bottom: wide ? 24 : below,
              height: math.max(height, 160),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: RulerBook.sideways(context) ? 600 : 520,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: wide ? 10 : 6),
                    child: RulerBook(
                      title: about.title,
                      leaves: about.leaves,
                      leaf: edit.leaf,
                      onTurn: edit.turn,
                      onClose: edit.close,
                      onDrag: (by) =>
                          setState(() => pulled = (pulled ?? 0) + by),
                      onDropped: dropped,
                      end: BookEnds(about.end),
                    ),
                  ),
                ),
              ),
            ),
          if (edit.editing && edit.opened == null && edit.lifted == null)
            Positioned(
              right: 0,
              bottom: widget.room,
              child: _Ribbon(onPressed: () => edit.open(const OpenWhole())),
            ),
          if (edit.editing && edit.lifted != null)
            RulerPile(edit, onBurn: burn),
          if (cracks case final cracks?)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: crack,
                builder: (_, _) =>
                    CustomPaint(painter: GoldCracks(cracks, crack.value)),
              ),
            ),
        ],
      );
    },
  );
}

/// The bookmark that sticks out of the edge of the screen while the book of
/// the whole app is shut.
class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.onPressed});
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final ink = readableOn(context.accent, bgDeep, fgBright, 4.5);
    return FocusBox(
      key: const Key('book-open'),
      radius: KageRadius.sm,
      frameGap: 0,
      onPressed: onPressed,
      child: Container(
        constraints: const BoxConstraints(minHeight: 50),
        padding: const EdgeInsets.fromLTRB(12, 6, 14, 6),
        decoration: BoxDecoration(
          color: context.accent,
          borderRadius: const BorderRadius.horizontal(
            left: Radius.circular(KageRadius.sm),
          ),
          boxShadow: const [BoxShadow(color: scrim, blurRadius: 16)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KanjiMark('本', size: 22, color: ink),
            const SizedBox(width: KageSpace.s2),
            Text(
              tr('Whole app'),
              style: uiStyle(context, weight: FontWeight.w600, color: ink),
            ),
          ],
        ),
      ),
    );
  }
}
