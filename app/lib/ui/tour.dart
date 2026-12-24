import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../data/movies.dart';
import '../data/store.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'components.dart';
import 'paper_note.dart';

class Note {
  const Note(this.id, this.kanji, this.title, this.text, {String? spot})
    : spot = spot ?? id;

  /// What it is remembered by once seen, and the [NoteSpot] it points at.
  final String id, spot;
  final String kanji, title, text;
}

/// Notes the profile on this device has yet to see. Setup and the tour put
/// them there, so nobody who used the app before is shown any.
extension Notes on AppStore {
  static const _key = 'Notes';
  static const _all = ['continue', 'lists', 'title-list', 'player'];
  bool noteWaits(String id) => strings(_key).contains(id);
  Future<void> bringNotes() => set(_key, _all);
  Future<void> noteSeen(String id) async {
    if (noteWaits(id)) {
      await set(_key, strings(_key).where((other) => other != id).toList());
    }
  }
}

const continueNote = Note(
  'continue',
  '続',
  'Continue watching',
  'What you started waits here and goes on where you stopped.',
);
const listsNote = Note(
  'lists',
  '棚',
  'Your lists',
  'Each list stands behind a spine. Press one to go from Planning to '
      'Watching, Completed and so on.',
);
const titleListNote = Note(
  'title-list',
  '録',
  'Save it for later',
  'Put it on a list here, and it waits for you on Home.',
);

/// The notes of the tour, as far as [home] has what they are about.
List<Note> tourNotes(
  BuildContext home,
  BuildContext shell,
  AppServices services,
  bool isTV,
) {
  bool there(BuildContext page, Note note) =>
      NoteSpot.find(page, note.spot) != null;
  const start = Note(
    'covers',
    '選',
    'Start with any cover',
    'Open one to read about it and play it. What you start waits at the top '
        'of Home.',
  );
  final finds = switch (contentModeOf(services.store)) {
    ContentMode.anime => 'Search finds any anime.',
    ContentMode.movies => 'Search finds movies and shows.',
    ContentMode.both => 'Search finds anime, movies and shows together.',
  };
  final tabs = Note(
    'tabs',
    '道',
    isTV && !isDesktop ? 'Up brings you here' : 'Search and More',
    '$finds More holds settings, schedule and profiles.',
  );
  final remote = isTV
      ? Note(
          'remote',
          '操',
          'Your phone is a remote',
          'Pair it in More, Phone remote, and it controls this '
              '${isDesktop ? 'computer' : 'TV'}.',
          spot: 'more',
        )
      : const Note(
          'remote',
          '操',
          'This phone is a TV remote',
          'Press here to find your TV. Then play, pause and pick titles from '
              'the sofa.',
        );
  return [
    if (there(home, continueNote))
      continueNote
    else if (there(home, start))
      start,
    if (there(home, listsNote)) listsNote,
    for (final note in [tabs, remote])
      if (there(shell, note)) note,
  ];
}

/// How far past the screen Home is laid out while the tour is due.
const tourExtent = ScrollCacheExtent.pixels(3000);

/// Shows [note] on [page] once, when its profile has not seen it yet. True
/// when it was shown.
Future<bool> showNoteOnce(
  BuildContext page,
  AppServices services,
  Note note,
) async {
  if (!services.store.noteWaits(note.id)) return false;
  await WidgetsBinding.instance.endOfFrame;
  if (!page.mounted ||
      ModalRoute.isCurrentOf(page) == false ||
      NoteSpot.find(page, note.spot) == null) {
    return false;
  }
  await showNotes(page, services, [note]);
  return true;
}

/// Lays [notes] over [page] one after the other, each beside its spot with
/// the rest of the page dimmed. Ends after the last one, or when stopped.
Future<void> showNotes(
  BuildContext page,
  AppServices services,
  List<Note> notes,
) async {
  if (notes.isEmpty) return;
  await showGeneralDialog<void>(
    context: page,
    barrierColor: Colors.transparent,
    transitionDuration: MediaQuery.disableAnimationsOf(page)
        ? Duration.zero
        : KageMotion.base,
    pageBuilder: (_, _, _) => Material(
      type: MaterialType.transparency,
      child: _NoteLayer(page: page, services: services, notes: notes),
    ),
  );
  // The page is the current one again after this frame.
  await WidgetsBinding.instance.endOfFrame;
}

class _NoteLayer extends StatefulWidget {
  const _NoteLayer({
    required this.page,
    required this.services,
    required this.notes,
  });
  final BuildContext page;
  final AppServices services;
  final List<Note> notes;
  @override
  State<_NoteLayer> createState() => _NoteLayerState();
}

