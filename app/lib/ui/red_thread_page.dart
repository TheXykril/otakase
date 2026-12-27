// Pick together on a phone: one title after another gets a yes or a no,
// until both people said yes to the same one.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../core.dart' show errorMessage;
import '../data/models.dart' show Anime, Json, number;
import '../data/profiles.dart' show Profile;
import '../data/red_thread.dart';
import '../data/sounds.dart';
import '../data/trakt.dart' show MediaTitle;
import '../data/tv_remote.dart';
import '../services.dart';
import 'card_stack.dart';
import 'community_page.dart' show communityMessage;
import 'components.dart';
import 'movies_pages.dart' show openTitle;
import 'profile_books.dart' show BooksHeader;
import 'red_line.dart';
import 'red_thread_titles.dart';
import 'tv_controls.dart';
import 'tv_page.dart';
import 'show_page.dart';
import 'add_tv_page.dart';
import 'screens_page.dart';
import '../words/words.dart';

class RedThreadPage extends StatefulWidget {
  const RedThreadPage({
    super.key,
    required this.services,
    this.pairCode,
    this.titles = threadTitles,
  });
  final AppServices services;

  /// From the code on a TV's own page, which this phone may not know yet.
  final RemotePairCode? pairCode;
  final Future<List<ThreadCard>> Function(AppServices services) titles;

  @override
  State<RedThreadPage> createState() => _RedThreadPageState();
}

