// What the ruler sets things with, as it stands on a page of the book.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/blocks.dart';
import '../data/festival.dart' show showJson;
import '../data/house.dart';
import '../data/models.dart' show Anime;
import '../data/search.dart' show SearchHit;
import '../data/sounds.dart';
import '../data/tongues.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import 'catalog_pages.dart' show catalogMessage;
import 'components.dart';
import 'ruler_parts.dart' show Grab;
import 'seal_controls.dart';
import 'summon_side.dart';
import '../words/dates.dart';
import '../words/words.dart';

/// [names] in the viewer's language.
Map<String, String> trAll(Map<String, String> names) => {
  for (final MapEntry(:key, :value) in names.entries) key: tr(value),
};

/// What a field is about, over it.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KageSpace.s3, bottom: KageSpace.s1),
    child: Text(
      label,
      style: uiStyle(context, size: 15, color: muted, weight: FontWeight.w500),
    ),
  );
}

/// A plate that is pressed: what it does, or, with [on], one of a few that can
/// be chosen.
class WordButton extends StatelessWidget {
  const WordButton(
    this.word, {
    super.key,
    required this.onPressed,
    this.icon,
    this.on,
    this.color,
  });
  final String word;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Whether it is the chosen one; null where there is nothing to choose.
  final bool? on;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink = onPressed == null
        ? muted.withValues(alpha: .6)
        : on == null
        ? color ?? fgBright
        : plateInk(context, on!);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: FocusBox(
        onPressed: onPressed,
        selected: on,
        radius: KageRadius.xs,
        frameGap: 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: on == null ? actionPlate : choicePlate(context, on!),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: ink),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  word,
                  style: uiStyle(
                    context,
                    height: 1.2,
                    weight: FontWeight.w600,
                    color: ink,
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

/// Under something that is pressed to do something.
BoxDecoration get actionPlate => BoxDecoration(
  color: panelRaised,
  borderRadius: BorderRadius.circular(KageRadius.xs),
);

/// Under something that is chosen or not.
BoxDecoration choicePlate(BuildContext context, bool on) => BoxDecoration(
  color: on ? context.accent : null,
  borderRadius: BorderRadius.circular(KageRadius.xs),
  border: Border.all(
    color: on ? context.accent : fgBright.withValues(alpha: .2),
  ),
);

/// The words on a [choicePlate].
Color plateInk(BuildContext context, bool on) =>
    on ? readableOn(context.accent, bgDeep, fgBright, 4.5) : muted;

class NumberField extends StatelessWidget {
  const NumberField({
    super.key,
    required this.label,
    required this.value,
    required this.least,
    required this.most,
    this.step = 1,
    required this.onChanged,
  });
  final String label;
  final double value, least, most, step;
  final ValueChanged<double> onChanged;

  String get _shown => step >= 1
      ? '${value.round()}'
      : value.toStringAsFixed(step * 10 % 1 == 0 ? 1 : 2);

  @override
  Widget build(BuildContext context) {
    void set(double value) {
      final near = (value / step).round() * step;
      if (near != this.value) onChanged(near.clamp(least, most));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: KageSpace.s3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: uiStyle(context, weight: FontWeight.w500),
                ),
              ),
              Text(
                _shown,
                style: display.copyWith(fontSize: 19, color: fgBright),
              ),
            ],
          ),
        ),
        SliderTheme(
          data: SliderThemeData(
            trackShape: const BrushTrack(),
            thumbShape: const SealThumb(side: 20),
            trackHeight: 4,
            activeTrackColor: context.accent,
            inactiveTrackColor: fgBright.withValues(alpha: .16),
            thumbColor: context.accent,
            overlayColor: context.accent.withValues(alpha: .14),
          ),
          child: Semantics(
            label: label,
            child: Slider(
              value: value.clamp(least, most),
              min: least,
              max: most,
              semanticFormatterCallback: (_) => _shown,
              onChanged: set,
            ),
          ),
        ),
      ],
    );
  }
}

