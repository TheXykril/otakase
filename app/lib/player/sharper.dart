import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import '../data/app_log.dart';
import '../data/store.dart';
import '../host.dart';
import '../ui/mpv.dart';
import 'picture_output.dart';

/// Which drawn pictures get sharper lines while they play.
enum SharperMode {
  off,

  /// Copies that are smaller than the screen.
  small,
  always;

  static SharperMode of(AppStore store) =>
      values.asNameMap()[store.text('SharperPicture')] ?? off;
}

/// How much of the filter runs, from the best to what most phones manage.
enum SharperStrength {
  best(['Clamp_Highlights', 'Restore_CNN_VL', 'Upscale_CNN_x2_VL']),
  strong(['Clamp_Highlights', 'Restore_CNN_M', 'Upscale_CNN_x2_M']),
  light(['Clamp_Highlights', 'Restore_CNN_S', 'Upscale_CNN_x2_S']);

  const SharperStrength(this.parts);
  final List<String> parts;
}

/// The size a [video] is drawn in to fill a [screen] with sharper lines, or
/// null when it is left as it is. Three times its size is the most that the
/// filter has something to add to.
Size? sharperSize(Size video, Size screen, SharperMode mode) {
  if (mode == SharperMode.off || video.isEmpty || screen.isEmpty) return null;
  final wide = Size(screen.longestSide, screen.shortestSide);
  final room = math.min(wide.width / video.width, wide.height / video.height);
  if (room <= 1.2) return mode == SharperMode.always ? video : null;
  final by = math.min(room, 3);
  return Size(
    (video.width * by / 2).round() * 2,
    (video.height * by / 2).round() * 2,
  );
}

/// The strength for a video of [pixels], when the device was too slow for the
/// strengths in [limits] with videos of that many pixels or more. Null when
/// nothing is left to try.
SharperStrength? sharperStrength(
  Map<String, Object?> limits,
  int pixels, {
  required SharperStrength from,
}) => SharperStrength.values
    .skip(from.index)
    .where((s) => pixels < (limits[s.name] as num? ?? double.infinity))
    .firstOrNull;

/// How a stretch of a video went.
enum SharperPace { fine, slow, stuck }

/// Judges a stretch by its [late] pictures, which came too late to be shown.
/// When next to none was shown the window is hidden, which says nothing about
/// the device.
SharperPace sharperPace(int late, Duration stretch, double fps) {
  final share = late / (stretch.inMilliseconds / 1000 * fps);
  if (share > .95 || share <= .1) return SharperPace.fine;
  return share > .3 ? SharperPace.stuck : SharperPace.slow;
}

/// Redraws the lines of drawn pictures while they play, with Anime4K. A
/// device that can't keep up gets the light filter, then none.
class SharperPicture extends ChangeNotifier {
  SharperPicture({
    required this.player,
    required VideoController controller,
    required this.store,
    required this.screen,
    required this.onTooSlow,
  }) : _output = PictureOutput(player, controller) {
    _sizes = player.stream.videoParams.listen((_) => unawaited(refresh()));
    store.addListener(_settingChanged);
  }

  final Player player;
  final AppStore store;

  /// The size of the whole screen in its own pixels.
  final Size Function() screen;

  /// Called when this device turned out to be too slow for any of it with the
  /// video that plays.
  final VoidCallback onTooSlow;
  final PictureOutput _output;
  late final StreamSubscription<VideoParams> _sizes;

  /// The strength in use, or null while the picture is left as it is.
  SharperStrength? get active => _active;
  SharperStrength? _active;
  SharperMode? _mode;
  Size? _drawn;
  bool _closed = false;

  /// On while the viewer compares, whatever the setting says.
  bool _trial = false;
  Future<void> _work = Future.value();

  /// The most this device keeps up with for the video that plays.
  SharperStrength? get _strength =>
      sharperStrength(
        _limits,
        _pixels,
        from: Host.android ? SharperStrength.light : SharperStrength.best,
      ) ??
      (_trial ? SharperStrength.light : null);

  Map<String, Object?> get _limits =>
      (store.value('SharperLimits') as Map? ?? {}).cast<String, Object?>();
  int get _pixels => (_video.width * _video.height).round();

  Size get _video {
    final p = player.state.videoParams;
    final size = Size((p.dw ?? 0).toDouble(), (p.dh ?? 0).toDouble());
    return (p.rotate ?? 0) % 180 == 0 ? size : size.flipped;
  }

  /// How many times larger the screen is than the video, 0 without one.
  double get room {
    final size = sharperSize(_video, screen(), SharperMode.small);
    return size == null ? 0 : size.height / _video.height;
  }

