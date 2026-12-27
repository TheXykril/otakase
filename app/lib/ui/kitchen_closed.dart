// The end of an evening from tonight's menu: the shop curtain is down, and
// then the screen is dark.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/evening.dart';
import '../data/sounds.dart';
import '../services.dart';
import 'components.dart';
import 'evening_dishes.dart' show eveningPlay;
import 'gold.dart';
import 'play.dart';
import '../words/words.dart';

Route<void> kitchenClosedRoute(
  AppServices services,
  Evening evening,
  bool isTV,
) => OtakaseRoute<void>(
  builder: (_) =>
      KitchenClosed(services: services, evening: evening, isTV: isTV),
);

class KitchenClosed extends StatefulWidget {
  const KitchenClosed({
    super.key,
    required this.services,
    required this.evening,
    required this.isTV,
  });
  final AppServices services;
  final Evening evening;
  final bool isTV;

  @override
  State<KitchenClosed> createState() => _KitchenClosedState();
}

class _KitchenClosedState extends State<KitchenClosed> {
  /// Whoever fell asleep needn't say good night.
  static const patience = Duration(minutes: 3);

  bool dark = false;
  Timer? waiting;

  /// The screen went off in the dark: whoever turns it on is awake.
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(touched);
    FocusManager.instance.addEarlyKeyEventHandler(pressed);
    lifecycle = AppLifecycleListener(
      onShow: () {
        if (dark) leave();
      },
    );
    wait();
  }

  @override
  void dispose() {
    lifecycle.dispose();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(touched);
    FocusManager.instance.removeEarlyKeyEventHandler(pressed);
    waiting?.cancel();
    widget.services.awake.night = false;
    super.dispose();
  }

  void wait() {
    waiting?.cancel();
    waiting = Timer(patience, goodNight);
  }

  void touched(PointerEvent event) {
    if (!dark && event is! PointerHoverEvent) wait();
  }

  /// The first key in the dark only turns the light on, once it is let go, so
  /// it presses nothing on Home.
  KeyEventResult pressed(KeyEvent event) {
    if (!dark) {
      wait();
      return KeyEventResult.ignored;
    }
    if (event is KeyUpEvent && !_sameKey) leave();
    _sameKey = false;
    return KeyEventResult.handled;
  }

  /// The key that said good night is still down.
  bool _sameKey = false;

  void goodNight() {
    if (!mounted || dark) return;
    waiting?.cancel();
    _sameKey = HardwareKeyboard.instance.logicalKeysPressed.isNotEmpty;
    widget.services.awake.night = true;
    setState(() => dark = true);
  }

  void leave() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  /// The show served last that has more of it.
  Dish? get another => widget.evening.menu.courses.reversed
      .map((course) => course.$2.another)
      .nonNulls
      .firstOrNull;

  void more(Dish dish) => unawaited(
    startPlaying(
      context,
      widget.services,
      eveningPlay(widget.services, widget.evening.more(dish)),
      isTV: widget.isTV,
      replace: true,
    ),
  );

  String get served {
    final evening = widget.evening;
    final courses = switch (evening.menu.courses.length) {
      1 => tr('One course'),
      2 => tr('Two courses'),
      3 => tr('Three courses'),
      4 => tr('Four courses'),
      5 => tr('Five courses'),
      6 => tr('Six courses'),
      final n => trn(n, '{n} course', '{n} courses'),
    };
    return '$courses, '
        '${runningTime(eveningClock().difference(evening.began).inSeconds)}.';
  }

  @override
  Widget build(BuildContext context) {
    if (dark) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) leave();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: leave,
          child: const MouseRegion(
            cursor: SystemMouseCursors.none,
            child: ColoredBox(
              key: Key('kitchen-dark'),
              color: Colors.black,
              child: SizedBox.expand(),
            ),
          ),
        ),
      );
    }
    final isTV = widget.isTV;
    final dish = another;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) leave();
      },
      child: Scaffold(
        backgroundColor: bgDeep,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(KageSpace.s5),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    WithSound(
                      Sound.curtain,
                      child: ExcludeSemantics(
                        child: Noren(height: isTV ? 270 : 290),
                      ),
                    ),
                    const SizedBox(height: KageSpace.s5),
                    Semantics(
                      container: true,
                      header: true,
                      namesRoute: true,
                      child: Text(
                        tr('Kitchen is closed'),
                        textAlign: TextAlign.center,
                        style: uiStyle(
                          context,
                          size: isTV ? 30 : 26,
                          weight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(height: KageSpace.s2),
                    Text(served, style: roleStyle(context, TextRole.meta)),
                    const SizedBox(height: KageSpace.s6),
                    if (dish != null) ...[
                      SizedBox(
                        width: double.infinity,
                        child: AppButton(
                          key: const Key('one-more'),
                          label: tr('One more episode'),
                          variant: ButtonVariant.secondary,
                          isTV: isTV,
                          onPressed: () => more(dish),
                        ),
                      ),
                      const SizedBox(height: KageSpace.s2),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: AppButton(
                        key: const Key('good-night'),
                        label: tr('Good night'),
                        filled: true,
                        isTV: isTV,
                        autofocus: true,
                        onPressed: goodNight,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The curtain at the door of a small restaurant, down: it is closed.
class Noren extends StatelessWidget {
  const Noren({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KageMotion.curtain,
    curve: KageMotion.enter,
    builder: (context, down, child) => CustomPaint(
      painter: _Curtain(down),
      child: Opacity(opacity: down, child: child),
    ),
    child: SizedBox(
      width: height * .86,
      height: height,
      child: Align(
        alignment: const Alignment(0, .02),
        child: MoltenMark.kanji('閉', size: height * .42, lasting: true),
      ),
    ),
  );
}

class _Curtain extends CustomPainter {
  _Curtain(this.down);

  /// How far it is down, 0 to 1.
  final double down;
  static const _strips = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final rod = size.height * .032, inset = size.width * .1;
    final each = (size.width - 2 * inset) / _strips, gap = each * .035;
    for (var i = 0; i < _strips; i++) {
      final outer = i == 0 || i == _strips - 1;
      final length = (size.height - rod) * (outer ? .95 : 1) * down;
      final strip = Rect.fromLTWH(
        inset + i * each + gap / 2,
        rod,
        each - gap,
        length,
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          strip,
          bottomLeft: const Radius.circular(KageRadius.poster),
          bottomRight: const Radius.circular(KageRadius.poster),
        ),
        Paint()
          ..shader = const LinearGradient(
            colors: [sealPaper, curtainFold, sealPaper],
          ).createShader(strip),
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, rod),
        const Radius.circular(KageRadius.full),
      ),
      Paint()..color = sealEdge,
    );
  }

  @override
  bool shouldRepaint(_Curtain old) => old.down != down;
}
