// A bento: downloads that fill a trip, planned by its length and kept as one
// box.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/account_sync.dart' show SyncPart;
import '../data/app_log.dart';
import '../data/bento.dart';
import '../data/bento_kitchen.dart';
import '../data/evening.dart';
import '../data/models.dart';
import '../data/save.dart' show saveQuality;
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import '../host.dart';
import '../player.dart';
import '../services.dart';
import 'bento_box.dart';
import 'components.dart';
import 'downloads_page.dart' as downloads show fileSize;
import 'downloads_page.dart' show downloadPlay;
import 'evening_dishes.dart';
import 'gold.dart';
import 'home_strip.dart';
import 'movies_pages.dart' show openTitle;
import 'profile_books.dart' show BooksHeader;
import 'show_page.dart';
import '../words/words.dart';

Future<void> openBento(
  BuildContext context,
  AppServices services,
  bool isTV, {
  bool plan = false,
  SentBento? sent,
}) => Navigator.push(
  context,
  OtakaseRoute<void>(
    builder: (_) =>
        BentoPage(services: services, isTV: isTV, plan: plan, sent: sent),
  ),
);

/// What another device of theirs put together for this phone.
SentBento? sentBento(AppServices services) {
  if (isDesktop || Host.tv) return null;
  final sent = SentBento.fromJson(services.store.value(SentBento.key));
  if (sent == null || sent.dishes.isEmpty) return null;
  return DateTime.now().difference(sent.at) < _forTrip ? sent : null;
}

/// A box for a trip is offered on Home for so long.
const _forTrip = Duration(days: 14);

/// The way to the bento, on Home while there is one to go on with, and
/// [always] on Downloads.
class BentoStrip extends StatelessWidget {
  const BentoStrip({
    super.key,
    required this.services,
    required this.isTV,
    this.always = false,
    this.padding = EdgeInsets.zero,
  });
  final AppServices services;
  final bool isTV, always;
  final EdgeInsets padding;

  /// Why it is on Home, in words; null when it is not.
  static String? _reason(BentoKitchen kitchen) {
    final box = kitchen.bento;
    if (box == null || kitchen.left.isEmpty) return null;
    if (kitchen.packing) {
      final here = kitchen.left
          .where((b) => kitchen.stateOf(b) == Packing.ready)
          .length;
      return tr('Packing, {here} of {left} ready', {
        'here': here,
        'left': kitchen.left.length,
      });
    }
    final left = tr('{time} left inside', {
      'time': runningTime(kitchen.secondsLeft),
    });
    if (kitchen.next == null) return null;
    if (kitchen.offline) return tr('No internet. {left}.', {'left': left});
    return box.trip && DateTime.now().difference(box.packed) < _forTrip
        ? left
        : null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.bento,
    builder: (context, _) {
      if (Host.tv) return const SizedBox();
      final kitchen = services.bento, sent = sentBento(services);
      final reason = _reason(kitchen);
      final String title, words;
      if (sent != null) {
        title = sent.from.isEmpty
            ? tr('A bento for this phone')
            : tr('{from} packed a bento', {'from': sent.from});
        words = tr('{time} for a trip of {hours} h', {
          'time': runningTime(sent.seconds),
          'hours': sent.hours,
        });
      } else if (reason != null) {
        title = tr('Your bento');
        words = reason;
      } else if (!always) {
        return const SizedBox();
      } else if (kitchen.bento != null) {
        title = tr('Your bento');
        words = kitchen.left.isEmpty
            ? tr('All of it is seen')
            : tr('{time} left inside', {
                'time': runningTime(kitchen.secondsLeft),
              });
      } else {
        title = tr('Pack a bento');
        words = tr('Downloads that fill a trip');
      }
      return Padding(
        padding: padding,
        child: HomeStrip(
          key: const Key('bento-strip'),
          mark: (wide) => KanjiMark('弁', size: wide ? 50 : 40),
          title: title,
          words: words,
          onOpen: () =>
              unawaited(openBento(context, services, isTV, sent: sent)),
        ),
      );
    },
  );
}

/// The longest trip there is a box for, in hours.
const longestTrip = 18;

/// "38 GB", without a nought behind the point, and never over two lines.
String fileSize(int bytes) => downloads
    .fileSize(bytes)
    .replaceFirst('.0 ', ' ')
    .replaceFirst(' ', '\u00a0');

