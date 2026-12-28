// The parts of Home the ruler put there, and what they set about all of them.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../data/auth.dart' show openWebPage;
import '../data/blocks.dart';
import '../data/effects.dart';
import '../data/in_season.dart';
import '../data/models.dart';
import '../data/movies.dart' show contentModeOf;
import '../data/search.dart';
import '../data/search_doors.dart' show Surprise;
import '../data/search_filters.dart';
import '../data/watch_stats.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import '../services.dart';
import '../words/dates.dart';
import '../words/words.dart';
import 'block_cards.dart';
import 'components.dart';
import 'page_groups.dart' show openSchedule;
import 'downloads_page.dart' show openDownloads;
import 'effects.dart';
import 'evening_page.dart' show openEvening;
import 'gold.dart';
import 'list_shelf.dart' show ShelfTitle;
import 'movies_pages.dart' show titleCardsOf;
import 'slow_ticker.dart';
import 'surprise_pick.dart';
import 'your_year.dart' show openYourYear;

/// What stands around a part of Home: its own colours, a ground, its place
/// and how it comes in. Without any of that it is only the part.
class BlockFrame extends StatelessWidget {
  const BlockFrame(this.block, {super.key, required this.children});
  final Block block;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    Widget child = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    if (!block.sets(frameSettings)) return child;
    final gold = block.color('gold'), sheet = block.color('sheet');
    final round = BorderRadius.circular(block.number('round'));
    final back = block.choice('back'), pad = block.number('pad');
    final side = back == 'none' ? 0.0 : (AppLayout.tvOf(context) ? 24.0 : 8.0);
    if (pad > 0) {
      child = Padding(
        padding: EdgeInsets.symmetric(vertical: pad, horizontal: pad / 2),
        child: child,
      );
    }
    if (back != 'none') {
      final ground = sheet ?? panel;
      final decoration = switch (back) {
        'glass' => BoxDecoration(
          color: ground.withValues(alpha: .55),
          border: Border.all(color: fgBright.withValues(alpha: .14)),
          borderRadius: round,
        ),
        'fade' => BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              (block.color('accent') ?? context.accent).withValues(alpha: .5),
              ground,
            ],
          ),
          borderRadius: round,
        ),
        _ => BoxDecoration(
          color: ground,
          border: Border.all(color: back == 'edge' ? gold ?? sealGold : line),
          borderRadius: round,
        ),
      };
      child = Container(
        clipBehavior: Clip.antiAlias,
        decoration: decoration,
        padding: const EdgeInsets.only(bottom: 14),
        child: child,
      );
      if (back == 'edge') {
        child = GoldFrame(corners: round, child: child);
      }
    }
    if (block.number('turn') case final turn when turn != 0) {
      child = Transform.rotate(angle: turn * math.pi / 180, child: child);
    }
    if (block.number('see') case final see when see < 1) {
      child = Opacity(opacity: see, child: child);
    }
    child = Padding(
      padding: EdgeInsets.fromLTRB(
        side,
        block.number('above') + (back == 'none' ? 0 : 14),
        side,
        block.number('below'),
      ),
      child: child,
    );
    final comes = block.choice('comes');
    if (comes != 'still' && !MediaQuery.disableAnimationsOf(context)) {
      child = _ComesIn(comes, key: ValueKey(comes), child: child);
    }
    return Inks(
      accent: block.color('accent'),
      words: block.color('words'),
      quiet: block.color('quiet'),
      gold: gold,
      sheet: sheet,
      child: child,
    );
  }
}

/// Lets [child] in once, as it first comes on screen.
class _ComesIn extends StatelessWidget {
  const _ComesIn(this.how, {super.key, required this.child});
  final String how;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(begin: 0.0, end: 1.0),
    duration: KageMotion.arrive,
    curve: KageMotion.enter,
    child: child,
    builder: (context, t, child) => Opacity(
      opacity: t,
      child: switch (how) {
        _ when t == 1 => child,
        'rise' => Transform.translate(
          offset: Offset(0, 60 * (1 - t)),
          child: child,
        ),
        'grow' => Transform.scale(scale: .7 + .3 * t, child: child),
        'flip' => Transform(
          alignment: Alignment.topCenter,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .0012)
            ..rotateX((t - 1) * math.pi / 2),
          child: child,
        ),
        _ => child,
      },
    ),
  );
}

/// What a part of Home needs from the app around it.
class BlockHands {
  const BlockHands({
    required this.services,
    required this.isTV,
    required this.onOpen,
    required this.onSearch,
  });
  final AppServices services;
  final bool isTV;
  final ValueChanged<Anime> onOpen;
  final VoidCallback onSearch;

  Anime card(SearchHit hit) =>
      hit.anime ?? titleCardsOf(services).card(hit.title!);

