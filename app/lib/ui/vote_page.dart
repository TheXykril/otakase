// The ruler's question in everybody's app: a gate for every answer, which
// the votes push open.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart' show errorMessage;
import '../data/question.dart';
import '../data/sounds.dart';
import '../data/world.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import 'components.dart';
import 'gate.dart';
import 'gold.dart';
import 'gold_ink.dart';
import 'profile_books.dart' show BooksHeader, wholeWords, widestWord;
import 'ruler_parts.dart' show untilLabel;
import '../words/words.dart';

/// Opens the question that stands. [mark] is the kanji on this person's
/// stamp.
Future<void> openVote(BuildContext context, World world, String mark) =>
    Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => VotePage(world: world, mark: mark),
      ),
    );

/// Who asks.
class AsksLine extends StatelessWidget {
  const AsksLine({super.key});

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RulerSeal(size: wide ? 34 : 24),
        SizedBox(width: wide ? 14 : 10),
        Flexible(
          child: Text(
            tr('The {ruler} asks', {'ruler': rulerName}),
            style: roleStyle(
              context,
              wide ? TextRole.heading : TextRole.label,
              color: sealGold,
              weight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// How many voted, in words.
String answered(int people) =>
    trn(people, '1 person answered', '{n} people answered');

/// The gates of [count] answers: two in a row on a phone, all in one row on
/// anything wide.
class GateStand extends StatelessWidget {
  const GateStand({super.key, required this.count, required this.gate});
  final int count;

  /// The gate at a place and what is under it.
  final (Widget, Widget) Function(int i) gate;

  /// The room each of [count] gates has.
  static double widthOf(BuildContext context, int count) {
    final page = MediaQuery.sizeOf(context).width;
    return page >= 900
        ? math.min(330, (page - 128) / count) - 12
        : (page - 40 - 16) / 2;
  }

  @override
  Widget build(BuildContext context) {
    final page = MediaQuery.sizeOf(context);
    final cells = [for (var i = 0; i < count; i++) gate(i)];
    if (page.width >= 900) {
      // The names have a row of their own, so that a long one doesn't lift
      // its gate.
      Widget row(CrossAxisAlignment align, Iterable<Widget> across) => Row(
        crossAxisAlignment: align,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final one in across)
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 330),
                child: Center(child: one),
              ),
            ),
        ],
      );
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: row(CrossAxisAlignment.center, [
              for (final (gate, _) in cells)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: AspectRatio(aspectRatio: .77, child: gate),
                ),
            ]),
          ),
          row(CrossAxisAlignment.start, [for (final (_, name) in cells) name]),
        ],
      );
    }
    final width = widthOf(context, count);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: KageSpace.s5,
      children: [
        for (final (gate, name) in cells)
          SizedBox(
            width: width,
            child: Column(
              children: [
                AspectRatio(aspectRatio: .77, child: gate),
                name,
              ],
            ),
          ),
      ],
    );
  }
}

/// The name under a gate. A word that is too long for [width] makes it
/// smaller, since it must not break.
class GateName extends StatelessWidget {
  const GateName(
    this.name, {
    super.key,
    required this.width,
    required this.style,
  });
  final String name;
  final double width;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final fits = wholeWords(context, name, style, width);
    return SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: math.max(width, widestWord(context, name, fits) + 1),
          child: Text(name, textAlign: TextAlign.center, style: fits),
        ),
      ),
    );
  }
}

class VotePage extends StatefulWidget {
  const VotePage({super.key, required this.world, required this.mark});
  final World world;
  final String mark;
  @override
  State<VotePage> createState() => _VotePageState();
}

