import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core.dart';
import '../data/profiles.dart';
import '../desktop/desktop_core.dart';
import '../desktop/window_frame.dart';
import 'app_shell.dart';
import 'components.dart';
import 'device_status.dart';
import 'profiles_page.dart';

/// "Who's watching?" as books: standing on a shelf on a TV and a computer,
/// lying in a stack on a phone.
class ProfilesChooser extends StatefulWidget {
  const ProfilesChooser({
    super.key,
    required this.manager,
    this.canGoBack = false,
  });
  final ProfileManager manager;

  /// Opened from the Profiles page, rather than before anyone is chosen.
  final bool canGoBack;
  @override
  State<ProfilesChooser> createState() => _ProfilesChooserState();
}

class _ProfilesChooserState extends State<ProfilesChooser> {
  String? error;

  /// The book on the shelf that shows its cover.
  late String open = widget.manager.activeId;
  late final last = {
    for (final p in widget.manager.profiles)
      p.id: widget.manager.lastWatched(p.id),
  };

  ProfileManager get manager => widget.manager;

  Future<void> choose(Profile p) async {
    if (manager.busy) return;
    if (error != null) setState(() => error = null);
    try {
      ProfileUnlock? unlock;
      if (p.locked && !(manager.activeId == p.id && manager.session != null)) {
        unlock = await requestProfileUnlock(context, manager, p.id);
        if (unlock == null) return;
      }
      await manager.switchTo(p.id, unlock: unlock);
      if (mounted && widget.canGoBack) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    }
  }

