// Tonight's menu: an evening put together from the lists, over by bedtime.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core.dart' show errorMessage;
import '../data/evening.dart';
import '../data/tv_remote.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import '../host.dart';
import '../services.dart';
import 'components.dart';
import 'evening_dishes.dart';
import 'gold.dart';
import 'movies_pages.dart' show openTitle;
import 'play_on.dart';
import 'profile_books.dart' show BooksHeader;
import 'remote_now_playing.dart';
import 'show_page.dart';

/// The time somebody goes to bed, in minutes past midnight.
const bedtimeKey = 'Bedtime';

/// How often Home offered the menu without it being opened, and the last day
/// it did, as "3 2026-12-31".
const _offersKey = 'EveningOffers';

Future<void> openEvening(
  BuildContext context,
  AppServices services,
  bool isTV,
) => Navigator.push(
  context,
  OtakaseRoute<void>(
    builder: (_) => EveningPage(services: services, isTV: isTV),
  ),
);

/// The bedtime to start from: the usual one while it is some hours away, else
/// three hours from [now].
DateTime firstBedtime(int minutes, DateTime now) {
  final usual = bedtimeAt(minutes, now);
  final away = usual.difference(now);
  if (away >= const Duration(minutes: 45) && away <= const Duration(hours: 7)) {
    return usual;
  }
  return _quarter(now.add(const Duration(hours: 3)));
}

/// [at], up to the next quarter of an hour.
DateTime _quarter(DateTime at) =>
    DateTime(at.year, at.month, at.day, at.hour, (at.minute / 15).ceil() * 15);

/// Whether people go to bed at this hour.
bool _isBedtime(DateTime at) => at.hour >= 19 || at.hour < 6;

class EveningPage extends StatefulWidget {
  const EveningPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;

  @override
  State<EveningPage> createState() => _EveningPageState();
}

class _EveningPageState extends State<EveningPage> {
  AppServices get services => widget.services;
  late DateTime bed = firstBedtime(
    services.store.integer(bedtimeKey),
    eveningClock(),
  );

  /// Null while the lists are looked through.
  List<Dish>? dishes;
  Menu? menu;
  int seed = 0;

  /// The menus turned down so far.
  final refused = <String>{};
  bool serving = false;
  Timer? clock;
  final serveFocus = FocusNode(debugLabel: 'Serve it');