class _VotePageState extends State<VotePage>
    with SingleTickerProviderStateMixin {
  World get world => widget.world;
  late Question question = world.question!;
  late int? mine = world.pickedFor(question.id);

  /// Whether the gates show how many voted, which is for those who did.
  late bool counted = mine != null;

  /// Whether they stood open as the page came.
  late final bool before = counted;
  int? focused;
  bool sending = false, writing = false;
  String? failure;
  final wish = TextEditingController();

  /// Everything shakes a little as the stamp lands.
  late final thud = AnimationController(
    vsync: this,
    duration: KageMotion.slow,
    value: 1,
  );

  bool get over => world.asked?.id != question.id;

  @override
  void initState() {
    super.initState();
    world.addListener(changed);
  }

  @override
  void dispose() {
    world.removeListener(changed);
    thud.dispose();
    wish.dispose();
    super.dispose();
  }

  void changed() {
    if (!mounted) return;
    final now = world.question;
    if (now?.id == question.id && now!.opened == null) {
      setState(() => question = now);
      return;
    }
    // It was taken back, or the opened gate comes over everything.
    final route = ModalRoute.of(context);
    if (route?.isActive ?? false) Navigator.of(context).removeRoute(route!);
  }

  void pick(int i) {
    if (sending || over) return;
    if (question.answers[i].own) {
      setState(() {
        writing = true;
        failure = null;
      });
    } else if (mine != i) {
      unawaited(send(i));
    }
  }

  Future<void> send(int i, {String wish = ''}) async {
    final last = mine;
    setState(() {
      mine = i;
      sending = true;
      writing = false;
      failure = null;
    });
    final still = MediaQuery.disableAnimationsOf(context);
    final landed = still
        ? Future<void>.value()
        : Future<void>.delayed(KageMotion.slow, () {
            unawaited(HapticFeedback.heavyImpact());
            if (mounted) Sounds.instance.play(Sound.stamp);
            if (mounted) unawaited(thud.forward(from: 0));
            return Future.delayed(KageMotion.slow);
          });
    try {
      await world.vote(i, wish: wish);
      await landed;
      if (!mounted) return;
      counted = true;
      this.wish.clear();
    } catch (e) {
      if (!mounted) return;
      failure = errorMessage(e);
      mine = last;
    }
    setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return PopScope(
      canPop: !writing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => writing = false);
      },
      child: Scaffold(
        backgroundColor: bgDeep,
        body: GateHall(
          dust: counted && !writing ? 1 : 0,
          child: Column(
            children: [
              if (wide)
                const BooksHeader(isTV: true, back: true)
              else
                const SafeArea(
                  bottom: false,
                  minimum: EdgeInsets.fromLTRB(8, 25, 8, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AppBackButton(),
                  ),
                ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : KageMotion.slow,
                  child: writing
                      ? _WishSide(
                          key: const ValueKey(true),
                          gate: question.answers.firstWhere((a) => a.own),
                          wish: wish,
                          wide: wide,
                          onSend: () => unawaited(
                            send(
                              question.answers.indexWhere((a) => a.own),
                              wish: wish.text.trim(),
                            ),
                          ),
                        )
                      : KeyedSubtree(
                          key: const ValueKey(false),
                          child: gates(context, wide),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget gates(BuildContext context, bool wide) {
    final stand = AnimatedBuilder(
      animation: thud,
      builder: (context, child) => Transform.translate(
        offset: Offset(
          math.sin(thud.value * math.pi * 7) * 4 * (1 - thud.value),
          0,
        ),
        child: child,
      ),
      child: GateStand(count: question.answers.length, gate: gate),
    );
    return CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: SafeArea(
            top: false,
            minimum: wide
                ? const EdgeInsets.fromLTRB(64, 0, 64, 32)
                : const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              crossAxisAlignment: wide
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                const AsksLine(),
                SizedBox(height: wide ? KageSpace.s3 : KageSpace.s2),
                Heading(
                  child: Text(
                    question.text,
                    textAlign: wide ? TextAlign.center : TextAlign.start,
                    style: display.copyWith(
                      fontSize: question.text.length > 40
                          ? (wide ? 40 : 26)
                          : (wide ? 56 : 34),
                    ),
                  ),
                ),
                const SizedBox(height: KageSpace.s5),
                if (wide)
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 380),
                      child: stand,
                    ),
                  )
                else
                  Center(child: stand),
                if (!wide) const Spacer(),
                const SizedBox(height: KageSpace.s5),
                Center(child: foot(context)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  (Widget, Widget) gate(int i) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final answer = question.answers[i], picked = mine == i;
    // Gates open from the picked one on.
    final wait = before || picked
        ? Duration.zero
        : KageMotion.base + KageMotion.fast * i;
    final share = question.percent(i);
    return (
      FocusBox(
        key: Key('gate-$i'),
        isTV: wide,
        autofocus: wide && i == (mine ?? 0),
        selected: picked,
        semanticLabel: [
          answer.name,
          if (counted) tr('{share} percent', {'share': share}),
          if (picked) tr('your pick'),
        ].join(', '),
        semanticHint: over || picked && !answer.own
            ? null
            : answer.own
            ? tr('Write it yourself')
            : tr('Vote for it'),
        onPressed: () => pick(i),
        onFocusChanged: (on) => setState(() {
          if (on) {
            focused = i;
          } else if (focused == i) {
            focused = null;
          }
        }),
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            Gate(
              answer.kanji,
              open: counted ? question.wide(i) : 0,
              from: before ? 0 : null,
              lit: counted && question.votes[i] > 0 || picked
                  ? 1
                  : focused == i && FocusRings.show
                  ? .5
                  : 0,
              hot: picked || focused == i && FocusRings.show,
              wait: wait,
            ),
            if (picked)
              Positioned(
                right: wide ? 2 : -2,
                bottom: wide ? -6 : -8,
                child: VoteStamp(widget.mark, size: wide ? 64 : 44),
              ),
          ],
        ),
      ),
      ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(top: KageSpace.s3),
          child: Column(
            children: [
              GateName(
                answer.name,
                width: GateStand.widthOf(context, question.answers.length),
                style: roleStyle(
                  context,
                  wide ? TextRole.heading : TextRole.body,
                  color: fgBright,
                  weight: FontWeight.w600,
                ),
              ),
              if (counted)
                TweenAnimationBuilder(
                  tween: Tween(begin: before ? null : 0.0, end: share * 1.0),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : KageMotion.gate + wait,
                  curve: KageMotion.enter,
                  builder: (context, share, _) => Text(
                    '${share.round()}%',
                    style: display.copyWith(
                      fontSize: wide ? 36 : 25,
                      color: picked ? gateGlare : warn,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget foot(BuildContext context) {
    final until = untilLabel(question.until);
    final (first, second) = over
        ? (tr('This vote is over.'), answered(question.voters))
        : counted
        ? (
            tr('{answered} so far.', {'answered': answered(question.voters)}),
            tr('You can change yours until {until}.', {'until': until}),
          )
        : (
            tr('One vote each, until {until}.', {'until': until}),
            tr('Nobody sees who picked what.'),
          );
    return Semantics(
      liveRegion: true,
      child: Column(
        children: [
          Text(
            failure ?? first,
            textAlign: TextAlign.center,
            style: uiStyle(
              context,
              weight: FontWeight.w600,
              color: failure != null
                  ? danger
                  : counted
                  ? warn
                  : fg,
            ),
          ),
          Text(
            second,
            textAlign: TextAlign.center,
            style: uiStyle(context, size: 15, color: muted),
          ),
        ],
      ),
    );
  }
}

/// This person's stamp, as it lands on what they picked.
class VoteStamp extends StatelessWidget {
  const VoteStamp(this.mark, {super.key, required this.size});
  final String mark;
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(begin: 0.0, end: 1.0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KageMotion.slow,
    curve: KageMotion.exit,
    builder: (context, down, child) => Opacity(
      opacity: math.min(1, down * 2),
      child: Transform.rotate(
        angle: -.16,
        child: Transform.scale(scale: 2.5 - 1.5 * down, child: child),
      ),
    ),
    child: Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * .09),
      decoration: BoxDecoration(
        color: context.accent,
        borderRadius: BorderRadius.circular(KageRadius.stamp),
        boxShadow: const [
          BoxShadow(color: scrim, blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: fgBright, width: size * .045),
          borderRadius: BorderRadius.circular(KageRadius.tag),
        ),
        child: Text(
          mark,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: 'NotoSerifJPMarks',
            fontFamilyFallback: const ['NotoSerifJP', 'NotoSansJP'],
            fontWeight: FontWeight.w900,
            fontSize: size * .56,
            height: 1,
            color: fgBright,
          ),
        ),
      ),
    ),
  );
}

/// Where people write what they want themselves. It hangs in front of its
/// gate on a black strip.
class _WishSide extends StatelessWidget {
  const _WishSide({
    super.key,
    required this.gate,
    required this.wish,
    required this.wide,
    required this.onSend,
  });
  final Answer gate;
  final TextEditingController wish;
  final bool wide;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    // A keyboard on the screen needs the gate's room.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          children: [
            Heading(
              child: Text(gate.name, style: roleStyle(context, TextRole.title)),
            ),
            const SizedBox(height: KageSpace.s4),
            if (!typing) ...[
              SizedBox(
                width: wide ? 210 : 150,
                height: wide ? 270 : 180,
                child: Gate(gate.kanji, open: .2, from: 0, lit: 1),
              ),
              const ColoredBox(
                color: sealGold,
                child: SizedBox(width: 1.5, height: KageSpace.s5),
              ),
            ],
            WishStrip(
              width: wide ? 520 : 300,
              child: FieldName(
                tr('Your wish'),
                controller: wish,
                child: RemoteTextInput(
                  isTV: wide && !isDesktop,
                  multiline: true,
                  builder: (focus) => TextField(
                    key: const Key('wish'),
                    controller: wish,
                    focusNode: focus,
                    autofocus: true,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: wishLetters,
                    textAlign: TextAlign.center,
                    textInputAction: TextInputAction.done,
                    cursorColor: sealGold,
                    style: roleStyle(
                      context,
                      TextRole.heading,
                      color: fgBright,
                      weight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      hintText: tr('What do you want?'),
                      counterText: '',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: KageSpace.s5),
            Text(
              tr('Your wish goes to the {ruler}.\nYour name is not on it.', {
                'ruler': rulerName,
              }),
              textAlign: TextAlign.center,
              style: uiStyle(context, color: muted),
            ),
            const SizedBox(height: KageSpace.s4),
            ListenableBuilder(
              listenable: wish,
              builder: (context, _) => AppButton(
                key: const Key('send-wish'),
                label: tr('Put it through the gate'),
                filled: true,
                isTV: wide,
                onPressed: wish.text.trim().isEmpty ? null : onSend,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A strip of black lacquer between two bands of gold, for a wish.
class WishStrip extends StatelessWidget {
  const WishStrip({super.key, required this.width, required this.child});
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const band = SizedBox(
      height: KageSpace.s2,
      width: double.infinity,
      child: GoldCloth(),
    );
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: gateDeep,
        border: Border.all(color: gateBrass),
        boxShadow: const [
          BoxShadow(color: scrim, blurRadius: 16, offset: Offset(0, 8)),
        ],
      ),
      child: Column(
        children: [
          band,
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              children: [
                ExcludeSemantics(child: MoltenMark.kanji(wishKanji, size: 44)),
                const SizedBox(height: KageSpace.s2),
                child,
              ],
            ),
          ),
          band,
        ],
      ),
    );
  }
}
