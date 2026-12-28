// Where the ruler lights the fireworks: at once, or on a second they choose.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../data/festival.dart';
import '../data/finish.dart';
import '../data/sounds.dart';
import '../data/world.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import 'components.dart';
import 'finish.dart';
import 'fireworks.dart';
import 'ruler_ring.dart' show NightSky;
import 'ruler_parts.dart';
import '../words/dates.dart';
import '../words/words.dart';

class LightPage extends StatefulWidget {
  const LightPage(this.reign, {super.key});
  final Reign reign;
  @override
  State<LightPage> createState() => _LightPageState();
}

class _LightPageState extends State<LightPage>
    with SingleTickerProviderStateMixin {
  Reign get reign => widget.reign;
  bool later = false;

  /// The next midnight, until another moment is picked.
  late DateTime at = () {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1);
  }();

  /// What was tried on this sky alone.
  final shells = <Shell>[];
  final seconds = ValueNotifier(0.0);
  final chance = math.Random();
  late final Ticker ticker = createTicker(burn);
  Offset? touched;

  @override
  void dispose() {
    ticker.dispose();
    seconds.dispose();
    super.dispose();
  }

  void burn(Duration elapsed) {
    final now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (shells.every((shell) => shell.over < now)) {
      ticker.stop();
      shells.clear();
    }
    seconds.value = now;
  }

  /// Sends one up to where the sky was touched.
  void tryOne() {
    final page = MediaQuery.sizeOf(context);
    final place = touched ?? _anywhere(page);
    touched = null;
    unawaited(HapticFeedback.lightImpact());
    Sounds.instance.play(Sound.boom);
    final still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      shells.clear();
    } else if (!ticker.isActive) {
      seconds.value = 0;
      unawaited(ticker.start());
    }
    setState(
      () => shells.add(
        Shell(
          seconds.value,
          Offset(place.dx / page.width, place.dy / page.height),
          .3 + chance.nextDouble() * .25,
          chance.nextInt(1 << 20),
          fire: chance.nextInt(12),
        ),
      ),
    );
  }

  Offset _anywhere(Size page) => Offset(
    page.width * (page.width < 900 ? .5 : .32) +
        (chance.nextDouble() - .5) * page.width * .3,
    page.height * (.25 + chance.nextDouble() * .25),
  );

  LookDays? get standing =>
      reign.world?.market.fireworksAt(DateTime.now().millisecondsSinceEpoch);

  late Finish finish = standing?.finish ?? Finish.plain;

  Future<void> send() async {
    late LookDays days;
    if (!await reign.ask(() async {
      final finish = await reign.said(this.finish);
      final from =
          (later ? at : DateTime.now().add(countdown)).millisecondsSinceEpoch;
      days = LookDays(
        fireworksName,
        from: from,
        until: from + fireworksLast.inMilliseconds,
        finish: finish,
      );
      return reign.throne.dress(days);
    })) {
      return;
    }
    if (mounted && ModalRoute.of(context)!.isCurrent) {
      Navigator.pop(context, Decree(fireworks: days));
    }
  }

  Future<void> pickDay() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      helpText: tr('Fireworks on'),
      initialDate: at.isBefore(today) ? today : at,
      firstDate: today,
      lastDate: today.add(const Duration(days: 364)),
    );
    if (picked == null || !mounted) return;
    setState(() => at = picked.copyWith(hour: at.hour, minute: at.minute));
  }

  Future<void> pickTime() async {
    final picked = await showTimePicker(
      context: context,
      helpText: tr('Fireworks at'),
      initialTime: TimeOfDay.fromDateTime(at),
      // A clock face needs a finger.
      initialEntryMode: AppLayout.tvOf(context)
          ? TimePickerEntryMode.input
          : TimePickerEntryMode.dial,
      builder: (context, picker) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: picker!,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => at = at.copyWith(hour: picked.hour, minute: picked.minute));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reign,
    builder: (context, _) => page(context),
  );

  Widget page(BuildContext context) {
    final isTV = AppLayout.tvOf(context), busy = reign.busy;
    final standing = this.standing;
    final over = later && at.isBefore(DateTime.now().add(countdown));
    final still = MediaQuery.disableAnimationsOf(context);
    return RulerFrame(
      name: tr('Fireworks'),
      ground: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: finish.ground ?? bgDeep),
          const NightSky(),
          CustomPaint(
            painter: _Tried(
              shells,
              seconds,
              still: still,
              fires: firesOf(finish.colors),
            ),
          ),
        ],
      ),
      stage: Listener(
        onPointerDown: (event) => touched = event.position,
        child: FocusBox(
          key: const Key('light-one'),
          isTV: isTV,
          radius: KageRadius.panel,
          semanticLabel: tr('Try one, only on this page'),
          onPressed: tryOne,
          child: Center(
            child: AnimatedOpacity(
              duration: KageMotion.base,
              opacity: shells.isEmpty ? 1 : 0,
              child: Text(
                isDesktop
                    ? tr('Click the sky to try one.\nOnly you see it.')
                    : isTV
                    ? tr('Press OK to try one.\nOnly you see it.')
                    : tr('Touch the sky to try one.\nOnly you see it.'),
                textAlign: TextAlign.center,
                style: uiStyle(context, color: muted),
              ),
            ),
          ),
        ),
      ),
      below: [
        AppSegmented<bool>(
          options: [(false, tr('Now')), (true, tr('Later'))],
          keyOf: (later) => Key(later ? 'light-later' : 'light-now'),
          selected: later,
          isTV: isTV,
          expand: true,
          onChanged: (value) => setState(() => later = value),
        ),
        const SizedBox(height: KageSpace.s3),
        if (later) ...[
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: PickBox(
                    key: const Key('light-day'),
                    label: tr('Day'),
                    value: shortDate(at),
                    isTV: isTV,
                    onPressed: () => unawaited(pickDay()),
                  ),
                ),
                const SizedBox(width: KageSpace.s2),
                Expanded(
                  child: PickBox(
                    key: const Key('light-time'),
                    label: tr('Time'),
                    value: clockTime(at),
                    isTV: isTV,
                    onPressed: () => unawaited(pickTime()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: KageSpace.s3),
        ],
        Text(
          over
              ? tr('That moment is over. Pick a later one.')
              : later
              ? tr(
                  'Every app that is open then counts down from ten, and lights '
                  'up on the same second.',
                )
              : tr(
                  'Every open app counts down from ten, and lights up on the '
                  'same second.',
                ),
          style: uiStyle(context, color: over ? warn : fg),
        ),
        if (standing != null) ...[
          const SizedBox(height: KageSpace.s2),
          Text(
            tr('They take the place of the ones that are set.'),
            style: uiStyle(context, color: muted),
          ),
        ],
        const SizedBox(height: KageSpace.s3),
        FinishFields(
          finish,
          parts: const {FinishPart.words, FinishPart.colors, FinishPart.ground},
          tongues: reign.tongues,
          usualGround: MarketColors.fireSky,
          usualColors: [for (final fire in MarketColors.fires) fire[1]],
          onChanged: (value) => setState(() => finish = value),
        ),
        const SizedBox(height: KageSpace.s4),
        if (reign.failure case final failure?) ...[
          Semantics(
            liveRegion: true,
            child: Text(failure, style: uiStyle(context, color: danger)),
          ),
          const SizedBox(height: KageSpace.s3),
        ],
        if (standing != null) ...[
          StandsNow(
            tr('Set for everybody'),
            detail: skyLabel(standing.from),
            isTV: isTV,
            onTakeBack: busy
                ? null
                : () => unawaited(
                    reign.ask(() => reign.throne.undress(fireworksName)),
                  ),
          ),
          const SizedBox(height: KageSpace.s2),
        ],
        HoldButton(
          key: const Key('light-hold'),
          label: later ? tr('Hold to set them') : tr('Hold to light every sky'),
          busyLabel: later ? tr('Setting them…') : tr('Lighting them…'),
          isTV: isTV,
          busy: busy,
          onHeld: busy || over ? null : () => unawaited(send()),
        ),
      ],
    );
  }
}

class _Tried extends CustomPainter {
  _Tried(this.shells, this.seconds, {required this.still, required this.fires})
    : super(repaint: seconds);
  final List<Shell> shells;
  final ValueNotifier<double> seconds;
  final List<List<Color>> fires;

  /// Without motion one just stands open.
  final bool still;

  @override
  void paint(Canvas canvas, Size size) => paintFireworks(
    canvas,
    size,
    shells,
    still ? Shell.climbs + 1 : seconds.value,
    fires: fires,
  );

  @override
  bool shouldRepaint(_Tried old) => true;
}
