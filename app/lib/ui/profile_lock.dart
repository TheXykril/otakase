import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart';
import '../data/profiles.dart';
import '../data/sounds.dart';
import 'components.dart';
import 'forgot_code.dart';
import 'gold.dart';
import 'paper_seal.dart';
import 'profile_books.dart';
import '../words/words.dart';

/// Asks for the code of a profile before it is changed.
Future<ProfileUnlock?> requestProfileUnlock(
  BuildContext context,
  ProfileManager manager,
  String id,
) => pushOverAll(context, ProfileLockPage(manager: manager, id: id));

/// Asks for the code of a profile and opens it with that. The open book stays
/// on screen until the profile takes its place.
Future<void> openLockedProfile(
  BuildContext context,
  ProfileManager manager,
  String id,
) => pushOverAll(
  context,
  ProfileLockPage(manager: manager, id: id, opening: true),
);

/// Asks for a new code, twice.
Future<String?> requestNewCode(
  BuildContext context,
  ProfileManager manager,
  String id,
) => pushOverAll(
  context,
  ProfileLockPage(manager: manager, id: id, fresh: true),
);

/// Opens a full page, also from inside a side panel.
Future<T?> pushOverAll<T>(BuildContext context, Widget page) => Navigator.of(
  context,
  rootNavigator: true,
).push(OtakaseRoute<T>(builder: (_) => page));

/// What people call the device they hold, as in "on this phone".
String deviceWord(BuildContext context) =>
    switch (AppLayout.screenOf(context)) {
      TypeScreen.tv => trAs('on this', 'TV'),
      TypeScreen.desktop => trAs('on this', 'computer'),
      TypeScreen.phone =>
        MediaQuery.sizeOf(context).shortestSide < 600
            ? trAs('on this', 'phone')
            : trAs('on this', 'tablet'),
    };

/// A locked profile's book under its paper seal. Every arrow tears the paper
/// a bit more; the right code takes it off. With [opening] that opens the book
/// and the profile, and the device can be told to stop asking. With [fresh] it
/// takes a new code.
class ProfileLockPage extends StatefulWidget {
  const ProfileLockPage({
    super.key,
    required this.manager,
    required this.id,
    this.opening = false,
    this.fresh = false,
  });
  final ProfileManager manager;
  final String id;
  final bool opening, fresh;
  @override
  State<ProfileLockPage> createState() => _ProfileLockPageState();
}

class _ProfileLockPageState extends State<ProfileLockPage> {
  static Map<String, String> get arrows => {
    'U': tr('Up'),
    'L': tr('Left'),
    'R': tr('Right'),
    'D': tr('Down'),
  };

  final keys = FocusNode(debugLabel: 'profile code');
  late Profile profile = manager.profile(widget.id);
  String code = '', first = '', message = '';

  /// How often the paper was sealed again, after a wrong or a new code.
  int sealed = 0;
  bool busy = false, trust = false;
  ProfileUnlock? unlock;

  /// The book is open and the profile loads.
  bool entering = false;
  Offset swipe = Offset.zero;
  Timer? pause, clock;

  ProfileManager get manager => widget.manager;
  int get wait => widget.fresh ? 0 : manager.waitSeconds(profile.id);
  bool get ready => !busy && unlock == null && wait == 0;

  /// Someone uses a screen reader or a switch: buttons instead of swipes and
  /// nothing on a timer.
  bool get assisted => MediaQuery.accessibleNavigationOf(context);

  @override
  void initState() {
    super.initState();
    manager.addListener(profileChanged);
    if (wait > 0) tick();
  }

  @override
  void dispose() {
    manager.removeListener(profileChanged);
    pause?.cancel();
    clock?.cancel();
    keys.dispose();
    super.dispose();
  }

  void profileChanged() {
    final now = manager.profiles.where((p) => p.id == profile.id).firstOrNull;
    if (!mounted) return;
    if (now != null) {
      setState(() => profile = now);
    } else if (ModalRoute.of(context) case final route? when route.isActive) {
      // Deleted here or on another device.
      Navigator.of(context).removeRoute(route);
    }
  }

