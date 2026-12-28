import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../desktop/player_bar.dart';
import 'components.dart';
import 'seal_controls.dart';
import '../words/words.dart';

class KageSeekSlider extends StatefulWidget {
  const KageSeekSlider({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
    required this.onChangeStart,
    required this.onChangeEnd,
    this.onStep,
    this.spoken,
    this.inactiveColor = trackRest,
    this.brush = false,
  });
  final double value, max;

  /// Colour of the rail after the thumb. The desktop player paints its own
  /// rail under the slider and passes a clear colour here.
  final Color inactiveColor;

  /// A stroke that gets thicker, for how loud something is.
  final bool brush;
  final ValueChanged<double> onChanged, onChangeStart, onChangeEnd;

  /// Left and Right on the focused timebar: -1 or 1, and whether the key
  /// is held. Without it they move the slider by a twentieth of the
  /// length, minutes in a film.
  final void Function(int direction, bool held)? onStep;

  /// What a screen reader says for a value, instead of a time.
  final String Function(double value)? spoken;
  @override
  State<KageSeekSlider> createState() => _KageSeekSliderState();
}

class _KageSeekSliderState extends State<KageSeekSlider> {
  late final focus = FocusNode(debugLabel: 'Timebar', onKeyEvent: key);

  /// The focused slider sees keys first, before its own arrow shortcuts.
  KeyEventResult key(FocusNode _, KeyEvent event) {
    final step = widget.onStep;
    if (step == null || (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (direction == 0) return KeyEventResult.ignored;
    step(direction, event is KeyRepeatEvent);
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SliderTheme(
    data: SliderTheme.of(context).copyWith(
      trackHeight: 5,
      activeTrackColor: context.accent,
      inactiveTrackColor: widget.inactiveColor,
      thumbColor: context.accent,
      thumbShape: const SealThumb(),
      trackShape: widget.brush ? const BrushTrack(inset: 20) : null,
    ),
    // Directional navigation: Left and Right seek, while Up and Down move
    // on to the controls around it. In the default mode the slider took
    // Up and Down too, so a TV remote got stuck on the timebar.
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(navigationMode: NavigationMode.directional),
      child: Slider(
        focusNode: focus,
        value: widget.value,
        max: widget.max,
        onChanged: widget.onChanged,
        onChangeStart: widget.onChangeStart,
        onChangeEnd: widget.onChangeEnd,
        // In steps of ten seconds: a screen reader resting here would read
        // out every second otherwise.
        semanticFormatterCallback:
            widget.spoken ??
            (value) => tr('Position {time} of {total}', {
              'time': DesktopPlayerBar.time(
                Duration(seconds: value ~/ 10000 * 10),
              ),
              'total': DesktopPlayerBar.time(
                Duration(milliseconds: widget.max.round()),
              ),
            }),
      ),
    ),
  );
}
