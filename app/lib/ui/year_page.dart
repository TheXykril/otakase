// Where the ruler gives each look its days. The year is a ring around the
// world, and a look is an arc on it.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/watch_party.dart' show monthNames;
import '../data/world.dart';
import 'components.dart';
import 'gold.dart';
import 'gold_ink.dart' show RulerSeal;
import 'ruler_parts.dart';

/// Wears [look] in this app alone. [days] says when everybody would.
typedef LookTrier = void Function(AppLook look, String days);

/// Days that were changed here and not set yet, by the name of the look. They
/// outlive the page, so that trying a look or a wrong Back loses nothing.
final _drafts = <String, LookDays>{};

DateTime _date(int at) => DateTime.fromMillisecondsSinceEpoch(at);

/// [at] on another day, at the same time of day.
int _shift(int at, int days) {
  final date = _date(at);
  return date.copyWith(day: date.day + days).millisecondsSinceEpoch;
}

/// The last minute of a look that is over at [until].
DateTime _last(int until) => _date(until).subtract(const Duration(minutes: 1));

String _day(DateTime date) => '${date.day} ${monthNames[date.month - 1]}';

String _moment(DateTime date) =>
    '${_day(date)}, ${date.hour.toString().padLeft(2, '0')}'
    ':${date.minute.toString().padLeft(2, '0')}';

String _span(LookDays days) =>
    '${_day(_date(days.from))} to ${_day(_last(days.until))}';

class YearPage extends StatefulWidget {
  const YearPage(this.reign, {super.key, this.look, required this.onTry});
  final Reign reign;

  /// The one to begin with, or null for the next of the year.
  final AppLook? look;
  final LookTrier onTry;
  @override
  State<YearPage> createState() => _YearPageState();
}

class _YearPageState extends State<YearPage> {
  Reign get reign => widget.reign;
  late AppLook look = widget.look ?? next;

  /// The days it has in every app, or null.
  LookDays? set(AppLook look) =>
      reign.world?.looks.where((days) => days.name == look.name).firstOrNull;

  LookDays days(AppLook look) => _drafts[look.name] ?? set(look) ?? look.usual;

  AppLook get next {
    final now = AppLook.clock().millisecondsSinceEpoch;
    final ahead = AppLook.all.where((look) => days(look).from > now).toList()
      ..sort((a, b) => days(a).from.compareTo(days(b).from));
    return ahead.firstOrNull ?? AppLook.all.first;
  }

  void change({int? from, int? until}) {
    final now = days(look);
    setState(
      () => _drafts[look.name] = LookDays(
        look.name,
        from: from ?? now.from,
        until: until ?? now.until,
      ),
    );
  }

  /// Moves it to this moment, as long as it is.
  void startNow() {
    final now = AppLook.clock(), was = days(look);
    final length = math.max(
      1,
      (was.until - was.from) ~/ Duration.millisecondsPerDay,
    );
    change(
      from: now.millisecondsSinceEpoch,
      until: DateTime(
        now.year,
        now.month,
        now.day + length,
      ).millisecondsSinceEpoch,
    );
  }

  Future<void> pick({required bool first}) async {
    final now = days(look), today = AppLook.clock();
    final from = _date(now.from), last = _last(now.until);
    final picked = await showDatePicker(
      context: context,
      helpText: first ? '${look.label} starts on' : '${look.label} ends on',
      initialDate: first ? from : last,
      firstDate: first
          ? (from.isBefore(today) ? from : today)
          : (from.isAfter(today) ? from : today),
      lastDate: first ? last : today.add(const Duration(days: 364)),
    );
    if (picked == null || !mounted) return;
    first
        ? change(
            from: picked
                .copyWith(hour: from.hour, minute: from.minute)
                .millisecondsSinceEpoch,
          )
        : change(
            until: picked.copyWith(day: picked.day + 1).millisecondsSinceEpoch,
          );
  }

  Future<void> send() async {
    final sent = days(look);
    if (!await reign.ask(() => reign.throne.dress(sent))) return;
    _drafts.remove(sent.name);
    if (mounted && ModalRoute.of(context)!.isCurrent) {
      Navigator.pop(context, true);
    }
  }