  void edit() {
    if (widget.canGoBack) {
      Navigator.pop(context);
      return;
    }
    unawaited(
      Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) => ProfilesPage(manager: manager, switcher: false),
        ),
      ),
    );
  }

  /// What the book of [p] may tell the room: nothing for a locked profile.
  LastWatched? shown(Profile p) => p.locked ? null : last[p.id];

  Widget book(
    Profile p, {
    required double gap,
    required Widget child,
    double radius = KageRadius.spine,
    bool opens = false,
  }) {
    final watched = shown(p);
    return FocusBox(
      key: ValueKey('profile-${p.id}'),
      isTV: manager.isTV,
      autofocus: p.id == manager.activeId,
      frameGap: gap,
      radius: radius,
      selected: p.id == manager.activeId,
      semanticLabel: [
        p.name,
        if (p.locked) 'locked',
        if (watched != null) 'last watched ${watched.title}',
        if (watched != null && watched.progress.isNotEmpty) watched.progress,
      ].join(', '),
      onFocused: opens ? () => setState(() => open = p.id) : null,
      onHover: opens
          ? (over) {
              if (over) setState(() => open = p.id);
            }
          : null,
      onPressed: () => choose(p),
      child: child,
    );
  }

  /// The board the books stand on; it fills up while a profile opens.
  Widget board(double height) => manager.busy
      ? LinearProgressIndicator(
          minHeight: height,
          color: shu,
          backgroundColor: lineStrong,
        )
      : ColoredBox(
          color: lineStrong,
          child: SizedBox(height: height, width: double.infinity),
        );

  Widget editButton() => FrameOutdent(
    child: AppButton(
      key: const Key('edit-profiles'),
      label: 'Edit profiles',
      icon: LucideIcons.pencil,
      isTV: manager.isTV,
      onPressed: edit,
    ),
  );

  Widget? errorLine(BuildContext context) => switch (error ?? manager.error) {
    final String text => Semantics(
      liveRegion: true,
      child: Text(text, style: uiStyle(context, color: warn)),
    ),
    null => null,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: manager,
    builder: (context, _) => Scaffold(
      body: Column(
        children: [
          _Header(isTV: manager.isTV, back: widget.canGoBack),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final fit = manager.isTV
                    ? _ShelfFit.of(
                        context,
                        box.biggest,
                        manager.profiles.length,
                      )
                    : null;
                return fit == null ? stack(context, box) : shelf(context, fit);
              },
            ),
          ),
        ],
      ),
    ),
  );

  Widget shelf(BuildContext context, _ShelfFit fit) {
    final people = manager.profiles;
    final opened = people.any((p) => p.id == open) ? open : manager.activeId;
    final question = Heading(
      child: Text("Who's watching?", style: _question(context)),
    );
    final problem = errorLine(context);
    final books = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, p) in people.indexed)
          book(
            p,
            gap: 2,
            radius: p.id == opened ? KageRadius.thumb : KageRadius.spine,
            opens: true,
            child: _StandingBook(
              profile: p,
              last: shown(p),
              open: p.id == opened,
              height:
                  fit.tallest * _ShelfFit.heights[i % _ShelfFit.heights.length],
              spine: fit.spine,
              cover: fit.cover,
            ),
          ),
      ],
    );
    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: fit.floor,
          child: board(_ShelfFit.board),
        ),
        Positioned(
          left: fit.beside ? fit.margin * 2 + fit.question : fit.margin,
          right: fit.margin,
          bottom: fit.floor,
          child: books,
        ),
        if (fit.beside)
          Positioned(
            left: fit.margin,
            width: fit.question,
            bottom: fit.floor + 56,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Who(size: fit.kanji),
                const SizedBox(height: 20),
                question,
                const SizedBox(height: 28),
                if (problem != null) ...[problem, const SizedBox(height: 12)],
                editButton(),
              ],
            ),
          )
        else
          Positioned(
            left: fit.margin,
            right: fit.margin,
            top: 0,
            height: fit.above,
            child: Row(
              children: [
                _Who(size: fit.kanji),
                const SizedBox(width: 20),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        flex: 3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: question,
                        ),
                      ),
                      if (problem != null) ...[
                        const SizedBox(width: 24),
                        Flexible(flex: 2, child: problem),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                editButton(),
              ],
            ),
          ),
      ],
    );
  }

  Widget stack(BuildContext context, BoxConstraints box) {
    final last = manager.active;
    final others = manager.profiles.where((p) => p.id != last.id).toList();
    // The room each book's focus frame takes; the board sits in the last one.
    const frame = 3.0;
    const left = [14.0, 26.0, 0.0, 18.0, 8.0];
    const right = [10.0, 0.0, 16.0, 6.0, 0.0];
    // Books get thinner until all of them fit above the button.
    const least = (cover: 170.0, book: 60.0), most = (cover: 262.0, book: 88.0);
    double total(({double cover, double book}) size) =>
        size.cover + others.length * (size.book + frame * 2) + frame * 2;
    final size =
        ((box.maxHeight - 200 - total(least)) / (total(most) - total(least)))
            .clamp(0.0, 1.0);
    final problem = errorLine(context);
    Widget row(Widget child) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20 - frame),
          child: child,
        ),
      ),
    );
    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            row(
              Padding(
                padding: const EdgeInsets.fromLTRB(frame, 12, frame, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const _Who(size: 44),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Heading(
                            child: LayoutBuilder(
                              builder: (context, box) => Text(
                                "Who's watching?",
                                style: _wholeWords(
                                  context,
                                  "Who's watching?",
                                  roleStyle(context, TextRole.display),
                                  box.maxWidth,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (problem != null) ...[
                      const SizedBox(height: 12),
                      problem,
                    ],
                  ],
                ),
              ),
            ),
            Column(
              children: [
                Stack(
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: board(frame),
                    ),
                    row(
                      Column(
                        children: [
                          book(
                            last,
                            gap: frame - 2,
                            radius: KageRadius.thumb,
                            child: LayoutBuilder(
                              builder: (context, box) => ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight:
                                      least.cover +
                                      (most.cover - least.cover) * size,
                                ),
                                child: ClipRRect(
                                  borderRadius: _coverCorners,
                                  child: _Cover(
                                    profile: last,
                                    last: shown(last),
                                    width: box.maxWidth,
                                    band: 62,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          for (final (i, p) in others.indexed)
                            Padding(
                              padding: EdgeInsets.only(
                                left: left[i % 5],
                                right: right[i % 5],
                              ),
                              child: book(
                                p,
                                gap: frame - 2,
                                child: _LyingBook(
                                  profile: p,
                                  last: shown(p),
                                  height:
                                      least.book +
                                      (most.book - least.book) * size,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                row(
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      frame,
                      24,
                      frame,
                      math.max(MediaQuery.viewPaddingOf(context).bottom, 12) +
                          20,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: editButton(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// How the shelf fills the screen. Null from [of] when the window is too
/// small for one, such as the launcher.
class _ShelfFit {
  const _ShelfFit._({
    required this.beside,
    required this.margin,
    required this.question,
    required this.above,
    required this.kanji,
    required this.floor,
    required this.tallest,
    required this.spine,
    required this.cover,
  });

  /// Books of one shelf are never quite the same height.
  static const heights = [1.0, .926, .97, .896, .948, .915];

  /// The board is as thick as the focus frame around a book, so the frame
  /// lies on the board and the book itself stands on it.
  static const board = 4.0;

  /// The question stands left of the books, else in a row [above] them.
  final bool beside;
  final double margin, question, above, kanji, floor, tallest, spine, cover;

  static _ShelfFit? of(BuildContext context, Size size, int people) {
    final tv = AppLayout.screenOf(context) == TypeScreen.tv;
    final padding = MediaQuery.paddingOf(context);
    final margin = math.max(48.0, math.max(padding.left, padding.right));
    final floor = size.height * .14;
    final question = _widthOf(context, 'watching?', _question(context)) + 2;
    _ShelfFit? fit({required bool beside}) {
      // Five and more share the shelf with the question on thinner books.
      final thin = beside && people > 4;
      final spine = tv ? (thin ? 136.0 : 148.0) : (thin ? 152.0 : 168.0);
      final cover = tv ? (thin ? 340.0 : 380.0) : (thin ? 420.0 : 462.0);
      final free = size.height - floor - board;
      final tallest = math.min(
        tv ? 540.0 : 660.0,
        free - (beside ? 16 : math.max(96, _question(context).fontSize! * 1.5)),
      );
      if (tallest < 340) return null;
      final open = math.min(cover, tallest * .7);
      final room =
          size.width -
          margin * 2 -
          (beside ? question + margin : 0) -
          people * board * 2;
      final squeeze = math.min(1.0, room / (open + (people - 1) * spine));
      if (squeeze < (beside ? .9 : .68)) return null;
      return _ShelfFit._(
        beside: beside,
        margin: margin,
        question: question,
        above: free - tallest,
        kanji: beside ? (tv ? 128 : 150) : 64,
        floor: floor,
        tallest: tallest,
        spine: (spine * squeeze).floorToDouble(),
        cover: (open * squeeze).floorToDouble(),
      );
    }

    return fit(beside: true) ?? fit(beside: false);
  }
}

TextStyle _question(BuildContext context) => display.copyWith(
  fontSize: AppLayout.screenOf(context) == TypeScreen.tv ? 60 : 68,
  height: 1,
);

double _widthOf(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// [style], made smaller when the longest word of [text] would break in
/// [width], but never under the screen's smallest text.
TextStyle _wholeWords(
  BuildContext context,
  String text,
  TextStyle style,
  double width,
) {
  final widest = text
      .split(RegExp(r'\s+'))
      .map((word) => _widthOf(context, word, style))
      .reduce(math.max);
  if (widest <= width) return style;
  return style.copyWith(
    letterSpacing: 0,
    fontSize: math.max(
      AppLayout.minTextOf(context),
      (style.fontSize! * width / widest).floorToDouble(),
    ),
  );
}

/// 誰, "who".
class _Who extends StatelessWidget {
  const _Who({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ProfileKanji('誰', size: size, color: shu),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.isTV, required this.back});
  final bool isTV, back;
  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    final row = Row(
      children: [
        if (back) ...[const AppBackButton(), const SizedBox(width: 8)],
        // Apple's own window buttons are in this corner.
        if (isDesktop && macWindowLayout)
          SizedBox(width: windowButtonsLeading)
        else
          MediaQuery.withNoTextScaling(child: const Brand()),
        const SizedBox(width: 16),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: TopBarEnd(isTV: isTV),
            ),
          ),
        ),
      ],
    );
    return WindowDragArea(
      child: Padding(
        padding: isTV
            ? EdgeInsets.fromLTRB(
                math.max(back ? 32 : 48, safe.left),
                math.max(16, safe.top),
                math.max(isDesktop ? 24 : 48, safe.right),
                0,
              )
            : EdgeInsets.fromLTRB(
                back ? 8 : 20,
                math.max(safe.top, 25),
                20,
                12,
              ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: isTV ? 56 : 38),
          child: row,
        ),
      ),
    );
  }
}

const _coverCorners = BorderRadius.horizontal(
  left: Radius.circular(KageRadius.spine),
  right: Radius.circular(KageRadius.thumb),
);

/// A book on the shelf: its spine, or its cover while [open].
class _StandingBook extends StatelessWidget {
  const _StandingBook({
    required this.profile,
    required this.last,
    required this.open,
    required this.height,
    required this.spine,
    required this.cover,
  });
  final Profile profile;
  final LastWatched? last;
  final bool open;
  final double height, spine, cover;

  @override
  Widget build(BuildContext context) {
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KageMotion.base;
    // Both sides keep their own width while the book turns, so nothing
    // inside reflows or loads its picture again on the way.
    Widget side({
      required bool shown,
      required double width,
      required Widget child,
    }) => Positioned.fill(
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minWidth: width,
        maxWidth: width,
        child: IgnorePointer(
          ignoring: !shown,
          child: AnimatedOpacity(
            duration: motion,
            curve: KageMotion.enter,
            opacity: shown ? 1 : 0,
            child: child,
          ),
        ),
      ),
    );
    return AnimatedContainer(
      duration: motion,
      curve: KageMotion.enter,
      width: open ? cover : spine,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: panel,
        borderRadius: _coverCorners,
      ),
      child: Stack(
        children: [
          side(
            shown: !open,
            width: spine,
            child: _Spine(profile: profile, width: spine),
          ),
          side(
            shown: open,
            width: cover,
            child: _Cover(
              profile: profile,
              last: last,
              width: cover,
              band: (cover * .185).roundToDouble(),
            ),
          ),
        ],
      ),
    );
  }
}

class _Spine extends StatelessWidget {
  const _Spine({required this.profile, required this.width});
  final Profile profile;
  final double width;
  @override
  Widget build(BuildContext context) {
    final tv = AppLayout.screenOf(context) == TypeScreen.tv;
    return Container(
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: _coverCorners,
      ),
      child: Column(
        children: [
          ProfileMark(profile, size: width),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 0),
              child: Text(
                profile.name,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: _wholeWords(
                  context,
                  profile.name,
                  uiStyle(
                    context,
                    size: tv ? 25 : 26,
                    weight: FontWeight.w700,
                    color: fgBright,
                    height: 1.2,
                  ),
                  width - 8,
                ),
              ),
            ),
          ),
          if (profile.locked)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Icon(LucideIcons.lockKeyhole, size: 28, color: muted),
            ),
          ColoredBox(
            color: Color(profile.color),
            child: SizedBox(width: width, height: 8),
          ),
        ],
      ),
    );
  }
}

/// A book lying in the phone's stack.
class _LyingBook extends StatelessWidget {
  const _LyingBook({
    required this.profile,
    required this.last,
    required this.height,
  });
  final Profile profile;
  final LastWatched? last;
  final double height;
  @override
  Widget build(BuildContext context) {
    // Larger text makes a thicker book.
    final tall = math.max(
      height,
      MediaQuery.textScalerOf(context).scale(44) + 16,
    );
    return Container(
      height: tall,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(KageRadius.spine),
      ),
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(KageRadius.spine),
      ),
      child: Row(
        children: [
          ProfileMark(profile, size: tall),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: uiStyle(
                      context,
                      size: 19,
                      weight: FontWeight.w700,
                      color: fgBright,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _Caption(profile: profile, last: last, color: muted),
                ],
              ),
            ),
          ),
          ColoredBox(
            color: Color(profile.color),
            child: SizedBox(width: 3, height: tall),
          ),
          const SizedBox(width: 9),
        ],
      ),
    );
  }
}

