import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../data/tv_install.dart';
import '../words/words.dart';
import 'components.dart';
import 'top_line.dart';
import 'gold.dart';
import 'profile_books.dart' show BookBoard;
import 'tv_install_art.dart';

/// One thing to do on the TV, and the button of the remote it needs.
class TVDo {
  const TVDo(this.text, [this.button]);
  final String text;
  final RemoteButton? button;
}

/// What one page says.
class TVView {
  const TVView(
    this.step,
    this.screen,
    this.title,
    this.text, {
    this.number = '',
    this.wrong = '',
    this.does = const [],
    this.needs = const [],
    this.waits = '',
    this.progress,
    this.small = '',
    this.choices = const [],
    this.buttons = const [],
    this.help = '',
    this.helpButton,
    this.of = 6,
    this.onDigits,
  });

  /// From 1 to [of]; one more once Otakase is on the TV, 0 for no steps at
  /// all.
  final int step, of;
  final TVScreen screen;
  final String title, text;

  /// The address to type on the TV. Where [wrong] is another one, only the
  /// parts to change are gold.
  final String number, wrong;

  /// What to do on the TV, one after the other, beside its remote.
  final List<TVDo> does;

  /// What to have at hand before it starts, each with a picture.
  final List<(Widget, String)> needs;

  /// What the phone waits for by itself.
  final String waits;
  final double? progress;

  /// The TV's own words about a failure.
  final String small;

  /// The TVs to choose from.
  final List<(String, VoidCallback)> choices;
  final List<(String, VoidCallback)> buttons;
  final String help;
  final (String, VoidCallback)? helpButton;

  /// Takes the six digits that the person reads off the TV.
  final ValueChanged<String>? onDigits;

  /// The gold buttons of the remote, numbered where there is more to do than
  /// one thing. No remote without any.
  Map<RemoteButton, int?> get lit => {
    for (final (i, one) in does.indexed)
      ?one.button: does.length > 1 ? i + 1 : null,
  };
}

/// What the steps of either kind of TV need from the page.
abstract interface class TVHands {
  TVInstall get install;
  void tell(String action, [String value]);
  void signIn(String note);
  void close();
}

String get sameWiFi => tr(
  'The TV has to be on, and on the same Wi‑Fi as this phone. Otakase works on Samsung TVs from 2021 and newer, and on TVs and boxes with Android TV or Google TV.',
);

/// What both kinds of TV show alike.
TVView lostTV(int of) => TVView(
  1,
  const TVDark(),
  tr('Your TV does not answer'),
  tr(
    'It has to be on, and on the same Wi‑Fi as this phone. This page goes on by itself.',
  ),
  does: [TVDo(tr('Is it off? Press the power button.'), RemoteButton.power)],
  waits: tr('Waiting for your TV'),
  help: sameWiFi,
  of: of,
);

TVView reachingTV(HomeTV tv, int of) => TVView(
  1,
  TVNamed(tv.label, tv.kind),
  tr('Reaching your TV'),
  tr('This takes a moment.'),
  waits: tr('Waiting for your TV'),
  help: sameWiFi,
  of: of,
);

TVView puttingOnTV(TVHands page, int of, {required String help}) => TVView(
  of,
  const TVKanji('任'),
  tr('Putting Otakase on your TV'),
  tr('Leave the TV on, and keep this page open.'),
  progress: page.install.progress,
  help: help,
  of: of,
);

TVView otherCopy(TVHands page, int of) => TVView(
  of,
  const TVKanji('任'),
  tr('Otakase is on the TV already'),
  tr(
    'It came from somewhere else, so this phone cannot renew it. Replace it? Its profiles and settings on the TV go with it.',
  ),
  buttons: [
    (tr('Replace it'), () => page.tell('replace')),
    (tr('Leave it there'), page.close),
  ],
  help: tr(
    'A TV renews an app only from the one who put it there. What your Otakase account keeps comes back once you sign in on the TV.',
  ),
  of: of,
);

/// [title] and [text] are null for a failure that says nothing by itself.
TVView failedTV(
  TVHands page,
  int of,
  TVStatus at, {
  String? title,
  String? text,
}) => TVView(
  of,
  const TVKanji('任'),
  title ?? tr('Something went wrong'),
  text ?? tr('Keep the TV on and this phone close to it, then try again.'),
  small: at.detail,
  buttons: [
    (tr('Try again'), () => page.tell('again')),
    (tr('Stop'), page.close),
  ],
  help: '${tr('Try again starts where it stopped.')} $sameWiFi',
  of: of,
);