class _NoteLayerState extends State<_NoteLayer> {
  int at = -1;
  BuildContext? spot;

  /// Where the spot is on the screen.
  Rect? target;

  /// Whether there is room beside it for the note, or the note covers it.
  bool beside = true;
  final paper = GlobalKey();
  bool get last => at == widget.notes.length - 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      next();
      follow();
    });
  }

  /// Keeps up with a page that still loads and moves under the note.
  void follow([Duration? _]) {
    if (!mounted) return;
    if (at >= 0) measure();
    WidgetsBinding.instance.addPostFrameCallback(follow);
  }

  void measure() {
    final at = spot, overlay = Overlay.of(context).context.findRenderObject();
    if (at == null || !at.mounted || overlay is! RenderBox) return;
    final box = at.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final found = (box.localToGlobal(Offset.zero, ancestor: overlay) & box.size)
        .inflate(4)
        .intersect((Offset.zero & overlay.size).deflate(4));
    final note = paper.currentContext?.size?.height;
    final safe = MediaQuery.viewPaddingOf(context);
    final room =
        note == null ||
        note + (beside ? 0 : PaperNote.reach) + _Beside.away <=
            math.max(
              found.top - safe.top,
              overlay.size.height - safe.bottom - found.bottom,
            );
    if (found != target || room != beside) {
      setState(() {
        target = found;
        beside = room;
      });
    }
  }

  Future<void> next() async {
    if (!mounted) return;
    if (last) return Navigator.pop(context);
    final note = widget.notes[at + 1];
    final found = widget.page.mounted
        ? NoteSpot.find(widget.page, note.spot)
        : null;
    if (found != null) {
      await Scrollable.ensureVisible(
        found,
        alignment: .5,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : KageMotion.slow,
        curve: KageMotion.move,
      );
    }
    if (!mounted) return;
    setState(() {
      at++;
      // The page may have dropped it since: the note still says it.
      spot = found;
    });
    measure();
    await widget.services.store.noteSeen(note.id);
  }

  KeyEventResult onKey(FocusNode _, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) Navigator.pop(context);
      return KeyEventResult.handled;
    }
    if (isDesktop || !AppLayout.tvOf(context)) return KeyEventResult.ignored;
    if ([
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.gameButtonA,
    ].contains(event.logicalKey)) {
      if (event is KeyDownEvent) next();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final remote = AppLayout.tvOf(context) && !isDesktop;
    return Focus(
      autofocus: remote,
      canRequestFocus: remote,
      onKeyEvent: onKey,
      child: at < 0
          ? const SizedBox.expand()
          : LayoutBuilder(
              builder: (context, box) => Stack(
                children: [
                  Positioned.fill(
                    child: ExcludeSemantics(
                      child: TweenAnimationBuilder<Rect?>(
                        tween: RectTween(end: target),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : KageMotion.base,
                        curve: KageMotion.move,
                        builder: (context, hole, _) =>
                            CustomPaint(painter: _Dimmed(hole)),
                      ),
                    ),
                  ),
                  Positioned.fill(child: placed(box.biggest, remote)),
                ],
              ),
            ),
    );
  }

  Widget placed(Size screen, bool remote) {
    final around =
        target ?? Offset(screen.width / 2, screen.height / 2) & .zero;
    final width = math.min(
      screen.width - 40,
      AppLayout.tvOf(context) ? 640.0 : 400.0,
    );
    final left = (around.center.dx - width / 2).clamp(
      20.0,
      screen.width - 20 - width,
    );
    final below = screen.height - around.bottom >= around.top;
    final note = widget.notes[at];
    return CustomSingleChildLayout(
      delegate: _Beside(
        around,
        below: below,
        left: left,
        width: width,
        safe: MediaQuery.viewPaddingOf(context),
      ),
      child: Semantics(
        key: paper,
        container: true,
        liveRegion: true,
        child: PaperNote(
          key: ValueKey('note-${note.id}'),
          kanji: note.kanji,
          title: note.title,
          text: note.text,
          side: target == null || !beside
              ? null
              : below
              ? NoteSide.top
              : NoteSide.bottom,
          pointer: (around.center.dx - left).clamp(28.0, width - 28),
          footer: footer(remote),
        ),
      ),
    );
  }

  Widget footer(bool remote) {
    final many = widget.notes.length > 1;
    final go = !many
        ? 'Got it'
        : last
        ? 'Done'
        : 'Next';
    return Wrap(
      alignment: many ? WrapAlignment.spaceBetween : WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: KageSpace.s2,
      children: [
        if (many)
          Text(
            '${at + 1} of ${widget.notes.length}',
            style: roleStyle(context, TextRole.kicker, color: paperMuted),
          ),
        if (remote)
          Wrap(
            spacing: KageSpace.s5,
            children: [
              if (many && !last)
                PaperKey('Back', 'Stop', onTap: () => Navigator.pop(context)),
              PaperKey('OK', go, onTap: next),
            ],
          )
        else
          Wrap(
            children: [
              if (many && !last)
                PaperButton(
                  key: const Key('note-stop'),
                  label: 'Stop',
                  onPressed: () => Navigator.pop(context),
                ),
              PaperButton(
                // Focus moves to the new one, which a screen reader reads.
                key: const Key('note-next'),
                label: go,
                filled: true,
                autofocus: isDesktop,
                onPressed: next,
              ),
            ],
          ),
      ],
    );
  }
}

