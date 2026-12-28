import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/look_scenes.dart';
import 'package:otakase/ui/look_town.dart';
import 'package:otakase/ui/looks.dart';

// The town behind Home in each look of the year.
void main() {
  LookPage page({required bool wide, List<LookCard> cards = const []}) =>
      LookPage(
        wide ? const Size(1280, 720) : const Size(412, 915),
        wide: wide,
        header: 72,
        cards: cards,
      );

  Future<ui.Image> drawn(LookScene scene, LookPage page) {
    final recorder = ui.PictureRecorder();
    scene.back(Canvas(recorder), page);
    return recorder.endRecording().toImage(
      page.width.toInt(),
      page.height.toInt(),
    );
  }

  for (final look in AppLook.all) {
    for (final wide in [false, true]) {
      testWidgets('${look.name} stays dark ${wide ? 'on a TV' : 'on a phone'}', (
        tester,
      ) async {
        await tester.runAsync(() async {
          final on = page(wide: wide);
          final image = await drawn(look.scene!, on);
          final dots = (await image.toByteData())!;
          Color at(double x, double y) {
            final i = (y.toInt() * image.width + x.toInt()) * 4;
            return Color.fromARGB(
              255,
              dots.getUint8(i),
              dots.getUint8(i + 1),
              dots.getUint8(i + 2),
            );
          }

          // Behind the words of the banner, and below the town. Only the stars
          // are light there.
          var all = 0, bright = 0;
          for (var y = 0.0; y < on.height; y += 7) {
            if (y > on.ground - 100 * on.scale && y < on.ground + 40) continue;
            for (var x = 4.0; x < on.width * .45; x += 9) {
              all++;
              if (1.05 / (at(x, y).computeLuminance() + .05) < 4.5) bright++;
            }
          }
          expect(bright / all, lessThan(.02));
          image.dispose();
        });
      });
    }
  }

  test('fireworks leave the cards alone', () {
    final free = besideCards(
      page(
        wide: false,
        cards: [
          (
            edge: RRect.fromRectXY(
              const Rect.fromLTWH(20, 90, 372, 290),
              16,
              16,
            ),
            seed: 1,
          ),
        ],
      ),
    );
    expect(free.contains(const Offset(200, 200)), isFalse);
    expect(free.contains(const Offset(200, 40)), isTrue);
    expect(free.contains(const Offset(200, 420)), isTrue);
  });
}
