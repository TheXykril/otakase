// The pages of the book of someone's year.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/your_year.dart';
import 'book_spine.dart';
import 'components.dart';
import 'gold.dart';
import 'ruler_parts.dart' show dayLabel;
import '../words/words.dart';
import '../words/dates.dart';

/// "Mika's year", or "Your year" without a name.
String yearOf(String name) => name.isEmpty
    ? tr('Your year')
    : name.endsWith('s')
    ? tr('{name}’ year', {'name': name})
    : tr('{name}’s year', {'name': name});

String _episodes(int n) =>
    trn(n, '{n} episode', '{n} episodes', {'n': grouped(n)});

String _hours(int minutes) {
  final hours = (minutes / 60).round();
  return hours < 1
      ? tr('{minutes} min', {'minutes': minutes})
      : trn(hours, '{n} hour', '{n} hours', {'n': grouped(hours)});
}

const _gold = TextStyle(
  fontFamily: 'ArchivoBlack',
  height: 1,
  letterSpacing: -1,
  color: sealGold,
);

/// One page: its paper, and the gold round the three sides that are not in
/// the fold.
class YearLeaf extends StatelessWidget {
  const YearLeaf({super.key, required this.right, required this.child});

  /// Which side of the fold it is on, null for a page by itself.
  final bool? right;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Paper(right),
    child: Padding(
      padding: right == null
          ? const EdgeInsets.all(KageSpace.s5)
          : EdgeInsets.fromLTRB(right! ? 52 : 40, 36, right! ? 40 : 52, 32),
      child: child,
    ),
  );
}

class _Paper extends CustomPainter {
  const _Paper(this.right);
  final bool? right;
  static const _round = Radius.circular(KageRadius.md);

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size, right = this.right;
    final corners = right == null
        ? RRect.fromRectAndRadius(box, _round)
        : RRect.fromRectAndCorners(
            box,
            topLeft: right ? Radius.zero : _round,
            bottomLeft: right ? Radius.zero : _round,
            topRight: right ? _round : Radius.zero,
            bottomRight: right ? _round : Radius.zero,
          );
    canvas
      ..save()
      ..clipRRect(corners)
      ..drawRect(box, Paint()..color = panel);
    if (right != null) {
      final fold = Rect.fromLTWH(
        right ? 0 : size.width - 90,
        0,
        90,
        size.height,
      );
      canvas.drawRect(
        fold,
        Paint()
          ..shader = LinearGradient(
            begin: right ? Alignment.centerLeft : Alignment.centerRight,
            end: right ? Alignment.centerRight : Alignment.centerLeft,
            colors: [bgDeep.withValues(alpha: .9), bgDeep.withValues(alpha: 0)],
          ).createShader(fold),
      );
    }
    canvas.restore();
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = sealGold;
    final frame = box.deflate(1);
    if (right == null) {
      canvas.drawRRect(RRect.fromRectAndRadius(frame, _round), edge);
      return;
    }
    // Drawn for the right page; the left one is its mirror.
    if (!right) {
      canvas
        ..save()
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    canvas.drawPath(
      Path()
        ..moveTo(0, frame.top)
        ..lineTo(frame.right - _round.x, frame.top)
        ..arcToPoint(Offset(frame.right, frame.top + _round.y), radius: _round)
        ..lineTo(frame.right, frame.bottom - _round.y)
        ..arcToPoint(
          Offset(frame.right - _round.x, frame.bottom),
          radius: _round,
        )
        ..lineTo(0, frame.bottom),
      edge,
    );
    if (!right) canvas.restore();
  }

  @override
  bool shouldRepaint(_Paper old) => old.right != right;
}

