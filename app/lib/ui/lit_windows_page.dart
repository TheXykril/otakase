// Lit windows: the street of this profile's friends. Whose window is lit
// watches something, and one can sit down with them or knock.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core.dart' show errorMessage;
import '../data/app_log.dart';
import '../data/lit_windows.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../desktop/desktop_home.dart' show desktopSide;
import '../services.dart';
import 'community_page.dart' show communityMessage;
import 'components.dart';
import 'more_page.dart' show openAccounts;
import 'profile_books.dart' show BooksHeader;
import 'seal_controls.dart';
import 'window_art.dart';
import 'your_window_page.dart';
import '../words/words.dart';

/// [code] is a friend's, from a link: the page asks whether to use it.
Future<void> openLitWindows(
  BuildContext context,
  AppServices services,
  bool isTV, {
  String? code,
}) => Navigator.push(
  context,
  OtakaseRoute<void>(
    builder: (_) => LitWindowsPage(services: services, isTV: isTV, code: code),
  ),
);

/// "Mio is watching Frieren".
String watchingLine(Neighbour who, Light? light) => light == null
    ? tr('It is dark at {name}’s', {'name': who.name})
    : tr('{name} is watching {title}', {
        'name': who.name,
        'title': light.playing.title,
      });

/// "Episode 12, 7 minutes in".
String placeLine(Light light, DateTime now) {
  final playing = light.playing;
  final minutes = light.positionAt(now) ~/ 60;
  final said = switch (minutes) {
    0 => tr('just started'),
    1 => tr('1 minute in'),
    _ => tr('{minutes} minutes in', {'minutes': minutes}),
  };
  final words = [
    if (playing.season > 1) tr('season {season}', {'season': playing.season}),
    if (playing.episode > 0)
      tr('episode {episode}', {'episode': playing.episode}),
    playing.playing ? said : tr('paused {time}', {'time': said}),
  ].join(', ');
  return words[0].toUpperCase() + words.substring(1);
}

/// "2 people want to be your friends".
String askingLine(List<Neighbour> asks) => trn(
  asks.length,
  '{name} wants to be your friend',
  '{n} people want to be your friends',
  {'name': asks.first.name},
);

class LitWindowsPage extends StatefulWidget {
  const LitWindowsPage({
    super.key,
    required this.services,
    required this.isTV,
    this.code,
  });
  final AppServices services;
  final bool isTV;
  final String? code;

  @override
  State<LitWindowsPage> createState() => _LitWindowsPageState();
}

class _LitWindowsPageState extends State<LitWindowsPage> {
  AppServices get services => widget.services;
  LitWindows get windows => services.litWindows;
  bool get wide => widget.isTV || isDesktop;

  final sitDown = FocusNode(debugLabel: 'Sit down');
  final along = ScrollController();

  /// The ids of the friends as they stand on the street: whose light was on
  /// first. Nobody moves while the page is open.
  final places = <String>[];
  String? picked;
  bool failed = false, loading = false, sitting = false;
  late String? code = widget.code;

  /// Until when a friend is not knocked on again.
  final knocked = <String, Timer>{};
  Timer? clock;

  @override
  void initState() {
    super.initState();
    windows.addListener(changed);
    clock = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
    unawaited(load());
  }

  @override
  void dispose() {
    windows.removeListener(changed);
    clock?.cancel();
    for (final timer in knocked.values) {
      timer.cancel();
    }
    sitDown.dispose();
    along.dispose();
    super.dispose();
  }

  void changed() {
    if (!mounted) return;
    // Signed in just now, or the connection is back.
    if (windows.street == null && windows.available && !loading) {
      unawaited(load());
    }
    setState(settle);
  }

  Future<void> load() async {
    if (!windows.available || loading) return;
    loading = true;
    setState(() => failed = false);
    try {
      await windows.refresh();
    } catch (caught) {
      logCaught('lit_windows', caught);
      if (mounted) setState(() => failed = windows.street == null);
    } finally {
      loading = false;
    }
    if (mounted && windows.street != null) await useCode();
  }

  Future<void> useCode() async {
    final code = this.code;
    if (code == null) return;
    this.code = null;
    await askFriend(context, services, code);
  }

  /// Gives everybody on the street their place.
  void settle() {
    final street = windows.street;
    if (street == null) return;
    final ids = [
      for (final lit in [true, false])
        for (final friend in street.friends)
          if (street.lights.containsKey(friend.id) == lit) friend.id,
    ];
    places
      ..removeWhere((id) => !ids.contains(id))
      ..addAll(ids.where((id) => !places.contains(id)));
    if (!places.contains(picked)) picked = places.firstOrNull;
  }

  List<Neighbour> get friends => [
    for (final id in places)
      ...windows.street!.friends.where((friend) => friend.id == id),
  ];

