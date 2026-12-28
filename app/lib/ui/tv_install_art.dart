import 'package:flutter/material.dart';

import 'components.dart';
import 'cover_wall.dart';
import 'gold.dart';

/// What the drawn TV shows: the same as the real one should.
sealed class TVScreen {
  const TVScreen();
}

/// One big kanji in gold, for what the phone does by itself.
class TVKanji extends TVScreen {
  const TVKanji(this.kanji);
  final String kanji;
}

class TVNamed extends TVScreen {
  const TVNamed(this.name, this.maker);
  final String name, maker;
}

/// The TV is off, or starts with its maker's name.
class TVDark extends TVScreen {
  const TVDark();
}

class TVStarts extends TVScreen {
  const TVStarts({this.dim = false});
  final bool dim;
}

/// A Samsung TV's question about this phone.
class TVAsks extends TVScreen {
  const TVAsks({this.refused = false});
  final bool refused;
}

/// The home row with Apps in it, the end of the Apps page, and the numbers
/// typed there.
class TVHomeRow extends TVScreen {
  const TVHomeRow();
}

class TVAppsEnd extends TVScreen {
  const TVAppsEnd();
}

class TVNumbers extends TVScreen {
  const TVNumbers();
}

/// Developer Mode's window with [address] typed in; the parts that differ
/// from [right] are wrong. Without an address it is as the TV opens it.
class TVDeveloper extends TVScreen {
  const TVDeveloper(this.address, {String? right}) : right = right ?? address;
  const TVDeveloper.opened() : this('...');
  final String address, right;
}

/// One line of an Android TV's settings. [on] is where its switch stands;
/// null for a line without one.
class TVRow {
  const TVRow(this.name, {this.on, this.lit = false});
  final String name;
  final bool? on;
  final bool lit;
}

/// A page of an Android TV's settings, at the side of the screen.
class TVMenu extends TVScreen {
  const TVMenu(this.title, this.rows);
  final String title;
  final List<TVRow> rows;
}

/// The window with six digits to type on the phone.
class TVDigits extends TVScreen {
  const TVDigits();
}

/// Android's question about this phone.
class TVDebugAsks extends TVScreen {
  const TVDebugAsks();
}

/// Otakase on the TV, over [covers].
class TVPlays extends TVScreen {
  const TVPlays(this.covers);
  final List<String> covers;
}

/// A TV on its feet, showing [screen].
class TVSet extends StatelessWidget {
  const TVSet(this.screen, {super.key, required this.width});
  final TVScreen screen;
  final double width;

  @override
  Widget build(BuildContext context) {
    // Everything grows with the TV, its letters too.
    final u = width / 380;
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: width,
              height: width * 9 / 16,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(u * 5),
                border: Border.all(color: SetColors.bezel, width: 1.6 * u),
                boxShadow: [
                  BoxShadow(
                    color: SetColors.lamp,
                    blurRadius: 60 * u,
                    spreadRadius: 2 * u,
                  ),
                ],
              ),
              padding: EdgeInsets.all(3 * u),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(u * 3),
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : KageMotion.slow,
                  child: SizedBox.expand(
                    key: ValueKey(screen.runtimeType),
                    child: _Screen(screen, u),
                  ),
                ),
              ),
            ),
            CustomPaint(size: Size(width, 20 * u), painter: const _Feet()),
          ],
        ),
      ),
    );
  }
}

class _Screen extends StatelessWidget {
  const _Screen(this.screen, this.u);
  final TVScreen screen;
  final double u;