  /// The video's height as qualities are named, by its width where the
  /// picture is wider than a screen.
  int get quality => math.max(_video.height, _video.width * 9 / 16).round();

  void _settingChanged() {
    if (SharperMode.of(store) != _mode) unawaited(refresh());
  }

  /// Puts the filter on or takes it off, as the setting, the video and this
  /// device have it now.
  Future<void> refresh() => _work = _work.then((_) => _refresh());

  Future<void> _refresh() async {
    if (_closed) return;
    _mode = SharperMode.of(store);
    final mode = _trial ? SharperMode.always : _mode!, video = _video;
    if (video.isEmpty) return;
    final wanted = _strength;
    final size = wanted == null ? null : sharperSize(video, screen(), mode);
    final next = size == null ? null : wanted;
    if (next == _active && size == _drawn) {
      // Another video can be of another size.
      if (_output.taken) await _output.draw(size ?? video);
      return;
    }
    try {
      if (next != _active) {
        await player.mpvSet(
          'glsl-shaders',
          next == null ? '' : await _file(next),
        );
      }
      await _output.draw(size ?? video);
      _drawn = size;
      _active = next;
      appLog(
        'player',
        next == null
            ? 'sharper picture off'
            : 'sharper picture ${next.name}, ${video.width.round()}x'
                  '${video.height.round()} drawn as ${size!.width.round()}x'
                  '${size.height.round()}',
      );
    } catch (e) {
      logCaught('player', e);
    }
    _watch();
    if (!_closed) notifyListeners();
  }

  /// The filter in one file, which the player takes by its path.
  static Future<String> _file(SharperStrength strength) async {
    final text = StringBuffer();
    for (final part in strength.parts) {
      text.writeln(
        await rootBundle.loadString('assets/shaders/Anime4K_$part.glsl'),
      );
    }
    final folder = await getApplicationSupportDirectory();
    final file = File(
      '${folder.path}${Host.pathSeparator}anime4k-${strength.name}.glsl',
    );
    final wanted = text.toString();
    if (!await file.exists() || await file.readAsString() != wanted) {
      await file.writeAsString(wanted, flush: true);
    }
    return file.path;
  }

  /// Starts comparing: gives the picture as it is without the filter, null
  /// where the player can't hand it out, and puts the filter on.
  Future<Uint8List?> compare() async {
    await show(false);
    final before = await player.screenshot().timeout(
      const Duration(seconds: 5),
      onTimeout: () => null,
    );
    await show(true);
    _trial = true;
    await refresh();
    return before;
  }

  Future<void> compared() {
    _trial = false;
    return refresh();
  }

  /// Shows the picture with the filter that is on, or without it.
  Future<void> show(bool sharper) async {
    final on = _active;
    if (on == null) return;
    await player.mpvSet('glsl-shaders', sharper ? await _file(on) : '');
  }

  Timer? _pace;
  int? _late;
  int _slowStretches = 0;
  static const _stretch = Duration(seconds: 3);

  void _watch() {
    _pace?.cancel();
    _late = null;
    _slowStretches = 0;
    if (_active != null && !_closed) {
      _pace = Timer.periodic(_stretch, (_) => unawaited(_look()));
    }
  }

  Future<void> _look() async {
    final state = player.state;
    if (_trial || !state.playing || state.buffering || state.rate != 1) {
      _late = null;
      return;
    }
    final late = int.tryParse(await player.mpvGet('frame-drop-count') ?? '');
    final before = _late;
    _late = late;
    // The first stretch has the start of the filter in it.
    if (late == null || before == null || late < before || _closed) return;
    final fps =
        double.tryParse(await player.mpvGet('container-fps') ?? '') ?? 24;
    switch (sharperPace(late - before, _stretch, fps)) {
      case SharperPace.fine:
        _slowStretches = 0;
        return;
      case SharperPace.slow when ++_slowStretches < 2:
        return;
      case _:
    }
    final was = _active!;
    appLog('player', 'sharper picture ${was.name} is too slow here');
    await store.set('SharperLimits', {..._limits, was.name: _pixels});
    await refresh();
    if (_active == null && !_closed) onTooSlow();
  }

  void close() {
    _closed = true;
    _pace?.cancel();
    store.removeListener(_settingChanged);
    unawaited(_sizes.cancel());
    dispose();
  }
}

/// Turns the filter to [mode]. A device that was too slow gets another try.
Future<void> setSharper(AppStore store, SharperMode mode) async {
  await store.set('SharperLimits', <String, Object?>{});
  await store.set('SharperPicture', mode.name);
}