  /// Counts the wait after too many wrong codes down.
  void tick() {
    clock?.cancel();
    clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (wait == 0) timer.cancel();
      setState(() {});
    });
  }

  void add(String arrow) {
    if (!ready || code.length == PaperSeal.most) return;
    pause?.cancel();
    setState(() {
      code += arrow;
      message = '';
    });
    unawaited(HapticFeedback.selectionClick());
    Sounds.instance.tear(code.length);
    if (widget.fresh) return;
    // A device that has seen the code knows its length. Any other waits for
    // a pause.
    final length = manager.codeLength(profile);
    if (code.length == (length ?? PaperSeal.most)) {
      unawaited(check());
    } else if (length == null && code.length >= 4 && !assisted) {
      pause = Timer(KageMotion.codePause, () => unawaited(check()));
    }
  }

  void undo() {
    pause?.cancel();
    if (!ready || code.isEmpty) return;
    setState(() => code = code.substring(0, code.length - 1));
  }

  void clear() {
    pause?.cancel();
    if (ready) setState(() => code = '');
  }

  void submit() {
    if (code.length < 4 || !ready) return;
    widget.fresh ? next() : unawaited(check());
  }

  void next() {
    if (first == code) {
      Navigator.pop(context, code);
      return;
    }
    Sounds.instance.play(first.isEmpty ? Sound.gold : Sound.wrong);
    setState(() {
      message = first.isEmpty ? '' : tr('Those were different. Start again.');
      first = first.isEmpty ? code : '';
      code = '';
      sealed++;
    });
  }

  Future<void> check() async {
    pause?.cancel();
    if (!ready || code.length < 4) return;
    setState(() => busy = true);
    ProfileUnlock? result;
    var problem = tr('Wrong code. Try again.');
    try {
      result = await manager.unlock(profile.id, code);
      if (result != null && trust) {
        await manager.setAsks(profile.id, false, unlock: result);
      }
    } catch (e) {
      problem = errorMessage(e);
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      unlock = result;
      if (result == null) {
        message = problem;
        code = '';
        sealed++;
      }
    });
    if (result == null) {
      unawaited(HapticFeedback.heavyImpact());
      Sounds.instance.play(Sound.wrong);
    } else {
      Sounds.instance.play(
        widget.opening && !MediaQuery.disableAnimationsOf(context)
            ? Sound.open
            : Sound.melt,
      );
    }
    if (wait > 0) tick();
  }

  Future<void> opened() async {
    // Back may have been pressed while the seal melted.
    if (!mounted || !ModalRoute.of(context)!.isActive) return;
    if (widget.opening) {
      setState(() => entering = true);
      try {
        await manager.switchTo(profile.id, unlock: unlock, stays: true);
      } catch (_) {
        // The page behind this one shows what went wrong.
      }
      if (!mounted) return;
    }
    Navigator.pop(context, widget.opening ? null : unlock);
  }

  /// What leaves the open book alone on the page.
  Widget around(Widget child) {
    final gone = widget.opening && unlock != null;
    return IgnorePointer(
      ignoring: gone,
      child: AnimatedOpacity(
        opacity: gone ? 0 : 1,
        duration: KageMotion.slow,
        curve: KageMotion.enter,
        child: child,
      ),
    );
  }

  Future<void> forgot() async {
    pause?.cancel();
    if (busy || unlock != null) return;
    final permit = await pushOverAll<ProfileUnlock>(
      context,
      ForgotCodePage(manager: manager, id: profile.id),
    );
    if (permit == null || !mounted) return;
    final fresh = await requestNewCode(context, manager, profile.id);
    if (fresh == null || !mounted) return;
    try {
      await manager.setLock(profile.id, fresh, unlock: permit);
      if (!mounted) return;
      clock?.cancel();
      setState(() => code = fresh);
      await check();
    } catch (e) {
      if (mounted) setState(() => message = errorMessage(e));
    }
  }

  KeyEventResult key(FocusNode node, KeyEvent event) {
    final arrow = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => 'U',
      LogicalKeyboardKey.arrowDown => 'D',
      LogicalKeyboardKey.arrowLeft => 'L',
      LogicalKeyboardKey.arrowRight => 'R',
      _ => null,
    };
    if (arrow != null) {
      // One press is one arrow, however long it is held.
      if (event is KeyDownEvent) add(arrow);
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.backspace:
        undo();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.select ||
              LogicalKeyboardKey.enter ||
              LogicalKeyboardKey.numpadEnter ||
              LogicalKeyboardKey.gameButtonA
          when node.hasPrimaryFocus:
        if (code.isEmpty && remote && !widget.fresh) {
          unawaited(forgot());
        } else {
          submit();
        }
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void swiped() {
    if (swipe.distance < 28) return;
    if (swipe.dx.abs() > swipe.dy.abs()) {
      add(swipe.dx > 0 ? 'R' : 'L');
    } else {
      add(swipe.dy > 0 ? 'D' : 'U');
    }
  }

  /// Vertical and horizontal apart, so a page that scrolls does not take
  /// half of the swipes.
  Widget swipes(Widget child) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragStart: (_) => swipe = Offset.zero,
    onHorizontalDragUpdate: (d) => swipe += d.delta,
    onHorizontalDragEnd: (_) => swiped(),
    onVerticalDragStart: (_) => swipe = Offset.zero,
    onVerticalDragUpdate: (d) => swipe += d.delta,
    onVerticalDragEnd: (_) => swiped(),
    child: child,
  );

  TypeScreen get screen => AppLayout.screenOf(context);
  bool get remote => screen == TypeScreen.tv;

  String get title => widget.fresh
      ? first.isEmpty
            ? tr('New code for {name}', {'name': profile.name})
            : tr('Same arrows again')
      : widget.opening
      ? tr('{name} is locked', {'name': profile.name})
      : tr("{name}'s code", {'name': profile.name});

  String get hint {
    if (widget.fresh) {
      return first.isEmpty ? tr('4 to 8 arrows. You enter it twice.') : '';
    }
    return switch (screen) {
      TypeScreen.tv => tr(
        'Press your arrows on the remote. It opens by itself.',
      ),
      TypeScreen.desktop => tr('Press your arrow keys. It opens by itself.'),
      TypeScreen.phone => tr('Swipe or tap your arrows. It opens by itself.'),
    };
  }

  Widget line(BuildContext context, {double size = 16}) {
    final seconds = wait;
    final problem = seconds > 0
        ? trn(
            seconds,
            'Too many wrong codes. Wait {n} second.',
            'Too many wrong codes. Wait {n} seconds.',
          )
        : message;
    final style = uiStyle(
      context,
      size: size,
      color: problem.isEmpty ? muted : warn,
    );
    return Semantics(
      liveRegion: true,
      // Not every second out loud.
      label: seconds > 0 ? tr('Too many wrong codes. Wait a moment.') : null,
      excludeSemantics: seconds > 0,
      child: Text(problem.isEmpty ? hint : problem, style: style),
    );
  }

  /// What a code that nobody remembers would mean, before one is set.
  Widget? warning(BuildContext context, {double size = 16}) =>
      widget.fresh && first.isEmpty && profile.account.isEmpty
      ? Text(
          tr(
            'Remember it. {name} is in no Otakase account, so a forgotten code cannot be reset.',
            {'name': profile.name},
          ),
          style: uiStyle(context, size: size, color: muted),
        )
      : null;

  List<Widget> get controls => widget.fresh
      ? [
          AppButton(
            label: tr('Clear'),
            isTV: manager.isTV,
            onPressed: code.isEmpty ? null : clear,
          ),
          AppButton(
            key: const Key('code-continue'),
            label: first.isEmpty ? tr('Next') : tr('Save code'),
            filled: true,
            isTV: manager.isTV,
            onPressed: code.length < 4 ? null : submit,
          ),
        ]
      : [
          if (assisted)
            AppButton(
              key: const Key('code-continue'),
              label: widget.opening ? tr('Open') : tr('Next'),
              filled: true,
              isTV: manager.isTV,
              onPressed: code.length < 4 || !ready ? null : submit,
            ),
          if (widget.opening && !remote)
            _Tick(
              label: tr("Don't ask on this {device}", {
                'device': deviceWord(context),
              }),
              value: trust,
              isTV: manager.isTV,
              onChanged: (value) => setState(() => trust = value),
            ),
          AppButton(
            key: const Key('forgot-code'),
            label: tr('Forgot code?'),
            variant: ButtonVariant.text,
            isTV: manager.isTV,
            onPressed: forgot,
          ),
        ];

  /// What the remote's buttons do, for a page that has none to select.
  Widget remoteKeys() => Wrap(
    spacing: 24,
    runSpacing: 12,
    children: [
      if (widget.fresh)
        KeyHint('OK', first.isEmpty ? tr('Next') : tr('Save code'))
      else
        KeyHint('OK', tr('Forgot code?')),
      KeyHint(tr('Back'), code.isEmpty ? tr('Leave') : tr('Start over')),
    ],
  );

  Widget shelf(BuildContext context, ShelfFit fit) {
    final large = screen == TypeScreen.tv ? 24.0 : 22.0;
    final hints = remote
        ? remoteKeys()
        : FrameOutdent(
            // The text of a button without a plate lines up with the title.
            by: widget.fresh ? 7 : 19,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: controls,
            ),
          );
    final note = warning(context, size: large);
    return BookShelf(
      fit: fit,
      books: [
        for (final (i, p) in manager.profiles.indexed)
          book(p, fit, fit.heightOf(i, gold: manager.golden(p))),
      ],
      lead: around(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Heading(
              child: Text(
                title,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: wholeWords(
                  context,
                  title,
                  shelfQuestion(context),
                  fit.question,
                ),
              ),
            ),
            const SizedBox(height: 18),
            line(context, size: large),
            if (note != null) ...[const SizedBox(height: 12), note],
            const SizedBox(height: 26),
            hints,
          ],
        ),
      ),
      above: around(
        Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Heading(
                      child: Text(
                        title,
                        style: roleStyle(context, TextRole.display),
                      ),
                    ),
                    const SizedBox(height: 6),
                    line(context, size: large),
                    ?note,
                  ],
                ),
              ),
            ),
            const SizedBox(width: 24),
            hints,
          ],
        ),
      ),
    );
  }

  /// A book where the chooser has it; only the locked one keeps its light.
  Widget book(Profile p, ShelfFit fit, double height) {
    final mine = p.id == profile.id;
    final radius = mine ? KageRadius.thumb : KageRadius.spine;
    return Container(
      padding: const EdgeInsets.all(ShelfFit.board - 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius + 2),
        border: Border.all(
          width: 2,
          // The gold edge of the open book takes its place.
          color: mine && remote && !entering ? fgBright : Colors.transparent,
        ),
      ),
      child: mine
          ? sealedBook(fit.cover, height, bandOf(fit.cover))
          : ExcludeSemantics(
              child: IgnorePointer(
                child: Opacity(
                  opacity: .34,
                  child: BoundInGold(
                    manager.golden(p),
                    child: StandingBook(
                      profile: p,
                      last: null,
                      sealed: manager.asks(p),
                      open: false,
                      height: height,
                      spine: fit.spine,
                      cover: fit.cover,
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget sealedBook(double width, double height, double band) => Semantics(
    container: true,
    liveRegion: true,
    label: trn(code.length, '{n} arrow in', '{n} arrows in'),
    child: ExcludeSemantics(
      child: BoundInGold(
        manager.golden(profile),
        child: _SealedBook(
          profile: profile,
          last: widget.opening ? manager.lastWatched(profile.id) : null,
          width: width,
          height: height,
          band: band,
          tears: code.length,
          sealed: sealed,
          checking: busy,
          opening: widget.opening,
          open: unlock != null,
          entering: entering,
          onOpened: opened,
        ),
      ),
    ),
  );

  /// The book lying down, for a phone, a small window and screen readers.
  Widget pages(BuildContext context, BoxConstraints box) {
    final pad = screen == TypeScreen.phone || assisted;
    final wide = pad && box.maxWidth >= 640 && box.maxWidth > box.maxHeight;
    final height =
        (box.maxHeight -
                (wide
                    ? 200
                    : pad
                    ? 500
                    : 330))
            .clamp(150.0, 330.0);
    final note = warning(context);
    final words = around(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Heading(
            child: LayoutBuilder(
              builder: (context, box) => Text(
                title,
                style: wholeWords(
                  context,
                  title,
                  roleStyle(context, TextRole.display),
                  box.maxWidth,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          line(context),
          if (note != null) ...[const SizedBox(height: 6), note],
        ],
      ),
    );
    final book = LayoutBuilder(
      builder: (context, box) {
        final cover = sealedBook(box.maxWidth, height, 62);
        return pad ? swipes(cover) : cover;
      },
    );
    final arrows = pad
        ? around(
            _ArrowPad(
              isTV: manager.isTV,
              onArrow: code.length == PaperSeal.most || !ready ? null : add,
            ),
          )
        : null;
    final foot = around(
      widget.fresh
          ? Row(children: [for (final c in controls) Expanded(child: c)])
          : wide
          ? Wrap(spacing: 8, runSpacing: 8, children: controls)
          : Column(children: controls),
    );
    final bottom = math.max(8.0, MediaQuery.viewPaddingOf(context).bottom) + 8;

    /// Text and book keep to the middle of a wide window.
    Widget narrow(Widget child, {double top = 0, double bottom = 0}) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, top, 20, bottom),
          child: child,
        ),
      ),
    );
    final Widget page;
    if (wide) {
      page = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, bottom),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      words,
                      const SizedBox(height: 16),
                      book,
                      const BookBoard(height: 3),
                      const SizedBox(height: 8),
                      foot,
                    ],
                  ),
                ),
                const SizedBox(width: 32),
                ?arrows,
              ],
            ),
          ),
        ),
      );
    } else {
      page = Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          narrow(words, top: 12, bottom: 20),
          Column(children: [narrow(book), const BookBoard(height: 3)]),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: arrows,
          ),
          narrow(foot, bottom: bottom),
        ],
      );
    }
    final scroll = SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: page,
      ),
    );
    return pad ? swipes(scroll) : scroll;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // A remote has no key to take one arrow back.
    canPop: !entering && (!remote || code.isEmpty || unlock != null),
    onPopInvokedWithResult: (popped, _) {
      if (!popped) clear();
    },
    child: Focus(
      focusNode: keys,
      autofocus: true,
      // Tab goes from button to button; the page itself is no stop.
      skipTraversal: true,
      onKeyEvent: key,
      child: Scaffold(
        body: Column(
          children: [
            BooksHeader(isTV: manager.isTV, back: !remote),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final fit = manager.isTV && !assisted
                      ? ShelfFit.of(
                          context,
                          box.biggest,
                          manager.profiles.length,
                        )
                      : null;
                  return fit == null
                      ? pages(context, box)
                      : shelf(context, fit);
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The locked book itself. The right code takes the seal off and, when the
/// profile opens with it, turns the cover over to what is inside. The book
/// lies in a gold edge while the profile loads.
class _SealedBook extends StatefulWidget {
  const _SealedBook({
    required this.profile,
    required this.last,
    required this.width,
    required this.height,
    required this.band,
    required this.tears,
    required this.sealed,
    required this.checking,
    required this.opening,
    required this.open,
    required this.entering,
    required this.onOpened,
  });
  final Profile profile;
  final LastWatched? last;
  final double width, height, band;
  final int tears, sealed;
  final bool checking, opening, open, entering;
  final VoidCallback onOpened;
  @override
  State<_SealedBook> createState() => _SealedBookState();
}

class _SealedBookState extends State<_SealedBook>
    with SingleTickerProviderStateMixin {
  late final turn =
      AnimationController(
        vsync: this,
        duration: widget.opening ? KageMotion.sealOpen : KageMotion.sealBurn,
      )..addStatusListener((status) {
        if (status.isCompleted) widget.onOpened();
      });

  @override
  void didUpdateWidget(_SealedBook old) {
    super.didUpdateWidget(old);
    if (!widget.open || old.open) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onOpened());
    } else {
      unawaited(turn.forward());
    }
  }

  @override
  void dispose() {
    turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cloth = widget.width - widget.band;
    final long = widget.height * .89;
    final strip = math.min(long / PaperSeal.shape, cloth * .46);
    return GoldFrame(
      corners: bookCorners,
      lit: widget.entering,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (widget.open && widget.opening)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: bookCorners,
                  child: BookCover(
                    profile: widget.profile,
                    last: widget.last,
                    width: widget.width,
                    band: widget.band,
                  ),
                ),
              )
            else
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: bookCorners,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: CoverBand(
                      profile: widget.profile,
                      width: widget.band,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: widget.band,
              top: 0,
              right: 0,
              bottom: 0,
              child: AnimatedBuilder(
                animation: turn,
                builder: (context, child) {
                  final t = widget.opening
                      ? KageMotion.move.transform(
                          ((turn.value - .5) / .5).clamp(0, 1),
                        )
                      : 0.0;
                  return Opacity(
                    opacity: 1 - ((t - .7) / .3).clamp(0, 1),
                    child: Transform(
                      alignment: Alignment.centerLeft,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, .0008)
                        ..rotateY(t * 1.95),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color.lerp(
                            clothOf(context, widget.profile),
                            bgDeep,
                            math.sin(t * math.pi / 2) * .6,
                          ),
                          borderRadius: BorderRadius.only(
                            topRight: bookCorners.topRight,
                            bottomRight: bookCorners.bottomRight,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Positioned(
              left: widget.band + (cloth - strip) / 2,
              top: 0,
              child: PaperSeal(
                width: strip,
                height: long,
                tears: widget.tears,
                refused: widget.sealed,
                checking: widget.checking,
                broken: widget.open,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The four arrows as buttons, laid out like the ones on a remote.
class _ArrowPad extends StatelessWidget {
  const _ArrowPad({required this.isTV, required this.onArrow});
  final bool isTV;
  final ValueChanged<String>? onArrow;

  static const icons = {
    'U': LucideIcons.arrowUp,
    'L': LucideIcons.arrowLeft,
    'R': LucideIcons.arrowRight,
    'D': LucideIcons.arrowDown,
  };

  @override
  Widget build(BuildContext context) {
    Widget arrow(String value) => FocusBox(
      key: ValueKey('code-$value'),
      isTV: isTV,
      radius: KageRadius.button,
      semanticLabel: _ProfileLockPageState.arrows[value],
      onPressed: onArrow == null ? null : () => onArrow!(value),
      child: Container(
        width: 68,
        height: 60,
        decoration: BoxDecoration(
          color: panelRaised,
          borderRadius: BorderRadius.circular(KageRadius.button),
          border: Border.all(color: line),
        ),
        child: Icon(icons[value], size: 26, color: fgBright),
      ),
    );
    return Column(
      children: [
        arrow('U'),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [arrow('L'), const SizedBox(width: 68), arrow('R')],
        ),
        arrow('D'),
      ],
    );
  }
}

/// A box to tick, with its words.
class _Tick extends StatelessWidget {
  const _Tick({
    required this.label,
    required this.value,
    required this.isTV,
    required this.onChanged,
  });
  final String label;
  final bool value, isTV;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => FocusBox(
    key: const Key('trust-device'),
    isTV: isTV,
    radius: KageRadius.button,
    toggled: value,
    onPressed: () => onChanged(!value),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: AppButton.heightOf(ButtonSize.md, isTV),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: value ? context.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(KageRadius.tag),
                border: Border.all(
                  width: 2,
                  color: value ? context.accent : lineStrong,
                ),
              ),
              child: value
                  ? const Icon(LucideIcons.check, size: 18, color: bgDeep)
                  : null,
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(label, style: uiStyle(context, color: fg)),
            ),
          ],
        ),
      ),
    ),
  );
}