  TextStyle ink(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w600,
  }) => TextStyle(
    fontFamily: 'Inter',
    fontFamilyFallback: const ['NotoSansJP'],
    fontSize: size * u,
    fontWeight: weight,
    height: 1.25,
    color: color,
  );

  Widget wall(Widget child) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: SetColors.wall,
      ),
    ),
    child: child,
  );

  Widget window(double width, Widget child) => wall(
    Center(
      child: Container(
        width: width * u,
        padding: EdgeInsets.all(14 * u),
        decoration: BoxDecoration(
          color: SetColors.window,
          borderRadius: BorderRadius.circular(u * 12),
        ),
        child: child,
      ),
    ),
  );

  Widget pill(String text, bool lit) => Container(
    padding: EdgeInsets.symmetric(horizontal: 20 * u, vertical: 8 * u),
    decoration: BoxDecoration(
      color: lit ? SetColors.lit : SetColors.rest,
      borderRadius: BorderRadius.circular(KageRadius.full),
      border: lit ? Border.all(color: sealGold, width: 3 * u) : null,
    ),
    child: Text(
      text,
      style: ink(
        16,
        color: lit ? SetColors.litInk : SetColors.soft,
        weight: FontWeight.w700,
      ).copyWith(height: 1.1),
    ),
  );

  /// One of the TV's apps; the one to press has gold around it.
  Widget tile({IconData? icon, String? name, bool lit = false}) => Container(
    width: 62 * u,
    height: 50 * u,
    decoration: BoxDecoration(
      color: lit ? SetColors.lit : SetColors.window,
      borderRadius: BorderRadius.circular(u * 7),
      border: lit ? Border.all(color: sealGold, width: 3 * u) : null,
    ),
    child: icon == null
        ? null
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 19 * u, color: SetColors.litInk),
              Text(
                name!,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: ink(8.4, color: SetColors.litInk),
              ),
            ],
          ),
  );

  /// A line of the settings; the one to press is light, with gold around it.
  Widget line(TVRow row) => Container(
    height: 35 * u,
    margin: EdgeInsets.only(bottom: 3 * u),
    padding: EdgeInsets.symmetric(horizontal: 10 * u),
    decoration: BoxDecoration(
      color: row.lit ? SetColors.lit : null,
      borderRadius: BorderRadius.circular(u * 7),
      border: row.lit ? Border.all(color: sealGold, width: 3 * u) : null,
    ),
    child: Row(
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              row.name,
              style: ink(
                15,
                color: row.lit ? SetColors.litInk : SetColors.soft,
                weight: row.lit ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
        if (row.on case final on?) ...[
          SizedBox(width: 6 * u),
          Container(
            width: 30 * u,
            height: 17 * u,
            padding: EdgeInsets.all(2.5 * u),
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: on ? sealGold : SetColors.rest,
              borderRadius: BorderRadius.circular(KageRadius.full),
            ),
            child: Container(
              width: 12 * u,
              height: 12 * u,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? SetColors.litInk : SetColors.soft,
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget tiles(List<Widget> all) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final (i, one) in all.indexed) ...[
        if (i > 0) SizedBox(width: 8 * u),
        one,
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final screen = this.screen;
    switch (screen) {
      case TVKanji():
        return ColoredBox(
          color: bgDeep,
          child: Center(
            child: MoltenMark.kanji(
              screen.kanji,
              key: ValueKey(screen.kanji),
              size: 96 * u,
              lasting: true,
            ),
          ),
        );
      case TVNamed():
        return wall(
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 24 * u),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  screen.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: ink(32, weight: FontWeight.w700),
                ),
                SizedBox(height: 4 * u),
                Text(
                  screen.maker,
                  style: ink(
                    19,
                    color: SetColors.soft,
                    weight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        );
      case TVDark():
        return Align(
          alignment: const Alignment(0, .94),
          child: Container(
            width: 5 * u,
            height: 5 * u,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: danger,
            ),
          ),
        );
      case TVStarts():
        return Center(
          child: Text(
            'SAMSUNG',
            style: ink(
              38,
              weight: FontWeight.w700,
              color: screen.dim ? SetColors.logoDim : SetColors.lit,
            ).copyWith(letterSpacing: 5 * u),
          ),
        );
      case TVAsks():
        return window(
          290,
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Allow Otakase to connect\nto this TV?',
                textAlign: TextAlign.center,
                style: ink(19),
              ),
              SizedBox(height: 14 * u),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  pill('Allow', !screen.refused),
                  SizedBox(width: 10 * u),
                  pill('Deny', screen.refused),
                ],
              ),
            ],
          ),
        );
      case TVHomeRow():
        return wall(
          Align(
            alignment: const Alignment(0, .72),
            child: tiles([
              tile(icon: LucideIcons.layoutGrid, name: 'Apps', lit: true),
              for (var i = 0; i < 4; i++) tile(),
            ]),
          ),
        );
      case TVAppsEnd():
        return wall(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var row = 0; row < 2; row++) ...[
                tiles([for (var i = 0; i < 5; i++) tile()]),
                SizedBox(height: 8 * u),
              ],
              tiles([
                for (var i = 0; i < 2; i++) tile(),
                tile(
                  icon: LucideIcons.settings,
                  name: 'App Settings',
                  lit: true,
                ),
                for (var i = 0; i < 2; i++) Opacity(opacity: 0, child: tile()),
              ]),
            ],
          ),
        );
      case TVNumbers():
        return wall(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final row in const ['12345', '67890']) ...[
                if (row != '12345') SizedBox(height: 10 * u),
                tiles([
                  for (final digit in row.split(''))
                    Container(
                      width: 50 * u,
                      height: 50 * u,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: row == '12345' ? SetColors.lit : SetColors.rest,
                        borderRadius: BorderRadius.circular(u * 9),
                        border: row == '12345'
                            ? Border.all(color: sealGold, width: 3 * u)
                            : null,
                      ),
                      child: Text(
                        digit,
                        style: ink(
                          24,
                          weight: FontWeight.w700,
                          color: row == '12345'
                              ? SetColors.litInk
                              : SetColors.soft,
                        ),
                      ),
                    ),
                ]),
              ],
            ],
          ),
        );
      case TVDeveloper():
        final parts = screen.address.split('.');
        final right = screen.right.split('.');
        final wrong = screen.address != screen.right;
        final blank = screen.address == '...';
        bool off(int i) => wrong && (i >= right.length || right[i] != parts[i]);
        return window(
          330,
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Developer mode', style: ink(17))),
                  pill('On', !blank),
                  SizedBox(width: 5 * u),
                  pill('Off', false),
                ],
              ),
              SizedBox(height: 14 * u),
              Text(
                'Host PC IP',
                style: ink(14, color: SetColors.soft, weight: FontWeight.w500),
              ),
              SizedBox(height: 5 * u),
              Row(
                children: [
                  for (final (i, part) in parts.indexed) ...[
                    if (i > 0)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4 * u),
                        child: Text('.', style: ink(22)),
                      ),
                    Expanded(
                      child: Container(
                        height: 38 * u,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: SetColors.field,
                          borderRadius: BorderRadius.circular(u * 5),
                          border: off(i)
                              ? Border.all(color: danger, width: 2 * u)
                              : wrong || blank
                              ? null
                              : Border.all(color: sealGold, width: 2 * u),
                        ),
                        child: Text(
                          part,
                          style: ink(
                            23,
                            weight: FontWeight.w700,
                            color: off(i) ? danger : fgBright,
                          ).copyWith(height: 1),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      case TVMenu():
        return wall(
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              width: 236 * u,
              height: double.infinity,
              color: SetColors.field,
              padding: EdgeInsets.fromLTRB(12 * u, 14 * u, 12 * u, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.only(left: 10 * u, bottom: 8 * u),
                    child: Text(
                      screen.title,
                      style: ink(19, weight: FontWeight.w700),
                    ),
                  ),
                  for (final row in screen.rows) line(row),
                ],
              ),
            ),
          ),
        );
      case TVDigits():
        return window(
          310,
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pair with device', style: ink(18)),
              SizedBox(height: 10 * u),
              Text(
                'Wi-Fi pairing code',
                style: ink(14, color: SetColors.soft, weight: FontWeight.w500),
              ),
              SizedBox(height: 5 * u),
              Row(
                children: [
                  for (var i = 0; i < 6; i++) ...[
                    if (i > 0) SizedBox(width: 6 * u),
                    Expanded(
                      child: Container(
                        height: 46 * u,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: SetColors.field,
                          borderRadius: BorderRadius.circular(u * 5),
                          border: Border.all(color: sealGold, width: 2 * u),
                        ),
                        child: Text('?', style: ink(24, color: sealGold)),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      case TVDebugAsks():
        return window(
          310,
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Allow USB debugging?', style: ink(19)),
              SizedBox(height: 12 * u),
              Row(
                children: [
                  Container(
                    width: 22 * u,
                    height: 22 * u,
                    decoration: BoxDecoration(
                      color: SetColors.lit,
                      borderRadius: BorderRadius.circular(u * 4),
                      border: Border.all(color: sealGold, width: 3 * u),
                    ),
                    child: Icon(
                      LucideIcons.check,
                      size: 14 * u,
                      color: SetColors.litInk,
                    ),
                  ),
                  SizedBox(width: 9 * u),
                  Expanded(
                    child: Text(
                      'Always allow from this computer',
                      style: ink(14.5, weight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 14 * u),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  pill('Cancel', false),
                  SizedBox(width: 10 * u),
                  pill('Allow', true),
                ],
              ),
            ],
          ),
        );
      case TVPlays():
        return Stack(
          fit: StackFit.expand,
          children: [
            CoverWall(covers: screen.covers, columns: 6),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: .9,
                  colors: [bgDeep90, bgDeep35],
                ),
              ),
            ),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KanjiMark('任', size: 44 * u),
                  SizedBox(width: 10 * u),
                  Text(
                    'OTAKASE',
                    style: display.copyWith(fontSize: 38 * u, height: 1.1),
                  ),
                ],
              ),
            ),
          ],
        );
    }
  }
}

