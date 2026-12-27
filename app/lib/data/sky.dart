// The sky around Home: its weather, and the hour as the sun has it.

import 'dart:math' as math;

import 'models.dart';
import '../words/words.dart';

enum SkyKind {
  clear('晴', 'Clear'),
  clouds('曇', 'Clouds'),
  rain('雨', 'Rain'),
  thunder('雷', 'Thunder'),
  snow('雪', 'Snow'),
  fog('霧', 'Fog');

  const SkyKind(this.kanji, this._label);
  final String kanji, _label;
  String get label => trAs('weather', _label);

  /// Whether something comes down.
  bool get falls => this == rain || this == thunder || this == snow;
}

class Weather {
  const Weather(this.kind, {this.much = 0, this.cloud = 0, this.wind = 0});

  /// The one the ruler sets.
  const Weather.ruled(this.kind)
    : much = 1,
      cloud = kind == SkyKind.clear
          ? .1
          : kind == SkyKind.fog
          ? .6
          : 1,
      wind = kind == SkyKind.thunder ? 45 : 15;

  /// Null for a weather that only a newer app has.
  static Weather? read(Object? json) {
    if (json is! Map) return null;
    final kind = SkyKind.values.asNameMap()[json['kind']];
    double share(Object? value) =>
        value is num ? value.toDouble().clamp(0.0, 1.0) : 0;
    return kind == null
        ? null
        : Weather(
            kind,
            much: share(json['much']),
            cloud: share(json['cloud']),
            wind: number(json['wind']),
          );
  }

  final SkyKind kind;

  /// How hard it rains or snows, how thick the fog is, and how much of the
  /// sky is covered.
  final double much, cloud;

  /// In kilometres an hour.
  final int wind;

  @override
  bool operator ==(Object other) =>
      other is Weather &&
      other.kind == kind &&
      other.much == much &&
      other.cloud == cloud &&
      other.wind == wind;

  @override
  int get hashCode => Object.hash(kind, much, cloud, wind);
}

/// The sky the ruler puts over every app. What it leaves out stays each
/// app's own.
class RuledSky {
  const RuledSky({this.kind, this.hour, this.until});

  /// Null for one with nothing this app knows.
  static RuledSky? read(Object? json) {
    if (json is! Map) return null;
    final kind = SkyKind.values.asNameMap()[json['kind']], hour = json['hour'];
    final until = json['until'];
    return kind == null && hour is! num
        ? null
        : RuledSky(
            kind: kind,
            hour: hour is num ? hour.toDouble() % 24 : null,
            until: until is num ? until.toInt() : null,
          );
  }

  final SkyKind? kind;

  /// An hour of [skyHour].
  final double? hour;

  /// When every app gets its own sky back, in milliseconds. Null stays until
  /// the ruler lets go.
  final int? until;

  bool onAt(int now) => until == null || now < until!;

  Json toJson() => {'kind': kind?.name, 'hour': hour, 'until': until};
}

/// When the sun rises, stands highest and sets on the clock of the sky.
const skyDawn = 6.2, skyNoon = 12.4, skyDusk = 18.3;

/// What an hour of the sky is called.
String skyHourLabel(double hour) => switch (hour) {
  < 4.8 || >= 20 => tr('Night'),
  < 7.4 => tr('Sunrise'),
  < 11 => tr('Morning'),
  < 14 => tr('Noon'),
  < 17 => tr('Afternoon'),
  _ => tr('Sunset'),
};

/// The hour of the sky over a place, from 0 to 24. Whatever the season, the
/// sun is up from [skyDawn] to [skyDusk] of it.
double skyHour(DateTime now, {required double lat, required double lon}) {
  double sin(double degrees) => math.sin(degrees * math.pi / 180);
  double cos(double degrees) => math.cos(degrees * math.pi / 180);
  const turn = 180 / math.pi;
  // Days since noon of the first of January 2000.
  final days =
      now.millisecondsSinceEpoch / Duration.millisecondsPerDay - 10957.5;
  final round = 357.529 + .98560028 * days;
  final along =
      280.459 + .98564736 * days + 1.915 * sin(round) + .02 * sin(2 * round);
  const tilt = 23.439;
  final right = math.atan2(cos(tilt) * sin(along), cos(along)) * turn;
  final high = math.asin(sin(tilt) * sin(along)) * turn;
  // How far the sun is past noon there, in degrees.
  final past =
      (280.46061837 + 360.98564737 * days + lon - right + 180) % 360 - 180;
  final flat = lat.clamp(-89.0, 89.0);
  final least = (sin(-.833) - sin(flat) * sin(high)) / (cos(flat) * cos(high));
  // It does not rise there today.
  if (least >= 1) return (21 + (past + 180) / 60) % 24;
  final half = least <= -1 ? 180.0 : math.acos(least) * turn;
  if (past.abs() <= half) {
    return skyNoon +
        past / half * (past < 0 ? skyNoon - skyDawn : skyDusk - skyNoon);
  }
  final night = (past - half) % 360 / (360 - 2 * half);
  return (skyDusk + night * (24 - skyDusk + skyDawn)) % 24;
}

/// What the sky around Home shows.
class SkyNow {
  const SkyNow(this.weather, this.hour, {this.ruled = false});
  final Weather weather;
  final double hour;

  /// Whether the ruler sent this weather. It goes over an event's look then.
  final bool ruled;

  /// How far it is day, from 0 to 1.
  double get day =>
      ((hour - 5.2) / 2.2).clamp(0.0, 1.0) *
      ((20 - hour) / 2.2).clamp(0.0, 1.0);

  @override
  bool operator ==(Object other) =>
      other is SkyNow &&
      other.weather == weather &&
      other.hour == hour &&
      other.ruled == ruled;

  @override
  int get hashCode => Object.hash(weather, hour, ruled);
}