  Future<void> takeBack() async {
    final name = look.name;
    if (await reign.ask(() => reign.throne.undress(name))) {
      _drafts.remove(name);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reign,
    builder: (context, _) => page(context),
  );

  Widget page(BuildContext context) {
    final isTV = AppLayout.tvOf(context), busy = reign.busy;
    final days = this.days(look), set = this.set(look);
    final now = AppLook.clock();
    final ahead = _date(days.from).isAfter(now);
    // By the calendar, so that tomorrow is one day away at any hour.
    final wait = DateUtils.dateOnly(_date(days.from))
        .difference(DateUtils.dateOnly(now))
        .inHours;
    final away = (wait / 24).round();
    final done =
        set != null && set.from == days.from && set.until == days.until;
    return RulerFrame(
      name: 'Theme',
      ground: AnimatedContainer(
        duration: KageMotion.slow,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [...look.sky.take(2), bgDeep],
            stops: const [0, .42, .8],
          ),
        ),
      ),
      // As high as a phone is wide, or all the room there is.
      stage: SizedBox(
        height: math.min(MediaQuery.sizeOf(context).width - 40, 420),
        child: YearRing(
          chosen: look,
          days: this.days,
          set: this.set,
          isTV: isTV,
          onChoose: (look) => setState(() => this.look = look),
          onChange: change,
        ),
      ),
      below: [
        Semantics(
          liveRegion: true,
          child: Text(
            look.label,
            textAlign: TextAlign.center,
            style: display.copyWith(fontSize: isTV ? 44 : 32),
          ),
        ),
        const SizedBox(height: KageSpace.s3),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final first in const [true, false]) ...[
                if (!first) const SizedBox(width: KageSpace.s2),
                Expanded(
                  child: _DayBox(
                    key: Key(first ? 'year-from' : 'year-until'),
                    label: first ? 'From' : 'Until',
                    date: first ? _date(days.from) : _last(days.until),
                    isTV: isTV,
                    onPressed: () => unawaited(pick(first: first)),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: KageSpace.s2),
        Row(
          children: [
            Expanded(
              child: Text(switch (away) {
                _ when !ahead => done ? 'On in every app' : 'Starts at once',
                0 => 'Starts by itself today',
                1 => 'Starts by itself tomorrow',
                _ => 'Starts by itself in $away days',
              }, style: uiStyle(context, color: muted)),
            ),
            if (ahead)
              AppButton(
                key: const Key('year-now'),
                label: 'Start now',
                variant: ButtonVariant.text,
                isTV: isTV,
                onPressed: startNow,
              ),
          ],
        ),
        const SizedBox(height: KageSpace.s2),
        if (reign.failure case final failure?) ...[
          Semantics(
            liveRegion: true,
            child: Text(failure, style: uiStyle(context, color: danger)),
          ),
          const SizedBox(height: KageSpace.s3),
        ],
        FrameOutdent(
          child: AppButton(
            key: const Key('year-try'),
            label: 'Try it, only in my app',
            isTV: isTV,
            onPressed: () => widget.onTry(look, _span(days)),
          ),
        ),
        const SizedBox(height: KageSpace.s2),
        if (set != null)
          StandsNow(
            'Set for everybody',
            detail: _span(set),
            isTV: isTV,
            onTakeBack: busy ? null : () => unawaited(takeBack()),
          ),
        if (set != null && !done) const SizedBox(height: KageSpace.s2),
        if (!done)
          HoldButton(
            key: const Key('year-hold'),
            label: set == null
                ? 'Hold to set it for everybody'
                : 'Hold to change it for everybody',
            busyLabel: 'Setting it…',
            isTV: isTV,
            busy: busy,
            onHeld: busy ? null : () => unawaited(send()),
          ),
      ],
    );
  }
}

/// The day a look starts or ends. Pressing it opens a calendar.
class _DayBox extends StatelessWidget {
  const _DayBox({
    super.key,
    required this.label,
    required this.date,
    required this.isTV,
    required this.onPressed,
  });
  final String label;
  final DateTime date;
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
              _moment(date),
              style: uiStyle(context, weight: FontWeight.w600, color: fgBright),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The year around the world, with January on top. The ends of the [chosen]
/// look's arc can be dragged to other days.
class YearRing extends StatefulWidget {
  const YearRing({
    super.key,
    required this.chosen,
    required this.days,
    required this.set,
    required this.isTV,
    required this.onChoose,
    required this.onChange,
  });
  final AppLook chosen;
  final LookDays Function(AppLook) days;

  /// The days a look has in every app, or null.
  final LookDays? Function(AppLook) set;
  final bool isTV;
  final ValueChanged<AppLook> onChoose;
  final void Function({int? from, int? until}) onChange;
  @override
  State<YearRing> createState() => _YearRingState();
}

class _YearRingState extends State<YearRing> {
  /// The end under the finger, the day it was on, where the finger is around
  /// the ring, and how far it went since.
  bool? first;
  int start = 0;
  double at = 0, gone = 0;

  LookDays get chosen => widget.days(widget.chosen);