class SwitchField extends StatelessWidget {
  const SwitchField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => FocusBox(
    toggled: value,
    radius: KageRadius.xs,
    frameGap: 1,
    onPressed: () {
      Sounds.instance.play(value ? Sound.off : Sound.on);
      onChanged(!value);
    },
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 54),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: uiStyle(context, weight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: KageSpace.s3),
          SealSwitch(value: value),
        ],
      ),
    ),
  );
}

/// One of a few, all of them seen at once.
class ChoiceField extends StatelessWidget {
  const ChoiceField({
    super.key,
    required this.label,
    required this.choices,
    required this.value,
    required this.onChanged,
  });
  final String label;

  /// In the viewer's language.
  final Map<String, String> choices;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (label.isNotEmpty) FieldLabel(label),
      Wrap(
        spacing: 6,
        children: [
          for (final MapEntry(:key, value: name) in choices.entries)
            WordButton(
              name,
              key: Key('choice-$key'),
              on: key == value,
              onPressed: () => onChanged(key),
            ),
        ],
      ),
    ],
  );
}

/// Any of a few: the picked ones stand first, in an order that is changed by
/// holding one and moving it.
class SeveralField extends StatelessWidget {
  const SeveralField({
    super.key,
    required this.label,
    required this.choices,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final Map<String, String> choices;
  final List<String> value;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final all = [
      ...value,
      for (final one in choices.keys)
        if (!value.contains(one)) one,
    ];
    final tall = MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 72.0 : 52.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label),
        SizedBox(
          height: tall,
          child: ReorderableListView.builder(
            scrollDirection: Axis.horizontal,
            buildDefaultDragHandles: false,
            proxyDecorator: (child, _, _) =>
                Material(type: MaterialType.transparency, child: child),
            itemCount: all.length,
            onReorderItem: (from, to) {
              if (from >= value.length) return;
              final at = math.min(to, value.length - 1);
              if (at == from) return;
              unawaited(HapticFeedback.selectionClick());
              onChanged(
                [...value]
                  ..removeAt(from)
                  ..insert(at, value[from]),
              );
            },
            itemBuilder: (context, i) {
              final one = all[i], on = i < value.length;
              final name = FocusBox(
                key: Key('several-$one'),
                toggled: on,
                radius: KageRadius.xs,
                frameGap: 1,
                onPressed: () => onChanged(
                  on
                      ? [
                          for (final other in value)
                            if (other != one) other,
                        ]
                      : [...value, one],
                ),
                child: Container(
                  height: tall - 8,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: choicePlate(context, on),
                  child: Text(
                    tr(choices[one]!),
                    style: uiStyle(
                      context,
                      weight: FontWeight.w600,
                      color: plateInk(context, on),
                    ),
                  ),
                ),
              );
              return Padding(
                key: ValueKey(one),
                padding: const EdgeInsets.only(right: 6),
                child: on
                    ? ReorderableDelayedDragStartListener(index: i, child: name)
                    : name,
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A place for words, with what they are in the other languages under them.
class WordsField extends StatefulWidget {
  const WordsField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.tongues,
    this.short = false,
    this.most = 200,
  });
  final String label;
  final Said value;
  final ValueChanged<Said> onChanged;
  final Tongues tongues;

  /// The same in every language.
  final bool short;
  final int most;

  @override
  State<WordsField> createState() => _WordsFieldState();
}

class _WordsFieldState extends State<WordsField> {
  late final text = TextEditingController(text: widget.value.now);
  Tongues get tongues => widget.tongues;

  @override
  void initState() {
    super.initState();
    if (widget.short) return;
    tongues
      ..know(widget.value)
      ..addListener(heard);
    if (widget.value.missing.isNotEmpty) tongues.typed([text.text]);
  }

  @override
  void didUpdateWidget(WordsField old) {
    super.didUpdateWidget(old);
    // Undone, or changed from somewhere else.
    if (widget.value.now != text.text.trim()) text.text = widget.value.now;
  }

  void heard() {
    final said = tongues.of(text.text);
    if (mounted &&
        said.missing.isEmpty &&
        '${said.by}' != '${widget.value.by}') {
      widget.onChanged(said);
    }
  }

  @override
  void dispose() {
    tongues.removeListener(heard);
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: KageSpace.s3),
      FieldName(
        widget.label,
        controller: text,
        child: RemoteTextInput(
          multiline: true,
          builder: (focus, resting) => TextField(
            focusNode: focus,
            readOnly: resting,
            controller: text,
            maxLength: widget.most,
            minLines: 1,
            maxLines: widget.short ? 1 : 4,
            textCapitalization: TextCapitalization.sentences,
            style: uiStyle(context, size: 17, weight: FontWeight.w600),
            decoration: InputDecoration(
              labelText: widget.label,
              counterText: '',
            ),
            onChanged: (words) {
              if (widget.short) {
                return widget.onChanged(
                  words.trim().isEmpty ? Said.none : Said({'en': words.trim()}),
                );
              }
              widget.onChanged(tongues.of(words));
              tongues.typed([words]);
            },
          ),
        ),
      ),
      if (!widget.short) OtherTongues(tongues, [text]),
    ],
  );
}

/// What the ruler's [texts] are in the other languages of the app, to read
/// and to correct. They are translated once the ruler stops typing.
class OtherTongues extends StatefulWidget {
  const OtherTongues(this.tongues, this.texts, {super.key, this.named = false});
  final Tongues tongues;
  final List<TextEditingController> texts;

  /// Whether each translation stands under the text it is of.
  final bool named;
  @override
  State<OtherTongues> createState() => _OtherTonguesState();
}

class _OtherTonguesState extends State<OtherTongues> {
  late List<TextEditingController> heard;
  late List<String> last;

  List<String> get now => {
    for (final text in heard)
      if (text.text.trim() case final own when own.isNotEmpty) own,
  }.toList();

  @override
  void initState() {
    super.initState();
    hear();
    if (last.isNotEmpty) widget.tongues.typed(last);
  }

  void hear() {
    heard = widget.texts;
    for (final text in heard) {
      text.addListener(typed);
    }
    last = now;
  }

  void leave() {
    for (final text in heard) {
      text.removeListener(typed);
    }
  }

  void typed() {
    final texts = now;
    if (listEquals(texts, last)) return;
    setState(() => last = texts);
    widget.tongues.typed(texts);
  }

  @override
  void didUpdateWidget(OtherTongues old) {
    super.didUpdateWidget(old);
    if (listEquals(widget.texts, heard)) return;
    final before = last;
    leave();
    hear();
    if (!listEquals(before, last)) widget.tongues.typed(last);
  }

  @override
  void dispose() {
    leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.tongues,
    builder: (context, _) {
      final tongues = widget.tongues;
      bool lacks(String text) => tongues.of(text).missing.isNotEmpty;
      return last.isEmpty
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final language in Tongues.others) ...[
                  if (widget.named)
                    Padding(
                      padding: const EdgeInsets.only(bottom: KageSpace.s1),
                      child: Text(
                        language.title,
                        style: uiStyle(context, color: muted),
                      ),
                    ),
                  for (final (i, text) in last.indexed)
                    Padding(
                      padding: const EdgeInsets.only(top: KageSpace.s2),
                      child: _Tongue(
                        tongues,
                        text,
                        language,
                        label: widget.named ? text : language.title,
                        key: ValueKey((language, i)),
                      ),
                    ),
                ],
                if (tongues.failed &&
                    last.any(lacks) &&
                    !last.any(tongues.waits))
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(top: KageSpace.s1),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr(
                                'No translation came. They will see your own words.',
                              ),
                              style: uiStyle(context, size: 14, color: warn),
                            ),
                          ),
                          WordButton(
                            tr('Try again'),
                            icon: LucideIcons.refreshCw,
                            onPressed: () => unawaited(tongues.learn(last)),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
    },
  );
}

