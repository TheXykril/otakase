import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core.dart';
import '../data/profiles.dart';
import 'components.dart';
import 'gold.dart';
import 'profile_books.dart';
import 'profile_lock.dart';
import 'profiles_page.dart';
import '../words/words.dart';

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

  /// The book that was picked.
  String? picked;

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
      if (manager.asks(p) &&
          !(manager.activeId == p.id && manager.session != null)) {
        await openLockedProfile(context, manager, p.id);
        return;
      }
      picked = p.id;
      await manager.switchTo(p.id, stays: true);
      if (mounted && widget.canGoBack) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    }
  }

  void edit() {
    if (manager.busy) return;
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
  LastWatched? shown(Profile p) => manager.asks(p) ? null : last[p.id];

  Widget book(
    Profile p, {
    required double gap,
    required Widget child,
    BorderRadius corners = bookCorners,
    double radius = KageRadius.spine,
    bool opens = false,
  }) {
    final watched = shown(p), golden = manager.golden(p);
    final opening = manager.busy && picked == p.id;
    return BoundInGold(
      golden,
      child: FocusBox(
        key: ValueKey('profile-${p.id}'),
        isTV: manager.isTV,
        autofocus: p.id == manager.activeId,
        frameGap: gap,
        radius: radius,
        selected: p.id == manager.activeId,
        semanticLabel: [
          p.name,
          if (manager.asks(p)) tr('locked'),
          if (watched != null)
            tr('last watched {title}', {'title': watched.title}),
          if (watched != null && watched.progress.isNotEmpty) watched.progress,
        ].join(', '),
        onFocused: opens ? () => setState(() => open = p.id) : null,
        onHover: opens
            ? (over) {
                if (over) setState(() => open = p.id);
              }
            : null,
        onPressed: () => choose(p),
        child: GoldFrame(
          corners: corners,
          lit: golden || opening,
          child: child,
        ),
      ),
    );
  }

  Widget editButton() => FrameOutdent(
    child: AppButton(
      key: const Key('edit-profiles'),
      label: tr('Edit profiles'),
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
    builder: (context, _) => PopScope(
      canPop: !manager.busy,
      child: Scaffold(
        body: Column(
          children: [
            BooksHeader(isTV: manager.isTV, back: widget.canGoBack),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final fit = manager.isTV
                      ? ShelfFit.of(
                          context,
                          box.biggest,
                          manager.profiles.length,
                        )
                      : null;
                  return fit == null
                      ? stack(context, box)
                      : shelf(context, fit);
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget shelf(BuildContext context, ShelfFit fit) {
    final people = manager.profiles;
    final opened = people.any((p) => p.id == open) ? open : manager.activeId;
    final question = Heading(
      child: Text(tr("Who's watching?"), style: shelfQuestion(context)),
    );
    final problem = errorLine(context);
    return BookShelf(
      fit: fit,
      books: [
        for (final (i, p) in people.indexed)
          book(
            p,
            gap: 2,
            radius: p.id == opened ? KageRadius.thumb : KageRadius.spine,
            opens: true,
            child: StandingBook(
              profile: p,
              last: shown(p),
              sealed: manager.asks(p),
              open: p.id == opened,
              height: fit.heightOf(i, gold: manager.golden(p)),
              spine: fit.spine,
              cover: fit.cover,
            ),
          ),
      ],
      lead: Column(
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
      above: Row(
        children: [
          _Who(size: fit.kanji),
          const SizedBox(width: 20),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  flex: 3,
                  child: FittedBox(fit: BoxFit.scaleDown, child: question),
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
                                tr("Who's watching?"),
                                style: wholeWords(
                                  context,
                                  tr("Who's watching?"),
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
                      child: const BookBoard(height: frame),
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
                                  borderRadius: bookCorners,
                                  child: manager.asks(last)
                                      ? SealedCover(
                                          profile: last,
                                          width: box.maxWidth,
                                          band: 62,
                                          lying: true,
                                        )
                                      : BookCover(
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
                                corners: BorderRadius.circular(
                                  KageRadius.spine,
                                ),
                                child: LyingBook(
                                  profile: p,
                                  last: shown(p),
                                  sealed: manager.asks(p),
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

/// 誰, "who".
class _Who extends StatelessWidget {
  const _Who({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ProfileKanji('誰', size: size, color: shu),
  );
}
