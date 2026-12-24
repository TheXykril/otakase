import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../desktop/player_bar.dart';
import 'components.dart';

class EpisodeProgressThread extends StatelessWidget {
  const EpisodeProgressThread({
    super.key,
    required this.episode,
    required this.current,
    required this.started,
    required this.x,
    required this.child,
  });
  final int episode, current;
  final bool started;
  final double x;
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      if (started && episode <= current)
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: EpisodeThreadPainter(
                episode: episode,
                current: current,
                x: x,
              ),
            ),
          ),
        ),
      if (started && episode == current)
        Positioned(
          left: x - 3.5,
          top: 0,
          bottom: 0,
          width: 7,
          child: IgnorePointer(
            child: Center(
              child: Container(
                key: ValueKey('episode-thread-node-$episode'),
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: shu,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class EpisodeThreadPainter extends CustomPainter {
  const EpisodeThreadPainter({
    required this.episode,
    required this.current,
    required this.x,
  });
  final int episode, current;
  final double x;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(x, episode == 1 ? size.height / 2 : 0),
      Offset(x, episode == current ? size.height / 2 : size.height),
      Paint()
        ..color = shu
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(EpisodeThreadPainter old) =>
      old.episode != episode || old.current != current || old.x != x;
}

class KageSeekSlider extends StatefulWidget {
  const KageSeekSlider({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
    required this.onChangeStart,
    required this.onChangeEnd,
    this.onStep,
    this.inactiveColor = trackRest,
  });
  final double value, max;

  /// Colour of the rail after the thumb. The desktop player paints its own
  /// rail under the slider and passes a clear colour here.
  final Color inactiveColor;
  final ValueChanged<double> onChanged, onChangeStart, onChangeEnd;

  /// Left and Right on the focused timebar: -1 or 1, and whether the key
  /// is held. Without it they move the slider by a twentieth of the
  /// length, minutes in a film.
  final void Function(int direction, bool held)? onStep;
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
      activeTrackColor: shu,
      inactiveTrackColor: widget.inactiveColor,
      thumbShape: const _ThreadThumb(),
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
        semanticFormatterCallback: (value) =>
            'Position ${DesktopPlayerBar.time(Duration(seconds: value ~/ 10000 * 10))}'
            ' of ${DesktopPlayerBar.time(Duration(milliseconds: widget.max.round()))}',
      ),
    ),
  );
}

class _ThreadThumb extends SliderComponentShape {
  const _ThreadThumb();
  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(13);
  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    context.canvas.drawCircle(center, 6.5, Paint()..color = fgBright);
    context.canvas.drawCircle(
      center,
      5.5,
      Paint()
        ..color = shu
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }
}