class _Tongue extends StatefulWidget {
  const _Tongue(
    this.tongues,
    this.text,
    this.language, {
    super.key,
    required this.label,
  });
  final Tongues tongues;
  final String text, label;
  final AppLanguage language;
  @override
  State<_Tongue> createState() => _TongueState();
}

class _TongueState extends State<_Tongue> {
  String get said =>
      widget.tongues.of(widget.text).by[widget.language.code] ?? '';
  late final words = TextEditingController(text: said);
  final focus = FocusNode();

  @override
  void didUpdateWidget(_Tongue old) {
    super.didUpdateWidget(old);
    if (!focus.hasFocus && words.text != said) words.text = said;
  }

  @override
  void dispose() {
    words.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RemoteTextInput(
    focusNode: focus,
    multiline: true,
    builder: (focus, resting) => TextField(
      key: Key('tongue-${widget.language.code}'),
      controller: words,
      focusNode: focus,
      readOnly: resting,
      minLines: 1,
      maxLines: 4,
      style: uiStyle(context),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.tongues.waits(widget.text) ? tr('Translating…') : null,
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
      onChanged: (value) =>
          widget.tongues.mend(widget.text, widget.language.code, value),
    ),
  );
}

/// Any colour there is.
class ColorField extends StatefulWidget {
  const ColorField({
    super.key,
    this.label,
    this.free,
    required this.value,
    required this.usual,
    required this.onChanged,
  });
  final String? label;

