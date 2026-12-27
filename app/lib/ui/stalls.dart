// The stalls of the night market. Every one of them ends with something to
// watch or to wear.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/festival.dart';
import '../data/models.dart';
import '../data/profiles.dart';
import '../data/search.dart' show SearchHit;
import 'components.dart';
import 'festival_art.dart';
import 'profile_books.dart' show BooksHeader;
import 'stall_fortune.dart';
import 'stall_goldfish.dart';
import 'stall_masks.dart';
import 'stall_shooting.dart';
import '../words/words.dart';

/// Somebody on the street, and what the stalls have for them.
class Visit {
  const Visit({
    required this.purse,
    required this.nights,
    required this.shows,
    required this.hitOf,
    required this.cardOf,
    required this.watch,
    this.profiles,
  });
  final Purse purse;

  /// How many nights the street still stands.
  final int nights;

  /// Shows and films that are new to them.
  final List<Anime> shows;

  /// A slip of paper keeps a show the way the account does.
  final SearchHit Function(Anime card) hitOf;
  final Anime Function(SearchHit hit) cardOf;
  final ValueChanged<Anime> watch;
  final ProfileManager? profiles;

  /// What to say when tonight's tries are over.
  String get later => nights > 1
      ? tr('Come back tomorrow night.')
      : tr('This is the last night of the street.');
}

Future<void> openStall(BuildContext context, Stall stall, Visit visit) =>
    Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => switch (stall) {
          Stall.goldfish => GoldfishPage(visit),
          Stall.fortune => FortunePage(visit),
          Stall.masks => MasksPage(visit),
          Stall.shooting => ShootingPage(visit),
        },
      ),
    );

/// "One more scoop tonight."
String triesLeft(Stall stall, int left) => stall == Stall.goldfish
    ? switch (left) {
        0 => tr('That was your last scoop tonight.'),
        1 => tr('One more scoop tonight.'),
        2 => tr('Two more scoops tonight.'),
        3 => tr('Three more scoops tonight.'),
        _ => trn(left, '{n} more scoop tonight.', '{n} more scoops tonight.'),
      }
    : switch (left) {
        0 => tr('That was your last cork tonight.'),
        1 => tr('One more cork tonight.'),
        2 => tr('Two more corks tonight.'),
        3 => tr('Three more corks tonight.'),
        4 => tr('Four more corks tonight.'),
        5 => tr('Five more corks tonight.'),
        _ => trn(left, '{n} more cork tonight.', '{n} more corks tonight.'),
      };

/// What a stall says, over the foot of its page.
class StallWords extends StatelessWidget {
  const StallWords(this.title, this.text, {super.key, this.buttons = const []});
  final String title, text;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    final size = wide
        ? (title.length > 26 ? 34.0 : 44.0)
        : (title.length > 26 ? 24.0 : 30.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(
          child: Text(
            title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: display.copyWith(fontSize: size, height: 1.12),
          ),
        ),
        const SizedBox(height: KageSpace.s2),
        Text(
          text,
          style: roleStyle(context, TextRole.body, color: MarketColors.words),
        ),
        if (buttons.isNotEmpty) ...[
          const SizedBox(height: KageSpace.s4),
          FrameOutdent(
            child: Wrap(
              spacing: wide ? 14 : 0,
              runSpacing: KageSpace.s1,
              children: buttons,
            ),
          ),
        ],
      ],
    );
  }
}

/// The page of a stall: its board all over it, and what it says at the foot,
/// or on anything wide at the left.
class StallPage extends StatelessWidget {
  const StallPage({
    super.key,
    required this.stall,
    required this.words,
    required this.board,
    this.ground = MarketColors.sky,
  });
  final Stall stall;
  final StallWords words;

  /// Its background from the top down.
  final List<Color> ground;

  /// What is on it, with the room that nothing else takes.
  final Widget Function(BuildContext context, Rect room) board;

