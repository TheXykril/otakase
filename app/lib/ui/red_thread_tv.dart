// Pick together on a TV or computer: two people, the thread between them and
// what each of them said yes to, until it is tied.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core.dart' show errorMessage;
import '../data/red_thread.dart';
import '../data/sounds.dart';
import '../data/tv_remote.dart';
import '../services.dart';
import 'components.dart';
import 'profile_books.dart' show BooksHeader;
import 'red_line.dart';
import 'red_thread_titles.dart';
import '../words/words.dart';

class ThreadTVPage extends StatefulWidget {
  const ThreadTVPage({super.key, required this.services, this.asked = false});
  final AppServices services;

  /// Opened by a phone: it goes when the last phone does.
  final bool asked;

  @override
  State<ThreadTVPage> createState() => _ThreadTVPageState();
}

class _ThreadTVPageState extends State<ThreadTVPage>
    with SingleTickerProviderStateMixin {
  TVRemote get remote => widget.services.tvRemote;
  late final RedThread thread = remote.thread ?? remote.beginThread();
  late final tie = AnimationController(vsync: this, duration: KageMotion.knot);
  final play = FocusNode(debugLabel: 'Play it');
  final close = FocusNode(debugLabel: 'Close');

  /// Why no phone can come in.
  String? problem;
  Timer? fresh;

  @override
  void initState() {
    super.initState();
    thread.addListener(changed);
    widget.services.awake.watched = true;
    unawaited(showCode());
    // Codes run out after ten minutes.
    fresh = Timer.periodic(
      const Duration(minutes: 9),
      (_) => unawaited(showCode()),
    );
    unawaited(
      popularTitles(widget.services).then((cards) {
        if (mounted && remote.thread == thread) thread.addPopular(cards);
      }),
    );
  }

  @override
  void dispose() {
    fresh?.cancel();
    widget.services.awake.watched = false;
    thread.removeListener(changed);
    remote.endPair();
    if (remote.thread == thread) remote.endThread();
    tie.dispose();
    play.dispose();
    close.dispose();
    super.dispose();
  }

  Future<void> showCode() async {
    if (thread.taken) return;
    try {
      await remote.beginPair();
      if (mounted) setState(() => problem = null);
    } catch (e) {
      if (mounted) setState(() => problem = errorMessage(e));
    }
  }

  void changed() {
    if (!mounted) return;
    if (widget.asked && thread.people.isEmpty) {
      final route = ModalRoute.of(context);
      if (route != null && route.isCurrent) Navigator.pop(context);
      return;
    }
    final tied = thread.state == ThreadState.tied;
    if (tied && tie.isDismissed) {
      Sounds.instance.play(Sound.knot);
      if (MediaQuery.disableAnimationsOf(context)) {
        tie.value = 1;
      } else {
        unawaited(tie.forward());
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) play.requestFocus();
      });
    } else if (!tied && !tie.isDismissed) {
      tie.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) close.requestFocus();
      });
    }
    if (thread.taken && remote.code != null) remote.endPair();
    if (!thread.taken && remote.code == null) unawaited(showCode());
    setState(() {});
  }

  ThreadPerson? person(int i) => thread.people.elementAtOrNull(i);

  /// The words under the thread.
  (String, String) get words => switch (thread.state) {
    _ when problem != null => (tr('No phone can join'), problem!),
    ThreadState.waiting when thread.people.isEmpty => (
      tr('Pick a title together'),
      tr(
        'Open More, Together, then Pick together, on both phones. Or scan the code with '
        'the camera.',
      ),
    ),
    ThreadState.waiting when !thread.taken => (
      tr('Waiting for the second phone'),
      tr(
        'Open More, Together, then Pick together, on it. Or scan the code with the camera.',
      ),
    ),
    ThreadState.waiting => (
      tr('One moment'),
      tr('Looking through both lists.'),
    ),
    ThreadState.picking => (
      tr('Say yes or no on your phones'),
      switch (thread.titles) {
        0 => tr('When you both say yes to the same title, it is tied.'),
        1 => tr('One title so far.'),
        final n => tr('{n} titles so far.', {'n': n}),
      },
    ),
    ThreadState.tied => (
      tr('You both want {name}', {'name': thread.tied!.name}),
      '',
    ),
    ThreadState.over => (
      tr('Nothing you both want yet'),
      tr('You went through {titles} titles.', {'titles': thread.titles}),
    ),
  };

  List<Widget> buttons() => switch (thread.state) {
    ThreadState.tied => [
      AppButton(
        key: const Key('thread-play'),
        label: thread.starting ? tr('Starting') : trAs('tied', 'Play it'),
        icon: LucideIcons.play,
        filled: true,
        isTV: true,
        focusNode: play,
        onPressed: thread.starting ? null : remote.playThread,
      ),
      AppButton(
        key: const Key('thread-more'),
        label: tr('Keep looking'),
        variant: ButtonVariant.secondary,
        isTV: true,
        onPressed: thread.starting ? null : thread.keepLooking,
      ),
    ],
    final state => [
      if (state == ThreadState.over && thread.close.isNotEmpty)
        AppButton(
          key: const Key('thread-again'),
          label: tr('Go through your yeses again'),
          filled: true,
          isTV: true,
          onPressed: thread.again,
        ),
      AppButton(
        key: const Key('thread-close'),
        label: tr('Close'),
        variant: ButtonVariant.secondary,
        isTV: true,
        autofocus: true,
        focusNode: close,
        onPressed: () => Navigator.maybePop(context),
      ),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final (title, more) = words;
    return Scaffold(
      backgroundColor: bgDeep,
      body: Column(
        children: [
          const BooksHeader(isTV: true, back: true),
          // Leaving would send everyone away.
          if (thread.people.isEmpty && PageTabs.of(context) != null)
            const Padding(
              padding: EdgeInsets.fromLTRB(48, 8, 48, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: PageTabRow(),
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: Column(
                  children: [
                    scene(box),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 48),
                      child: Semantics(
                        container: true,
                        header: true,
                        liveRegion: true,
                        namesRoute: true,
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: display.copyWith(fontSize: 34),
                        ),
                      ),
                    ),
                    if (more.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(48, 10, 48, 0),
                        child: Text(
                          more,
                          textAlign: TextAlign.center,
                          style: roleStyle(
                            context,
                            TextRole.body,
                            color: muted,
                          ),
                        ),
                      ),
                    const SizedBox(height: 20),
                    Wrap(alignment: WrapAlignment.center, children: buttons()),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Where the last titles of each side hang.
  static const _left = [424.0, 292.0], _right = [858.0, 990.0];

  /// The part of the drawing the thread is in, 1280 wide.
  static const _top = 140.0, _tall = 410.0, _code = 200.0;

  Widget scene(BoxConstraints box) {
    final text = math.max(1, MediaQuery.textScalerOf(context).scale(1));
    final wanted = thread.tied;
    final code = thread.taken ? null : remote.code;
    final tall = code == null ? _tall : _tall + 54;
    final height = math.max(250.0, box.maxHeight - 200 * text);
    final scale = math.min(math.min(box.maxWidth / 1280, height / tall), 1.4);
    final sides = [
      for (final (i, places) in const [_left, _right].indexed)
        for (final (n, card)
            in (person(i)?.yes.reversed ?? const <ThreadCard>[])
                .where((c) => c.key != wanted?.key)
                .take(2)
                .indexed)
          (places[n], card),
    ];
    Widget at(double x, double y, double width, Widget child) => Positioned(
      left: (x - width / 2) * scale,
      top: (y - _top) * scale,
      width: width * scale,
      child: child,
    );
    return SizedBox(
      width: 1280 * scale,
      height: tall * scale,
      child: AnimatedBuilder(
        animation: tie,
        builder: (context, _) {
          final shape = shapeBetween(wideLoose, wideTied, tie.value);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                top: -_top * scale,
                width: 1280 * scale,
                height: 720 * scale,
                child: CustomPaint(
                  painter: RedLine(
                    loose: wideLoose,
                    tied: wideTied,
                    tie: tie,
                    color: context.accent,
                    hanging: [
                      for (final (x, _) in sides) x,
                      if (code != null) 640,
                    ],
                  ),
                ),
              ),
              for (final (i, x) in const [150.0, 1130.0].indexed) ...[
                at(x, 150, 108, ThreadBook(person(i), width: 108 * scale)),
                Positioned(
                  left: (x - 110) * scale,
                  width: 220 * scale,
                  top: (306 - _top) * scale,
                  child: Text(
                    person(i)?.name ??
                        (i == 0 ? tr('First phone') : tr('Second phone')),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: uiStyle(
                      context,
                      size: 20,
                      weight: FontWeight.w600,
                      color: person(i) == null ? muted : fg,
                    ),
                  ),
                ),
              ],
              for (final (x, card) in sides)
                at(
                  x,
                  threadAt(shape, x) + 22,
                  104,
                  Semantics(
                    label: tr('{name} said yes to {title}', {
                      'name': person(x < 640 ? 0 : 1)!.name,
                      'title': card.name,
                    }),
                    image: true,
                    child: Opacity(
                      opacity: .55,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(KageRadius.thumb),
                        child: CoverImage(
                          card.cover,
                          width: 104 * scale,
                          height: 148 * scale,
                        ),
                      ),
                    ),
                  ),
                ),
              if (code != null)
                at(
                  640,
                  threadAt(shape, 640) + 22,
                  _code,
                  ColoredBox(
                    color: qrPaper,
                    child: QrImageView(
                      data: code.qrTo('thread').toString(),
                      size: _code * scale,
                      padding: EdgeInsets.all(8 * scale),
                    ),
                  ),
                ),
              if (wanted != null) ...[
                at(
                  640,
                  236,
                  212,
                  Opacity(
                    opacity: tie.value,
                    child: TiedCover(wanted.cover, width: 212 * scale),
                  ),
                ),
                at(640, 160, 160, GoldBow(tie, width: 160 * scale)),
              ],
            ],
          );
        },
      ),
    );
  }
}