  /// What leaving it to the app is called.
  final String? free;

  /// Null while it is that of the app, [usual].
  final Color? value;
  final Color usual;

  /// Null for the app's own again.
  final ValueChanged<Color?> onChanged;

  /// The ones picked last.
  static final recent = <Color>[];

  @override
  State<ColorField> createState() => _ColorFieldState();
}

class _ColorFieldState extends State<ColorField> {
  Color get color => widget.value ?? widget.usual;
  late var hsv = HSVColor.fromColor(color);
  late final hex = TextEditingController(text: hexOf(color));
  final typing = FocusNode();

  @override
  void didUpdateWidget(ColorField old) {
    super.didUpdateWidget(old);
    if (hexOf(hsv.toColor()) != hexOf(color)) {
      hsv = HSVColor.fromColor(color);
    }
    if (!typing.hasFocus) hex.text = hexOf(color);
  }

  @override
  void dispose() {
    hex.dispose();
    typing.dispose();
    super.dispose();
  }

  void set(HSVColor value) {
    hsv = value;
    widget.onChanged(value.toColor());
  }

  void keep() {
    final now = color;
    ColorField.recent
      ..removeWhere((color) => hexOf(color) == hexOf(now))
      ..insert(0, now);
    if (ColorField.recent.length > 8) ColorField.recent.removeLast();
    setState(() {});
  }

