// What the ruler's side is made of.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart' show errorMessage;
import '../data/festival.dart';
import '../data/question.dart';
import '../data/search.dart' show SearchHit;
import '../data/sky.dart' show RuledSky;
import '../data/sounds.dart';
import '../data/watch_party.dart' show partyStartLabel;
import '../data/world.dart';
import '../desktop/window_frame.dart';
import 'components.dart';
import 'device_status.dart';
import 'gold.dart';
import 'gold_fire.dart';
import 'gold_ink.dart' show RulerSeal;
import 'profile_books.dart' show BooksHeader;
import '../words/words.dart';
import '../words/dates.dart';

/// What the ruler's pages know of the world, and what they do to it.
class Reign extends ChangeNotifier {
  Reign(this.throne, {this.live}) {
    live?.addListener(notifyListeners);
    unawaited(ask(throne.look));
    // Apps come and go meanwhile.
    _watch = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!busy) unawaited(ask(throne.look, quiet: true));
    });
  }
  final Throne throne;

  /// What this app hears like all others. Votes come through it at once.
  final World? live;
  WorldState? world;

  /// The last question with its newest counts, or null.
  Question? get question {
    final known = world?.question, heard = live?.question;
    return known != null &&
            heard != null &&
            heard.id == known.id &&
            known.opened == null &&
            heard.voters >= known.voters
        ? heard
        : known;
  }

  /// The sky that is over every app, or null while each has its own.
  RuledSky? get ruled => switch (world?.sky) {
    final sky? when sky.onAt(DateTime.now().millisecondsSinceEpoch) => sky,
    _ => null,
  };

  /// The fireworks that every app counts down to or shows now, or null.
  LookDays? get sky => live?.sky;

  String? failure;
  bool busy = false;
  int _asked = 0;
  bool _over = false;
  late final Timer _watch;

  /// Whether the server did it. A [quiet] ask fails without a word.
  Future<bool> ask(
    Future<WorldState> Function() what, {
    bool quiet = false,
  }) async {
    if (!quiet) {
      busy = true;
      failure = null;
      notifyListeners();
    }
    final asked = ++_asked;
    try {
      final answer = await what();
      // A slow count must not undo what was sent after it.
      if (asked == _asked) world = answer;
      return true;
    } catch (e) {
      if (!quiet) failure = errorMessage(e);
      return false;
    } finally {
      if (!quiet) busy = false;
      if (!_over) notifyListeners();
    }
  }

  /// Forgets what went wrong on another page.
  void clear() {
    failure = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _over = true;
    live?.removeListener(notifyListeners);
    _watch.cancel();
    super.dispose();
  }
}

/// The way back and the ruler's name over the world.
class RulerHeader extends StatelessWidget {
  const RulerHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final safe = MediaQuery.viewPaddingOf(context);
    return WindowDragArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          math.max(wide ? 32 : 8, safe.left) + windowButtonsLeading,
          math.max(wide ? 16 : 25, safe.top),
          math.max(wide ? 24 : 20, safe.right),
          0,
        ),
        child: SizedBox(
          height: wide ? 72 : 56,
          child: NavigationToolbar(
            leading: const Align(widthFactor: 1, child: AppBackButton()),
            middle: MediaQuery.withNoTextScaling(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: MoltenMark.kanji('支配者', size: wide ? 28 : 22),
                  ),
                  const SizedBox(height: KageSpace.s1),
                  Heading(
                    child: Text(
                      rulerName,
                      style: display.copyWith(fontSize: wide ? 24 : 18),
                    ),
                  ),
                ],
              ),
            ),
            trailing: TopBarEnd(isTV: wide),
          ),
        ),
      ),
    );
  }
}

/// A page of the ruler's: its [stage] beside what can be done with it, or
/// between that on a phone.
class RulerFrame extends StatelessWidget {
  const RulerFrame({
    super.key,
    required this.name,
    this.stage,
    this.results,
    this.above = const [],
    required this.below,
    this.ground,
  });
  final String name;

  /// What is shown, or the sliver [results] to scroll through.
  final Widget? stage, results;
  final List<Widget> above, below;