  /// The end of the arc near enough to [finger] to take, or null.
  bool? endAt(Offset finger, _Year year) {
    final from = (finger - year.on(chosen.from)).distance;
    final until = (finger - year.on(chosen.until)).distance;
    return math.min(from, until) > 30 ? null : from < until;
  }

  void take(Offset finger, _Year year) {
    first = endAt(finger, year);
    start = first == true ? chosen.from : chosen.until;
    at = (finger - year.middle).direction;
    gone = 0;
  }

  void drag(Offset finger, _Year year) {
    final first = this.first;
    if (first == null) return;
    final now = (finger - year.middle).direction;
    // The short way, also past the point where the angle starts over.
    gone += (now - at + math.pi) % (2 * math.pi) - math.pi;
    at = now;
    final to = _shift(start, (gone / (2 * math.pi) * 365).round());
    final today = AppLook.clock();
    // A look lasts from a day to most of a year, and ends in the coming one.
    final int day;
    if (first) {
      day = to
          .clamp(_shift(chosen.until, -300), _shift(chosen.until, -1))
          .toInt();
    } else {
      final tomorrow = DateUtils.addDaysToDate(today, 1).millisecondsSinceEpoch;
      final last = _shift(tomorrow, 364);
      day = to
          .clamp(
            math.max(_shift(chosen.from, 1), tomorrow),
            math.min(_shift(chosen.from, 300), last),
          )
          .toInt();
    }
    if (day == (first ? chosen.from : chosen.until)) return;
    unawaited(HapticFeedback.selectionClick());
    first ? widget.onChange(from: day) : widget.onChange(until: day);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final year = _Year(box.biggest, wide: widget.isTV);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: RawGestureDetector(
              key: const Key('year-ring'),
              gestures: {
                _Grab: GestureRecognizerFactoryWithHandlers<_Grab>(
                  _Grab.new,
                  (grab) => grab
                    ..takes = ((finger) => endAt(finger, year) != null)
                    ..dragStartBehavior = DragStartBehavior.down
                    ..onStart = ((it) => take(it.localPosition, year))
                    ..onUpdate = ((it) => drag(it.localPosition, year)),
                ),
              },
              child: CustomPaint(
                painter: _RingPainter(
                  year,
                  [
                    for (final look in AppLook.all)
                      if (look != widget.chosen)
                        (
                          look.accent,
                          widget.days(look),
                          widget.set(look) == null ? .4 : 1,
                        ),
                    (widget.chosen.accent, chosen, 1),
                  ],
                  now: AppLook.clock().millisecondsSinceEpoch,
                  labels: uiStyle(
                    context,
                    size: widget.isTV ? 18 : 13,
                    color: muted,
                  ),
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: Rect.fromCenter(
              center: year.middle.translate(0, year.radius * .06),
              width: year.radius,
              height: year.radius * 1.165,
            ),
            child: IgnorePointer(
              child: Image.asset(
                'assets/world/isle.webp',
                excludeFromSemantics: true,
              ),
            ),
          ),
          for (final look in AppLook.all) mark(look, year),
        ],
      );
    },
  );