  void wheel(Offset at, double side) {
    final from = at - Offset(side / 2, side / 2);
    set(
      hsv
          .withHue((from.direction * 180 / math.pi + 360) % 360)
          .withSaturation(math.min(1, from.distance / (side / 2)))
          // In the dark no colour is seen.
          .withValue(hsv.value < .12 ? .6 : hsv.value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final side = math.min(176.0, MediaQuery.sizeOf(context).width * .34);
    final label = widget.label;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label != null) FieldLabel(label),
        const SizedBox(height: KageSpace.s2),
        Row(
          children: [
            Semantics(
              label: tr('Colour wheel'),
              value: hexOf(color),
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: {
                  Grab: GestureRecognizerFactoryWithHandlers<Grab>(
                    Grab.new,
                    (grab) => grab
                      ..takes = ((_) => true)
                      ..dragStartBehavior = DragStartBehavior.down
                      ..onDown = ((down) => wheel(down.localPosition, side))
                      ..onUpdate = ((move) => wheel(move.localPosition, side))
                      ..onEnd = ((_) => keep()),
                  ),
                },
                child: CustomPaint(
                  key: const Key('color-wheel'),
                  size: Size.square(side),
                  painter: _Wheel(hsv),
                ),
              ),
            ),
            const SizedBox(width: KageSpace.s4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RemoteTextInput(
                    focusNode: typing,
                    builder: (focus, resting) => TextField(
                      key: const Key('color-hex'),
                      controller: hex,
                      focusNode: focus,
                      readOnly: resting,
                      autocorrect: false,
                      style: mono.copyWith(fontSize: 16, color: fgBright),
                      decoration: InputDecoration(labelText: tr('Code')),
                      onChanged: (text) {
                        final typed = readColor(
                          text.startsWith('#') ? text : '#$text',
                        );
                        if (typed != null) {
                          set(HSVColor.fromColor(typed));
                          keep();
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: KageSpace.s3),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final color in ColorField.recent)
                        _Dab(
                          color,
                          onPressed: () => set(HSVColor.fromColor(color)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: KageSpace.s3),
        SliderTheme(
          data: SliderThemeData(
            trackShape: _Light(hsv.withValue(1).toColor()),
            thumbShape: const SealThumb(side: 24),
            trackHeight: 18,
            thumbColor: fgBright,
            overlayShape: SliderComponentShape.noOverlay,
          ),
          child: Semantics(
            label: tr('Brightness'),
            child: Slider(
              value: hsv.value,
              onChanged: (value) => set(hsv.withValue(value)),
              onChangeEnd: (_) => keep(),
            ),
          ),
        ),
        if (widget.value != null)
          Align(
            alignment: Alignment.centerLeft,
            child: WordButton(
              widget.free ?? tr('Same as the app'),
              icon: widget.free == null ? LucideIcons.undo2 : LucideIcons.x,
              onPressed: () => widget.onChanged(null),
            ),
          ),
      ],
    );
  }
}

class _Wheel extends CustomPainter {
  const _Wheel(this.at);
  final HSVColor at;
  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero), round = size.shortestSide / 2;
    final box = Rect.fromCircle(center: middle, radius: round);
    canvas
      ..drawCircle(
        middle,
        round,
        Paint()
          ..shader = SweepGradient(
            colors: [
              for (var i = 0; i <= 6; i++)
                HSVColor.fromAHSV(1, i * 60 % 360, 1, 1).toColor(),
            ],
          ).createShader(box),
      )
      ..drawCircle(
        middle,
        round,
        Paint()
          ..shader = RadialGradient(
            colors: [Colors.white, Colors.white.withValues(alpha: 0)],
          ).createShader(box),
      )
      ..drawCircle(
        middle,
        round,
        Paint()..color = Colors.black.withValues(alpha: (1 - at.value) * .8),
      );
    final dot =
        middle +
        Offset.fromDirection(at.hue * math.pi / 180, at.saturation * round);
    canvas
      ..drawCircle(dot, 13, Paint()..color = at.toColor())
      ..drawCircle(
        dot,
        13,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.white,
      );
  }

  @override
  bool shouldRepaint(_Wheel old) => old.at != at;
}

/// From black to the colour at its brightest.
class _Light extends BrushTrack {
  const _Light(this.color);
  final Color color;
  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final box = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    context.canvas.drawRRect(
      RRect.fromRectXY(box, KageRadius.full, KageRadius.full),
      Paint()
        ..shader = LinearGradient(colors: [Colors.black, color])
            .createShader(box),
    );
  }
}

class _Dab extends StatelessWidget {
  const _Dab(this.color, {required this.onPressed});
  final Color color;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => FocusBox(
    onPressed: onPressed,
    semanticLabel: hexOf(color),
    radius: KageRadius.xs,
    frameGap: 1,
    child: Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(KageRadius.xs),
        border: Border.all(color: fgBright.withValues(alpha: .3)),
      ),
    ),
  );
}

/// Several colours of one thing: the picked one is opened under them.
class ColorsField extends StatefulWidget {
  const ColorsField(this.parts, {super.key, this.free});
  final List<ColorPart> parts;
  final String? free;
  @override
  State<ColorsField> createState() => _ColorsFieldState();
}