/// What a book says under the name: the show, or why there is none.
class _Caption extends StatelessWidget {
  const _Caption({
    required this.profile,
    required this.last,
    this.color = fg,
    this.weight = FontWeight.w400,
    this.lines = 1,
    this.size = 15,
  });
  final Profile profile;
  final LastWatched? last;
  final Color color;
  final FontWeight weight;
  final int lines;
  final double size;
  @override
  Widget build(BuildContext context) {
    final text = Text(
      profile.locked ? 'Locked' : last?.title ?? 'Nothing watched yet',
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: uiStyle(
        context,
        size: size,
        color: color,
        weight: weight,
        height: 1.3,
      ),
    );
    if (!profile.locked) return text;
    return Row(
      children: [
        Icon(LucideIcons.lockKeyhole, size: size + 2, color: color),
        const SizedBox(width: 7),
        Flexible(child: text),
      ],
    );
  }
}

/// The front of a book: the last show's art and a cloth band in the person's
/// colour.
class _Cover extends StatelessWidget {
  const _Cover({
    required this.profile,
    required this.last,
    required this.width,
    required this.band,
  });
  final Profile profile;
  final LastWatched? last;
  final double width, band;

  @override
  Widget build(BuildContext context) {
    final screen = AppLayout.screenOf(context);
    final phone = screen == TypeScreen.phone;
    final color = Color(profile.color);
    final art = last?.art ?? '';
    final progress = last?.progress ?? '';
    final inset = phone ? 16.0 : 22.0, fade = phone ? 44.0 : 72.0;
    final name = roleStyle(context, TextRole.display).copyWith(
      fontSize: switch (screen) {
        TypeScreen.phone => 30,
        TypeScreen.desktop => 52,
        TypeScreen.tv => 44,
      },
    );
    final kicker = roleStyle(context, TextRole.kicker);
    return Stack(
      alignment: Alignment.bottomLeft,
      children: [
        Positioned(
          left: band,
          top: 0,
          right: 0,
          bottom: 0,
          child: art.isEmpty
              ? ColoredBox(
                  color: panelRaised,
                  child: LayoutBuilder(
                    // Clear of the words, which are at the foot.
                    builder: (context, box) => Align(
                      alignment: box.maxWidth > box.maxHeight
                          ? const Alignment(.8, -.4)
                          : const Alignment(0, -.3),
                      child: ProfileKanji(
                        profile.mark,
                        size: box.biggest.shortestSide * .55,
                        color: color.withValues(alpha: .3),
                      ),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, box) => CoverImage(
                    art,
                    width: box.maxWidth,
                    height: box.maxHeight,
                    alignment: const Alignment(0, -.5),
                  ),
                ),
        ),
        Padding(
          padding: EdgeInsets.only(left: band),
          child: CustomPaint(
            painter: art.isEmpty ? null : _FootShade(fade),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(inset, fade + 4, inset, inset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _wholeWords(
                      context,
                      profile.name,
                      name,
                      width - band - inset * 2,
                    ),
                  ),
                  SizedBox(height: phone ? 7 : 12),
                  _Caption(
                    profile: profile,
                    last: last,
                    weight: FontWeight.w600,
                    lines: 2,
                    size: phone ? 16 : 23,
                  ),
                  if (progress.isNotEmpty) ...[
                    SizedBox(height: phone ? 4 : 8),
                    Text(
                      // Episode and time left go on two lines when narrow.
                      _widthOf(context, progress.toUpperCase(), kicker) <=
                              width - band - inset * 2
                          ? progress.toUpperCase()
                          : progress.toUpperCase().replaceAll(' · ', '\n'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: kicker,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: band,
          child: ColoredBox(
            color: color,
            child: Align(
              alignment: Alignment.topCenter,
              child: profile.avatar.isNotEmpty
                  ? ProfileMark(profile, size: band)
                  : Padding(
                      padding: EdgeInsets.only(top: band * .22),
                      child: ProfileKanji(
                        profile.mark,
                        size: band * .7,
                        color: bgDeep,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The shade under a cover's words, dark enough to read them over a white
/// picture. It comes in over the first [fade] pixels, above the words.
class _FootShade extends CustomPainter {
  const _FootShade(this.fade);
  final double fade;
  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRect(
      // Past the edges, or a sliver of the picture shows along them when the
      // cover ends between two pixels.
      area.inflate(1),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [bgDeepClear, bgDeep70, bgDeep90],
          stops: [0, math.min(1, fade / size.height), 1],
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_FootShade old) => old.fade != fade;
}