  /// Goes to one of [places].
  void go(BuildContext context, String place, [Block? block]) {
    switch (place) {
      case 'search':
        onSearch();
      case 'downloads':
        unawaited(openDownloads(context, services, isTV));
      case 'season':
        unawaited(openSchedule(context, services, isTV, season: true));
      case 'evening':
        unawaited(openEvening(context, services, isTV));
      case 'year':
        unawaited(openYourYear(context, services, isTV));
      case 'surprise':
        unawaited(_surprise(context));
      case 'show':
        if (block?.shows('shows').firstOrNull case final hit?) {
          onOpen(card(hit));
        }
      case 'link':
        final link = Uri.tryParse(block?.text('link').trim() ?? '');
        if (link != null && link.scheme == 'https' && link.host.isNotEmpty) {
          unawaited(openWebPage(link));
        }
    }
  }

  Future<void> _surprise(BuildContext context) async {
    final mode = contentModeOf(services.store);
    final hit = await showSurprise(
      context,
      picks: Surprise([
        for (final category in ([
          ...categoriesFor(mode, adult: false),
        ]..shuffle()).take(3))
          search(Surprise.liked(SearchFilters(categories: {category.name}))),
      ]),
      isTV: isTV,
      mode: mode,
    );
    if (hit != null) onOpen(card(hit));
  }

  Search search(SearchFilters filters) => Search(
    catalog: services.catalog,
    trakt: services.trakt,
    mode: contentModeOf(services.store),
    adult: false,
    filters: filters,
  );
}

/// One part of Home that the app does not have by itself.
class HomeBlock extends StatelessWidget {
  const HomeBlock(this.block, {super.key, required this.hands});
  final Block block;
  final BlockHands hands;

  @override
  Widget build(BuildContext context) {
    final wide = isDesktop || hands.isTV;
    Widget placed(Widget child) => Padding(
      padding: EdgeInsets.fromLTRB(
        wide ? desktopSide : 20,
        20,
        wide ? desktopSide : 20,
        wide ? 12 : 0,
      ),
      child: child,
    );
    return switch (block.kind) {
      'shelf' => BlockCards(
        block,
        titles: [
          for (final anime in hands.services.availability.visible([
            for (final hit in block.shows('shows')) hands.card(hit),
          ]))
            ShelfTitle(anime),
        ],
        isTV: hands.isTV,
        onOpen: hands.onOpen,
        title: tr('Picked for you'),
        kanji: '選',
      ),
      'genre' || 'season' || 'today' => _Found(block, hands),
      'countdown' => placed(_Board(block, child: CountDown(block))),
      'note' => placed(_Board(block)),
      'clock' => placed(_Clock(block)),
      'picture' => placed(_Picture(block, hands)),
      'button' => placed(_Button(block, hands)),
      'buttons' => placed(_Buttons(block, hands)),
      'ticker' => Padding(
        padding: const EdgeInsets.only(top: 20),
        child: _Ticker(block),
      ),
      'hello' => placed(_Hello(block, hands)),
      'stats' => placed(_Stats(block, hands)),
      'goal' => placed(_Goal(block, hands)),
      'streak' => placed(_Streak(block, hands)),
      'kanji' => placed(_Huge(block)),
      'words' => placed(_Words(block)),
      'line' => placed(_Line(block)),
      'space' => SizedBox(height: block.number('tall')),
      'scene' => _Scene(block),
      _ => const SizedBox.shrink(),
    };
  }
}

/// A row that asks the catalogs. What it found stays for a while, so coming
/// back to Home asks nothing.
class _Found extends StatefulWidget {
  const _Found(this.block, this.hands);
  final Block block;
  final BlockHands hands;

  @override
  State<_Found> createState() => _FoundState();
}

class _FoundState extends State<_Found> {
  static const _lasts = Duration(minutes: 30);
  static final _kept = <String, (DateTime, List<ShelfTitle>)>{};

  List<ShelfTitle>? found;
  String? asked;

  Season get season {
    final now = Season.at(DateTime.now());
    final step = switch (widget.block.choice('which')) {
      'last' => -1,
      'next' => 1,
      _ => 0,
    };
    final quarter = now.quarter + step;
    return Season(now.year + (quarter < 0 ? -1 : quarter ~/ 4), quarter % 4);
  }

  /// Everything the answer depends on.
  String get question {
    final block = widget.block;
    return [
      block.kind,
      contentModeOf(widget.hands.services.store).name,
      ...switch (block.kind) {
        'genre' => [
          block.several('genre'),
          block.choice('of'),
          block.choice('sort'),
          block.number('years'),
          block.number('least'),
        ],
        'season' => [season.key],
        _ => [DateTime.now().day],
      },
    ].join('|');
  }

