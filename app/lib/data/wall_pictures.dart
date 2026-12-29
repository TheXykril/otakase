import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show HSVColor;
import 'package:http/http.dart' as http;

import 'app_log.dart';
import 'picture_cache.dart';
import 'steady_client.dart';
import 'wall_plan.dart';

/// The pictures of a show: its poster upright and its wide one.
class WallImages {
  const WallImages({this.poster, this.wide, this.tone});
  final ui.Image? poster, wide;

  /// The show's strongest colour, or null when it has none.
  final ui.Color? tone;
  bool get none => poster == null && wide == null;
  void dispose() {
    poster?.dispose();
    wide?.dispose();
  }
}

/// Looks for large pictures. AniList's covers are 460 wide at most, so an
/// anime's come from TheTVDB where ani.zip knows it.
class WallPictures {
  WallPictures({http.Client? client})
    : client = client ?? SteadyClient(http.Client(), retries: 1);
  final http.Client client;
  final _found = <int, ({String poster, String wide})>{};

  /// The poster of [show], and where it is [wide] too its wide picture. That
  /// one alone when there is no poster.
  Future<WallImages> load(WallShow show, {bool wide = false}) async {
    final large = await _large(show.anilist);
    final poster = await _first([large.poster, show.poster]);
    return WallImages(
      poster: poster,
      wide: wide || poster == null
          // An anime's own wide picture on AniList is a low strip.
          ? await _first([
              large.wide,
              if (poster == null || show.anilist == 0) show.wide,
            ])
          : null,
      tone: poster == null ? null : await toneOf(poster),
    );
  }

  /// The strongest colour of a picture, or null for a grey one.
  static Future<ui.Color?> toneOf(ui.Image image) async {
    const side = 24;
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final small = await picture.toImage(side, side);
    picture.dispose();
    final data = await small.toByteData();
    small.dispose();
    if (data == null) return null;
    // Twelve parts of the colour wheel; the fullest one wins.
    final weight = List.filled(12, .0);
    final sums = List.generate(12, (_) => [.0, .0, .0]);
    for (var i = 0; i < side * side * 4; i += 4) {
      final r = data.getUint8(i) / 255,
          g = data.getUint8(i + 1) / 255,
          b = data.getUint8(i + 2) / 255;
      final colour = HSVColor.fromColor(
        ui.Color.from(alpha: 1, red: r, green: g, blue: b),
      );
      final w = colour.saturation * colour.saturation * colour.value;
      final part = (colour.hue ~/ 30) % 12;
      weight[part] += w;
      for (final (k, v) in [r, g, b].indexed) {
        sums[part][k] += v * w;
      }
    }
    var best = 0;
    for (var i = 1; i < 12; i++) {
      if (weight[i] > weight[best]) best = i;
    }
    final total = weight[best];
    if (total < side * side * .01) return null;
    return ui.Color.from(
      alpha: 1,
      red: sums[best][0] / total,
      green: sums[best][1] / total,
      blue: sums[best][2] / total,
    );
  }

  Future<({String poster, String wide})> _large(int id) async {
    if (id <= 0) return (poster: '', wide: '');
    if (_found[id] case final found?) return found;
    try {
      final answer = await client
          .get(Uri.https('api.ani.zip', '/mappings', {'anilist_id': '$id'}))
          .timeout(const Duration(seconds: 8));
      if (answer.statusCode != 200) return (poster: '', wide: '');
      final json = await compute(_read, answer.bodyBytes);
      return _found[id] = json;
    } catch (caught) {
      logCaught('wallpaper', caught);
      return (poster: '', wide: '');
    }
  }

  static ({String poster, String wide}) _read(Uint8List body) {
    final images = (jsonDecode(utf8.decode(body)) as Map)['images'];
    String of(String type) => switch (images) {
      final List list =>
        list
                .whereType<Map>()
                .where((i) => i['coverType'] == type)
                .map((i) => i['url'])
                .whereType<String>()
                .where((url) => url.startsWith('https://'))
                .firstOrNull ??
            '',
      _ => '',
    };
    return (poster: of('Poster'), wide: of('Fanart'));
  }

  Future<ui.Image?> _first(List<String> urls) async {
    for (final url in urls) {
      if (url.isEmpty) continue;
      try {
        return await picture(url);
      } catch (caught) {
        logCaught('wallpaper', caught);
      }
    }
    return null;
  }

  Future<ui.Image> picture(String url) async {
    final file = await pictures.getSingleFile(url);
    final codec = await ui.instantiateImageCodec(await file.readAsBytes());
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }
}