  /// Behind the whole page.
  final Widget? ground;

  @override
  Widget build(BuildContext context) {
    final ground = this.ground;
    if (ground == null) return page(context, bg);
    return Stack(
      fit: StackFit.expand,
      children: [ground, page(context, Colors.transparent)],
    );
  }

  Widget page(BuildContext context, Color color) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final isTV = AppLayout.tvOf(context);
    final title = Row(
      children: [
        RulerSeal(size: isTV ? 40 : 26),
        const SizedBox(width: KageSpace.s3),
        Flexible(
          child: Text(
            name,
            style: isTV ? roleStyle(context, TextRole.title) : null,
          ),
        ),
      ],
    );
    if (!wide) {
      return Scaffold(
        backgroundColor: color,
        appBar: AppBar(
          backgroundColor: color,
          leading: const AppBackButton(),
          titleSpacing: 0,
          title: title,
          actions: [
            TopBarEnd(isTV: isTV),
            const SizedBox(width: KageSpace.s4),
          ],
        ),
        body: SafeArea(
          top: false,
          child: CustomScrollView(
            slivers: [
              if (results case final results?) ...[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  sliver: SliverList.list(children: [...above, ...below]),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  sliver: results,
                ),
              ] else
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...above,
                        if (above.isNotEmpty)
                          const SizedBox(height: KageSpace.s3),
                        Expanded(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 260),
                            child: stage,
                          ),
                        ),
                        const SizedBox(height: KageSpace.s4),
                        ...below,
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: color,
      body: Column(
        children: [
          const BooksHeader(isTV: true, back: true),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(48, 24, 48, 48),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: results == null
                        ? stage!
                        : CustomScrollView(slivers: [results!]),
                  ),
                  const SizedBox(width: KageSpace.s6),
                  SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Heading(child: title),
                          const SizedBox(height: KageSpace.s4),
                          ...above,
                          const SizedBox(height: KageSpace.s5),
                          ...below,
                        ],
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

/// When something that lasts [until] these milliseconds is over.
String untilLabel(int until) =>
    partyStartLabel(DateTime.fromMillisecondsSinceEpoch(until), DateTime.now());

/// When the fireworks of [from] are lit: "At 22:50" or "Tomorrow 00:00".
String skyLabel(int from) {
  final at = DateTime.fromMillisecondsSinceEpoch(from);
  final when = DateUtils.isSameDay(at, DateTime.now())
      ? tr('at {time}', {'time': clockTime(at)})
      : untilLabel(from);
  return '${when[0].toUpperCase()}${when.substring(1)}';
}

String dayLabel(DateTime date) => shortDayAndMonth(date);

/// What the ruler just sent to every app.
class Decree {
  const Decree({
    this.message,
    this.summoned,
    this.asked,
    this.dressed,
    this.stalls,
    this.fireworks,
    this.sky,
  });
  final RulerMessage? message;
  final List<Answer>? asked;
  final SearchHit? summoned;
  final LookDays? dressed, fireworks;
  final RuledSky? sky;

  /// The open ones of a night market.
  final Set<Stall>? stalls;

  /// What [apps] of them have now, to go under the number.
  String onApps(int apps) {
    if (message != null) {
      return trn(apps, 'app has your message', 'apps have your message');
    }
    if (summoned != null) {
      return trn(apps, 'app has it on Home', 'apps have it on Home');
    }
    if (asked != null) {
      return trn(apps, 'app has your question', 'apps have your question');
    }
    if (stalls != null) {
      return trn(
        apps,
        'Home is your night market',
        'Homes are your night market',
      );
    }
    if (fireworks case final fireworks?) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now > fireworks.until) {
        return trn(apps, 'app saw your fireworks', 'apps saw your fireworks');
      }
      if (now > fireworks.from - countdown.inMilliseconds) {
        return trn(apps, 'app sees your fireworks', 'apps see your fireworks');
      }
      return trn(apps, 'app lights up {time}', 'apps light up {time}', {
        'time': untilLabel(fireworks.from),
      });
    }
    if (sky != null) {
      return trn(apps, 'app is under your sky', 'apps are under your sky');
    }
    final from = DateTime.fromMillisecondsSinceEpoch(dressed!.from);
    if (from.isAfter(AppLook.clock())) {
      return trn(apps, 'app wears it from {day}', 'apps wear it from {day}', {
        'day': dayLabel(from),
      });
    }
    return trn(apps, 'app has your theme', 'apps have your theme');
  }
}

/// Fills up while it is held and calls [onHeld] once full. Letting go or
/// sliding off empties it. A short press is a tap.
class HoldToFill extends StatefulWidget {
  const HoldToFill({
    super.key,
    required this.builder,
    required this.onHeld,
    this.onTap,
    this.canHold,
    this.focusable = false,
    this.autofocus = false,
  });
  final Widget Function(BuildContext context, double filled, bool focused)
  builder;
  final VoidCallback onHeld;
  final VoidCallback? onTap;