  Future<List<ShelfTitle>> ask() async {
    final block = widget.block, hands = widget.hands;
    switch (block.kind) {
      case 'season':
        final page = await hands.services.catalog.search(
          '',
          adult: false,
          filters: SearchFilters(
            season: season.code,
            year: season.year,
            sort: 'POPULAR',
          ),
        );
        return [for (final anime in page.items) ShelfTitle(anime)];
      case 'today':
        final airing = await hands.services.catalog.schedule(
          DateTime.now(),
          adult: false,
        );
        return [
          for (final one in airing)
            ShelfTitle(
              one.anime,
              caption: tr('Episode {n}, {time}', {
                'n': one.episode,
                'time': clockTime(one.at),
              }),
            ),
        ];
      default:
        final years = block.number('years').round();
        final least = block.number('least').round();
        final found = await Future.wait([
          for (final genre in block.several('genre').take(4))
            hands
                .search(
                  SearchFilters(
                    categories: {genre},
                    kind: switch (block.choice('of')) {
                      'anime' => 'ANIME',
                      'film' => 'MOVIE',
                      'series' => 'SERIES',
                      _ => null,
                    },
                    sort: block.choice('sort'),
                    minScore: least == 0 ? null : least,
                  ),
                )
                .next(),
        ]);
        final keys = <String>{};
        return [
          for (final hit in dealt(found))
            if (keys.add(hit.key) &&
                (years == 0 || hit.year > DateTime.now().year - years))
              ShelfTitle(hands.card(hit)),
        ];
    }
  }

  void look() {
    final question = this.question;
    if (question == asked) return;
    asked = question;
    final kept = _kept[question];
    if (kept != null && DateTime.now().difference(kept.$1) < _lasts) {
      found = kept.$2;
      return;
    }
    unawaited(
      ask()
          .then((titles) {
            _kept[question] = (DateTime.now(), titles);
            if (mounted && asked == question) setState(() => found = titles);
          })
          .catchError((Object caught) {
            logCaught('home_blocks', caught);
            // Home comes by again once a minute.
            if (mounted && asked == question) asked = null;
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    look();
    final titles = found;
    if (titles == null) return const SizedBox.shrink();
    final shown = widget.hands.services.availability.visible([
      for (final title in titles) title.anime,
    ]).toSet();
    final (title, kanji) = switch (widget.block.kind) {
      'season' => (season.name, '季'),
      'today' => (tr('Airing today'), '放'),
      _ => (
        [for (final genre in widget.block.several('genre')) tr(genre)]
            .join(', '),
        searchCategories
                .where(
                  (category) =>
                      widget.block.several('genre').contains(category.name),
                )
                .firstOrNull
                ?.kanji ??
            '',
      ),
    };
    return BlockCards(
      widget.block,
      titles: [
        for (final title in titles)
          if (shown.contains(title.anime)) title,
      ],
      isTV: widget.hands.isTV,
      onOpen: widget.hands.onOpen,
      title: title,
      kanji: kanji,
    );
  }
}

TextStyle _big(BuildContext context, double size, Color color) => uiStyle(
  context,
  size: size,
  weight: FontWeight.w700,
  color: color,
  height: 1.15,
).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

/// Words on a board, on paper or on nothing, with something under them.
class _Board extends StatelessWidget {
  const _Board(this.block, {this.child});
  final Block block;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context),
        paper = block.choice('look') == 'paper';
    final gilt = block.on('gilt'), kanji = block.text('kanji');
    final color = gilt ? context.ink(sealGold) : context.accentText;
    final ink = paper ? bgDeep : context.ink(fgBright);
    final title = block.text('title');
    final say = block.kind == 'note' ? block.text('say') : '';
    final size = block.kind == 'note' ? block.number('big') : 16.0;
    final words = Row(
      children: [
        if (kanji.isNotEmpty) ...[
          ExcludeSemantics(
            child: gilt
                ? MoltenMark.kanji(kanji, size: wide ? 56 : 46)
                : KanjiMark(
                    kanji,
                    size: wide ? 56 : 46,
                    color: paper ? context.accentDeep : color,
                  ),
          ),
          SizedBox(width: wide ? 20 : 14),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title.isNotEmpty)
                Text(
                  title,
                  style: uiStyle(
                    context,
                    size: math.max(wide ? 22 : 18, size * 1.1),
                    weight: FontWeight.w700,
                    color: ink,
                  ).copyWith(color: ink),
                ),
              if (say.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: title.isEmpty ? 0 : 4),
                  child: Text(
                    say,
                    style: uiStyle(
                      context,
                      size: size,
                    ).copyWith(color: paper ? ink : null),
                  ),
                ),
              ?child,
            ],
          ),
        ),
      ],
    );
    if (block.choice('look') == 'words') return MergeSemantics(child: words);
    return MergeSemantics(
      child: Container(
        decoration: BoxDecoration(
          color: paper
              ? fgBright
              : Color.alphaBlend(
                  color.withValues(alpha: .07),
                  context.ink(panel),
                ),
          border: Border.all(color: color.withValues(alpha: .55)),
          borderRadius: BorderRadius.circular(
            paper ? KageRadius.xs : KageRadius.panel,
          ),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: wide ? 24 : 16,
          vertical: wide ? 18 : 14,
        ),
        child: words,
      ),
    );
  }
}