typedef ColorPart = ({
  String label,
  Color? value,
  Color usual,
  ValueChanged<Color?> set,
});

class _ColorsFieldState extends State<ColorsField> {
  int picked = 0;

  @override
  Widget build(BuildContext context) {
    final parts = widget.parts, at = math.min(picked, parts.length - 1);
    final part = parts[at];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 2,
          runSpacing: KageSpace.s2,
          children: [
            for (final (i, part) in parts.indexed)
              FocusBox(
                key: Key('color-part-$i'),
                selected: i == at,
                radius: KageRadius.xs,
                frameGap: 1,
                onPressed: () => setState(() => picked = i),
                child: SizedBox(
                  width: math.min(
                    124,
                    MediaQuery.textScalerOf(context).scale(78),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(height: 4),
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: part.value ?? part.usual,
                          borderRadius: BorderRadius.circular(KageRadius.sm),
                          border: Border.all(
                            width: i == at ? 3 : 1,
                            color: i == at
                                ? fgBright
                                : fgBright.withValues(alpha: .25),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        part.label,
                        textAlign: TextAlign.center,
                        style: uiStyle(
                          context,
                          size: 14,
                          height: 1.15,
                          weight: i == at ? FontWeight.w700 : FontWeight.w500,
                          color: i == at ? fgBright : muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        ColorField(
          key: ValueKey(at),
          value: part.value,
          usual: part.usual,
          free: widget.free,
          onChanged: part.set,
        ),
      ],
    );
  }
}

/// Such as "Thu 31 Dec 23:50".
String momentLabel(int moment) {
  final at = DateTime.fromMillisecondsSinceEpoch(moment);
  return '${shortDayName(at.weekday)} ${shortDayAndMonth(at)} ${clockTime(at)}';
}

/// A moment that can be left open.
class MomentField extends StatelessWidget {
  const MomentField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  Future<void> pick(BuildContext context) async {
    final now = DateTime.now();
    final was = value == 0
        ? now.add(const Duration(days: 1))
        : DateTime.fromMillisecondsSinceEpoch(value);
    final first = was.isBefore(now) ? was : now;
    final day = await showDatePicker(
      context: context,
      helpText: label,
      initialDate: was,
      firstDate: DateTime(first.year, first.month, first.day),
      lastDate: now.add(const Duration(days: 730)),
    );
    if (day == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      helpText: label,
      initialTime: TimeOfDay.fromDateTime(was),
      initialEntryMode: isDesktop
          ? TimePickerEntryMode.input
          : TimePickerEntryMode.dial,
      builder: (context, picker) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: picker!,
      ),
    );
    if (time == null) return;
    onChanged(
      day.copyWith(hour: time.hour, minute: time.minute).millisecondsSinceEpoch,
    );
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(label, style: uiStyle(context, weight: FontWeight.w500)),
      ),
      WordButton(
        value == 0 ? tr('Any time') : momentLabel(value),
        icon: LucideIcons.calendar,
        onPressed: () => unawaited(pick(context)),
      ),
      if (value != 0)
        IconButton(
          tooltip: tr('Clear'),
          icon: const Icon(LucideIcons.x),
          onPressed: () => onChanged(0),
        ),
    ],
  );
}

/// Titles that are looked for and stand in an order.
class TitlesField extends StatefulWidget {
  const TitlesField({
    super.key,
    required this.label,
    required this.value,
    required this.find,
    required this.onChanged,
    this.onPick,
  });
  final String label;

  /// Takes the wide picture of one instead of the titles.
  final void Function(SearchHit hit, String picture)? onPick;
  final List<SearchHit> value;
  final TitleFinder find;