/// A free compartment is worth showing from here on, in seconds.
const _worthShowing = 5 * 60;

class BentoPage extends StatefulWidget {
  const BentoPage({
    super.key,
    required this.services,
    required this.isTV,
    this.plan = false,
    this.sent,
  });
  final AppServices services;
  final bool isTV;

  /// Another box is wanted while there is one.
  final bool plan;

  /// What another device put together, to pack here.
  final SentBento? sent;

  @override
  State<BentoPage> createState() => _BentoPageState();
}

class _BentoPageState extends State<BentoPage> {
  AppServices get services => widget.services;
  BentoKitchen get kitchen => services.bento;
  bool get wide => widget.isTV;

  late bool planning =
      widget.plan || widget.sent != null || kitchen.bento == null;

  /// Null while the lists are looked through.
  List<Dish>? dishes;
  List<Bite> bites = const [];
  int hours = 4, seed = 0;

  /// The boxes and the shows turned down so far.
  final refused = <String>{}, turnedDown = <String>{};

  /// Shows whose page was asked for the stills of their episodes.
  final detailed = <String>{};
  int? free;
  bool busy = false, sending = false, sent = false;

  int get seconds => hours * 3600;
  int get filled => bites.fold(0, (sum, b) => sum + b.seconds);

  @override
  void initState() {
    super.initState();
    unawaited(kitchen.look());
    if (planning) unawaited(look());
  }

  Future<void> look() async {
    final wanted = widget.sent;
    final (found, there, space) = await (
      eveningDishes(services),
      wanted == null
          ? Future.value(const <Dish>[])
          : dishesFrom(services, wanted.dishes),
      services.downloads.freeSpace(),
    ).wait;
    if (!mounted) return;
    setState(() {
      dishes = found;
      free = space;
      if (there.isEmpty) return plan();
      hours = wanted!.hours.clamp(1, longestTrip);
      bites = [
        for (final dish in there)
          for (final serving in dish.servings) Bite.of(dish, serving),
      ];
    });
    unawaited(findStills());
  }

  void plan() {
    bites = packBento(dishes ?? const [], seconds: seconds, seed: seed);
    sent = false;
  }

  /// The lists know a show's banner only; its own page has the stills.
  Future<void> findStills() async {
    final shows = {
      for (final b in bites)
        if (b.anime case final a? when !b.film && detailed.add(a.key)) a.key: a,
    };
    await Future.wait([
      for (final a in shows.values)
        () async {
          try {
            final full = await services.catalog.detail(
              a,
              adult: services.store.adultAllowed,
            );
            if (!mounted) return;
            setState(() {
              dishes = [
                for (final d in dishes ?? const <Dish>[])
                  if (d.key == a.key)
                    Dish(anime: full, servings: d.servings, rest: d.rest)
                  else
                    d,
              ];
              bites = [
                for (final b in bites) b.show == a.key ? b.withAnime(full) : b,
              ];
            });
          } catch (caught) {
            logCaught('bento', caught);
          }
        }(),
    ]);
  }

  void setHours(int by) {
    setState(() {
      hours += by;
      refused.clear();
      plan();
    });
    unawaited(findStills());
  }

  String get signature => bites.map((b) => b.id).join('|');

  /// Another box than those before; when there are no more, it starts over.
  void somethingElse() {
    refused.add(signature);
    setState(() {
      for (var i = 1; i <= 60; i++) {
        seed++;
        plan();
        if (bites.isNotEmpty && !refused.contains(signature)) return;
      }
      refused.clear();
      seed = 0;
      plan();
    });
    unawaited(findStills());
  }

  void note(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(placeNote(context, SnackBar(content: Text(text))));
  }