String _two(int n) => '$n'.padLeft(2, '0');

/// Builds again as the clock moves on by [step], while it can be seen.
class _Ticking extends StatefulWidget {
  const _Ticking({required this.step, required this.builder});

  /// The time until the next build, or null to stop.
  final Duration? Function() step;
  final WidgetBuilder builder;

  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  Timer? next;
  bool shown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    shown = TickerMode.valuesOf(context).enabled;
    wait();
  }

  @override
  void didUpdateWidget(_Ticking old) {
    super.didUpdateWidget(old);
    wait();
  }

  void wait() {
    next?.cancel();
    final step = shown ? widget.step() : null;
    if (step == null) return;
    next = Timer(step, () => setState(wait));
  }

  @override
  void dispose() {
    next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// How long it still is, and then the words for when it is there.
class CountDown extends StatelessWidget {
  const CountDown(this.block, {super.key});
  final Block block;

  Duration get left => Duration(
    milliseconds: block.moment('to') - DateTime.now().millisecondsSinceEpoch,
  );

  @override
  Widget build(BuildContext context) => _Ticking(
    step: () {
      final left = this.left;
      if (left.isNegative) return null;
      // Seconds only show in the last hour.
      final step = left.inHours > 0 ? 60000 : 1000;
      return Duration(milliseconds: left.inMilliseconds % step + 20);
    },
    builder: (context) {
      final left = this.left, look = block.choice('look');
      final wide = AppLayout.tvOf(context), big = block.number('big');
      final color = block.on('gilt')
          ? context.ink(sealGold)
          : context.accentText;
      if (left.isNegative) {
        final done = block.text('done');
        return Text(
          done.isEmpty ? tr('It is here') : done,
          style: roleStyle(context, TextRole.body),
        );
      }
      final minutes = left.inMinutes % 60;
      final parts = [
        if (left.inDays > 0) (left.inDays, tr('days')),
        if (left.inHours > 0) (left.inHours % 24, tr('hours')),
        (minutes, tr('min')),
        if (left.inHours == 0) (left.inSeconds % 60, tr('s')),
      ];
      if (look == 'boxes') {
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (n, name) in parts)
                _NumberBox(_two(n), name, color: color, scale: big),
            ],
          ),
        );
      }
      if (look == 'ring') {
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _Ring(
            // A day goes once around, and the last hour too.
            left.inHours > 0
                ? 1 - (left.inMinutes % 1440) / 1440
                : 1 - left.inSeconds / 3600,
            color: color,
            size: 112 * big,
            number: '${parts.first.$1}',
            name: parts.first.$2,
          ),
        );
      }
      return Text(
        left.inHours == 0
            ? '${_two(minutes)}:${_two(left.inSeconds % 60)}'
            : left.inDays == 0
            ? tr('{hours} h {minutes} min', {
                'hours': left.inHours,
                'minutes': _two(minutes),
              })
            : tr('{days} d {hours} h {minutes} min', {
                'days': left.inDays,
                'hours': left.inHours % 24,
                'minutes': _two(minutes),
              }),
        style: _big(context, (wide ? 40 : 32) * big, color),
      );
    },
  );
}

class _NumberBox extends StatelessWidget {
  const _NumberBox(
    this.number,
    this.name, {
    required this.color,
    this.scale = 1,
  });
  final String number, name;
  final Color color;
  final double scale;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      constraints: BoxConstraints(minWidth: 68 * scale),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bgDeep.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(KageRadius.sm),
      ),
      child: Column(
        children: [
          Text(number, style: _big(context, 30 * scale, color)),
          Text(name, style: uiStyle(context, size: 15, color: muted)),
        ],
      ),
    ),
  );
}

