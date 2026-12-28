import 'package:flutter/material.dart';

import '../data/sounds.dart';
import '../desktop/desktop_core.dart';
import 'components.dart';

/// Where a phone's tabs end, for a [TabNote] to come out of.
class TabsEdge extends InheritedWidget {
  const TabsEdge({
    super.key,
    required this.bottom,
    this.side = 0,
    this.lying,
    required super.child,
  });

  /// From the bottom of the page up to the top of its tabs, 0 without any.
  final double bottom;

  /// From the side of the page to the tabs.
  final double side;

  /// The snow or leaves on the tabs, which stay in front of a note.
  final CustomPainter? lying;
  static TabsEdge? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabsEdge>();
  @override
  bool updateShouldNotify(TabsEdge old) =>
      old.bottom != bottom ||
      old.side != side ||
      (lying == null
          ? old.lying != null
          : old.lying == null || lying!.shouldRepaint(old.lying!));
}

/// The app's small message: a plate that slides up from behind a phone's
/// tabs and sinks back. Pages without tabs, TVs and computers let it out of
/// the edge of the screen.
class TabNote extends SnackBar {
  const TabNote({
    super.key,
    required super.content,
    this.mark = usual,
    super.action,
    super.duration,
    super.animation,
    // A message with a button would stay until somebody presses it.
  }) : super(persist: false, behavior: SnackBarBehavior.fixed);

  static const usual = '報', lost = '断', found = '繋', failed = '誤', out = '出';
  final String mark;

  @override
  TabNote withAnimation(Animation<double> newAnimation, {Key? fallbackKey}) =>
      TabNote(
        key: key ?? fallbackKey,
        content: content,
        mark: mark,
        action: action,
        duration: duration,
        animation: newAnimation,
      );

  @override
  State<SnackBar> createState() => _TabNoteState();
}

class _TabNoteState extends State<SnackBar> {
  late final rise = CurvedAnimation(
    parent: widget.animation!,
    curve: KageMotion.enter,
    reverseCurve: KageMotion.exit,
  );
  final swiped = UniqueKey();

  @override
  void initState() {
    super.initState();
    final sound = switch ((widget as TabNote).mark) {
      TabNote.failed || TabNote.lost => Sound.fail,
      TabNote.found => Sound.on,
      _ => null,
    };
    if (sound == null) return;
    // The pages under this one hold the same message.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
        Sounds.instance.play(sound);
      }
    });
  }

  @override
  void dispose() {
    rise.dispose();
    super.dispose();
  }

  void gone(SnackBarClosedReason why) =>
      ScaffoldMessenger.of(context).removeCurrentSnackBar(reason: why);

  @override
  Widget build(BuildContext context) {
    final note = widget as TabNote;
    final tv = AppLayout.tvOf(context);
    final edge = TabsEdge.of(context);
    final tabs = edge?.bottom ?? 0.0;
    final still =
        MediaQuery.accessibleNavigationOf(context) ||
        MediaQuery.disableAnimationsOf(context);
    // The edge of a TV's picture can be cut off.
    final under = tabs > 0
        // Room for the snow in front of it.
        ? (edge?.lying == null ? 0.0 : 8.0)
        : tv && !isDesktop
        ? 27.0
        : MediaQuery.paddingOf(context).bottom;
    final line = BorderSide(color: lineStrong);
    final plate = DecoratedBox(
      decoration: BoxDecoration(
        color: panelRaised,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(KageRadius.lg),
        ),
        border: Border(top: line, left: line, right: line),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          note.action == null ? 12 : 4,
          note.action == null ? 16 : 6,
          (note.action == null ? 12 : 4) + under,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            KanjiMark(note.mark, size: tv ? 24 : 20),
            const SizedBox(width: 10),
            Flexible(
              child: DefaultTextStyle(
                style: uiStyle(
                  context,
                  size: tv ? 20 : 15,
                  weight: FontWeight.w600,
                  color: fgBright,
                  height: 1.25,
                ),
                child: note.content,
              ),
            ),
            ?note.action,
          ],
        ),
      ),
    );
    return Padding(
      // Over the line on top of the tabs, so that the two are one piece.
      padding: EdgeInsets.fromLTRB(54, 0, 54, tabs > 0 ? tabs - 1 : 0),
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: CustomPaint(
            key: const Key('before-note'),
            foregroundPainter: switch (edge?.lying) {
              final lying? => _Front(
                lying,
                still ? kAlwaysCompleteAnimation : rise,
                page: MediaQuery.sizeOf(context).width,
                side: edge!.side,
              ),
              null => null,
            },
            child: ClipRect(
              child: AnimatedBuilder(
                animation: rise,
                builder: (context, child) => FractionalTranslation(
                  translation: Offset(0, still ? 0 : 1 - rise.value),
                  child: child,
                ),
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  onDismiss: () => gone(SnackBarClosedReason.dismiss),
                  child: Dismissible(
                    key: swiped,
                    direction: DismissDirection.down,
                    resizeDuration: null,
                    behavior: HitTestBehavior.deferToChild,
                    onDismissed: (_) => gone(SnackBarClosedReason.swipe),
                    child: Material(
                      type: MaterialType.transparency,
                      child: plate,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What lies on the tabs, once more over the foot of a note, so that the note
/// comes up behind it.
class _Front extends CustomPainter {
  _Front(this.lying, this.rise, {required this.page, required this.side})
    : super(repaint: rise);
  final CustomPainter lying;
  final Animation<double> rise;
  final double page, side;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(
          0,
          size.height * (1 - rise.value),
          size.width,
          size.height,
        ),
      )
      // A note lies in the middle of the page and ends a line below the top of
      // the tabs.
      ..translate(side - (page - size.width) / 2, size.height - 1);
    lying.paint(canvas, Size(page - side * 2, 0));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Front old) =>
      old.page != page || old.side != side || lying.shouldRepaint(old.lying);
}
