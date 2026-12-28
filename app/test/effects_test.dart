import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/effects.dart';
import 'package:otakase/ui/effect_shapes.dart';
import 'package:otakase/ui/effects.dart';

void main() {
  void draw(Effect effect, {double seconds = 7.3}) {
    final recorder = PictureRecorder();
    EffectArt.of(effect).paint(
      Canvas(recorder),
      const Size(390, 600),
      seconds,
      touches: [
        for (var i = 0; i < 6; i++)
          (at: Offset(60 + i * 40, 200), seconds: seconds - i * .1, id: i),
      ],
    );
    recorder.endRecording().dispose();
  }

  test('what is odd in an effect is put right or left out', () {
    expect(Effect.read(const {'shape': 'dragon', 'motion': 'fall'}), isNull);
    expect(Effect.read(const {'shape': 'dot', 'motion': 'think'}), isNull);
    expect(Effect.read(const {'light': 'black hole'}), isNull);
    expect(Effect.read(3), isNull);
    final effect = Effect.read({
      'shape': 'dot',
      'motion': 'fall',
      'n': 1e9,
      'size': -4,
      'speed': double.nan,
      'colors': [for (var i = 0; i < 30; i++) '#ffffff', 'pink'],
    })!;
    expect(effect.n, 300);
    expect(effect.size, 1);
    expect(effect.speed, 1);
    expect(effect.colors, hasLength(Effect.mostColors));
  });

  test('an effect comes through as it was sent', () {
    for (final effect in readyEffects.values) {
      expect(
        Effect.read(effect.toJson())!.toJson(),
        effect.toJson(),
        reason: effect.name,
      );
    }
  });

  testWidgets('every ready effect draws, at the start and later', (_) async {
    for (final effect in readyEffects.values) {
      draw(effect, seconds: 0);
      draw(effect);
      draw(effect, seconds: 86400);
    }
  });

  testWidgets('every shape moves in every way', (_) async {
    for (final shape in shapeNames.keys) {
      draw(Effect(shape: shape, text: '任せ'));
    }
    for (final motion in motionNames.keys) {
      draw(Effect(motion: motion));
    }
  });

  test('a drawing of the ruler’s own is read', () {
    final box = svgPath('M-1 -1h2v2h-2z').getBounds();
    expect(box, const Rect.fromLTRB(-1, -1, 1, 1));
    expect(svgPath('M0,0 L1-1 .5.5').getBounds().top, -1);
    expect(() => svgPath('M0 0 L1'), throwsFormatException);
    expect(() => svgPath('hello'), throwsFormatException);
  });

  testWidgets('a broken drawing does not take the page down', (_) async {
    for (final path in ['M0 0 L1', 'hello', '']) {
      draw(Effect(shape: 'dot', path: path));
    }
  });
}
