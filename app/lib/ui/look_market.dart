import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'look_scenes.dart';
import 'tokens.dart';

/// The app while the night market stands on Home: the light of its lanterns
/// on the ground, and sparks that rise from the stalls.
class MarketScene extends LookScene {
  const MarketScene();

  @override
  void back(Canvas canvas, LookPage page) {
    final middle = Offset(page.width / 2, page.height * (page.wide ? .3 : .34));
    final far = math.max(page.width * .75, page.height * .5);
    canvas.drawRect(
      Offset.zero & page.size,
      Paint()
        ..shader = ui.Gradient.radial(
          middle,
          far,
          [
            MarketColors.glow,
            MarketColors.glow.withValues(alpha: .45),
            MarketColors.glow.withValues(alpha: 0),
          ],
          const [0, .5, 1],
        ),
    );
  }

  static final _sparks = Drift(
    count: 22,
    size: (3, 9),
    speed: (-14, -38),
    alpha: (.35, .95),
    wind: 7,
    sway: 10,
    spin: 1.1,
    kind: (near) => near > .55 ? 1 : 0,
    stamps: Stamps(2, 5, (canvas, kind, turn) {
      if (kind == 0) {
        canvas.drawCircle(
          Offset.zero,
          1,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              1,
              [
                sealGlint,
                MarketColors.spark,
                MarketColors.spark.withValues(alpha: 0),
              ],
              const [0, .3, 1],
            ),
        );
      } else {
        // A fleck of gold paper that turns over.
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: 1.3,
            height: .75 * (.2 + .8 * turn),
          ),
          Paint()..color = MarketColors.spark,
        );
      }
    }),
  );

  @override
  void move(Canvas canvas, LookPage page, double seconds, double strength) =>
      _sparks.paint(canvas, page, seconds, strength);
}