  /// Asked as it is pressed.
  final bool Function()? canHold;

  /// Whether a held Enter key fills it too.
  final bool focusable, autofocus;
  @override
  State<HoldToFill> createState() => _HoldToFillState();
}

class _HoldToFillState extends State<HoldToFill>
    with SingleTickerProviderStateMixin {
  late final filled = AnimationController(
    vsync: this,
    duration: KageMotion.hold,
    reverseDuration: KageMotion.slow,
    // It has to be held as long with reduced motion.
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(full);
  Offset pressed = Offset.zero;
  bool focused = false, down = false;

  void full(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    down = false;
    unawaited(HapticFeedback.heavyImpact());
    Sounds.instance.play(Sound.hit);
    unawaited(filled.reverse());
    widget.onHeld();
  }

  void hold() {
    down = true;
    if (widget.canHold?.call() ?? true) unawaited(filled.forward());
  }

  void lift() {
    final tapped = down && filled.value < .3;
    leave();
    if (tapped) widget.onTap?.call();
  }

  void leave() {
    down = false;
    if (filled.status == AnimationStatus.forward) unawaited(filled.reverse());
  }

  KeyEventResult key(FocusNode _, KeyEvent event) {
    if (![
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.numpadEnter,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.select,
    ].contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) hold();
    if (event is KeyUpEvent) lift();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    filled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: widget.focusable,
    autofocus: widget.autofocus,
    skipTraversal: !widget.focusable,
    onKeyEvent: widget.focusable ? key : null,
    onFocusChange: (value) {
      setState(() => focused = value);
      if (!value) leave();
    },
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        pressed = event.position;
        hold();
      },
      onPointerMove: (event) {
        if ((event.position - pressed).distance > 24) leave();
      },
      onPointerUp: (_) => lift(),
      onPointerCancel: (_) => leave(),
      child: AnimatedBuilder(
        animation: filled,
        builder: (context, _) =>
            widget.builder(context, filled.value, focused && FocusRings.show),
      ),
    ),
  );
}

/// What stands in every app now, and the way to take it back.
class StandsNow extends StatelessWidget {
  const StandsNow(
    this.what, {
    super.key,
    required this.detail,
    required this.isTV,
    required this.onTakeBack,
  });
  final String what, detail;
  final bool isTV;
  final VoidCallback? onTakeBack;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
    decoration: BoxDecoration(
      color: panel,
      borderRadius: BorderRadius.circular(KageRadius.tile),
      border: Border.all(color: line),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                what,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: uiStyle(context, weight: FontWeight.w600),
              ),
              Text(detail, style: uiStyle(context, size: 14, color: muted)),
            ],
          ),
        ),
        AppButton(
          key: const Key('ruler-take-back'),
          label: tr('Take it back'),
          variant: ButtonVariant.text,
          size: ButtonSize.sm,
          isTV: isTV,
          onPressed: onTakeBack,
        ),
      ],
    ),
  );
}

