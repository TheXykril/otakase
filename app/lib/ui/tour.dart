import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../data/movies.dart';
import '../data/store.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'burning_note.dart';
import 'components.dart';
import '../words/words.dart';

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

Note get continueNote => Note(
  'continue',
  '続',
  tr('Continue watching'),
  tr('What you started waits here and goes on where you stopped.'),
);
Note get listsNote => Note(
  'lists',
  '棚',
  tr('Your lists'),
  tr(
    'Each list stands behind a spine. Press one to go from Planning to '
    'Watching, Completed and so on.',
  ),
);
Note get titleListNote => Note(
  'title-list',
  '録',
  tr('Save it for later'),
  tr('Put it on a list here, and it waits for you on Home.'),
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
  final start = Note(
    'covers',
    '選',
    tr('Start with any cover'),
    tr(
      'Open one to read about it and play it. What you start waits at the top '
      'of Home.',
    ),
  );
  final finds = switch (contentModeOf(services.store)) {
    ContentMode.anime => tr('Search finds any anime.'),
    ContentMode.movies => tr('Search finds movies and shows.'),
    ContentMode.both => tr('Search finds anime, movies and shows together.'),
  };
  final tabs = Note(
    'tabs',
    '道',
    isTV && !isDesktop ? tr('Up brings you here') : tr('Search and More'),
    tr('{finds} More holds settings, schedule and profiles.', {'finds': finds}),
  );
  final remote = isTV
      ? Note(
          'remote',
          '操',
          tr('Your phone is a remote'),
          isDesktop
              ? tr(
                  'Pair it in More, Phone remote, and it controls this computer.',
                )
              : tr('Pair it in More, Phone remote, and it controls this TV.'),
          spot: 'more',
        )
      : Note(
          'remote',
          '操',
          tr('This phone is a TV remote'),
          tr(
            'Press here to find your TV. Then play, pause and pick titles from '
            'the sofa.',
          ),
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

/// Shows [notes] over [page] one after the other, each setting its spot
/// alight. Ends after the last one, or when stopped.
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

  /// While the page scrolls to the next spot it is only dark.
  bool moving = false;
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
    if (at >= 0 && !moving) measure();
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
    final seen = found.isEmpty ? null : found;
    if (seen != target) setState(() => target = seen);
  }

  Future<void> next() async {
    if (!mounted || moving) return;
    if (last) return Navigator.pop(context);
    setState(() => moving = true);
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
      moving = false;
      at++;
      // The page may have dropped it since: the note still says it.
      spot = found;
      if (found == null) target = null;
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
      child: moving || at < 0
          ? const ColoredBox(color: bgDeep90, child: SizedBox.expand())
          : note(widget.notes[at]),
    );
  }

  Widget note(Note note) {
    final many = widget.notes.length > 1;
    return BurningNote(
      kanji: note.kanji,
      title: note.title,
      text: note.text,
      spot: target,
      count: many
          ? tr('{at} of {notes}', {'at': at + 1, 'notes': widget.notes.length})
          : null,
      go: !many
          ? tr('Got it')
          : last
          ? tr('Done')
          : tr('Next'),
      // Focus moves to the new one, which a screen reader reads.
      goKey: const Key('note-next'),
      stopKey: const Key('note-stop'),
      onGo: next,
      onStop: many && !last ? () => Navigator.pop(context) : null,
    );
  }
}

/// How to jump in a video, said once over the first one: on a phone beside
/// the side to tap, elsewhere by the keys that do it.
class JumpNote extends StatelessWidget {
  const JumpNote({super.key, required this.isTV, required this.onDone});
  final bool isTV;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    if (isTV || isDesktop) {
      return note(
        title: isDesktop
            ? tr('Arrow keys jump 10 seconds')
            : tr('Left and right jump 10 seconds'),
        text: isDesktop
            ? tr('Space pauses and F fills the screen. Press ? for every key.')
            : tr(
                'OK pauses, and held down it plays at double speed. Up or down '
                'shows everything else.',
              ),
      );
    }
    final safe = MediaQuery.viewPaddingOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        // In the third of the screen that takes the double tap.
        final room = safe.deflateRect(Offset.zero & box.biggest);
        final spot = Rect.fromCenter(
          center: Offset(room.left + room.width * 5 / 6, room.center.dy),
          width: 104,
          height: 104,
        );
        return Stack(
          children: [
            Positioned.fill(
              child: note(
                title: tr('Double tap here'),
                text: tr(
                  'Jumps 10 seconds ahead. Left side goes back. Hold the '
                  'picture for double speed.',
                ),
                spot: spot,
              ),
            ),
            Positioned.fromRect(
              rect: spot,
              child: IgnorePointer(
                child: ExcludeSemantics(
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
          ],
        );
      },
    );
  }

  Widget note({required String title, required String text, Rect? spot}) =>
      BurningNote(
        kanji: '飛',
        title: title,
        text: text,
        spot: spot,
        round: KageRadius.full,
        overVideo: true,
        go: tr('Got it'),
        goKey: const Key('jump-note-done'),
        onGo: onDone,
      );
}
