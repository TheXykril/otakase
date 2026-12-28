import 'dart:ui' show Color;

import 'effects.dart';
import 'house.dart';
import 'models.dart' show Json;

/// How the ruler dresses one thing they send: a message, a question, the
/// night market or the fireworks. What is left out looks as it does by itself.
class Finish {
  const Finish({
    this.ground,
    this.ink,
    this.colors = const [],
    this.effect,
    this.words = Said.none,
  });

  static Finish read(Object? json) => json is! Map
      ? plain
      : Finish(
          ground: readColor(json['ground']),
          ink: readColor(json['ink']),
          colors: [
            if (json['colors'] case final List colors)
              for (final color in colors.take(Effect.mostColors))
                ?readColor(color),
          ],
          effect: Effect.read(json['effect']),
          words: Said.read(json['words']),
        );

  static const plain = Finish();

  /// The colour behind it, and the one its gold is in.
  final Color? ground, ink;

  /// Those of the fireworks.
  final List<Color> colors;

  /// What moves over it.
  final Effect? effect;

  /// A line of the ruler's own beside it.
  final Said words;

  bool get empty =>
      ground == null &&
      ink == null &&
      colors.isEmpty &&
      effect == null &&
      words.empty;

  Json toJson() => {
    if (ground case final color?) 'ground': hexOf(color),
    if (ink case final color?) 'ink': hexOf(color),
    if (colors.isNotEmpty) 'colors': [...colors.map(hexOf)],
    'effect': ?effect?.toJson(),
    if (!words.empty) 'words': words.toJson(),
  };

  Finish copy({
    Color? Function()? ground,
    Color? Function()? ink,
    List<Color>? colors,
    Effect? Function()? effect,
    Said? words,
  }) => Finish(
    ground: ground == null ? this.ground : ground(),
    ink: ink == null ? this.ink : ink(),
    colors: colors ?? this.colors,
    effect: effect == null ? this.effect : effect(),
    words: words ?? this.words,
  );
}