/// Gold flows into it while it is held.
class HoldButton extends StatelessWidget {
  const HoldButton({
    super.key,
    required this.label,
    required this.busyLabel,
    required this.isTV,
    required this.busy,
    required this.onHeld,
  });
  final String label, busyLabel;
  final bool isTV, busy;
  final VoidCallback? onHeld;

  @override
  Widget build(BuildContext context) {
    final on = onHeld != null;
    return Semantics(
      button: true,
      enabled: on,
      onLongPress: onHeld,
      child: HoldToFill(
        focusable: on,
        canHold: () => on,
        onHeld: () => onHeld?.call(),
        builder: (context, filled, focused) {
          Widget words(Color color) => Center(
            child: Text(
              busy
                  ? busyLabel
                  : filled > 0
                  ? tr('Keep holding')
                  : label,
              textAlign: TextAlign.center,
              style: uiStyle(context, weight: FontWeight.w600, color: color),
            ),
          );
          return Container(
            constraints: BoxConstraints(
              minHeight: AppButton.heightOf(ButtonSize.md, isTV),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KageRadius.button),
              border: Border.all(
                color: focused
                    ? fgBright
                    : on
                    ? sealGold
                    : line,
                width: focused ? 2 : 1.5,
              ),
            ),
            decoration: BoxDecoration(
              color: bgDeep,
              borderRadius: BorderRadius.circular(KageRadius.button),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                words(on ? fgBright : muted),
                if (filled > 0)
                  Positioned.fill(
                    child: ClipRect(
                      clipper: _Filled(filled),
                      child: CustomPaint(
                        painter: _Gold(filled),
                        child: words(sealChar),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The left part of a box, [share] of it.
class _Filled extends CustomClipper<Rect> {
  const _Filled(this.share);
  final double share;
  @override
  Rect getClip(Size size) =>
      Offset.zero & Size(size.width * share, size.height);
  @override
  bool shouldReclip(_Filled old) => old.share != share;
}

class _Gold extends CustomPainter {
  const _Gold(this.share);
  final double share;
  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & Size(size.width * share, size.height);
    canvas.drawRect(
      box,
      Paint()
        ..shader = MoltenGold.shader(
          box,
          seconds: share * 1.1,
          grain: size.height,
          along: true,
        ),
    );
  }

  @override
  bool shouldRepaint(_Gold old) => old.share != share;
}

/// A day or a time. Pressing it opens the calendar or the clock.
class PickBox extends StatelessWidget {
  const PickBox({
    super.key,
    required this.label,
    required this.value,
    required this.isTV,
    required this.onPressed,
  });
  final String label, value;
  final bool isTV;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FrameOutdent(
    child: FocusBox(
      isTV: isTV,
      radius: KageRadius.tile,
      onPressed: onPressed,
      child: Container(
        padding: const EdgeInsets.all(KageSpace.s3),
        decoration: BoxDecoration(
          color: bgDeep80,
          borderRadius: BorderRadius.circular(KageRadius.tile),
          border: Border.all(color: sealGold.withValues(alpha: .4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: uiStyle(context, size: 14, color: muted)),
            const SizedBox(height: KageSpace.s1),
            Text(
              value,
              style: uiStyle(context, weight: FontWeight.w600, color: fgBright),
            ),
          ],
        ),
      ),
    ),
  );
}

/// For how long apps that open later get it.
class StaysFor extends StatelessWidget {
  const StaysFor({
    super.key,
    required this.label,
    required this.hours,
    required this.isTV,
    required this.onChanged,
  });
  final String label;
  final int hours;
  final bool isTV;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: uiStyle(context, color: muted)),
      const SizedBox(height: KageSpace.s2),
      AppSegmented<int>(
        options: [
          (1, tr('1 hour')),
          (24, tr('1 day')),
          (72, tr('3 days')),
          (168, tr('1 week')),
        ],
        selected: hours,
        isTV: isTV,
        expand: true,
        onChanged: onChanged,
      ),
    ],
  );
}

/// Takes a finger at once where [takes] says so, before the page scrolls.
class Grab extends PanGestureRecognizer {
  bool Function(Offset finger)? takes;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (takes?.call(event.localPosition) != true) return;
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