class _RedThreadPageState extends State<RedThreadPage>
    with SingleTickerProviderStateMixin {
  AppServices get services => widget.services;
  TVRemote get remote => services.tvRemote;
  late final tie = AnimationController(vsync: this, duration: KageMotion.knot);
  RemoteLink? link;
  String who = '';
  ThreadView? view;
  bool started = false, joining = false, joined = false, gone = false;
  String? problem;

  /// Whether it is that something plays there already.
  bool busy = false;
  late final Future<List<ThreadCard>> mine = widget.titles(services);

  /// How many titles were answered here. It runs ahead of the TV while an
  /// answer is on its way.
  int at = 0;
  Timer? ahead;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(begin()));
  }

  @override
  void dispose() {
    ahead?.cancel();
    link?.removeListener(follow);
    if (joined && !gone) control('leave').ignore();
    tie.dispose();
    super.dispose();
  }

  /// Goes on with the TV that is known already, or asks for one.
  Future<void> begin() async {
    await remote.initialize();
    if (!mounted) return;
    setState(() => started = true);
    final paired = remote.paired;
    if (widget.pairCode case final code?) {
      final known = paired.where((tv) => tv.id == code.device.id).firstOrNull;
      return known == null ? findTV(code) : join(known);
    }
    final tv =
        services.remoteLink.value?.tv ??
        (paired.length == 1 ? paired.first : null);
    if (tv != null) await join(tv);
  }

  Future<void> findTV([RemotePairCode? code]) async {
    final tv = await Navigator.push(
      context,
      OtakaseRoute<TVDevice>(
        builder: (_) => code == null
            ? ScreensPage(services: services, pick: true)
            : AddTVPage(services: services, pairCode: code),
      ),
    );
    if (tv != null && mounted) await join(tv);
  }

  Future<void> control(String what, [Json args = const {}]) =>
      link!.send('thread', args: {'who': who, 'do': what, ...args});

  String reason(Object e) => e is TVRefusal && e.unknown
      ? tr('Update Otakase on {name} to pick together there.', {
          'name': link!.tv.name,
        })
      : errorMessage(e);

  /// [stop] ends what plays there now.
  Future<void> join(TVDevice tv, {bool stop = false}) async {
    final next = services.controlTV(tv);
    if (next != link) {
      if (joined) control('leave').ignore();
      link?.removeListener(follow);
      link = next..addListener(follow);
      who = remote.phoneId(tv.id);
    }
    setState(() {
      view = null;
      problem = null;
      busy = false;
      joined = false;
      joining = true;
    });
    final me = services.profiles?.active ?? Profile(id: '', name: remote.name);
    try {
      await next.ready();
      if (!mounted || link != next) return;
      await control('join', {
        'name': me.name,
        'mark': me.mark,
        'color': me.color,
        if (stop) 'stop': true,
      });
      joined = true;
      final parts = threadParts(await mine);
      for (final (i, part) in parts.indexed) {
        if (!mounted || link != next) return;
        await control('offer', {
          'cards': [for (final c in part) c.toJson()],
          'last': i == parts.length - 1,
        });
      }
    } catch (e) {
      if (mounted && link == next) {
        setState(() {
          problem = reason(e);
          busy = e is TVRefusal && e.answer == RedThread.busy;
        });
      }
    }
    if (mounted && link == next) setState(() => joining = false);
  }

  /// What the TV tells about the thread.
  void follow() {
    if (!mounted) return;
    final link = this.link!;
    final before = view, next = ThreadView.of(link.status, who);
    if (link.live && (next?.mine != null || !joining)) view = next;
    final now = view;
    if (now?.mine case final me?) {
      if (me.at == at) ahead?.cancel();
      if (!(ahead?.isActive ?? false)) at = me.at;
    }
    if (now?.starting ?? before?.tied != null && playing(link.status)) {
      return watch(before!.tied!.name);
    }
    if (now?.tied != null && before?.tied == null) {
      unawaited(HapticFeedback.mediumImpact());
      Sounds.instance.play(Sound.knot);
      if (MediaQuery.disableAnimationsOf(context)) {
        tie.value = 1;
      } else {
        unawaited(tie.forward(from: 0));
      }
    }
    setState(() {});
  }

  bool playing(Json status) => status['has_player'] == true;

  /// The TV starts what was tied: this phone is its remote now.
  void watch(String name) {
    if (gone) return;
    gone = true;
    services.remoteLink.value?.expect(name);
    final route = OtakaseRoute<void>(
      builder: (_) => TVPage(services: services),
    );
    final navigator = Navigator.of(context);
    if (ModalRoute.of(context)!.isCurrent) {
      unawaited(navigator.pushReplacement(route));
    } else {
      navigator.popUntil((r) => r == ModalRoute.of(context));
      unawaited(navigator.pushReplacement(route));
    }
  }

  void step(int to) {
    ahead?.cancel();
    ahead = Timer(ThreadView.settles, () {
      if (mounted) setState(() => at = view?.mine?.at ?? at);
    });
    setState(() => at = to);
  }

  Future<void> tell(String what, [Json args = const {}]) async {
    try {
      await control(what, args);
    } catch (e) {
      if (!mounted) return;
      ahead?.cancel();
      setState(() => at = view?.mine?.at ?? at);
      communityMessage(context, reason(e));
    }
  }

  void answer(ThreadCard card, bool yes) {
    step(at + 1);
    unawaited(tell('answer', {'key': card.key, 'yes': yes}));
  }

  void takeBack() {
    step(at - 1);
    unawaited(tell('back'));
  }

  void open(ThreadCard card) {
    final start = card.start;
    if (start['title'] case final Map title) {
      final found = MediaTitle.fromJson(title.cast<String, dynamic>());
      unawaited(openTitle(context, services, found, false));
      return;
    }
    final anime = Anime(
      id: number(start['anilist_id']),
      title: card.name,
      cover: card.cover,
    );
    unawaited(
      Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) =>
              ShowPage(services: services, anime: anime, isTV: false),
        ),
      ),
    );
  }

  String get otherName => switch (view?.other?.name) {
    final String name when name.isNotEmpty => name,
    _ => tr('the other one'),
  };

  /// "2014, 2 h 49 min, on Guest's watchlist".
  String facts(ThreadCard card) {
    final own = card.by.contains(who), theirs = card.by.any((id) => id != who);
    final from = own && theirs
        ? tr('on both your lists')
        : own
        ? tr('on your list')
        : theirs
        ? tr("on {friend}'s list", {'friend': otherName})
        : tr('popular now');
    return card.facts.isEmpty
        ? '${from[0].toUpperCase()}${from.substring(1)}'
        : '${card.facts}, $from';
  }

  Widget heading() {
    final link = this.link;
    final note = link == null
        ? null
        : !link.live && joined
        ? remoteStateText(link)
        : view?.other == null
        ? tr('On {name}', {'name': link.tv.name})
        : tr('With {friend}, on {name}', {
            'friend': otherName,
            'name': link.tv.name,
          });
    return Row(
      children: [
        Expanded(child: PageHeading(tr('Pick together'), '縁', note: note)),
        if (view?.state == ThreadState.picking && at > 0)
          AppButton(
            key: const Key('thread-back'),
            label: tr('Take back the last answer'),
            icon: LucideIcons.undo2,
            iconOnly: true,
            variant: ButtonVariant.secondary,
            onPressed: link!.live ? takeBack : null,
          ),
      ],
    );
  }

  /// Words with buttons below them, under the heading.
  Widget page(
    String title,
    String text, {
    Widget? above,
    List<Widget> buttons = const [],
  }) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
    children: [
      heading(),
      const SizedBox(height: KageSpace.s5),
      ?above,
      Semantics(
        liveRegion: true,
        child: Text(title, style: roleStyle(context, TextRole.title)),
      ),
      const SizedBox(height: 8),
      Text(text, style: roleStyle(context, TextRole.body)),
      const SizedBox(height: KageSpace.s4),
      for (final button in buttons)
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: FrameOutdent(child: button),
        ),
    ],
  );

  Widget elsewhere(String label) => AppButton(
    key: const Key('thread-elsewhere'),
    label: label,
    variant: ButtonVariant.secondary,
    onPressed: () => unawaited(findTV()),
  );

  Widget choose() {
    final paired = remote.paired;
    return page(
      paired.isEmpty
          ? tr('Two phones and one screen')
          : tr('Which screen is yours?'),
      tr(
        'Each of you says yes or no to titles, alone on your own phone. When '
        'you both say yes to the same one, it plays on the TV or computer '
        'between you.',
      ),
      buttons: [
        for (final tv in paired)
          FocusBox(
            key: Key('thread-on-${tv.id}'),
            radius: KageRadius.spine,
            onPressed: () => unawaited(join(tv)),
            child: BookTile(
              band: const Icon(LucideIcons.tv, size: 26, color: fgBright),
              title: tv.name,
              trailing: const Icon(
                LucideIcons.chevronRight,
                size: 20,
                color: muted,
              ),
            ),
          ),
        elsewhere(
          paired.isEmpty ? tr('Find your TV or computer') : tr('Another one'),
        ),
      ],
    );
  }

  /// Both books with the thread between them, the second one still missing.
  Widget pair() => Padding(
    padding: const EdgeInsets.only(bottom: KageSpace.s5),
    child: ExcludeSemantics(
      child: SizedBox(
        height: 118,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ThreadBook(view!.mine, width: 76),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 34),
                child: LayoutBuilder(
                  builder: (context, box) => CustomPaint(
                    size: Size(box.maxWidth, box.maxWidth / 412 * 96),
                    painter: RedLine(
                      loose: narrowLoose,
                      tied: narrowTied,
                      tie: kAlwaysDismissedAnimation,
                      color: context.accent,
                    ),
                  ),
                ),
              ),
            ),
            ThreadBook(view!.other, width: 76),
          ],
        ),
      ),
    ),
  );

  Widget waiting() {
    final alone = view!.other == null, tv = link!.tv.name;
    return page(
      alone ? tr('Waiting for the second phone') : tr('One moment'),
      alone
          ? tr(
              'Open More, then Pick together, on it too. Or scan the code on {tv} with its camera.',
              {'tv': tv},
            )
          : tr('Looking through both lists.'),
      above: pair(),
      buttons: [
        if (alone && remote.paired.length > 1)
          elsewhere(tr('Use another screen')),
      ],
    );
  }

  Widget picking() {
    final view = this.view!, cards = view.from(at);
    if (cards.isEmpty) {
      return at < view.titles
          ? page(tr('One moment'), tr('The next titles are on their way.'))
          : page(
              tr('That was every title'),
              tr(
                '{friend} is still looking. The first one you both want shows here.',
                {'friend': otherName},
              ),
              above: pair(),
            );
    }
    final card = cards.first, live = link!.live;
    final text = math.max(1, MediaQuery.textScalerOf(context).scale(1));
    // On a short screen it scrolls away in favour of the title.
    final short = MediaQuery.sizeOf(context).height < 700 * text;
    final note = Text(
      tr('Swipe works too. {friend} never sees your No.', {
        'friend': otherName,
      }),
      textAlign: TextAlign.center,
      style: roleStyle(context, TextRole.meta),
    );
    Widget button(bool yes) => Expanded(
      child: AppButton(
        key: Key(yes ? 'thread-yes' : 'thread-no'),
        label: yes ? tr('Yes') : tr('No'),
        icon: yes ? LucideIcons.check : LucideIcons.x,
        filled: yes,
        variant: yes ? null : ButtonVariant.secondary,
        onPressed: live ? () => answer(card, yes) : null,
      ),
    );
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final height = math.min(
                math.max(160.0, box.maxHeight - 270 * text),
                (box.maxWidth - 90) / .7,
              );
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight - 28),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      heading(),
                      CardStack(
                        key: const Key('thread-cards'),
                        cardKey: const Key('thread-card'),
                        cards: [
                          for (final c in cards.take(3))
                            StackedCard(c.key, name: c.name, cover: c.cover),
                        ],
                        size: Size(height * .7, height),
                        stamp: '見',
                        thread: short ? 24 : 44,
                        draggable: live,
                        onOpen: () => open(card),
                        onAnswer: (yes) => answer(card, yes),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          children: [
                            Text(
                              card.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: roleStyle(context, TextRole.title),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              facts(card),
                              textAlign: TextAlign.center,
                              style: roleStyle(context, TextRole.meta),
                            ),
                            if (short) ...[const SizedBox(height: 24), note],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: FrameOutdent(
            child: Row(children: [button(false), button(true)]),
          ),
        ),
        if (short)
          const SizedBox(height: 8)
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: note,
          ),
      ],
    );
  }

  Widget tied(ThreadCard card) {
    final live = link!.live, count = view!.count;
    return LayoutBuilder(
      builder: (context, box) {
        final width = math.min(box.maxWidth, 520.0), scale = width / 412;
        return SingleChildScrollView(
          child: Column(
            children: [
              const SizedBox(height: KageSpace.s5),
              SizedBox(
                width: width,
                height: 340 * scale,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: RedLine(
                          loose: narrowLoose,
                          tied: narrowTied,
                          tie: tie,
                          color: context.accent,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 116 * scale,
                      top: 82 * scale,
                      child: Semantics(
                        image: true,
                        label: card.name,
                        child: TiedCover(card.cover, width: 180 * scale),
                      ),
                    ),
                    Positioned(
                      left: 126 * scale,
                      top: 4 * scale,
                      child: GoldBow(tie, width: 160 * scale),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        liveRegion: true,
                        child: Text(
                          tr("It's tied"),
                          textAlign: TextAlign.center,
                          style: display.copyWith(fontSize: 30),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text.rich(
                        TextSpan(
                          text: tr('You both said yes to '),
                          children: [
                            TextSpan(
                              text: card.name,
                              style: const TextStyle(
                                color: fgBright,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            TextSpan(
                              text: trn(
                                count,
                                ', the first title.',
                                ' after {n} titles.',
                              ),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                        style: roleStyle(context, TextRole.body),
                      ),
                      const SizedBox(height: KageSpace.s5),
                      AppButton(
                        key: const Key('thread-play'),
                        label: tr('Play on {name}', {'name': link!.tv.name}),
                        icon: LucideIcons.cast,
                        filled: true,
                        onPressed: live ? () => unawaited(tell('play')) : null,
                      ),
                      const SizedBox(height: 4),
                      AppButton(
                        key: const Key('thread-more'),
                        label: tr('Keep looking'),
                        variant: ButtonVariant.secondary,
                        onPressed: live ? () => unawaited(tell('more')) : null,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget over() {
    final again = view!.again;
    return page(
      tr('Nothing you both want yet'),
      again == 0
          ? tr('You went through every title.')
          : trn(
              again,
              'You went through every title. One got a yes from just one of '
                  'you.',
              'You went through every title. {n} got a yes from just one of '
                  'you.',
            ),
      above: pair(),
      buttons: [
        if (again > 0)
          AppButton(
            key: const Key('thread-again'),
            label: trn(again, 'See it again', 'See those {n} again'),
            filled: true,
            onPressed: link!.live
                ? () {
                    ahead?.cancel();
                    unawaited(tell('again'));
                  }
                : null,
          ),
      ],
    );
  }

  Widget body() {
    if (!started) {
      return page(tr('One moment'), tr('Looking for your screens.'));
    }
    final link = this.link;
    if (link == null) return choose();
    if (busy) {
      return page(
        tr('Something plays on {name}', {'name': link.tv.name}),
        tr('Picking together there stops it. Where it is now is kept.'),
        buttons: [
          AppButton(
            key: const Key('thread-stop'),
            label: tr('Stop it and pick together'),
            filled: true,
            onPressed: () => unawaited(join(link.tv, stop: true)),
          ),
          elsewhere(tr('Use another screen')),
        ],
      );
    }
    if (problem case final problem?) {
      return page(
        tr('This did not work'),
        problem,
        buttons: [
          AppButton(
            key: const Key('thread-retry'),
            label: tr('Try again'),
            filled: true,
            onPressed: () => unawaited(join(link.tv)),
          ),
          elsewhere(tr('Use another screen')),
        ],
      );
    }
    final view = this.view;
    if (view?.mine == null) {
      return joining || !link.live
          ? page(
              tr('One moment'),
              tr('Connecting to {name}.', {'name': link.tv.name}),
            )
          : page(
              tr('It was closed on {name}', {'name': link.tv.name}),
              tr('Your answers went with it.'),
              buttons: [
                AppButton(
                  key: const Key('thread-retry'),
                  label: tr('Start again'),
                  filled: true,
                  onPressed: () => unawaited(join(link.tv)),
                ),
              ],
            );
    }
    return switch (view!.state) {
      ThreadState.waiting => waiting(),
      ThreadState.picking => picking(),
      ThreadState.tied => tied(view.tied!),
      ThreadState.over => over(),
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: bgDeep,
    body: Column(
      children: [
        const BooksHeader(isTV: false, back: true),
        Expanded(child: SafeArea(top: false, child: body())),
      ],
    ),
  );
}