class _Ring extends StatelessWidget {
  const _Ring(
    this.part, {
    required this.color,
    required this.size,
    required this.number,
    required this.name,
  });
  final double part, size;
  final Color color;
  final String number, name;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(part.clamp(0, 1), color, line),
        child: Center(
          child: FittedBox(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(number, style: _big(context, size * .3, color)),
                Text(name, style: uiStyle(context, size: 15, color: muted)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.part, this.color, this.rest);
  final double part;
  final Color color, rest;

  @override
  void paint(Canvas canvas, Size size) {
    final wide = size.width * .07;
    final box = (Offset.zero & size).deflate(wide / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wide
      ..strokeCap = StrokeCap.round
      ..color = rest;
    canvas
      ..drawOval(box, paint)
      ..drawArc(
        box,
        -math.pi / 2,
        math.pi * 2 * part,
        false,
        paint..color = color,
      );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.part != part || old.color != color || old.rest != rest;
}

class _Clock extends StatelessWidget {
  const _Clock(this.block);
  final Block block;

  @override
  Widget build(BuildContext context) => _Ticking(
    step: () {
      final now = DateTime.now();
      return Duration(milliseconds: 60000 - now.second * 1000 + 20);
    },
    builder: (context) {
      final now = DateTime.now(), size = block.number('big');
      final color = context.ink(fgBright);
      return Column(
        children: [
          switch (block.choice('look')) {
            'hands' => Semantics(
              label: clockTime(now),
              child: CustomPaint(
                size: Size.square(size * 2.4),
                painter: _Hands(
                  now.hour * 60 + now.minute,
                  color,
                  context.accent,
                  context.ink(panel),
                ),
              ),
            ),
            'kanji' => Semantics(
              label: clockTime(now),
              excludeSemantics: true,
              child: FittedBox(
                child: KanjiMark(
                  '${_kanjiOf(now.hour)}時${_kanjiOf(now.minute)}分',
                  size: size,
                  color: color,
                ),
              ),
            ),
            _ => FittedBox(
              child: Text(clockTime(now), style: _big(context, size, color)),
            ),
          },
          if (block.on('date'))
            Text(
              '${dayName(now.weekday)}, ${dayAndMonth(now)}',
              style: uiStyle(context, color: muted),
            ),
        ],
      );
    },
  );

  static String _kanjiOf(int n) => n == 0 ? '〇' : kanjiNumber(n);
}

class _Hands extends CustomPainter {
  const _Hands(this.minutes, this.ink, this.accent, this.face);
  final int minutes;
  final Color ink, accent, face;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero), r = size.width / 2;
    canvas
      ..drawCircle(middle, r, Paint()..color = face)
      ..drawCircle(
        middle,
        r - 1,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    void hand(double turn, double from, double to, double wide, Color color) {
      final way = Offset.fromDirection(turn - math.pi / 2);
      canvas.drawLine(
        middle + way * r * from,
        middle + way * r * to,
        Paint()
          ..color = color
          ..strokeWidth = r * wide
          ..strokeCap = StrokeCap.round,
      );
    }

    for (var i = 0; i < 12; i++) {
      hand(i * math.pi / 6, .84, .9, i % 3 == 0 ? .05 : .025, ink);
    }
    hand(minutes / 720 * math.pi * 2, -.1, .5, .08, ink);
    hand(minutes % 60 / 60 * math.pi * 2, -.14, .76, .05, accent);
  }

  @override
  bool shouldRepaint(_Hands old) =>
      old.minutes != minutes || old.ink != ink || old.accent != accent;
}

class _Picture extends StatelessWidget {
  const _Picture(this.block, this.hands);
  final Block block;
  final BlockHands hands;

  @override
  Widget build(BuildContext context) {
    final hit = block.shows('shows').firstOrNull;
    if (hit == null) return const SizedBox.shrink();
    final words = block.text('say'), tall = block.number('tall');
    return FocusBox(
      isTV: hands.isTV,
      outsideFrame: true,
      radius: KageRadius.panel,
      semanticLabel: words.isEmpty ? hit.names.first : words,
      onPressed: () => hands.onOpen(hands.card(hit)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KageRadius.panel),
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            children: [
              CoverImage(
                hit.art.isEmpty ? hit.poster : hit.art,
                width: box.maxWidth,
                height: tall,
                banner: true,
              ),
              Positioned.fill(
                child: ColoredBox(
                  color: bgDeep.withValues(alpha: block.number('dark')),
                ),
              ),
              if (words.isNotEmpty)
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 14,
                  child: Text(
                    words,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: display.copyWith(
                      fontSize: 28,
                      height: 1.05,
                      color: context.ink(fgBright),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button(this.block, this.hands);
  final Block block;
  final BlockHands hands;

  @override
  Widget build(BuildContext context) {
    final goes = block.choice('goes'), said = block.text('say');
    final words = said.isEmpty ? tr(places[goes]!) : said;
    final kanji = block.text('kanji'), look = block.choice('look');
    final accent = look == 'gold' ? context.ink(sealGold) : context.accent;
    final filled = look != 'line';
    final ink = filled ? readableOn(accent, fgBright, bgDeep, 4.5) : accent;
    return Align(
      child: FocusBox(
        isTV: hands.isTV,
        outsideFrame: true,
        radius: KageRadius.button,
        semanticLabel: words,
        onPressed: () => hands.go(context, goes, block),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          decoration: BoxDecoration(
            color: filled ? accent : null,
            border: filled ? null : Border.all(color: accent, width: 1.5),
            borderRadius: BorderRadius.circular(KageRadius.button),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (kanji.isNotEmpty) ...[
                KanjiMark(kanji, size: 24, color: ink),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Text(
                  words,
                  style: uiStyle(
                    context,
                    weight: FontWeight.w600,
                  ).copyWith(color: ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons(this.block, this.hands);
  final Block block;
  final BlockHands hands;

  static const _kanji = {
    'search': '探',
    'downloads': '蔵',
    'season': '季',
    'evening': '夜',
    'year': '年',
    'surprise': '運',
  };

  @override
  Widget build(BuildContext context) {
    final size = block.number('big'), to = block.several('to');
    return LayoutBuilder(
      builder: (context, box) => Wrap(
        alignment: WrapAlignment.spaceEvenly,
        spacing: 12,
        runSpacing: 14,
        children: [
          for (final place in to)
            SizedBox(
              width: math.max(
                size,
                (box.maxWidth / to.length - 12).clamp(84, 150),
              ),
              child: FocusBox(
                isTV: hands.isTV,
                semanticLabel: tr(places[place]!),
                onPressed: () => hands.go(context, place),
                child: Column(
                  children: [
                    Container(
                      width: size,
                      height: size,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: context.ink(panel),
                        border: Border.all(color: context.accent),
                      ),
                      child: KanjiMark(_kanji[place]!, size: size * .46),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr(places[place]!),
                      textAlign: TextAlign.center,
                      style: uiStyle(context, size: 14, height: 1.2),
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

/// Words that go past, over and over. Without animations they stand.
class _Ticker extends StatefulWidget {
  const _Ticker(this.block);
  final Block block;

  @override
  State<_Ticker> createState() => _TickerState();
}

class _TickerState extends State<_Ticker> with SingleTickerProviderStateMixin {
  late final way = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    turn();
  }

  @override
  void didUpdateWidget(_Ticker old) {
    super.didUpdateWidget(old);
    turn();
  }

  void turn() {
    way.duration = Duration(
      milliseconds: (widget.block.number('secs') * 1000).round(),
    );
    MediaQuery.disableAnimationsOf(context)
        ? way.stop()
        : unawaited(way.repeat());
  }

  @override
  void dispose() {
    way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.block.text('say');
    if (words.isEmpty) return const SizedBox.shrink();
    final style = uiStyle(
      context,
      size: widget.block.number('big'),
      weight: FontWeight.w600,
      color: fgBright,
    );
    return Semantics(
      label: words,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.accent.withValues(alpha: .16),
          border: Border.symmetric(
            horizontal: BorderSide(color: context.accent),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ClipRect(
            child: CustomPaint(
              painter: _Passing(
                way,
                '$words　任　',
                style,
                MediaQuery.textScalerOf(context),
              ),
              child: SizedBox(
                width: double.infinity,
                height: MediaQuery.textScalerOf(context)
                    .scale(style.fontSize! * 1.4),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Passing extends CustomPainter {
  _Passing(this.way, String words, TextStyle style, TextScaler scaler)
    : text = TextPainter(
        text: TextSpan(text: words, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout(),
      super(repaint: way);
  final AnimationController way;
  final TextPainter text;

  @override
  void paint(Canvas canvas, Size size) {
    if (text.width == 0) return;
    for (var x = -way.value * text.width; x < size.width; x += text.width) {
      text.paint(canvas, Offset(x, 0));
    }
  }

  @override
  bool shouldRepaint(_Passing old) => old.text.text != text.text;
}

class _Hello extends StatelessWidget {
  const _Hello(this.block, this.hands);
  final Block block;
  final BlockHands hands;

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour, said = block.text('say');
    final words = said.isNotEmpty
        ? said
        : hour < 5
        ? tr('Still up, {name}?')
        : hour < 12
        ? tr('Good morning, {name}')
        : hour < 18
        ? tr('Good afternoon, {name}')
        : tr('Good evening, {name}');
    final name = hands.services.profiles?.active.name ?? '';
    final more = block.text('more');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name.isEmpty
              ? words.replaceAll(RegExp(',? ?{name}'), '')
              : words.replaceAll('{name}', name),
          style: display.copyWith(
            fontSize: block.number('big'),
            height: 1.1,
            color: context.ink(fgBright),
          ),
        ),
        if (more.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(more, style: uiStyle(context, color: muted)),
        ],
      ],
    );
  }
}

/// A heading over something of the person's own.
class _Own extends StatelessWidget {
  const _Own(this.block, this.title, this.kanji, {required this.child});
  final Block block;
  final String title, kanji;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final said = block.text('title'), mark = block.text('kanji');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionLabel(
          said.isEmpty ? title : said,
          kanji: mark.isEmpty ? kanji : mark,
        ),
        const SizedBox(height: 12),
        child,
      ],
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats(this.block, this.hands);
  final Block block;
  final BlockHands hands;

  @override
  Widget build(BuildContext context) {
    final all = WatchStats.of(hands.services.store)
        .totals(days: block.number('days').round());
    return _Own(
      block,
      tr('Your numbers'),
      '数',
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final one in block.several('show'))
            switch (one) {
              'episodes' => _box(context, all.episodes, tr('Episodes')),
              'hours' => _box(context, all.hours, tr('Hours')),
              'titles' => _box(context, all.titles, tr('Titles')),
              'nights' => _box(context, all.nights, tr('Nights')),
              _ => _box(context, all.streak, tr('Nights in a row')),
            },
        ],
      ),
    );
  }

  static Widget _box(BuildContext context, int n, String name) =>
      _NumberBox('$n', name, color: context.accentText);
}

class _Goal extends StatelessWidget {
  const _Goal(this.block, this.hands);
  final Block block;
  final BlockHands hands;

  @override
  Widget build(BuildContext context) {
    final days = block.number('days').round();
    final goal = block.number('goal').round();
    final done = WatchStats.of(hands.services.store)
        .totals(days: days)
        .episodes;
    final color = done >= goal ? context.ink(sealGold) : context.accentText;
    return _Own(
      block,
      trn(days, 'Episodes today', 'Episodes in {n} days'),
      '的',
      child: block.choice('look') == 'ring'
          ? _Ring(
              done / goal,
              color: color,
              size: 124,
              number: '$done',
              name: tr('of {n}', {'n': goal}),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GoldBar(done / goal, height: 12, round: KageRadius.xs),
                const SizedBox(height: 6),
                Text(
                  '$done / $goal',
                  style: mono.copyWith(fontSize: 16, color: context.ink(muted)),
                ),
              ],
            ),
    );
  }
}

class _Streak extends StatelessWidget {
  const _Streak(this.block, this.hands);
  final Block block;
  final BlockHands hands;

  @override
  Widget build(BuildContext context) {
    final stats = WatchStats.of(hands.services.store);
    final streak = stats.totals().streak;
    final lit = stats.lit(block.number('days').round());
    return _Own(
      block,
      trn(streak, '{n} night in a row', '{n} nights in a row'),
      '連',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (final on in lit)
              Expanded(
                child: Container(
                  height: 22,
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(
                    color: on ? context.ink(sealGold) : line,
                    borderRadius: BorderRadius.circular(KageRadius.xs),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Huge extends StatelessWidget {
  const _Huge(this.block);
  final Block block;

  @override
  Widget build(BuildContext context) {
    final kanji = block.text('kanji'), size = block.number('big');
    final say = block.text('say'), color = context.accent;
    return Column(
      children: [
        ExcludeSemantics(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: switch (block.choice('look')) {
              'gold' => MoltenMark.kanji(kanji, size: size),
              'outline' => Text(
                kanji,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: 'NotoSerifJP',
                  fontFamilyFallback: const ['NotoSansJP'],
                  fontWeight: FontWeight.w900,
                  fontSize: size,
                  height: 1.1,
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = math.max(1.5, size * .014)
                    ..color = context.ink(sealGold),
                ),
              ),
              'faint' => KanjiMark(
                kanji,
                size: size,
                color: context.ink(fgBright).withValues(alpha: .1),
              ),
              _ => KanjiMark(kanji, size: size, color: color),
            },
          ),
        ),
        if (say.isNotEmpty)
          Text(
            say,
            textAlign: TextAlign.center,
            style: uiStyle(context, size: 18, weight: FontWeight.w600),
          ),
      ],
    );
  }
}

class _Words extends StatelessWidget {
  const _Words(this.block);
  final Block block;

  @override
  Widget build(BuildContext context) {
    final size = block.number('big'), color = context.ink(fgBright);
    return Text(
      block.text('say'),
      textAlign: switch (block.choice('sits')) {
        'middle' => TextAlign.center,
        'right' => TextAlign.right,
        _ => TextAlign.left,
      },
      style: switch (block.choice('font')) {
        'plain' => uiStyle(context, size: size, height: 1.2),
        'machine' => mono.copyWith(fontSize: size, height: 1.2, color: color),
        'brush' => TextStyle(
          fontFamily: 'NotoSerifJP',
          fontFamilyFallback: const ['NotoSansJP'],
          fontWeight: FontWeight.w900,
          fontSize: size,
          height: 1.2,
          color: color,
        ),
        _ => display.copyWith(fontSize: size, height: 1.1, color: color),
      },
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.block);
  final Block block;

  @override
  Widget build(BuildContext context) {
    final look = block.choice('look'), thick = block.number('thick');
    return Align(
      child: FractionallySizedBox(
        widthFactor: block.number('wide'),
        child: CustomPaint(
          size: Size.fromHeight(thick + (look == 'wave' ? 18 : 6)),
          painter: _LinePainter(look, thick, switch (look) {
            'brush' => context.ink(sealGold),
            'thin' => context.ink(lineStrong),
            _ => context.accent,
          }),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.look, this.thick, this.color);
  final String look;
  final double thick;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2, w = size.width;
    final paint = Paint()
      ..color = color
      ..strokeWidth = thick
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    switch (look) {
      case 'brush':
        // Heavy where the brush comes down and thin where it leaves.
        canvas.drawPath(
          Path()
            ..moveTo(0, y - thick * .3)
            ..quadraticBezierTo(w * .02, y - thick * .7, w * .1, y - thick * .4)
            ..quadraticBezierTo(w * .6, y - thick * .2, w, y - thick * .05)
            ..quadraticBezierTo(w * .7, y + thick * .3, w * .3, y + thick * .4)
            ..quadraticBezierTo(w * .03, y + thick * .7, 0, y - thick * .3),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              Offset(w, 0),
              [color, sealGlint, color],
              const [0, .3, 1],
            ),
        );
      case 'dots':
        for (var x = thick; x < w; x += thick * 3.5) {
          canvas.drawCircle(Offset(x, y), thick / 2, Paint()..color = color);
        }
      case 'wave':
        final path = Path()..moveTo(0, y);
        for (var x = 0.0; x < w; x += 3) {
          path.lineTo(x, y + math.sin(x * .16) * 7);
        }
        canvas.drawPath(path, paint);
      default:
        canvas.drawLine(Offset(0, y), Offset(w, y), paint);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.look != look || old.thick != thick || old.color != color;
}

class _Scene extends StatelessWidget {
  const _Scene(this.block);
  final Block block;

  @override
  Widget build(BuildContext context) {
    final effect = block.effect('effect');
    return SizedBox(
      height: block.number('tall') + 20,
      child: effect == null ? null : EffectView(effect, burns: true),
    );
  }
}

/// An effect in a box of its own. It rests after a while where it [burns]
/// down, and stands still without animations.
class EffectView extends StatefulWidget {
  const EffectView(this.effect, {super.key, this.burns = false, this.most});
  final Effect effect;
  final bool burns;

  /// More would fill a small picture.
  final int? most;

  @override
  State<EffectView> createState() => _EffectViewState();
}

class _EffectViewState extends State<EffectView>
    with SingleTickerProviderStateMixin {
  late final SlowTicker ticker = SlowTicker(this, (elapsed) {
    seconds.value = 7 + elapsed.inMicroseconds / 1e6;
    if (widget.burns && elapsed > KageMotion.drift) ticker.stop();
  });
  final seconds = ValueNotifier(7.0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      ticker.stop();
    } else if (!ticker.isActive) {
      ticker.start();
    }
  }

  @override
  void dispose() {
    ticker.dispose();
    seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: ClipRect(
        child: CustomPaint(
          size: Size.infinite,
          painter: _EffectPainter(widget.effect, seconds, widget.most),
        ),
      ),
    ),
  );
}

class _EffectPainter extends CustomPainter {
  _EffectPainter(this.effect, this.seconds, this.most)
    : super(repaint: seconds);
  final Effect effect;
  final ValueNotifier<double> seconds;
  final int? most;

  @override
  void paint(Canvas canvas, Size size) => EffectArt.of(effect).paint(
    canvas,
    size,
    seconds.value,
    most: most,
    // Without a finger, one is made up.
    touches: effect.motion != 'touch'
        ? const []
        : [
            for (var i = 0; i < 8; i++)
              if (seconds.value - (8 - i) * .12 case final at)
                (
                  at: Offset(
                    size.width * (.5 + .35 * math.cos(at * 1.7)),
                    size.height * (.5 + .3 * math.sin(at * 2.3)),
                  ),
                  seconds: at,
                  id: (at * 8).floor(),
                ),
          ],
  );

  @override
  bool shouldRepaint(_EffectPainter old) =>
      old.effect != effect || old.most != most;
}