  @override
  Widget build(BuildContext context) {
    final page = MediaQuery.sizeOf(context), wide = page.width >= 900;
    final safe = MediaQuery.viewPaddingOf(context);
    final foot = 214 + safe.bottom + roomForText(context, 170);
    final room = wide
        ? Rect.fromLTRB(page.width * .36, 96, page.width - 48, page.height - 48)
        : Rect.fromLTRB(
            16,
            math.max(safe.top, 25) + 60,
            page.width - 16,
            math.max(page.height - foot, 380),
          );
    final still = MediaQuery.disableAnimationsOf(context);
    final said = Align(
      alignment: Alignment.bottomLeft,
      child: Padding(
        padding: wide
            ? const EdgeInsets.fromLTRB(56, 0, 0, 64)
            : EdgeInsets.fromLTRB(20, 0, 20, 24 + safe.bottom),
        child: SizedBox(
          width: wide ? page.width * .36 - 72 : null,
          child: AnimatedSwitcher(
            duration: still ? Duration.zero : KageMotion.slow,
            // The last words are gone at once, with their buttons.
            layoutBuilder: (now, _) => now!,
            child: KeyedSubtree(
              key: ValueKey('${words.title} ${words.text}'),
              child: Semantics(liveRegion: true, child: words),
            ),
          ),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: ground.last,
      body: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: ground,
              ),
            ),
          ),
          board(context, room),
          // Shade under the words, which the board lies beneath.
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: wide ? Alignment.centerLeft : Alignment.bottomCenter,
                  end: wide ? Alignment.center : Alignment.topCenter,
                  colors: const [bgDeep90, bgDeep70, bgDeepClear],
                  stops: wide ? const [0, .5, 1] : const [0, .22, .4],
                ),
              ),
            ),
          ),
          said,
          Positioned(
            left: 0,
            top: 0,
            right: 0,
            child: wide
                ? const BooksHeader(isTV: true, back: true)
                : SafeArea(
                    bottom: false,
                    minimum: const EdgeInsets.fromLTRB(8, 25, 20, 0),
                    child: Row(
                      children: [
                        const AppBackButton(),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            stall.label,
                            style: roleStyle(
                              context,
                              TextRole.heading,
                              color: fgBright,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Tells the painters that there is a new moment to draw.
class Moment extends ChangeNotifier {
  void pass() => notifyListeners();
}

/// A game in which something is aimed at: with a finger that lets go, with
/// the mouse, or with the arrows and OK.
abstract class AimState<T extends StatefulWidget> extends State<T>
    with SingleTickerProviderStateMixin {
  Visit get visit;
  Stall get stall;

  /// Aims for people who can't see the board, and fires.
  void lucky();

  /// Fires at [aim].
  void fire();

  /// Whether it can be fired now.
  bool get ready;

  /// Moves what is on the board on by [by] seconds.
  void advance(double by);

  /// Whether something still moves when animations are off.
  bool get busy;

  final goods = Covers(), moment = Moment();
  final board = FocusNode(), button = FocusNode();
  final _held = <LogicalKeyboardKey>{};
  late final _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  /// Seconds since the page opened.
  double time = 0;
  bool still = false;
  Rect room = Rect.zero;
  Offset aim = Offset.zero;

  /// How fast it moves, in points a second.
  Offset pace = Offset.zero;
  Offset _aimed = Offset.zero, _pressed = Offset.zero;

  late int left = visit.purse.left(stall);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    still = MediaQuery.disableAnimationsOf(context);
    goods.load(context, [for (final show in visit.shows) coverOf(show)]);
    go();
  }

  @override
  void dispose() {
    _ticker.dispose();
    goods.dispose();
    moment.dispose();
    board.dispose();
    button.dispose();
    super.dispose();
  }

  /// Lets time pass until nothing moves.
  void go() {
    if (_ticker.isActive || still && !busy && _held.isEmpty) return;
    _last = Duration.zero;
    unawaited(_ticker.start());
  }

  void _tick(Duration elapsed) {
    // A page that was away doesn't jump.
    final by = math.min((elapsed - _last).inMicroseconds / 1e6, .05);
    _last = elapsed;
    if (by <= 0) return;
    time += by;
    if (_held.isNotEmpty && ready) {
      double way(LogicalKeyboardKey more, LogicalKeyboardKey less) =>
          (_held.contains(more) ? 1.0 : 0) - (_held.contains(less) ? 1 : 0);
      point(
        aim +
            Offset(
                  way(
                    LogicalKeyboardKey.arrowRight,
                    LogicalKeyboardKey.arrowLeft,
                  ),
                  way(LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowUp),
                ) *
                (room.shortestSide * .8 * by),
      );
    }
    final now = (aim - _aimed) / by;
    pace = Offset.lerp(pace, now, .25)!;
    _aimed = aim;
    advance(by);
    moment.pass();
    if (still && !busy && _held.isEmpty) _ticker.stop();
  }

  void place(Rect now) {
    if (now == room) return;
    final first = room == Rect.zero;
    placed(room, now);
    room = now;
    aim = first ? now.center : clamped(aim);
    if (first) _aimed = aim;
  }

  /// The board changed from [before], which is nothing at first.
  void placed(Rect before, Rect now) {}

  Offset clamped(Offset at) => Offset(
    clampDouble(at.dx, room.left, room.right),
    clampDouble(at.dy, room.top, room.bottom),
  );

  void point(Offset at) {
    aim = clamped(at);
    if (still) moment.pass();
  }

  bool _touches(PointerEvent event) => event.kind == PointerDeviceKind.touch;

  /// A finger that moves on hides what it is over, so the aim leaves it
  /// upwards.
  Offset _over(PointerEvent event) {
    if (!_touches(event)) return event.localPosition;
    final way = (event.localPosition - _pressed).distance;
    return event.localPosition - Offset(0, math.min(56, way * .6));
  }

  void _down(PointerDownEvent event) {
    if (!ready) return;
    _pressed = event.localPosition;
    point(event.localPosition);
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (const [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    ].contains(key)) {
      // Without a try there are only the buttons.
      if (!ready && event is! KeyUpEvent) return KeyEventResult.ignored;
      event is KeyUpEvent ? _held.remove(key) : _held.add(key);
      go();
      return KeyEventResult.handled;
    }
    if (const [
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.numpadEnter,
      LogicalKeyboardKey.space,
    ].contains(key)) {
      if (event is KeyDownEvent) shoot();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void shoot() {
    if (!ready) return;
    unawaited(HapticFeedback.lightImpact());
    unawaited(visit.purse.use(stall));
    setState(() => left--);
    fire();
    go();
  }

  /// Shows [then] what the shot came to, with the remote on its buttons, or
  /// back on the board for the next one.
  void settle(VoidCallback then) {
    if (!mounted) return;
    setState(then);
    _held.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (button.context != null ? button : board).requestFocus();
    });
  }

  /// The board that [painter] draws.
  Widget aimed(CustomPainter painter, {required String label}) => Focus(
    focusNode: board,
    autofocus: left > 0,
    onKeyEvent: _key,
    child: Semantics(
      container: true,
      button: ready,
      label: label,
      onTap: ready ? lucky : null,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerHover: (event) {
          if (ready) point(event.localPosition);
        },
        onPointerDown: _down,
        onPointerMove: (event) {
          if (ready) point(_over(event));
        },
        onPointerUp: (_) => shoot(),
        child: CustomPaint(
          size: Size.infinite,
          painter: painter,
          willChange: !still,
        ),
      ),
    ),
  );

  /// What can be done with a show that was won.
  List<Widget> won(Anime show, {required VoidCallback back}) {
    final wide = AppLayout.tvOf(context);
    return [
      AppButton(
        key: const Key('stall-watch'),
        label: tr('Watch'),
        icon: LucideIcons.play,
        filled: true,
        isTV: wide,
        focusNode: button,
        onPressed: () => visit.watch(show),
      ),
      AppButton(
        key: const Key('stall-back'),
        label: tr('Put it back'),
        isTV: wide,
        onPressed: back,
      ),
    ];
  }

  /// The way out when no try is left.
  List<Widget> get leave => [
    AppButton(
      key: const Key('stall-leave'),
      label: tr('Back to the street'),
      isTV: AppLayout.tvOf(context),
      focusNode: button,
      onPressed: () => Navigator.maybePop(context),
    ),
  ];
}

/// The picture that stands for a show at the stalls.
String coverOf(Anime show) =>
    show.cover.isNotEmpty ? show.cover : show.coverLarge;