  Future<bool> sure(String title, String text, String no, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(c, false),
              child: Text(no),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  // ---- Planning ---------------------------------------------------------

  int get bytes => bentoBytes(
    bites,
    quality: saveQuality(services),
    saved: [
      for (final d in services.downloads.items)
        if (d.done && d.bytes > 0)
          if (_length(d.meta) case final length when length > 0)
            (d.bytes, length),
    ],
  );

  static int _length(Json meta) => switch (meta) {
    {'anime': final Map a} => number(a['duration']) * 60,
    {'runtime': final Object minutes} => number(minutes) * 60,
    _ => 0,
  };

  /// What the box before takes, which goes when this one is packed.
  int get oldBytes => services.downloads.items
      .where((d) => d.packed)
      .fold(0, (sum, d) => sum + d.bytes);

  bool get fits => free == null || bytes <= free! + oldBytes;

  Future<void> pack() async {
    if (busy) return;
    setState(() => busy = true);
    final old = kitchen.left.where((b) => !bites.any((n) => n.id == b.id));
    var go =
        old.isEmpty ||
        await sure(
          tr('Pack this one instead?'),
          trn(
            old.length,
            '{n} thing you have not seen in your old bento will be thrown out.',
            '{n} things you have not seen in your old bento will be thrown '
                'out.',
          ),
          tr('Keep the old one'),
          tr('Pack it'),
        );
    if (go && mounted && await services.core.metered()) {
      go =
          mounted &&
          await sure(
            tr('Pack on mobile data?'),
            tr('It takes about {size}.', {'size': fileSize(bytes)}),
            tr('Not now'),
            tr('Pack it'),
          );
    }
    if (!mounted) return;
    if (!go) return setState(() => busy = false);
    unawaited(kitchen.pack(Bento(bites, hours: hours, packed: DateTime.now())));
    if (widget.sent != null) unawaited(services.store.set(SentBento.key, null));
    if (widget.plan) return Navigator.pop(context);
    setState(() => planning = busy = false);
  }

  /// Whether another device of theirs would hear of a box.
  bool get canSend =>
      isDesktop &&
      (services.profiles?.accounts?.activeRun?.sync.switches.on(
            SyncPart.settings,
          ) ??
          false);

  Future<void> send() async {
    final from = services.profiles!.accounts!.manager.device.name;
    setState(() => sending = true);
    await services.store.set(
      SentBento.key,
      SentBento.of(
        bites,
        from: from,
        at: DateTime.now(),
        hours: hours,
      ).toJson(),
    );
    if (!mounted) return;
    setState(() {
      sending = false;
      sent = true;
    });
    note(tr('Sent. Open Otakase on your phone to pack it there.'));
  }

  Future<void> change(BuildContext at, Bite bite) async {
    final other = tr('Something else instead'),
        out = tr('Leave it out'),
        about = tr('About it');
    final picked = await chooseValue(at, bite.name, [other, out, about]);
    if (!mounted) return;
    switch (picked) {
      case _ when picked == other:
        turnedDown.add(bite.show);
        var next = exchange(
          bites,
          bite,
          dishes!,
          seconds: seconds,
          turnedDown: turnedDown,
        );
        if (next == null) {
          turnedDown
            ..clear()
            ..add(bite.show);
          next = exchange(bites, bite, dishes!, seconds: seconds);
        }
        if (next == null) return note(tr('Nothing else from your lists fits.'));
        setState(() {
          bites = next!;
          sent = false;
        });
        unawaited(findStills());
      case _ when picked == out:
        setState(() {
          bites = leaveOut(bites, bite);
          sent = false;
        });
      case _ when picked == about:
        open(bite);
    }
  }

  Future<void> addOne(BuildContext at, List<Bite> more) async {
    final names = {
      for (final b in more.take(12))
        '${b.name}${b.film ? '' : ', ${b.label}'}, ${runningTime(b.seconds)}':
            b,
    };
    final picked = names[await chooseValue(at, tr('Add one'), [...names.keys])];
    if (picked == null || !mounted) return;
    setState(() {
      bites = addTo(bites, picked);
      sent = false;
    });
    unawaited(findStills());
  }

  void open(Bite bite) {
    if (bite.title case final title?) {
      unawaited(openTitle(context, services, title, wide));
      return;
    }
    unawaited(
      Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) =>
              ShowPage(services: services, anime: bite.anime!, isTV: wide),
        ),
      ),
    );
  }

  Widget step(int by) => AppButton(
    key: Key(by < 0 ? 'trip-shorter' : 'trip-longer'),
    label: by < 0 ? tr('Shorter') : tr('Longer'),
    icon: by < 0 ? LucideIcons.minus : LucideIcons.plus,
    iconOnly: true,
    isTV: wide,
    onPressed: busy || hours + by < 1 || hours + by > longestTrip
        ? null
        : () => setHours(by),
  );

  Widget tripTime(double size) => Semantics(
    label: trn(hours, 'The trip takes {n} hour', 'The trip takes {n} hours'),
    liveRegion: true,
    excludeSemantics: true,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: MoltenMark(
        tr('{hours} h', {'hours': hours}),
        style: display.copyWith(fontSize: size, height: 1),
      ),
    ),
  );

  Widget question() => Text(
    tr('How long is the trip?'),
    style: roleStyle(context, TextRole.meta),
  );

  Widget amount() {
    if (bites.isEmpty) return const SizedBox();
    final style = roleStyle(context, TextRole.meta);
    if (!fits) {
      return Text(
        tr(
          'This takes about {size}, and only {free} is free. A shorter trip needs less.',
          {'size': fileSize(bytes), 'free': fileSize(free!)},
        ),
        style: style.copyWith(color: warn),
      );
    }
    final facts = {'time': runningTime(filled), 'size': fileSize(bytes)};
    return Text(
      free == null
          ? tr('{time}, about {size}', facts)
          : tr('{time}, about {size} of {free} free', {
              ...facts,
              'free': fileSize(free!),
            }),
      style: style,
    );
  }

  Widget plannedBox() {
    final left = seconds - filled;
    final more = extras(bites, dishes!, left);
    return BentoBox(
      key: const Key('bento-box'),
      bites: bites,
      wide: wide,
      tile: (bite, size) => Builder(
        builder: (at) => BiteTile(
          bite,
          key: Key('bite-${bite.id}'),
          size: size,
          wide: wide,
          onPressed: busy ? null : () => unawaited(change(at, bite)),
        ),
      ),
      free: left < _worthShowing
          ? null
          : (size) => Builder(
              builder: (at) => FreeTile(
                key: const Key('free-time'),
                size: size,
                wide: wide,
                words: size.width < 150
                    ? runningTime(left)
                    : more.isEmpty
                    ? tr('{time} free', {'time': runningTime(left)})
                    : tr('{time} free, add one', {'time': runningTime(left)}),
                onPressed: more.isEmpty || busy
                    ? null
                    : () => unawaited(addOne(at, more)),
              ),
            ),
    );
  }

  /// In place of the box while there is none.
  Widget empty() {
    final text = kitchen.offline
        ? tr('No internet. Packing needs Wi-Fi or mobile data.')
        : dishes!.isEmpty
        ? tr(
            'There is nothing to pack yet. Start a show or save a film, then '
            'come back.',
          )
        : tr(
            'Nothing from your lists fits in {hours} h. A longer trip helps.',
            {'hours': hours},
          );
    return Text(text, style: roleStyle(context, TextRole.body));
  }

  Widget planned() => dishes == null
      ? WorkingLine(label: tr('Looking through your lists'))
      : bites.isEmpty || kitchen.offline
      ? empty()
      : plannedBox();

  List<Widget> planButtons() {
    final off = bites.isEmpty || busy || kitchen.offline;
    return [
      AppButton(
        key: const Key('pack'),
        label: tr('Pack it'),
        icon: LucideIcons.download,
        filled: true,
        isTV: wide,
        onPressed: off || !fits ? null : () => unawaited(pack()),
      ),
      if (canSend)
        AppButton(
          key: const Key('send-bento'),
          label: sent ? tr('Sent to your phone') : tr('Send to my phone'),
          icon: LucideIcons.smartphone,
          isTV: wide,
          onPressed: off || sent || sending ? null : () => unawaited(send()),
        ),
      AppButton(
        key: const Key('something-else'),
        label: tr('Something else'),
        icon: LucideIcons.rotateCcw,
        isTV: wide,
        onPressed: off ? null : somethingElse,
      ),
    ];
  }

  // ---- The box that is packed -------------------------------------------

  Future<void> play(Bite bite) async {
    final file = kitchen.saved(bite);
    if (file == null || !file.done) return;
    await Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => PlayerPage.title(
          services: services,
          isTV: wide,
          request: downloadPlay(services, file),
        ),
      ),
    );
    if (mounted) unawaited(kitchen.look());
  }

  Future<void> tapped(BuildContext at, Bite bite) async {
    final state = kitchen.stateOf(bite);
    if (kitchen.saved(bite)?.done ?? false) return play(bite);
    if (state == Packing.eaten) return open(bite);
    final again = tr('Try again'),
        other = tr('Something else instead'),
        out = tr('Leave it out'),
        about = tr('About it');
    final failed = state == Packing.failed;
    final picked = await chooseValue(at, bite.name, [
      if (!kitchen.offline) ...[if (failed) again, other],
      out,
      about,
    ], note: failed ? kitchen.problem(bite) : null);
    if (!mounted) return;
    switch (picked) {
      case _ when picked == again:
        kitchen.retry(bite);
      case _ when picked == other:
        final box = kitchen.bento!;
        turnedDown.add(bite.show);
        final found = dishes ??= await eveningDishes(services);
        final next = exchange(
          [bite],
          bite,
          found,
          seconds: math.max(
            bite.length,
            box.hours * 3600 - box.seconds + bite.length,
          ),
          turnedDown: {...turnedDown, for (final b in box.bites) b.show},
        );
        if (next == null) return note(tr('Nothing else from your lists fits.'));
        await kitchen.swap(bite, next);
      case _ when picked == out:
        await kitchen.swap(bite, const []);
      case _ when picked == about:
        open(bite);
    }
  }

  Future<void> throwOut() async {
    final yes = await sure(
      tr('Throw it out?'),
      tr('Everything in this bento is deleted from the device.'),
      tr('Keep it'),
      tr('Throw it out'),
    );
    if (!yes || !mounted) return;
    unawaited(kitchen.clear());
    Navigator.pop(context);
  }

  Widget packedBox() {
    final box = kitchen.bento!, next = kitchen.next;
    return BentoBox(
      key: const Key('bento-box'),
      bites: box.bites,
      wide: wide,
      tile: (bite, size) {
        final state = kitchen.stateOf(bite), current = bite.id == next?.id;
        return Builder(
          builder: (at) => BiteTile(
            bite,
            key: Key('bite-${bite.id}'),
            size: size,
            wide: wide,
            state: state,
            current: current,
            progress: state == Packing.saving
                ? kitchen.saved(bite)?.progress ?? 0
                : current && bite.length > 0
                ? (kitchen.spot(bite) / bite.length).clamp(0, 1)
                : 0,
            onPressed: () => unawaited(tapped(at, bite)),
          ),
        );
      },
      free: box.trip && box.hours * 3600 - box.seconds >= _worthShowing
          ? (size) => FreeTile(size: size, wide: wide)
          : null,
    );
  }

  /// How the box is getting on, under its heading.
  String get standing {
    final left = kitchen.left;
    if (left.isEmpty) return tr('All of it is seen.');
    final here = left.where((b) => kitchen.stateOf(b) == Packing.ready).length;
    if (kitchen.packing) {
      return tr(
        'Packing, {here} of {left} ready. It goes on when you leave this page.',
        {'here': here, 'left': left.length},
      );
    }
    final missing = left.length - here;
    return [
      if (kitchen.offline) tr('No internet.'),
      if (missing > 0)
        tr('{missing} could not be saved.', {'missing': missing}),
      tr('{time} left inside.', {'time': runningTime(kitchen.secondsLeft)}),
    ].join(' ');
  }

  /// What to go on with, in words.
  Widget nextWords() {
    final next = kitchen.next;
    if (next == null) return const SizedBox();
    final spot = kitchen.spot(next);
    final words = [
      if (!next.film) '${next.label}.',
      spot > 0
          ? tr('{time} in.', {'time': runningTime(spot)})
          : '${runningTime(next.length)}.',
      if (kitchen.left.length < kitchen.bento!.bites.length)
        tr('Empty boxes are what you finished.'),
      if (kitchen.offline) tr('Your lists catch up when you are online again.'),
    ].join(' ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          next.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: roleStyle(context, TextRole.heading, weight: FontWeight.w600),
        ),
        const SizedBox(height: KageSpace.s1),
        Text(words, style: roleStyle(context, TextRole.meta)),
      ],
    );
  }

  List<Widget> boxButtons() {
    final next = kitchen.next;
    Widget throwIt({bool small = false}) => AppButton(
      key: const Key('throw-out'),
      label: tr('Throw it out'),
      icon: LucideIcons.trash2,
      iconOnly: small,
      isTV: wide,
      onPressed: () => unawaited(throwOut()),
    );
    final another = AppButton(
      key: const Key('pack-another'),
      label: tr('Pack another'),
      icon: LucideIcons.download,
      filled: next == null && !kitchen.packing,
      isTV: wide,
      onPressed: () =>
          unawaited(openBento(context, services, wide, plan: true)),
    );
    return [
      if (next != null)
        AppButton(
          key: const Key('keep-watching'),
          label: kitchen.spot(next) > 0 ? tr('Keep watching') : tr('Watch'),
          icon: LucideIcons.play,
          filled: true,
          isTV: wide,
          onPressed: () => unawaited(play(next)),
        ),
      if (wide || kitchen.offline) ...[
        if (!kitchen.offline) another,
        throwIt(),
      ] else
        // On a phone the box needs the room.
        Row(
          children: [
            Expanded(child: another),
            const SizedBox(width: KageSpace.s2),
            throwIt(small: true),
          ],
        ),
    ];
  }

  // ---- The page ---------------------------------------------------------

  Widget night() => PageSwitch(
    key: const Key('night-packing'),
    title: Host.android
        ? tr('Pack my next episodes every night')
        : tr('Pack my next episodes every day'),
    subtitle: Host.android
        ? tr('On Wi-Fi, while it charges. What you have seen is thrown out.')
        : tr('While Otakase is open. What you have seen is thrown out.'),
    value: services.store.flag(nightPackingKey),
    isTV: wide,
    onChanged: (on) => unawaited(services.store.set(nightPackingKey, on)),
  );

  Widget heading() {
    if (planning) return PageHeading(tr('Pack a bento'), '弁');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeading(tr('Your bento'), '弁'),
        Text(standing, style: roleStyle(context, TextRole.meta)),
      ],
    );
  }

  Widget widePage(BoxConstraints box) {
    final small = box.maxWidth < 1100;
    final side = small ? 250.0 : 300.0, between = small ? 32.0 : 48.0;
    final room = box.maxWidth - 2 * desktopSide - side - between;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(desktopSide, 12, desktopSide, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading(),
          const SizedBox(height: KageSpace.s5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: math.min(room, 860),
                child: planning ? planned() : packedBox(),
              ),
              SizedBox(width: between),
              SizedBox(
                width: side,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (planning) ...[
                      question(),
                      const SizedBox(height: KageSpace.s2),
                      Row(
                        children: [
                          FrameOutdent(child: step(-1)),
                          const SizedBox(width: KageSpace.s3),
                          Flexible(child: tripTime(58)),
                          const SizedBox(width: KageSpace.s3),
                          step(1),
                        ],
                      ),
                      const SizedBox(height: KageSpace.s4),
                      amount(),
                    ] else
                      nextWords(),
                    const SizedBox(height: KageSpace.s5),
                    for (final button
                        in planning ? planButtons() : boxButtons())
                      Padding(
                        padding: const EdgeInsets.only(bottom: KageSpace.s2),
                        child: SizedBox(
                          width: double.infinity,
                          child: FrameOutdent(child: button),
                        ),
                      ),
                    const SizedBox(height: KageSpace.s4),
                    night(),
                  ],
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
        heading(),
        const SizedBox(height: KageSpace.s4),
        if (planning) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    question(),
                    const SizedBox(height: KageSpace.s1),
                    tripTime(50),
                  ],
                ),
              ),
              FrameOutdent(child: step(-1)),
              const SizedBox(width: KageSpace.s3),
              FrameOutdent(child: step(1)),
            ],
          ),
          const SizedBox(height: KageSpace.s5),
          planned(),
          const SizedBox(height: KageSpace.s4),
          amount(),
        ] else ...[
          packedBox(),
          const SizedBox(height: KageSpace.s4),
          nextWords(),
        ],
        const SizedBox(height: KageSpace.s4),
        night(),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: kitchen,
    builder: (context, _) {
      // Thrown out from under this page.
      if (!planning && kitchen.bento == null) return const Scaffold();
      return Scaffold(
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
                    for (final (i, button)
                        in (planning ? planButtons() : boxButtons())
                            .indexed) ...[
                      if (i > 0) const SizedBox(height: KageSpace.s2),
                      FrameOutdent(child: button),
                    ],
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}