  Light? lightOf(Neighbour friend) => windows.street!.lights[friend.id];

  Future<void> sit(Neighbour friend) async {
    if (sitting) return;
    setState(() => sitting = true);
    try {
      await windows.sitDown(friend);
    } finally {
      if (mounted) setState(() => sitting = false);
    }
  }

  void knock(Neighbour friend) {
    if (!windows.knock(friend)) {
      communityMessage(context, tr('You are offline. Try again in a moment.'));
      return;
    }
    setState(() {
      knocked[friend.id] = Timer(const Duration(seconds: 15), () {
        if (mounted) setState(() => knocked.remove(friend.id));
      });
    });
  }

  void openOwn() => unawaited(
    Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => YourWindowPage(services: services, isTV: widget.isTV),
      ),
    ),
  );

  // ---- Words and buttons ------------------------------------------------------

  Widget heading() {
    final street = windows.street, asks = street?.asks ?? const [];
    final asked = asks.isNotEmpty;
    // Large letters need the whole width of a phone.
    final large = !wide && MediaQuery.textScalerOf(context).scale(100) > 125;
    final title = PageHeading(
      tr('Lit windows'),
      '灯',
      note: street == null
          ? null
          : street.open
          ? tr('Your curtain is open')
          : tr('Your curtain is closed'),
    );
    if (street == null) return title;
    final own = AppButton(
      key: const Key('own-window'),
      label: wide && asked ? askingLine(asks) : tr('Your window'),
      icon: LucideIcons.blinds,
      iconOnly: !wide && !large,
      filled: wide && asked,
      isTV: widget.isTV,
      onPressed: openOwn,
    );
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          FrameOutdent(child: own),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: title),
        own,
      ],
    );
  }

  Widget words(Neighbour? friend) {
    final light = friend == null ? null : lightOf(friend);
    final (title, more) = friend == null
        ? (
            tr('Your street is still empty'),
            tr('Give a friend your code. Their window comes here.'),
          )
        : light == null
        ? (
            watchingLine(friend, null),
            tr('Nobody watches there, or the curtain is closed.'),
          )
        : (
            watchingLine(friend, light),
            '${placeLine(light, windows.now())}${wide ? tr('. The curtain is open.') : ''}',
          );
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: uiStyle(
              context,
              size: wide ? 26 : 18,
              weight: FontWeight.w700,
              color: fgBright,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 4),
          Text(more, style: roleStyle(context, TextRole.meta)),
        ],
      ),
    );
  }

  List<Widget> buttons(Neighbour? friend) {
    if (friend == null) {
      return [
        AppButton(
          key: const Key('add-friend'),
          label: tr('Add a friend'),
          icon: LucideIcons.userPlus,
          filled: true,
          isTV: widget.isTV,
          onPressed: openOwn,
        ),
      ];
    }
    final waits = knocked.containsKey(friend.id);
    return [
      if (lightOf(friend) != null)
        AppButton(
          key: const Key('sit-down'),
          label: wide
              ? tr('Sit down with {name}', {'name': friend.name})
              : tr('Sit down'),
          filled: true,
          isTV: widget.isTV,
          focusNode: sitDown,
          onPressed: sitting ? null : () => unawaited(sit(friend)),
        ),
      AppButton(
        key: const Key('knock'),
        label: waits
            ? tr('You knocked')
            : wide
            ? tr('Knock on the window')
            : tr('Knock'),
        variant: ButtonVariant.secondary,
        isTV: widget.isTV,
        onPressed: waits ? null : () => knock(friend),
      ),
    ];
  }

  // ---- The street -------------------------------------------------------------

  Widget window(
    Neighbour? friend, {
    required Widget Function(Color? ring) child,
    required bool first,
  }) {
    final light = friend == null ? null : lightOf(friend);
    return _Window(
      key: ValueKey('window-${friend?.id ?? 'new'}'),
      picked: friend != null && picked == friend.id,
      isTV: widget.isTV,
      autofocus: first && widget.isTV,
      label: friend == null
          ? tr('Add a friend')
          : light == null
          ? tr('{name}, dark', {'name': friend.name})
          : '${watchingLine(friend, light)}, '
                '${placeLine(light, windows.now())}',
      onPicked: friend == null
          ? null
          : () {
              if (picked != friend.id) setState(() => picked = friend.id);
            },
      onPressed: friend == null
          ? openOwn
          : () {
              setState(() => picked = friend.id);
              if (widget.isTV && light != null) sitDown.requestFocus();
            },
      builder: child,
    );
  }

  Widget plate(Neighbour? friend, double size) => DoorPlate(
    friend,
    lit: friend != null && lightOf(friend) != null,
    size: size,
  );

  /// A house for each friend, one for the next, and empty ones to the end.
  Widget houses(double height, double width) {
    final friends = this.friends;
    final count = math.max(friends.length + 1, HouseShape.all.length);
    final scale = math.min(height / HouseShape.height, width / 1280);
    final low = height - HouseShape.height * scale;
    return SingleChildScrollView(
      controller: along,
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: math.max(width, HouseShape.street(count) * scale),
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < count; i++)
              if (HouseShape.all[i % HouseShape.all.length] case final shape)
                Positioned(
                  left: HouseShape.left(i) * scale,
                  top: low,
                  width: shape.width * scale,
                  bottom: 0,
                  child: CustomPaint(
                    painter: HouseFront(shape, scale),
                    child: house(
                      shape,
                      scale,
                      friends.elementAtOrNull(i),
                      i: i,
                      empty: i > friends.length,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget house(
    HouseShape shape,
    double scale,
    Neighbour? friend, {
    required int i,
    required bool empty,
  }) {
    final box = shape.window;
    final glass = SizedBox(
      width: box.width * scale,
      height: box.height * scale,
      child: LitWindow(panes: shape.panes, parted: shape.parted),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: box.left * scale,
          top: box.top * scale,
          child: empty
              ? ExcludeSemantics(child: glass)
              : window(
                  friend,
                  first: i == 0,
                  child: (ring) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox.fromSize(
                        size: box.size * scale,
                        child: LitWindow(
                          light: friend == null ? null : lightOf(friend),
                          panes: shape.panes,
                          parted: shape.parted,
                          ring: ring,
                        ),
                      ),
                      SizedBox(height: 18 * scale),
                      SizedBox(
                        width: box.width * scale,
                        child: plate(friend, 30 * scale),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget widePage() => LayoutBuilder(
    builder: (context, box) {
      final text = math.max(1, MediaQuery.textScalerOf(context).scale(1));
      final street = math.max(230.0, box.maxHeight - 80 * text - 140 * text);
      final friend = friends.where((f) => f.id == picked).firstOrNull;
      return SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: desktopSide),
                child: heading(),
              ),
              houses(street, box.maxWidth),
              ColoredBox(
                color: bgDeep,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: StreetColors.roof, width: 2),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      desktopSide,
                      24,
                      desktopSide - 5,
                      24,
                    ),
                    child: Row(
                      children: [
                        Expanded(child: words(friend)),
                        const SizedBox(width: KageSpace.s5),
                        ...buttons(friend),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget phonePage() {
    final friends = this.friends;
    final friend = friends.where((f) => f.id == picked).firstOrNull;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              children: [
                heading(),
                if (windows.street!.asks.isNotEmpty) ...[
                  const SizedBox(height: KageSpace.s3),
                  AskStrip(
                    windows: windows,
                    who: windows.street!.asks.first,
                    isTV: widget.isTV,
                  ),
                ],
                const SizedBox(height: KageSpace.s5),
                _FlatHouse(
                  minHeight: box.maxHeight - 120,
                  columns: (box.maxWidth / 190).floor().clamp(2, 4),
                  children: [
                    for (var i = 0; i <= friends.length; i++)
                      window(
                        friends.elementAtOrNull(i),
                        first: i == 0,
                        child: (ring) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AspectRatio(
                              aspectRatio: 1.52,
                              child: LitWindow(
                                light: i < friends.length
                                    ? lightOf(friends[i])
                                    : null,
                                ring: ring,
                              ),
                            ),
                            const SizedBox(height: 14),
                            plate(friends.elementAtOrNull(i), 24),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        // The house goes on behind the card.
        CustomPaint(
          painter: const _Wall(),
          child: SafeArea(
            top: false,
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              padding: const EdgeInsets.fromLTRB(16, 14, 11, 9),
              decoration: BoxDecoration(
                color: panel,
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(KageRadius.tile),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: words(friend),
                  ),
                  const SizedBox(height: 8),
                  FrameOutdent(
                    child: Row(
                      children: [
                        for (final button in buttons(friend))
                          Expanded(child: button),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ---- Nothing to show yet ----------------------------------------------------

  Widget apart(Widget child) => ListView(
    padding: EdgeInsets.fromLTRB(
      wide ? desktopSide : 20,
      wide ? 0 : 16,
      wide ? desktopSide : 20,
      24,
    ),
    children: [
      heading(),
      const SizedBox(height: KageSpace.s5),
      child,
    ],
  );

  Widget page() {
    if (windows.street != null) return wide ? widePage() : phonePage();
    if (!windows.available) {
      return apart(
        EmptyState(
          message: tr(
            'Lit windows need an Otakase account, so that friends can find '
            'your window.',
          ),
          action: AppButton(
            key: const Key('windows-sign-in'),
            label: tr('Sign in'),
            filled: true,
            isTV: widget.isTV,
            autofocus: widget.isTV,
            onPressed: () =>
                unawaited(openAccounts(context, services, widget.isTV)),
          ),
        ),
      );
    }
    if (failed) {
      return apart(
        FailureView(
          message: tr(
            'The street could not be loaded. Check your connection and '
            'retry.',
          ),
          onRetry: () => unawaited(load()),
          isTV: widget.isTV,
        ),
      );
    }
    return apart(
      const Padding(
        padding: EdgeInsets.only(top: 80),
        child: Center(child: SealBusy()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: bgDeep,
    body: CustomPaint(
      painter: NightSky(hills: wide && windows.street != null),
      child: Column(
        children: [
          BooksHeader(isTV: wide, back: true),
          Expanded(child: page()),
        ],
      ),
    ),
  );
}

/// One window that can be chosen. The frame around it says which one is.
class _Window extends StatefulWidget {
  const _Window({
    super.key,
    required this.picked,
    required this.isTV,
    required this.autofocus,
    required this.label,
    required this.onPicked,
    required this.onPressed,
    required this.builder,
  });
  final bool picked, isTV, autofocus;
  final String label;
  final VoidCallback? onPicked;
  final VoidCallback onPressed;
  final Widget Function(Color? ring) builder;

  @override
  State<_Window> createState() => _WindowState();
}

class _WindowState extends State<_Window> {
  bool focused = false;

  @override
  Widget build(BuildContext context) => FocusBox(
    isTV: widget.isTV,
    autofocus: widget.autofocus,
    showFocusBorder: false,
    frameGap: 0,
    radius: KageRadius.thumb,
    semanticLabel: widget.label,
    selected: widget.onPicked == null ? null : widget.picked,
    onFocused: widget.onPicked,
    onFocusChanged: (on) => setState(() => focused = on),
    onPressed: widget.onPressed,
    child: ExcludeSemantics(
      child: widget.builder(
        focused || widget.picked && !widget.isTV
            ? fgBright
            : widget.picked
            ? StreetColors.light
            : null,
      ),
    ),
  );
}

/// The one house a phone shows, seen from near: its roof, and the windows in
/// rows under it.
class _FlatHouse extends StatelessWidget {
  const _FlatHouse({
    required this.minHeight,
    required this.columns,
    required this.children,
  });
  final double minHeight;
  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        height: 14,
        decoration: const BoxDecoration(
          color: StreetColors.roof,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(KageRadius.tag),
          ),
        ),
      ),
      Container(
        margin: const EdgeInsets.symmetric(horizontal: _Wall.inset - 20),
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
        constraints: BoxConstraints(minHeight: math.max(0, minHeight)),
        color: StreetColors.wall,
        alignment: Alignment.topCenter,
        child: LayoutBuilder(
          builder: (context, box) {
            const gap = 26.0;
            final width = (box.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: 22,
              children: [
                for (final child in children)
                  SizedBox(width: width, child: child),
              ],
            );
          },
        ),
      ),
    ],
  );
}

/// The wall of that house where something else stands in front of it.
class _Wall extends CustomPainter {
  const _Wall();
  static const inset = 28.0;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTRB(inset, 0, size.width - inset, size.height),
    Paint()..color = StreetColors.wall,
  );

  @override
  bool shouldRepaint(_Wall old) => false;
}

/// Someone who wants to be on the street, with the two answers.
class AskStrip extends StatefulWidget {
  const AskStrip({
    super.key,
    required this.windows,
    required this.who,
    required this.isTV,
  });
  final LitWindows windows;
  final Neighbour who;
  final bool isTV;

  @override
  State<AskStrip> createState() => _AskStripState();
}

class _AskStripState extends State<AskStrip> {
  bool busy = false;

  Future<void> answer(bool yes) async {
    setState(() => busy = true);
    try {
      await widget.windows.answer(widget.who, yes);
    } catch (e) {
      logCaught('lit_windows', e);
      if (mounted) communityMessage(context, errorMessage(e));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Container(
    key: ValueKey('ask-${widget.who.id}'),
    padding: const EdgeInsets.fromLTRB(16, 12, 11, 7),
    decoration: BoxDecoration(
      color: StreetColors.picked,
      border: Border.all(color: StreetColors.light),
      borderRadius: BorderRadius.circular(KageRadius.tile),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('{name} wants to be your friend', {'name': widget.who.name}),
          style: roleStyle(context, TextRole.label, color: fgBright),
        ),
        const SizedBox(height: 4),
        FrameOutdent(
          child: Wrap(
            children: [
              AppButton(
                key: const Key('ask-yes'),
                label: tr('Let them in'),
                filled: true,
                isTV: widget.isTV,
                onPressed: busy ? null : () => unawaited(answer(true)),
              ),
              AppButton(
                key: const Key('ask-no'),
                label: tr('No'),
                variant: ButtonVariant.secondary,
                isTV: widget.isTV,
                onPressed: busy ? null : () => unawaited(answer(false)),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