  /// The round kanji of a look in the middle of its arc. The chosen one steps
  /// inside, off the ends of a short arc.
  Widget mark(AppLook look, _Year year) {
    final on = look == widget.chosen, set = widget.set(look);
    final days = widget.days(look);
    // A finger gets more room than the mark shows.
    final room = widget.isTV ? 0.0 : 6.0;
    final size = year.mark * (on ? 1.3 : 1) + (widget.isTV ? 0 : 8);
    final kanji = (size - room * 2) * .58;
    final place = year.on(
      (days.from + days.until) ~/ 2,
      inside: on ? year.mark * 1.15 : 0,
    );
    return AnimatedPositioned(
      key: Key('year-${look.name}'),
      duration: KageMotion.base,
      curve: KageMotion.enter,
      left: place.dx - size / 2,
      top: place.dy - size / 2,
      width: size,
      height: size,
      child: FocusBox(
        isTV: widget.isTV,
        radius: KageRadius.full,
        outsideFrame: true,
        touchRoom: EdgeInsets.all(room),
        selected: on,
        semanticLabel:
            '${look.label}, ${_span(days)}, '
            '${set == null ? 'not set' : 'set for everybody'}',
        onPressed: () => widget.onChoose(look),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bgDeep,
            shape: BoxShape.circle,
            border: Border.all(
              color: on
                  ? sealGold
                  : look.accent.withValues(alpha: set == null ? .6 : 1),
              width: on ? 2.5 : 1.5,
            ),
            boxShadow: [
              if (on)
                BoxShadow(
                  color: sealGold.withValues(alpha: .5),
                  blurRadius: 16,
                ),
            ],
          ),
          child: Center(
            child: on
                ? MoltenMark.kanji(look.kanji, size: kanji)
                : Text(
                    look.kanji,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontFamily: 'NotoSerifJP',
                      fontWeight: FontWeight.w900,
                      fontSize: kanji,
                      height: 1.1,
                      color: look.accentText,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Where the days are around the ring.
class _Year {
  _Year(Size size, {required bool wide})
    : middle = size.center(Offset.zero),
      radius = size.shortestSide / 2 - (wide ? 52 : 34),
      mark = wide ? 56 : 40;
  final Offset middle;
  final double radius, mark;

  /// How far around [at] is, clockwise from the top.
  static double turn(int at) {
    final date = _date(at);
    final start = DateTime(date.year).millisecondsSinceEpoch;
    final end = DateTime(date.year + 1).millisecondsSinceEpoch;
    return (at - start) / (end - start) * 2 * math.pi - math.pi / 2;
  }

  Offset on(int at, {double inside = 0}) =>
      middle + Offset.fromDirection(turn(at), radius - inside);
}

/// Takes a finger at once where [takes] says so, before the page scrolls.
class _Grab extends PanGestureRecognizer {
  bool Function(Offset finger)? takes;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (takes?.call(event.localPosition) != true) return;
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.year, this.arcs, {required this.now, required this.labels});
  final _Year year;

  /// Each look's colour, days and strength. The chosen one comes last.
  final List<(Color, LookDays, double)> arcs;
  final int now;
  final TextStyle labels;

  @override
  void paint(Canvas canvas, Size size) {
    final width = year.mark * .32;
    final ring = Rect.fromCircle(center: year.middle, radius: year.radius);
    canvas.drawCircle(
      year.middle,
      year.radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = fgBright.withValues(alpha: .1),
    );
    for (final (i, name) in monthNames.indexed) {
      final turn = (i - 3) / 12 * 2 * math.pi;
      canvas.drawLine(
        year.middle + Offset.fromDirection(turn, year.radius - width / 2),
        year.middle + Offset.fromDirection(turn, year.radius + width / 2),
        Paint()
          ..strokeWidth = 1
          ..color = fgBright.withValues(alpha: .25),
      );
      final label = TextPainter(
        text: TextSpan(text: name, style: labels),
        textDirection: TextDirection.ltr,
      )..layout();
      label
        ..paint(
          canvas,
          year.middle +
              Offset.fromDirection(
                turn + math.pi / 12,
                year.radius + year.mark * .58,
              ) -
              label.size.center(Offset.zero),
        )
        ..dispose();
    }
    for (final (color, days, strength) in arcs) {
      final from = _Year.turn(days.from);
      final years = _date(days.until).year - _date(days.from).year;
      canvas.drawArc(
        ring,
        from,
        _Year.turn(days.until) - from + years * 2 * math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width * .8
          ..color = color.withValues(alpha: strength),
      );
    }
    // Today.
    final today = _Year.turn(now);
    canvas.drawLine(
      year.middle + Offset.fromDirection(today, year.radius - width),
      year.middle + Offset.fromDirection(today, year.radius + width),
      Paint()
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = fgBright,
    );
    final (_, chosen, _) = arcs.last;
    for (final end in [chosen.from, chosen.until]) {
      canvas
        ..drawCircle(year.on(end), width * .72, Paint()..color = bgDeep)
        ..drawCircle(year.on(end), width * .55, Paint()..color = sealGold);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => true;
}

/// Says that only the ruler sees the look that is on, over every tab.
class TryingBar extends StatelessWidget {
  const TryingBar(this.days, {super.key, required this.onBack});
  final String days;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(KageRadius.panel);
    return GoldFrame(
      corners: corners,
      child: Container(
        padding: const EdgeInsets.all(KageSpace.s3),
        decoration: BoxDecoration(color: bgDeep, borderRadius: corners),
        child: Row(
          children: [
            const RulerSeal(size: 40),
            const SizedBox(width: KageSpace.s3),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Only you see this',
                    style: uiStyle(
                      context,
                      weight: FontWeight.w600,
                      color: fgBright,
                    ),
                  ),
                  Text(days, style: uiStyle(context, size: 14, color: muted)),
                ],
              ),
            ),
            const SizedBox(width: KageSpace.s2),
            AppButton(
              key: const Key('trying-back'),
              label: 'Back',
              size: ButtonSize.sm,
              isTV: AppLayout.tvOf(context),
              onPressed: onBack,
            ),
          ],
        ),
      ),
    );
  }
}