  /// As they are kept.
  final ValueChanged<List<Object>> onChanged;
  @override
  State<TitlesField> createState() => _TitlesFieldState();
}

class _TitlesFieldState extends State<TitlesField> {
  late final search = SummonSearch(widget.find);

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void set(List<SearchHit> hits) =>
      widget.onChanged([for (final hit in hits) showJson(hit)]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: search,
    builder: (context, _) {
      final value = widget.value;
      final others = [
        for (final hit in search.found)
          if (hit.anime?.isAdult != true &&
              value.every((other) => other.key != hit.key))
            hit,
      ];
      Widget cover(SearchHit hit, {required bool on}) => Padding(
        padding: const EdgeInsets.only(right: 10),
        child: _Cover(
          hit,
          on: on,
          card: search.card(hit),
          onPressed: () {
            if (widget.onPick case final pick?) {
              final card = search.card(hit);
              return pick(
                hit,
                card.banner.isEmpty ? card.coverLarge : card.banner,
              );
            }
            set(
              on
                  ? [
                      for (final other in value)
                        if (other.key != hit.key) other,
                    ]
                  : [...value, hit],
            );
          },
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldLabel(widget.label),
          if (value.isNotEmpty)
            SizedBox(
              height: 126,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [for (final hit in value) cover(hit, on: true)],
              ),
            ),
          SummonField(search),
          const SizedBox(height: KageSpace.s3),
          if (search.error case final error?)
            Text(
              catalogMessage(error, tr('Titles could not be loaded.')),
              style: uiStyle(context, color: danger),
            )
          else
            SizedBox(
              height: 126,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [for (final hit in others) cover(hit, on: false)],
              ),
            ),
        ],
      );
    },
  );
}

class _Cover extends StatelessWidget {
  const _Cover(
    this.hit, {
    required this.on,
    required this.card,
    required this.onPressed,
  });
  final SearchHit hit;
  final bool on;
  final Anime card;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => FocusBox(
    key: ValueKey('title-${hit.key}'),
    toggled: on,
    semanticLabel: hit.names.first,
    radius: KageRadius.poster,
    frameGap: 1,
    onPressed: onPressed,
    child: SizedBox(
      width: 80,
      height: 116,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(KageRadius.sm),
            child: CoverImage(card.cover, width: 80, height: 116),
          ),
          if (on)
            const Positioned(right: 5, top: 5, child: SealCheck(size: 24)),
        ],
      ),
    ),
  );
}

/// The field of [setting] on [block], or null for one that goes elsewhere.
Widget? settingField(
  Setting setting,
  Block block, {
  required Tongues tongues,
  required TitleFinder find,
  required void Function(Object? value, {bool slides}) put,
  required Widget Function(EffectSetting setting) effect,
}) {
  final key = ValueKey('${block.id} ${setting.key}');
  final label = tr(setting.label);
  return switch (setting) {
    WordsSetting(:final short) => WordsField(
      key: key,
      label: label,
      value: block.said(setting.key),
      short: short,
      most: short ? (setting.key == 'link' ? 300 : 4) : 200,
      tongues: tongues,
      onChanged: (said) => put(
        said.empty ? null : (short ? said.now : said.toJson()),
        slides: true,
      ),
    ),
    NumberSetting(:final least, :final most, :final step) => NumberField(
      key: key,
      label: label,
      value: block.number(setting.key),
      least: least,
      most: most,
      step: step,
      onChanged: (value) => put(value, slides: true),
    ),
    SwitchSetting() => SwitchField(
      key: key,
      label: label,
      value: block.on(setting.key),
      onChanged: put,
    ),
    ChoiceSetting(:final choices) => ChoiceField(
      key: key,
      label: label,
      choices: trAll(choices),
      value: block.choice(setting.key),
      onChanged: put,
    ),
    SeveralSetting(:final choices) => SeveralField(
      key: key,
      label: label,
      choices: choices,
      value: block.several(setting.key),
      onChanged: put,
    ),
    TitlesSetting() => TitlesField(
      key: key,
      label: label,
      value: block.shows(setting.key),
      find: find,
      onChanged: put,
    ),
    MomentSetting() => MomentField(
      key: key,
      label: label,
      value: block.moment(setting.key),
      onChanged: (at) => put(at == 0 ? null : at),
    ),
    EffectSetting() => effect(setting),
    ColorSetting() => null,
  };
}