/// Puts the note under or over [target], and over a part of it where the
/// screen has no room beside it.
class _Beside extends SingleChildLayoutDelegate {
  const _Beside(
    this.target, {
    required this.below,
    required this.left,
    required this.width,
    required this.safe,
  });
  final Rect target;
  final bool below;
  final double left, width;
  final EdgeInsets safe;
  static const _gap = 6.0, _margin = 12.0, away = _gap + _margin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) => BoxConstraints(
    minWidth: width,
    maxWidth: width,
    maxHeight: math.max(0, box.maxHeight - safe.vertical - _margin * 2),
  );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final highest = safe.top + _margin;
    final lowest = math.max(
      highest,
      size.height - safe.bottom - _margin - child.height,
    );
    return Offset(
      left,
      (below ? target.bottom + _gap : target.top - _gap - child.height).clamp(
        highest,
        lowest,
      ),
    );
  }

  @override
  bool shouldRelayout(_Beside old) =>
      old.target != target || old.width != width || old.safe != safe;
}

/// The page behind a note: dark, but for what the note is about.
class _Dimmed extends CustomPainter {
  const _Dimmed(this.hole);
  final Rect? hole;
  @override
  void paint(Canvas canvas, Size size) {
    final dark = Path()..addRect(Offset.zero & size);
    final hole = this.hole;
    if (hole == null || hole.isEmpty) {
      canvas.drawPath(dark, Paint()..color = bgDeep70);
      return;
    }
    final spot = RRect.fromRectAndRadius(
      hole,
      const Radius.circular(KageRadius.tile),
    );
    canvas
      ..drawPath(
        dark
          ..addRRect(spot)
          ..fillType = PathFillType.evenOdd,
        Paint()..color = bgDeep70,
      )
      ..drawRRect(
        spot,
        Paint()
          ..color = shu
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
  }

  @override
  bool shouldRepaint(_Dimmed old) => old.hole != hole;
}

/// How to jump in a video, said once over the first one: on a phone beside
/// the side to tap, elsewhere by the keys that do it.
class JumpNote extends StatelessWidget {
  const JumpNote({super.key, required this.isTV, required this.onDone});
  final bool isTV;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final button = PaperButton(
      key: const Key('jump-note-done'),
      label: 'Got it',
      filled: true,
      onPressed: onDone,
    );
    if (isTV || isDesktop) {
      return Align(
        alignment: const Alignment(0, .7),
        child: SizedBox(
          width: 620,
          child: PaperNote(
            kanji: '飛',
            title: isDesktop
                ? 'Arrow keys jump 10 seconds'
                : 'Left and right jump 10 seconds',
            text: isDesktop
                ? 'Space pauses and F fills the screen. Press ? for every key.'
                : 'OK pauses. Up or down shows everything else.',
            footer: Align(
              alignment: Alignment.centerRight,
              child: isDesktop
                  ? button
                  : PaperKey('OK', 'Got it', onTap: onDone),
            ),
          ),
        ),
      );
    }
    return SafeArea(
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: PaperNote(
                  kanji: '飛',
                  title: 'Double tap here',
                  text: 'Jumps 10 seconds ahead. Left side goes back.',
                  side: NoteSide.right,
                  footer: Align(
                    alignment: Alignment.centerRight,
                    child: button,
                  ),
                ),
              ),
            ),
          ),
          // The third of the screen that takes the double tap.
          Expanded(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Center(
                  child: Container(
                    width: 104,
                    height: 104,
                    decoration: const BoxDecoration(
                      color: bgDeep70,
                      shape: BoxShape.circle,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          LucideIcons.fastForward,
                          size: 36,
                          color: fgBright,
                        ),
                        MediaQuery.withNoTextScaling(
                          child: Text(
                            '10 s',
                            style: roleStyle(
                              context,
                              TextRole.label,
                              color: fgBright,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