class _Feet extends CustomPainter {
  const _Feet();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = SetColors.feet
      ..strokeWidth = size.height * .16
      ..strokeCap = StrokeCap.round;
    for (final (x, side) in [(.2, -1), (.8, 1)]) {
      final top = Offset(size.width * x, 0);
      canvas
        ..drawLine(
          top,
          top + Offset(side * size.height * .75, size.height * .9),
          paint,
        )
        ..drawLine(
          top,
          top + Offset(-side * size.height * .55, size.height * .9),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(_Feet old) => false;
}

/// The buttons of the remote that a page can ask for.
enum RemoteButton { power, numbers, arrows, ok, back, home }

/// A slim remote, as Samsung's. The buttons to press are molten gold, each
/// with the number of its step where there is more than one.
class RemoteDrawing extends StatelessWidget {
  const RemoteDrawing({super.key, required this.width, required this.lit});
  final double width;
  final Map<RemoteButton, int?> lit;

  /// How far down the lowest gold button reaches, in widths.
  static double reach(Iterable<RemoteButton> lit) => switch (lit) {
    _ when lit.contains(RemoteButton.home) || lit.contains(RemoteButton.back) =>
      1.92,
    _ when lit.contains(RemoteButton.arrows) || lit.contains(RemoteButton.ok) =>
      1.62,
    _ => .8,
  };

  @override
  Widget build(BuildContext context) {
    final u = width / 170;
    final arrows = lit.containsKey(RemoteButton.arrows);
    // Beside what the button shows; OK's own at the bottom, off the ring's.
    Widget numbered(RemoteButton? button, Widget child) =>
        switch (lit[button]) {
          final number? => Stack(
            clipBehavior: Clip.none,
            children: [
              child,
              Positioned(
                // The button on the right of these two is drawn over them.
                left: switch (button) {
                  RemoteButton.home || RemoteButton.back => -20 * u,
                  _ => null,
                },
                right: switch (button) {
                  RemoteButton.arrows => 2 * u,
                  RemoteButton.ok => -12 * u,
                  RemoteButton.numbers || RemoteButton.power => -24 * u,
                  _ => null,
                },
                top: switch (button) {
                  RemoteButton.arrows => 2 * u,
                  RemoteButton.ok => null,
                  _ => -16 * u,
                },
                bottom: button == RemoteButton.ok ? -12 * u : null,
                child: StepNumber(number, size: 34 * u, dark: true),
              ),
            ],
          ),
          null => child,
        };
    Widget round(
      double size, {
      RemoteButton? button,
      IconData? icon,
      String? text,
      Color color = SetColors.buttonInk,
    }) {
      final gold = lit.containsKey(button);
      return numbered(
        button,
        Container(
          width: size * u,
          height: size * u,
          alignment: Alignment.center,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: SetColors.button,
            boxShadow: gold
                ? [
                    BoxShadow(
                      color: sealGold.withValues(alpha: .75),
                      blurRadius: 34 * u,
                      spreadRadius: 5 * u,
                    ),
                  ]
                : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (gold)
                SizedBox.square(dimension: size * u, child: const GoldCloth()),
              if (icon != null)
                Icon(icon, size: size * u * .46, color: gold ? bgDeep : color),
              if (text != null && gold)
                Text(
                  text,
                  style: display.copyWith(
                    fontSize: size * u * .33,
                    height: 1,
                    color: bgDeep,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    Widget pair(List<Widget> buttons) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: buttons,
    );
    Widget rocker(IconData up, IconData down) => Container(
      width: 40 * u,
      height: 92 * u,
      decoration: BoxDecoration(
        color: SetColors.button,
        borderRadius: BorderRadius.circular(u * 20),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (final icon in [up, down])
            Icon(icon, size: 20 * u, color: SetColors.buttonInk),
        ],
      ),
    );
    final numbers = lit.containsKey(RemoteButton.numbers);
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: Container(
          width: width,
          height: width * 3.3,
          padding: EdgeInsets.fromLTRB(20 * u, 22 * u, 20 * u, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(u * 34),
            gradient: const LinearGradient(colors: SetColors.shell),
            border: Border.all(color: SetColors.shellEdge, width: 1.4 * u),
          ),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: round(
                  46,
                  button: RemoteButton.power,
                  icon: LucideIcons.power,
                  color: SetColors.power,
                ),
              ),
              SizedBox(height: 14 * u),
              pair([
                round(
                  numbers ? 46 : 34,
                  button: RemoteButton.numbers,
                  icon: numbers ? null : LucideIcons.settings,
                  text: '123',
                ),
                round(34, icon: LucideIcons.mic),
              ]),
              SizedBox(height: (numbers ? 4 : 16) * u),
              numbered(
                RemoteButton.arrows,
                Container(
                  width: 130 * u,
                  height: 130 * u,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: SetColors.button,
                    border: arrows
                        ? Border.all(color: sealGold, width: 3 * u)
                        : null,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      for (final (at, icon) in const [
                        (Alignment.topCenter, LucideIcons.chevronUp),
                        (Alignment.bottomCenter, LucideIcons.chevronDown),
                        (Alignment.centerLeft, LucideIcons.chevronLeft),
                        (Alignment.centerRight, LucideIcons.chevronRight),
                      ])
                        Align(
                          alignment: at,
                          child: Padding(
                            padding: EdgeInsets.all(5 * u),
                            child: Icon(
                              icon,
                              size: 24 * u,
                              color: arrows ? sealGold : SetColors.buttonInk,
                            ),
                          ),
                        ),
                      round(64, button: RemoteButton.ok, text: 'OK'),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 16 * u),
              pair([
                round(
                  36,
                  button: RemoteButton.back,
                  icon: LucideIcons.arrowLeft,
                ),
                round(36, button: RemoteButton.home, icon: LucideIcons.house),
                round(36, icon: LucideIcons.play),
              ]),
              SizedBox(height: 18 * u),
              pair([
                rocker(LucideIcons.plus, LucideIcons.minus),
                rocker(LucideIcons.chevronUp, LucideIcons.chevronDown),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// The remote as small as an icon.
class SmallRemote extends StatelessWidget {
  const SmallRemote({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 24,
    height: 44,
    child: CustomPaint(painter: _RemoteIcon()),
  );
}

class _RemoteIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = sealGold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    final middle = size.width / 2;
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(2),
          Radius.circular(middle * .7),
        ),
        line,
      )
      ..drawCircle(Offset(middle, size.height * .4), middle * .42, line)
      ..drawCircle(
        Offset(middle, size.height * .7),
        1.8,
        Paint()..color = sealGold,
      );
  }

  @override
  bool shouldRepaint(_RemoteIcon old) => false;
}

/// The number of a step, before its words and on the button it needs.
class StepNumber extends StatelessWidget {
  const StepNumber(
    this.number, {
    super.key,
    required this.size,
    this.dark = false,
  });
  final int number;
  final double size;

  /// Black with a gold rim, to stand on a gold button.
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: dark ? bgDeep : sealGold,
      border: dark ? Border.all(color: sealGold, width: size * .07) : null,
    ),
    child: Text(
      '$number',
      textScaler: TextScaler.noScaling,
      style: display.copyWith(
        fontSize: size * .56,
        height: 1,
        color: dark ? sealGold : bgDeep,
      ),
    ),
  );
}

/// A piece of gold running along a line, while the phone waits for the TV.
class GoldRunner extends StatefulWidget {
  const GoldRunner({super.key});
  @override
  State<GoldRunner> createState() => _GoldRunnerState();
}

class _GoldRunnerState extends State<GoldRunner>
    with SingleTickerProviderStateMixin {
  late final run = AnimationController(vsync: this, duration: KageMotion.run);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      run
        ..stop()
        ..value = .5;
    } else if (!run.isAnimating) {
      run.repeat();
    }
  }

  @override
  void dispose() {
    run.dispose();
    super.dispose();
  }

  static const _piece = .3;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(KageRadius.track),
    child: ColoredBox(
      color: line,
      child: SizedBox(
        width: double.infinity,
        height: 5,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: run,
            // Runs in at one end and out at the other.
            builder: (context, child) => FractionalTranslation(
              translation: Offset(
                -_piece + (1 + _piece) * KageMotion.runs.transform(run.value),
                0,
              ),
              child: child,
            ),
            child: const Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: _piece,
                child: GoldBar(1, height: 5, round: KageRadius.track),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