  @override
  void initState() {
    super.initState();
    unawaited(services.store.set(_offersKey, null));
    unawaited(look());
    clock = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted || menu == null) return;
      // Whoever thinks about it for long gets a shorter evening.
      setState(menu!.times(eveningClock()).last.isAfter(bed) ? plan : () {});
    });
  }

  @override
  void dispose() {
    clock?.cancel();
    serveFocus.dispose();
    super.dispose();
  }

  Future<void> look() async {
    final found = await eveningDishes(services);
    if (!mounted) return;
    setState(() {
      dishes = found;
      plan();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && menu != null && widget.isTV) serveFocus.requestFocus();
    });
  }

  void plan() => menu = planMenu(
    dishes ?? const [],
    now: eveningClock(),
    bed: bed,
    seed: seed,
  );

  /// Another menu than those before; when there are no more, it starts over.
  void somethingElse() {
    final now = eveningClock();
    refused.add(menu!.signature);
    for (var i = 1; i <= 60; i++) {
      final other = planMenu(dishes!, now: now, bed: bed, seed: seed + i);
      if (other == null || refused.contains(other.signature)) continue;
      return setState(() {
        seed += i;
        menu = other;
      });
    }
    refused.clear();
    setState(() {
      seed = 0;
      plan();
    });
  }

  DateTime step(int by) => bed.add(Duration(minutes: 15 * by));

  bool canStep(int by) {
    final away = step(by).difference(eveningClock());
    return away > const Duration(minutes: 10) &&
        away <= const Duration(hours: 10);
  }

  void setBed(int by) {
    setState(() {
      bed = step(by);
      refused.clear();
      plan();
    });
    if (_isBedtime(bed)) {
      unawaited(services.store.set(bedtimeKey, bed.hour * 60 + bed.minute));
    }
  }

  Future<void> serve() async {
    if (serving) return;
    setState(() => serving = true);
    final evening = Evening(menu!, began: eveningClock());
    await Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => eveningPlayer(services, evening, widget.isTV),
      ),
    );
    // Somebody left in the middle: the rest of the evening starts from there.
    if (!mounted) return;
    setState(() => serving = false);
    unawaited(look());
  }

  /// The TVs this phone controls.
  List<TVDevice> get tvs => widget.isTV || isDesktop
      ? const []
      : services.remoteLink.value == null
      ? services.tvRemote.paired
      : [services.remoteLink.value!.tv];

  Future<void> serveOnTV() async {
    if (serving) return;
    final messenger = ScaffoldMessenger.of(context);
    var tv = tvs.first;
    if (tvs.length > 1) {
      final target = await pickPlayTarget(
        context,
        services,
        here: false,
        cast: false,
      );
      if (target is! PlayOnTV) return;
      tv = target.tv;
    }
    if (!mounted) return;
    setState(() => serving = true);
    String? problem;
    try {
      final link = services.controlTV(tv);
      await link.ready();
      await link.send('menu', args: menu!.toJson());
    } on StateError catch (e) {
      problem = e.message == 'Unknown control.'
          ? 'Update Otakase on ${tv.name} to serve a menu there.'
          : e.message;
    } catch (e) {
      problem = errorMessage(e);
    }
    if (mounted) setState(() => serving = false);
    if (problem != null) {
      final note = SnackBar(content: Text(problem));
      messenger.showSnackBar(mounted ? placeNote(context, note) : note);
      return;
    }
    if (!mounted) return;
    await Navigator.pushReplacement(
      context,
      OtakaseRoute<void>(
        builder: (_) => RemoteNowPlaying(
          services: services,
          starting: menu!.courses.first.$2.name,
        ),
      ),
    );
  }

  void open(Dish dish) {
    if (dish.title case final title?) {
      unawaited(openTitle(context, services, title, widget.isTV));
      return;
    }
    unawaited(
      Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) => ShowPage(
            services: services,
            anime: dish.anime!,
            isTV: widget.isTV,
          ),
        ),
      ),
    );
  }

  bool get wide => widget.isTV;

  /// "Bedtime", or what it is called in the afternoon.
  String get bedName => _isBedtime(bed) ? 'Bedtime' : 'Until';

  Widget bedStep(int by) => AppButton(
    key: Key(by < 0 ? 'bed-earlier' : 'bed-later'),
    label: by < 0 ? 'Earlier' : 'Later',
    icon: by < 0 ? LucideIcons.minus : LucideIcons.plus,
    iconOnly: true,
    isTV: wide,
    onPressed: canStep(by) && !serving ? () => setBed(by) : null,
  );

  Widget bedTime(double size) => Semantics(
    label: '$bedName ${clockTime(bed)}',
    liveRegion: true,
    excludeSemantics: true,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: MoltenMark(
        clockTime(bed),
        style: display.copyWith(fontSize: size, height: 1),
      ),
    ),
  );

  Widget bedLabel() => ExcludeSemantics(
    child: Text(bedName, style: roleStyle(context, TextRole.meta)),
  );

  String get ending {
    final end = clockTime(menu!.times(eveningClock()).last);
    final screen = Host.tv
        ? 'TV'
        : isDesktop
        ? 'screen'
        : tvs.isEmpty
        ? 'phone'
        : 'TV';
    return 'Ends at $end, then the $screen goes dark.';
  }

  List<Widget> buttons() {
    final remote = tvs.isNotEmpty;
    final off = menu == null || serving;
    return [
      if (remote)
        AppButton(
          key: const Key('serve-on-tv'),
          label: 'Serve it on the TV',
          icon: LucideIcons.cast,
          filled: true,
          onPressed: off ? null : () => unawaited(serveOnTV()),
        ),
      AppButton(
        key: const Key('serve'),
        label: remote ? 'Serve it here' : 'Serve it',
        icon: LucideIcons.play,
        filled: !remote,
        isTV: wide,
        focusNode: serveFocus,
        onPressed: off ? null : () => unawaited(serve()),
      ),
      AppButton(
        key: const Key('something-else'),
        label: 'Something else',
        icon: LucideIcons.rotateCcw,
        variant: ButtonVariant.secondary,
        isTV: wide,
        onPressed: off ? null : somethingElse,
      ),
    ];
  }

  /// In place of the courses while there are none.
  Widget empty() {
    if (dishes == null) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [WorkingLine(label: 'Looking through your lists')],
      );
    }
    return Text(
      dishes!.isEmpty
          ? 'There is nothing to serve yet. Start a show or save a film, '
                'then come back.'
          : 'Nothing fits before ${clockTime(bed)}. A later bedtime helps.',
      style: roleStyle(context, TextRole.body),
    );
  }

  TextStyle get timeStyle =>
      mono.copyWith(fontSize: wide ? 21 : 15, color: sealGold);

  String said(Course course, Dish dish, DateTime at) =>
      '${course.label} at ${clockTime(at)}. ${dish.name}. ${dish.label}';

  Widget words(Dish dish) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        dish.name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: roleStyle(
          context,
          TextRole.body,
          color: fgBright,
          weight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        dish.label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: roleStyle(context, TextRole.meta),
      ),
    ],
  );

  Widget spine(Course course, double width) => Container(
    width: width,
    color: sealPaper,
    alignment: Alignment.topCenter,
    padding: EdgeInsets.only(top: width * .26),
    child: ExcludeSemantics(child: KanjiMark(course.kanji, size: width * .58)),
  );

  /// The courses beside each other, and the bar of the evening under them.
  Widget across(double width, DateTime now) {
    final menu = this.menu!, times = menu.times(now);
    final gap = width < 700 ? 20.0 : 36.0;
    final each = math.min(250.0, (width - 2 * gap) / 3 - 1);
    final spineWidth = each * .22, height = (each - spineWidth) * 1.43;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, (course, dish)) in menu.courses.indexed) ...[
              if (i > 0) SizedBox(width: gap),
              SizedBox(
                width: each,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(clockTime(times[i]), style: timeStyle),
                          const SizedBox(width: KageSpace.s2),
                          Flexible(
                            child: Text(
                              course.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: roleStyle(context, TextRole.meta),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: KageSpace.s3),
                    FrameOutdent(
                      child: FocusBox(
                        key: Key('course-$i'),
                        isTV: true,
                        radius: KageRadius.poster,
                        semanticLabel: said(course, dish, times[i]),
                        onPressed: () => open(dish),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            KageRadius.poster,
                          ),
                          child: SizedBox(
                            height: height,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                spine(course, spineWidth),
                                Expanded(
                                  child: CoverImage(
                                    dish.cover,
                                    width: each - spineWidth,
                                    height: height,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: KageSpace.s4),
                    ExcludeSemantics(child: words(dish)),
                  ],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: KageSpace.s6),
        ExcludeSemantics(
          child: SizedBox(
            width: 3 * each + 2 * gap,
            child: Column(
              children: [
                EveningBar(menu, now: now),
                const SizedBox(height: KageSpace.s2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final word in ['Now', bedName])
                      Text(
                        word,
                        style: mono.copyWith(fontSize: 15, color: muted),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The courses under each other along the evening, on a phone.
  Widget down(DateTime now) {
    final menu = this.menu!, times = menu.times(now);
    // Large text needs the room more than the covers do.
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.2;
    final spineWidth = large ? 30.0 : 40.0, coverWidth = large ? 58.0 : 84.0;
    return Column(
      children: [
        for (final (i, (course, dish)) in menu.courses.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: 48,
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(clockTime(times[i]), style: timeStyle),
                        ),
                        const SizedBox(height: 6),
                        if (i < menu.courses.length - 1)
                          Expanded(
                            child: Container(
                              width: 3,
                              margin: const EdgeInsets.only(bottom: 6),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [sealGold, goldRest],
                                ),
                                borderRadius: BorderRadius.circular(
                                  KageRadius.full,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: KageSpace.s3),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: KageSpace.s3),
                    child: FrameOutdent(
                      child: FocusBox(
                        key: Key('course-$i'),
                        radius: KageRadius.md,
                        semanticLabel: said(course, dish, times[i]),
                        onPressed: () => open(dish),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 122),
                          decoration: BoxDecoration(
                            color: panel,
                            border: Border.all(color: line),
                            borderRadius: BorderRadius.circular(KageRadius.md),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            children: [
                              Positioned(
                                left: 0,
                                top: 0,
                                bottom: 0,
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    spine(course, spineWidth),
                                    LayoutBuilder(
                                      builder: (context, box) => CoverImage(
                                        dish.cover,
                                        width: coverWidth,
                                        height: box.maxHeight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  spineWidth + coverWidth + 14,
                                  14,
                                  12,
                                  14,
                                ),
                                child: words(dish),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget widePage(BoxConstraints box) {
    final now = eveningClock();
    final small = box.maxWidth < 1100;
    final left = small ? 262.0 : 320.0, between = small ? 32.0 : 48.0;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(desktopSide, 12, desktopSide, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PageHeading("Tonight's menu", '献'),
          const SizedBox(height: KageSpace.s5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: left,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bedLabel(),
                    const SizedBox(height: KageSpace.s2),
                    Row(
                      children: [
                        FrameOutdent(child: bedStep(-1)),
                        const SizedBox(width: KageSpace.s2),
                        Flexible(child: bedTime(62)),
                        const SizedBox(width: KageSpace.s2),
                        bedStep(1),
                      ],
                    ),
                    const SizedBox(height: KageSpace.s4),
                    if (menu != null)
                      Text(ending, style: roleStyle(context, TextRole.meta)),
                    const SizedBox(height: KageSpace.s5),
                    SizedBox(
                      width: 250,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final button in buttons())
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: KageSpace.s2,
                              ),
                              child: FrameOutdent(child: button),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: between),
              Expanded(
                child: menu == null
                    ? empty()
                    : across(
                        box.maxWidth - 2 * desktopSide - left - between,
                        now,
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget phonePage() => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PageHeading("Tonight's menu", '献'),
        const SizedBox(height: KageSpace.s5),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bedLabel(),
                  const SizedBox(height: KageSpace.s1),
                  bedTime(50),
                ],
              ),
            ),
            FrameOutdent(child: bedStep(-1)),
            const SizedBox(width: KageSpace.s3),
            FrameOutdent(child: bedStep(1)),
          ],
        ),
        const SizedBox(height: KageSpace.s5),
        if (menu == null) empty() else down(eveningClock()),
        if (menu != null)
          Text(ending, style: roleStyle(context, TextRole.meta)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: bgDeep,
    body: Column(
      children: [
        BooksHeader(isTV: wide, back: true),
        Expanded(
          child: wide
              ? LayoutBuilder(builder: (_, box) => widePage(box))
              : phonePage(),
        ),
        if (!wide)
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, button) in buttons().indexed) ...[
                  if (i > 0) const SizedBox(height: KageSpace.s2),
                  FrameOutdent(child: button),
                ],
              ],
            ),
          ),
      ],
    ),
  );
}

/// The time until bed, with a piece for each course; the first one glows.
class EveningBar extends StatelessWidget {
  const EveningBar(this.menu, {super.key, required this.now});
  final Menu menu;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final free = menu.bed.difference(now).inSeconds - menu.seconds;
    Widget part(int seconds, Widget child) =>
        Expanded(flex: math.max(1, seconds), child: child);
    return SizedBox(
      height: 7,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (_, dish)) in menu.courses.indexed) ...[
            if (i > 0) const SizedBox(width: 4),
            part(
              dish.seconds,
              i == 0
                  ? const GoldBar(1, height: 7, burning: true)
                  : const ColoredBox(color: goldRest),
            ),
          ],
          if (free > 60) ...[
            const SizedBox(width: 4),
            part(free, const ColoredBox(color: line)),
          ],
        ],
      ),
    );
  }
}

/// On Home in the evening: the way to the menu.
class EveningStrip extends StatelessWidget {
  const EveningStrip({super.key, required this.onOpen});
  final VoidCallback onOpen;

  /// So many evenings it is offered without an answer.
  static const _patience = 5;

  static (int, String) _offers(AppServices services) {
    final parts = services.store.text(_offersKey).split(' ');
    return parts.length == 2
        ? (int.tryParse(parts.first) ?? 0, parts.last)
        : (0, '');
  }

  static String _day(DateTime now) => '${now.year}-${now.month}-${now.day}';

  static bool shown(AppServices services) {
    final now = eveningClock();
    if (now.hour < 17 || now.hour >= 23) return false;
    // A new profile has nothing of its own to serve yet.
    if (services.store.history.isEmpty &&
        services.auth.accounts.isEmpty &&
        services.movies.continuing.isEmpty &&
        services.movies.watchlist.isEmpty) {
      return false;
    }
    final bed = bedtimeAt(services.store.integer(bedtimeKey), now);
    if (bed.difference(now) < const Duration(minutes: 45)) return false;
    final (count, day) = _offers(services);
    return count < _patience || day == _day(now);
  }

  /// Counts this evening, once.
  static void offered(AppServices services) {
    final today = _day(eveningClock());
    final (count, day) = _offers(services);
    if (day != today) {
      unawaited(services.store.set(_offersKey, '${count + 1} $today'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    return FrameOutdent(
      child: FocusBox(
        key: const Key('evening-strip'),
        isTV: wide,
        radius: KageRadius.panel,
        onPressed: onOpen,
        child: Container(
          decoration: BoxDecoration(
            color: panel,
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(KageRadius.panel),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 22 : 16,
            vertical: wide ? 14 : 12,
          ),
          child: Row(
            children: [
              KanjiMark('献', size: wide ? 50 : 40),
              SizedBox(width: wide ? 20 : 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Tonight's menu",
                      style: roleStyle(
                        context,
                        TextRole.body,
                        color: fgBright,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'An evening that ends at bedtime',
                      style: roleStyle(context, TextRole.meta),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: KageSpace.s2),
              const Icon(LucideIcons.chevronRight, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