/// The page itself: how far it is, the TV, the words and the buttons.
class TVInstallView extends StatelessWidget {
  const TVInstallView(this.at, {super.key, required this.onHelp});
  final TVView at;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Column(
        children: [
          _Top(at, onHelp: at.help.isEmpty ? null : onHelp),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => _Body(at, box: box.biggest),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Top extends StatelessWidget {
  const _Top(this.view, {this.onHelp});
  final TVView view;
  final VoidCallback? onHelp;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TopLine(
        end: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (view.step > 0 && view.step <= view.of)
              ExcludeSemantics(
                child: Text(
                  tr('{step} of {of}', {'step': view.step, 'of': view.of}),
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.2),
                  style: uiStyle(
                    context,
                    size: 16,
                    color: muted,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
            if (onHelp case final onHelp?)
              TextButton(
                onPressed: onHelp,
                style: TextButton.styleFrom(
                  minimumSize: const Size(64, 48),
                  foregroundColor: context.accentText,
                  textStyle: uiStyle(
                    context,
                    size: 18,
                    weight: FontWeight.w600,
                  ),
                ),
                child: Text(tr('Help')),
              ),
          ],
        ),
      ),
      if (view.step > 0)
        Semantics(
          label: view.step > view.of
              ? tr('All steps done')
              : tr('Step {step} of {of}', {'step': view.step, 'of': view.of}),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              TopLine.side,
              0,
              TopLine.side,
              0,
            ),
            child: Row(
              children: [
                for (var i = 1; i <= view.of; i++) ...[
                  if (i > 1) const SizedBox(width: 6),
                  Expanded(
                    child: AnimatedContainer(
                      duration: KageMotion.slow,
                      height: 5,
                      decoration: BoxDecoration(
                        color: i < view.step
                            ? sealGold
                            : i == view.step
                            ? context.accent
                            : line,
                        borderRadius: BorderRadius.circular(KageRadius.track),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
    ],
  );
}

class _Body extends StatelessWidget {
  const _Body(this.at, {required this.box});
  final TVView at;
  final Size box;

  @override
  Widget build(BuildContext context) {
    // Large letters need the whole width.
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.4;
    final remote = at.lit.isNotEmpty;
    final number = at.number.isNotEmpty;
    // The address leaves the remote less room on a short phone.
    final short = box.height < 740;
    final beside = number ? (short ? .275 : .36) : (short ? .32 : .335);
    final narrow = box.width < 390;
    final steps = _Steps(at.does, size: narrow ? 19 : 21);
    return SingleChildScrollView(
      child: _Fit(
        height: box.height,
        top: (box.height * .04).clamp(8, 34),
        children: [
          FittedBox(child: TVSet(at.screen, width: box.width - 28)),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const BookBoard(height: 3),
              const SizedBox(height: 22),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Title(
                      at.title,
                      size: (remote || number ? 32 : 38) - (narrow ? 4 : 0),
                    ),
                    if (number) ...[
                      const SizedBox(height: 10),
                      _Number(at.number, wrong: at.wrong),
                    ],
                    ..._words(context),
                    if (remote) const SizedBox(height: 18),
                    if (remote && large) ...[steps, const SizedBox(height: 20)],
                  ],
                ),
              ),
              if (remote)
                Expanded(
                  child: _BesideRemote(
                    width: math.min(box.width * beside, 150),
                    lit: at.lit,
                    child: large ? const SizedBox() : steps,
                  ),
                )
              else
                const Spacer(),
            ],
          ),
          _Foot(at),
        ],
      ),
    );
  }

  List<Widget> _words(BuildContext context) => [
    if (at.text.isNotEmpty) ...[
      const SizedBox(height: 12),
      Text(
        at.text,
        style: uiStyle(
          context,
          size: 21,
          weight: FontWeight.w500,
          height: 1.38,
        ),
      ),
    ],
    for (final (picture, name) in at.needs)
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Row(
          children: [
            SizedBox(width: 44, child: Center(child: picture)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                style: uiStyle(
                  context,
                  size: 20,
                  weight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    for (final (name, choose) in at.choices) ...[
      const SizedBox(height: 12),
      _BigButton(name, onPressed: choose, second: true),
    ],
    if (at.onDigits case final onDigits?) ...[
      const SizedBox(height: 16),
      _Digits(onDone: onDigits),
    ],
    if (at.progress case final progress?) ...[
      const SizedBox(height: 40),
      Semantics(
        label: tr('On the TV'),
        value: '${(progress * 100).round()} %',
        child: GoldBar(
          progress,
          height: 14,
          burning: true,
          lasting: true,
          round: 7,
        ),
      ),
    ],
    if (at.small.isNotEmpty) ...[
      const SizedBox(height: 16),
      SelectableText(at.small, style: uiStyle(context, size: 15, color: muted)),
    ],
  ];
}

class _Title extends StatelessWidget {
  const _Title(this.text, {required this.size});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.2,
    child: Heading(
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: display.copyWith(fontSize: size, height: 1.1, color: fgBright),
        ),
      ),
    ),
  );
}

/// What to do on the TV, with the numbers that its remote shows too.
class _Steps extends StatelessWidget {
  const _Steps(this.does, {required this.size});
  final List<TVDo> does;
  final double size;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, one) in does.indexed)
        Padding(
          padding: EdgeInsets.only(top: i > 0 ? 18 : 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (does.length > 1) ...[
                StepNumber(i + 1, size: 28),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  one.text,
                  style: uiStyle(
                    context,
                    size: size,
                    weight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

/// The TV, the words and the buttons on one page. The TV gives way first, so
/// that a small phone shows all words and buttons. What still does not fit
/// scrolls.
class _Fit extends MultiChildRenderObjectWidget {
  const _Fit({
    required this.height,
    required this.top,
    required super.children,
  });
  final double height, top;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFit(height, top);

  @override
  void updateRenderObject(BuildContext context, _RenderFit renderObject) =>
      renderObject
        ..height = height
        ..top = top
        ..markNeedsLayout();
}

class _FitData extends ContainerBoxParentData<RenderBox> {}

class _RenderFit extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FitData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FitData> {
  _RenderFit(this.height, this.top);
  double height, top;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FitData) child.parentData = _FitData();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final picture = firstChild!;
    final words = childAfter(picture)!;
    final buttons = lastChild!;
    buttons.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final need = words.getMinIntrinsicHeight(width);
    final most = picture.getMinIntrinsicHeight(width);
    final room = height - top - need - buttons.size.height;
    picture.layout(
      BoxConstraints(maxWidth: width, maxHeight: room.clamp(most * .46, most)),
      parentUsesSize: true,
    );
    final left = height - top - picture.size.height - buttons.size.height;
    words.layout(
      BoxConstraints.tightFor(width: width, height: math.max(need, left)),
      parentUsesSize: true,
    );
    var y = top;
    for (final child in [picture, words, buttons]) {
      (child.parentData! as _FitData).offset = Offset(
        (width - child.size.width) / 2,
        y,
      );
      y += child.size.height;
    }
    size = Size(width, y);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// [child] with the remote beside it, which runs down behind the page.
class _BesideRemote extends StatelessWidget {
  const _BesideRemote({
    required this.width,
    required this.lit,
    required this.child,
  });
  final double width;
  final Map<RemoteButton, int?> lit;
  final Widget child;

  /// The drawing looks like something to press.
  void _tapped(BuildContext context) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(tr('This is a picture. Use the remote of your TV.')),
      ),
    );

  @override
  Widget build(BuildContext context) {
    const edge = 18.0, fade = 44.0, name = 28.0;
    return Stack(
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            // The gold buttons always show.
            minHeight: name + width * RemoteDrawing.reach(lit.keys) + fade,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 0, width + edge + 12, 12),
            child: child,
          ),
        ),
        Positioned(
          top: 0,
          right: edge,
          width: width,
          child: Text(
            tr('TV remote'),
            textAlign: TextAlign.center,
            textScaler: TextScaler.noScaling,
            style: uiStyle(context, size: 15, color: muted),
          ),
        ),
        Positioned(
          top: name,
          bottom: 0,
          right: edge,
          width: width,
          child: ClipRect(
            clipper: const _Below(),
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: 0,
              maxHeight: double.infinity,
              child: GestureDetector(
                excludeFromSemantics: true,
                onTap: () => _tapped(context),
                child: RemoteDrawing(width: width, lit: lit),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          right: 0,
          width: width + edge * 2,
          height: fade,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [bgDeepClear, bgDeep],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Cuts only below, so the light of a gold button spreads.
class _Below extends CustomClipper<Rect> {
  const _Below();
  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-40, -40, size.width + 40, size.height);
  @override
  bool shouldReclip(_Below old) => false;
}

/// The address to type, as wide as the page.
class _Number extends StatelessWidget {
  const _Number(this.address, {required this.wrong});
  final String address, wrong;

  @override
  Widget build(BuildContext context) {
    final style = display.copyWith(fontSize: 50, height: 1.1);
    final typed = wrong.split('.');
    Widget still(String text) => Text(
      text,
      textScaler: TextScaler.noScaling,
      style: style.copyWith(color: disabled),
    );
    return Semantics(
      label: tr('The number is {address}', {'address': address}),
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              if (wrong.isEmpty)
                MoltenMark(address, style: style, lasting: true)
              else
                for (final (i, part) in address.split('.').indexed) ...[
                  if (i > 0) still('.'),
                  if (i < typed.length && typed[i] == part)
                    still(part)
                  else
                    MoltenMark(part, style: style, lasting: true),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Six boxes to type digits into, which go off by themselves once all are
/// there.
class _Digits extends StatefulWidget {
  const _Digits({required this.onDone});
  final ValueChanged<String> onDone;
  @override
  State<_Digits> createState() => _DigitsState();
}

class _DigitsState extends State<_Digits> {
  static const _count = 6;
  final text = TextEditingController();
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    text.addListener(() => setState(() {}));
    focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    super.dispose();
  }

  void changed(String typed) {
    if (typed.length < _count) return;
    focus.unfocus();
    widget.onDone(typed);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 64,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: Row(
            children: [
              for (var i = 0; i < _count; i++) ...[
                if (i > 0) SizedBox(width: i == _count / 2 ? 18 : 8),
                Expanded(
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: panel,
                      borderRadius: BorderRadius.circular(KageRadius.button),
                      border: Border.all(
                        color: focus.hasFocus && i == text.text.length
                            ? sealGold
                            : lineStrong,
                        width: 2,
                      ),
                    ),
                    child: Text(
                      i < text.text.length ? text.text[i] : '',
                      textScaler: TextScaler.noScaling,
                      style: display.copyWith(
                        fontSize: 34,
                        height: 1,
                        color: fgBright,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        // The boxes only show what this field holds.
        Opacity(
          opacity: 0,
          alwaysIncludeSemantics: true,
          child: Semantics(
            label: tr('Six digits from the TV'),
            child: TextField(
              controller: text,
              focusNode: focus,
              autofocus: true,
              showCursor: false,
              expands: true,
              maxLines: null,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(_count),
              ],
              onChanged: changed,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Foot extends StatelessWidget {
  const _Foot(this.at);
  final TVView at;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (at.waits.isNotEmpty) ...[
          const ExcludeSemantics(child: GoldRunner()),
          const SizedBox(height: 12),
          Text(
            at.waits,
            style: uiStyle(
              context,
              size: 18,
              color: muted,
              weight: FontWeight.w500,
            ),
          ),
        ],
        for (final (i, (name, press)) in at.buttons.indexed) ...[
          if (i > 0 || at.waits.isNotEmpty) const SizedBox(height: 12),
          _BigButton(
            name,
            onPressed: press,
            // Nothing has to be pressed here while the phone waits, or asks
            // for something above.
            second:
                i > 0 ||
                at.waits.isNotEmpty ||
                at.choices.isNotEmpty ||
                at.onDigits != null,
          ),
        ],
      ],
    ),
  );
}

/// A button that is easy to read and hard to miss.
class _BigButton extends StatelessWidget {
  const _BigButton(this.name, {required this.onPressed, this.second = false});
  final String name;
  final VoidCallback onPressed;
  final bool second;

  @override
  Widget build(BuildContext context) => FrameOutdent(
    child: FocusBox(
      radius: KageRadius.button,
      onPressed: onPressed,
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: second ? null : context.accent,
          border: second ? Border.all(color: lineStrong, width: 1.5) : null,
          borderRadius: BorderRadius.circular(KageRadius.button),
        ),
        child: Text(
          name,
          textAlign: TextAlign.center,
          style: uiStyle(
            context,
            size: 21,
            // The accent of some looks is too light for light letters.
            color: second || context.accent.computeLuminance() < .2
                ? fgBright
                : bgDeep,
            weight: FontWeight.w700,
            height: 1.15,
          ),
        ),
      ),
    ),
  );
}

class TVHelp extends StatelessWidget {
  const TVHelp(this.text, {super.key, this.button, required this.onReport});
  final String text;
  final (String, VoidCallback)? button;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    void then(VoidCallback what) {
      Navigator.pop(context);
      what();
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Heading(
              child: Text(
                tr('Help'),
                style: display.copyWith(fontSize: 28, height: 1.1),
              ),
            ),
            const SizedBox(height: 12),
            Text(text, style: uiStyle(context, size: 19, height: 1.45)),
            const SizedBox(height: 24),
            if (button case (final name, final press)) ...[
              _BigButton(name, onPressed: () => then(press)),
              const SizedBox(height: 12),
            ],
            _BigButton(
              tr('Report a problem'),
              onPressed: () => then(onReport),
              second: true,
            ),
          ],
        ),
      ),
    );
  }
}