/// The words of a page. A phone with large text scrolls them.
class _Words extends StatelessWidget {
  const _Words(this.children, {this.heading});
  final String? heading;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (heading case final heading?)
              Padding(
                padding: const EdgeInsets.only(bottom: KageSpace.s4),
                child: Heading(
                  child: Text(
                    heading,
                    style: roleStyle(
                      context,
                      TextRole.heading,
                      color: fgBright,
                    ),
                  ),
                ),
              ),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// The closed book.
class YearCover extends StatelessWidget {
  const YearCover({super.key, required this.year, required this.name});
  final int year;
  final String name;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = math.min(box.maxWidth, box.maxHeight * .7);
      final height = width / .7, spine = width * .145, off = width * .035;
      final letters = name.characters.length;
      return Align(
        alignment: AppLayout.tvOf(context)
            ? Alignment.centerLeft
            : Alignment.center,
        child: SizedBox(
          width: width,
          height: height,
          child: MediaQuery.withNoTextScaling(
            child: Stack(
              children: [
                // The gold edge of its pages.
                Positioned(
                  left: off * 1.5,
                  top: off * 1.6,
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: sealGold,
                      borderRadius: BorderRadius.circular(KageRadius.poster),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  right: off,
                  bottom: off,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(KageRadius.poster),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: spine,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [bgDeep, panelRaised, panel],
                            ),
                            border: Border(right: BorderSide(color: gateGold)),
                          ),
                          padding: EdgeInsets.symmetric(vertical: height * .04),
                          child: Column(
                            children: [
                              KanjiMark('任', size: spine * .56),
                              const Spacer(),
                              if (letters > 0)
                                SpineLetters(
                                  name,
                                  color: sealGold,
                                  step: math.min(
                                    spine * .46,
                                    height * .7 / letters,
                                  ),
                                ),
                              const Spacer(),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Container(
                            color: panel,
                            padding: EdgeInsets.all(width * .05),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(color: sealGold, width: 2),
                                borderRadius: BorderRadius.circular(
                                  KageRadius.xs,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  ExcludeSemantics(
                                    child: MoltenMark.kanji(
                                      '年',
                                      size: width * .52,
                                    ),
                                  ),
                                  SizedBox(height: height * .06),
                                  MoltenMark(
                                    '$year',
                                    style: _gold.copyWith(
                                      fontSize: width * .16,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// How much it was.
class YearNumbers extends StatelessWidget {
  const YearNumbers(this.book, {super.key, required this.name});
  final YearBook book;
  final String name;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return _Words(heading: yearOf(name), [
      FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: MoltenMark(
          '${book.year}',
          style: _gold.copyWith(fontSize: wide ? 148 : 124, letterSpacing: -3),
        ),
      ),
      SizedBox(height: wide ? KageSpace.s6 : KageSpace.s8),
      for (final (count, what) in _counts(book))
        Padding(
          padding: EdgeInsets.only(top: wide ? KageSpace.s3 : KageSpace.s6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    grouped(count),
                    style: _gold.copyWith(fontSize: wide ? 60 : 68),
                  ),
                ),
              ),
              const SizedBox(width: KageSpace.s3),
              Padding(
                padding: const EdgeInsets.only(bottom: KageSpace.s1),
                child: Text(what, style: roleStyle(context, TextRole.heading)),
              ),
            ],
          ),
        ),
    ]);
  }
}

List<(int, String)> _counts(YearBook book) => [
  if (book.episodes > 0)
    (book.episodes, trn(book.episodes, 'episode', 'episodes')),
  if (book.films > 0) (book.films, trn(book.films, 'film', 'films')),
  if (book.hours > 0) (book.hours, trn(book.hours, 'hour', 'hours')),
];

/// A cover for every month, 休 where nothing was watched.
class _Months extends StatelessWidget {
  const _Months(this.book, {required this.across, required this.style});
  final YearBook book;
  final int across;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 12.0;
      final width = (box.maxWidth - gap * (across - 1)) / across;
      return Wrap(
        spacing: gap - .01,
        runSpacing: gap,
        children: [
          for (final (i, title) in book.months.indexed)
            Semantics(
              label: '${monthName(i + 1)}: ${title?.name ?? tr('nothing')}',
              child: ExcludeSemantics(
                child: SizedBox(
                  width: width,
                  child: Column(
                    children: [
                      _Cover(title, width: width),
                      const SizedBox(height: 6),
                      Text(shortMonthName(i + 1), style: style),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _Cover extends StatelessWidget {
  const _Cover(this.title, {required this.width});
  final YearTitle? title;
  final double width;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(KageRadius.thumb),
    child: title == null
        ? Container(
            width: width,
            height: width * 1.42,
            color: panelRaised,
            alignment: Alignment.center,
            child: KanjiMark('休', size: width * .4, color: lineStrong),
          )
        : CoverImage(title!.cover, width: width, height: width * 1.42),
  );
}

/// What each month was about, and the longest night.
class YearMonths extends StatelessWidget {
  const YearMonths(this.book, {super.key, this.night = true});
  final YearBook book;

  /// Whether the longest night has no page of its own.
  final bool night;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context),
        night = this.night ? book.night : null;
    return _Words(heading: tr('What each month was about'), [
      _Months(
        book,
        across: wide ? 6 : 4,
        style: roleStyle(context, TextRole.meta, color: sealGold),
      ),
      if (night != null) ...[
        SizedBox(height: wide ? KageSpace.s6 : KageSpace.s5),
        _NightLine(night),
      ],
    ]);
  }
}

class _NightLine extends StatelessWidget {
  const _NightLine(this.night);
  final LongestNight night;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return Row(
      children: [
        KanjiMark('夜', size: wide ? 56 : 44),
        SizedBox(width: wide ? 18 : 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Longest night: {day}', {'day': dayLabel(night.night)}),
                style: roleStyle(
                  context,
                  TextRole.body,
                  color: fgBright,
                  weight: FontWeight.w600,
                ),
              ),
              Text(
                nightLine(night),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: roleStyle(context, TextRole.meta),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The longest night on a page of its own, where the pages of a TV would not
/// come out even.
class YearNight extends StatelessWidget {
  const YearNight(this.night, {super.key});
  final LongestNight night;

  @override
  Widget build(BuildContext context) => _Words([
    if (night.title case final title?) ...[
      Center(child: _Cover(title, width: 230)),
      const SizedBox(height: KageSpace.s6),
    ],
    _NightLine(night),
  ]);
}

/// "9 episodes of Frieren, lights out at 04:20".
String nightLine(LongestNight night) {
  final LongestNight(:count, :title, :ofTitle, :until) = night;
  final what = title == null
      ? trn(count, '{n} episode', '{n} episodes')
      : ofTitle == count
      ? trn(count, '{n} episode of {name}', '{n} episodes of {name}', {
          'name': title.name,
        })
      : title.film
      ? tr('{n} films and episodes, {name} among them', {
          'n': count,
          'name': title.name,
        })
      : tr('{n} in a row, {part} of them {name}', {
          'n': count,
          'part': ofTitle,
          'name': title.name,
        });
  final values = {'what': what, 'time': clockTime(until)};
  final late = until.hour >= 21 || until.hour < 6;
  return late
      ? tr('{what}, lights out at {time}', values)
      : tr('{what}, the last one at {time}', values);
}

/// What took the most time.
class YearMost extends StatelessWidget {
  const YearMost(this.book, {super.key});
  final YearBook book;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    final width = wide ? 48.0 : 72.0;
    return _Words(heading: tr('What took the most time'), [
      for (final (i, (:title, :count, :minutes)) in book.most.indexed)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : KageSpace.s4),
          child: Row(
            children: [
              _Cover(title, width: width),
              SizedBox(width: wide ? 20 : 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.name,
                      maxLines: wide ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: roleStyle(
                        context,
                        TextRole.body,
                        color: fgBright,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      title.film
                          ? _hours(minutes)
                          : '${_episodes(count)}, ${_hours(minutes)}',
                      style: roleStyle(context, TextRole.meta),
                    ),
                    const SizedBox(height: 6),
                    GoldBar(
                      minutes / math.max(1, book.most.first.minutes),
                      height: 4,
                      round: 2,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ]);
  }
}

/// The titles with the best scores.
class YearBest extends StatelessWidget {
  const YearBest(this.book, {super.key});
  final YearBook book;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return _Words(heading: tr('You liked these best'), [
      LayoutBuilder(
        builder: (context, box) {
          const gap = 16.0;
          final width = math.min(
            (box.maxWidth - gap * 2) / 3,
            wide ? 124.0 : double.infinity,
          );
          return Wrap(
            spacing: wide ? (box.maxWidth - width * 3) / 2 - .01 : gap - .01,
            runSpacing: KageSpace.s4,
            children: [
              for (final (:title, :score) in book.best)
                Semantics(
                  label: tr('{name}, {score} out of 10', {
                    'name': title.name,
                    'score': _score(score),
                  }),
                  child: ExcludeSemantics(
                    child: SizedBox(
                      width: width,
                      child: Column(
                        children: [
                          _Cover(title, width: width),
                          const SizedBox(height: 8),
                          Text(
                            _score(score),
                            style: _gold.copyWith(fontSize: wide ? 28 : 24),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ]);
  }
}

String _score(double score) => score == score.roundToDouble()
    ? '${score.round()}'
    : score.toStringAsFixed(1);

/// Which day of the week was the biggest.
class YearWeek extends StatelessWidget {
  const YearWeek(this.book, {super.key});
  final YearBook book;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    final most = book.week.reduce(math.max);
    final best = book.week.indexOf(most), tall = wide ? 270.0 : 380.0;
    return _Words(
      heading: tr('{weekday} was your day', {'weekday': weekdays[best].$2}),
      [
        SizedBox(height: wide ? 0 : KageSpace.s4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, (kanji, name)) in weekdays.indexed)
              Expanded(
                child: Semantics(
                  label: '$name: ${_hours(book.week[i])}',
                  child: ExcludeSemantics(
                    child: Column(
                      children: [
                        Text(
                          grouped((book.week[i] / 60).round()),
                          style: roleStyle(
                            context,
                            TextRole.meta,
                            color: i == best ? sealGold : muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: wide ? 34 : 24,
                          height: math.max(4, tall * book.week[i] / most),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(KageRadius.xs),
                            child: i == best
                                ? const GoldCloth()
                                : const ColoredBox(color: lineStrong),
                          ),
                        ),
                        const SizedBox(height: 10),
                        KanjiMark(
                          kanji,
                          size: wide ? 34 : 26,
                          color: i == best ? null : muted,
                        ),
                        Text(
                          shortDayName(i + 1),
                          style: roleStyle(context, TextRole.meta),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: KageSpace.s4),
        Text(
          tr('Hours of the year on each day.'),
          textAlign: TextAlign.center,
          style: roleStyle(context, TextRole.meta),
        ),
      ],
    );
  }
}

/// How the year began and ended.
class YearEdges extends StatelessWidget {
  const YearEdges(this.book, {super.key, required this.over});
  final YearBook book;

  /// Whether the year has ended.
  final bool over;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    Widget words(({YearTitle title, DateTime at}) edge) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          dayLabel(edge.at),
          style: roleStyle(
            context,
            TextRole.body,
            color: sealGold,
            weight: FontWeight.w600,
          ),
        ),
        Text(
          edge.title.name,
          maxLines: wide ? 2 : 5,
          overflow: TextOverflow.ellipsis,
          style: roleStyle(
            context,
            TextRole.body,
            color: fgBright,
            weight: FontWeight.w600,
          ),
        ),
      ],
    );
    final edges = [book.first!, book.last!];
    return _Words(
      heading: over ? tr('First and last') : tr('First and latest'),
      [
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final edge in edges)
                SizedBox(
                  width: 220,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Cover(edge.title, width: 220),
                      const SizedBox(height: KageSpace.s3),
                      words(edge),
                    ],
                  ),
                ),
            ],
          )
        else
          for (final (i, edge) in edges.indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : KageSpace.s5),
              child: Row(
                children: [
                  _Cover(edge.title, width: 170),
                  const SizedBox(width: KageSpace.s4),
                  Expanded(child: words(edge)),
                ],
              ),
            ),
      ],
    );
  }
}

/// The page that is made to be shown to others. It is drawn at one size, so
/// that its picture looks the same from every device.
class YearCard extends StatelessWidget {
  const YearCard(this.book, {super.key, required this.name});
  final YearBook book;
  final String name;

  static const size = Size(460, 756);

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: SizedBox.fromSize(
      size: size,
      child: ColoredBox(
        color: bg,
        child: YearLeaf(
          right: null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  MoltenMark(
                    '${book.year}',
                    style: _gold.copyWith(fontSize: 78, letterSpacing: -2),
                  ),
                  const Spacer(),
                  const KanjiMark('年', size: 68, color: shu),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tr('{title} on Otakase', {'title': yearOf(name)}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _text(18, fgBright),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  for (final (count, what) in _counts(book))
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              grouped(count),
                              style: _gold.copyWith(fontSize: 40),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(what, style: _text(16, muted)),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              _Months(book, across: 4, style: _text(15, sealGold)),
            ],
          ),
        ),
      ),
    ),
  );

  static TextStyle _text(double size, Color color) => TextStyle(
    fontFamily: 'Inter',
    fontFamilyFallback: const ['NotoSansJP'],
    fontSize: size,
    height: 1.2,
    fontWeight: FontWeight.w500,
    color: color,
  );
}
