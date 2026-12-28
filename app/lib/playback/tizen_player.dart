import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart' hide VideoTrack;
import 'package:media_kit/media_kit.dart' as kit show VideoTrack;
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:video_player_tizen/video_player_tizen.dart';

import '../data/app_log.dart';
import 'ass_overlay.dart';
import 'subtitle_cues.dart';
import 'tizen_core.dart';

/// Playback on Samsung TVs, through the TV's own player. mpv does not run
/// there; this stands in for it behind media_kit's [Player], so the app's
/// player page is the same everywhere.
///
/// The TV draws the video into a texture and nothing else: subtitle files are
/// drawn here, ASS by libass ([AssOverlay]) and other kinds as text. What is
/// embedded in a video file cannot be read.
///
/// Its player sends no headers of ours. The core therefore gives this TV
/// addresses of its own relay (mobilecore/samsung_tv.go).
///
/// Those are on 127.0.0.1, which web apps on TVs with Tizen 9 or newer cannot
/// reach. Whether this player can is not known, so a video that will not open
/// there is asked for at the TV's address in the home network as well, where
/// the relay also answers.
class TizenPlayer extends PlatformPlayer {
  TizenPlayer({
    super.configuration = const PlayerConfiguration(),
    VideoPlayerPlatform? video,
    Future<String?> Function()? homeAddress,
  }) : _video = video ?? VideoPlayerTizen(),
       _homeAddress = homeAddress ?? _findHomeAddress {
    completer.complete();
  }

  final VideoPlayerPlatform _video;
  final Future<String?> Function() _homeAddress;

  /// Which address the next video is asked for at, and whether one has played
  /// from there. They hold until the app closes.
  @visibleForTesting
  static bool atHome = false, proven = false;

  /// Setting the plugin up closes every open player, so once is enough.
  static bool _setUp = false;

  /// The texture on screen and its width by height.
  final picture = ValueNotifier<({int id, double shape})?>(null);

  /// The line of a subtitle file shown now, unless it is an ASS one.
  final line = ValueNotifier<String>('');
  final ass = ValueNotifier<AssOverlay?>(null);
  final look = ValueNotifier<SubtitleLook>(const SubtitleLook());

  /// Counts what is opened, so an answer about an earlier video is dropped.
  int _run = 0;
  int? _id;
  bool _loaded = false, _disposed = false;

  /// Whether it plays or will, once loaded.
  bool _wanted = false;
  StreamSubscription<VideoEvent>? _events;
  Timer? _poll, _draw;
  int _subtitle = 0;

  /// Runs since the position last changed.
  final _still = Stopwatch();
  Duration? _target;
  Future<void>? _seeking;

  /// The quality asked for: 'max', 'min' or bits per second.
  String _quality = 'max';

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    await stop();
    final media = playable is Playlist
        ? playable.medias[playable.index]
        : playable as Media;
    _wanted = play;
    _playing(play);
    _buffering(true);
    _own = _isOwn(media.uri);
    _again = _own && !proven;
    await _create(_run, media);
  }

  /// Whether the video being opened comes from the core on this TV, and may
  /// still be asked for at the other address.
  bool _own = false, _again = false;

  static bool _isOwn(String uri) => Uri.tryParse(uri)?.host == '127.0.0.1';

  static Future<String?> _findHomeAddress() async {
    try {
      final found = await NetworkInterface.list(type: InternetAddressType.IPv4);
      return found.firstOrNull?.addresses.firstOrNull?.address;
    } on SocketException {
      return null;
    }
  }

  Future<String> _addressOf(String uri) async {
    final home = atHome && _isOwn(uri) ? await _homeAddress() : null;
    return home == null ? uri : '${Uri.parse(uri).replace(host: home)}';
  }

  Future<void> _create(int run, Media media) async {
    try {
      if (!_setUp) {
        await _video.init();
        _setUp = true;
      }
      final uri = await _addressOf(media.uri);
      if (run != _run) return;
      final id = await _video.createWithOptions(
        VideoCreationOptions(
          dataSource: DataSource(
            sourceType: media.uri.startsWith('http')
                ? DataSourceType.network
                : DataSourceType.file,
            uri: uri,
            httpHeaders: media.httpHeaders ?? const {},
          ),
          viewType: VideoViewType.textureView,
        ),
      );
      if (id == null) throw PlatformException(code: 'no player');
      if (run != _run) return await _video.dispose(id);
      _id = id;
      _events = _video
          .videoEventsFor(id)
          .listen(
            (e) => unawaited(_event(id, run, e)),
            onError: (Object e) => _failed(run, media, e),
          );
    } on PlatformException catch (e) {
      _failed(run, media, e);
    }
  }

  void _failed(int run, Media media, Object error) {
    if (run != _run) return;
    final uri = media.uri;
    final reason = error is PlatformException
        ? '${error.code}: ${error.message}'
        : '$error';
    if (_again && !_loaded) {
      _again = false;
      atHome = !atHome;
      appLog(
        'tv player',
        'did not open, $reason. Now at '
            '${atHome ? "the TV's home address" : '127.0.0.1'}',
      );
      unawaited(_reopen(run, media));
      return;
    }
    appLog('tv player', '${_loaded ? 'stopped' : 'did not open'}, $reason');
    if (errorController.isClosed) return;
    // mpv's words, which the app knows for a copy that will not open.
    errorController.add(_loaded ? reason : 'Failed to open $uri: $reason');
    // Another app took the TV's player.
    if (_loaded &&
        error is PlatformException &&
        error.code == 'Interrupted error') {
      _wanted = false;
      _playing(false);
    }
  }

  Future<void> _reopen(int run, Media media) async {
    final id = _id;
    _id = null;
    unawaited(_events?.cancel());
    _events = null;
    if (id != null) await _try('close', () => _video.dispose(id));
    if (run == _run) await _create(run, media);
  }

  Future<void> _event(int id, int run, VideoEvent event) async {
    if (run != _run || id != _id) return;
    switch (event.eventType) {
      case VideoEventType.initialized:
        if (_loaded) return;
        _loaded = true;
        if (_own && !proven) {
          proven = true;
          appLog(
            'tv player',
            'plays from ${atHome ? "the TV's home address" : '127.0.0.1'}',
          );
        }
        final size = event.size ?? Size.zero;
        picture.value = (
          id: id,
          shape: size.isEmpty ? 16 / 9 : size.width / size.height,
        );
        await _try('volume', () => _video.setVolume(id, state.volume / 100));
        await _limitQuality();
        await _readTracks(id, run);
        if (run != _run) return;
        // It says 1 ms when it does not know, as for a live channel.
        final length = event.duration ?? Duration.zero;
        if (length > const Duration(milliseconds: 1)) {
          state = state.copyWith(duration: length);
          durationController.add(length);
        }
        _buffering(false);
        if (_wanted) await _start();
      case VideoEventType.completed:
        _poll?.cancel();
        _wanted = false;
        _playing(false);
        _buffering(false);
        _completed(true);
      default:
    }
  }

  /// Runs a call to the TV that playback can do without.
  Future<void> _try(String what, Future<void> Function() call) async {
    try {
      await call();
    } on PlatformException catch (e) {
      appLog('tv player', '$what refused, ${e.code}: ${e.message}');
    }
  }

  Future<void> _readTracks(int id, int run) async {
    await _try('audio tracks', () async {
      final found = await _video.getAudioTracks(id);
      if (run != _run) return;
      final audio = [
        for (final t in found)
          AudioTrack(
            t.id,
            t.label,
            const {'', 'und', 'unknown'}.contains(t.language ?? '')
                ? null
                : t.language,
          ),
      ];
      final chosen = found.indexWhere((t) => t.isSelected);
      state = state.copyWith(
        tracks: Tracks(
          audio: [AudioTrack.auto(), AudioTrack.no(), ...audio],
          subtitle: [SubtitleTrack.auto(), SubtitleTrack.no()],
          video: [kit.VideoTrack.auto(), kit.VideoTrack.no()],
        ),
        track: state.track.copyWith(audio: chosen < 0 ? null : audio[chosen]),
      );
      tracksController.add(state.tracks);
      trackController.add(state.track);
    });
  }

  Future<void> _start() async {
    final id = _id;
    if (id == null) return;
    await _try('play', () => _video.play(id));
    // Only a video that plays takes a speed.
    if (state.rate != 1) {
      await _try('speed', () => _video.setPlaybackSpeed(id, state.rate));
    }
    _still
      ..reset()
      ..start();
    _poll?.cancel();
    _poll = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => unawaited(_look(id)),
    );
  }

  /// The TV tells neither where it is nor that it waits for data.
  Future<void> _look(int id) async {
    if (_seeking != null) return;
    final Duration at;
    try {
      at = await _video.getPosition(id);
    } on PlatformException {
      return;
    }
    if (id != _id || _seeking != null) return;
    if (at != state.position) {
      _moved(at);
      _buffering(false);
    } else if (state.playing && _still.elapsed > const Duration(seconds: 1)) {
      _buffering(true);
    }
  }

  void _moved(Duration at) {
    _still
      ..reset()
      ..start();
    if (_disposed) return;
    state = state.copyWith(position: at);
    positionController.add(at);
  }

  void _playing(bool value) {
    if (_disposed) return;
    state = state.copyWith(playing: value);
    playingController.add(value);
  }

  void _buffering(bool value) {
    if (_disposed) return;
    state = state.copyWith(buffering: value);
    bufferingController.add(value);
  }

  void _completed(bool value) {
    if (_disposed) return;
    state = state.copyWith(completed: value);
    completedController.add(value);
  }

  @override
  Future<void> play() async {
    _wanted = true;
    _playing(true);
    if (_loaded) await _start();
  }

  @override
  Future<void> pause() async {
    _wanted = false;
    _playing(false);
    _poll?.cancel();
    final id = _id;
    if (id != null && _loaded) await _try('pause', () => _video.pause(id));
  }

  @override
  Future<void> playOrPause() => state.playing ? pause() : play();

  /// The TV takes one jump at a time and never answers for one that another
  /// replaced, so only the newest waits.
  @override
  Future<void> seek(Duration duration) async {
    final id = _id;
    if (id == null || !_loaded) return;
    _target = duration;
    _completed(false);
    _moved(duration);
    final running = _seeking;
    if (running != null) return running;
    final seeking = _seek(id);
    _seeking = seeking;
    await seeking;
    if (identical(_seeking, seeking)) _seeking = null;
  }

  Future<void> _seek(int id) async {
    // It jumps at normal speed only.
    final rate = state.rate;
    if (rate != 1) await _try('speed', () => _video.setPlaybackSpeed(id, 1));
    while (_target != null && id == _id) {
      final to = _target!;
      _target = null;
      try {
        await _video.seekTo(id, to).timeout(const Duration(seconds: 15));
      } on PlatformException catch (e) {
        appLog('tv player', 'seek refused, ${e.code}: ${e.message}');
      } on TimeoutException {
        appLog('tv player', 'seek to ${to.inSeconds} s was not answered');
      }
    }
    if (rate != 1 && id == _id && _wanted) {
      await _try('speed', () => _video.setPlaybackSpeed(id, rate));
    }
  }

  @override
  Future<void> stop() async {
    _run++;
    final id = _id;
    // Given up on before it opened: maybe the TV waits for an address that
    // never answers, so the next one goes the other way.
    if (id != null && !_loaded && _again) atHome = !atHome;
    _id = null;
    _loaded = false;
    _wanted = false;
    _target = null;
    _seeking = null;
    _poll?.cancel();
    _clearSubtitles();
    picture.value = null;
    state = PlayerState(volume: state.volume, rate: state.rate);
    if (!_disposed) {
      playingController.add(false);
      completedController.add(false);
      positionController.add(Duration.zero);
      durationController.add(Duration.zero);
      bufferingController.add(false);
    }
    unawaited(_events?.cancel());
    _events = null;
    if (id != null) await _try('close', () => _video.dispose(id));
  }

  @override
  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume);
    volumeController.add(volume);
    final id = _id;
    if (id != null && _loaded) {
      await _try('volume', () => _video.setVolume(id, volume / 100));
    }
  }

  @override
  Future<void> setRate(double rate) async {
    final id = _id;
    if (id != null && _loaded && _wanted) {
      try {
        await _video.setPlaybackSpeed(id, rate);
      } on PlatformException catch (e) {
        appLog('tv player', 'speed refused, ${e.code}: ${e.message}');
        return;
      }
    }
    state = state.copyWith(rate: rate);
    rateController.add(rate);
  }

  @override
  Future<void> setAudioTrack(AudioTrack track) async {
    final id = _id;
    if (id == null || !state.tracks.audio.contains(track)) return;
    if (track.id == 'auto' || track.id == 'no') return;
    await _try('audio track', () async {
      await _video.selectAudioTrack(id, track.id);
      state = state.copyWith(track: state.track.copyWith(audio: track));
      trackController.add(state.track);
    });
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    _clearSubtitles();
    state = state.copyWith(track: state.track.copyWith(subtitle: track));
    trackController.add(state.track);
    if (!track.data && !track.uri) return;
    final request = _subtitle;
    final text = track.data ? track.id : await _load(track.id);
    if (request != _subtitle) return;
    if (looksLikeAss(text)) {
      final overlay = await AssOverlay.create(
        tizenLibrary('libotakase_ass.so'),
        text,
      );
      if (request != _subtitle) return overlay?.dispose();
      if (overlay != null) {
        ass.value = overlay;
        _draw = Timer.periodic(
          const Duration(milliseconds: 40),
          (_) => overlay.show(_now),
        );
        return;
      }
      appLog('tv player', 'libass did not load, subtitles are plain text');
    }
    final cues = SubtitleCues.parse(text);
    _draw = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => line.value = cues.at(_now),
    );
  }

  Future<String> _load(String address) async {
    final uri = Uri.parse(address);
    final bytes = uri.scheme.startsWith('http')
        ? (await http.get(uri).timeout(const Duration(seconds: 15))).bodyBytes
        : await File(uri.toFilePath()).readAsBytes();
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Where the video is, between two of the TV's answers too.
  Duration get _now {
    if (!state.playing || state.buffering || _seeking != null) {
      return state.position;
    }
    final since = _still.elapsedMicroseconds * state.rate;
    return state.position +
        Duration(microseconds: since.clamp(0, 1000000).round());
  }

  void _clearSubtitles() {
    _subtitle++;
    _draw?.cancel();
    line.value = '';
    ass.value?.dispose();
    ass.value = null;
  }

  /// Takes the mpv options that mean something here; the others are mpv's
  /// own business.
  Future<void> setProperty(String name, String value) async {
    if (name == 'hls-bitrate') {
      _quality = value;
      if (_loaded) await _limitQuality();
    } else {
      look.value = look.value.set(name, value);
    }
  }

  Future<void> _limitQuality() async {
    final id = _id;
    if (id == null || _quality == 'max') return;
    await _try('quality', () async {
      final tracks = await _video.getVideoTracks(id);
      final rates = [
        for (final t in tracks)
          if (t.bitrate case final int rate) rate,
      ]..sort();
      if (rates.isEmpty) return;
      final limit = int.tryParse(_quality) ?? rates.first;
      final fits = rates.lastWhere(
        (r) => r <= limit,
        orElse: () => rates.first,
      );
      await _video.selectVideoTrack(
        id,
        tracks.firstWhere((t) => t.bitrate == fits),
      );
    });
  }

  @override
  Future<Uint8List?> screenshot({
    String? format = 'image/jpeg',
    bool includeLibassSubtitles = false,
  }) async => null;

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    await super.dispose();
  }
}

/// How subtitles look, from the mpv options of the same settings. Sizes are
/// for a screen 720 high, as mpv counts them.
class SubtitleLook {
  const SubtitleLook({
    this.shown = true,
    this.size = 44,
    this.colour = Colors.white,
    this.back = Colors.transparent,
    this.outline = 2,
    this.position = 100,
  });
  final bool shown;
  final double size, outline, position;
  final Color colour, back;

  SubtitleLook set(String name, String value) {
    final number = double.tryParse(value);
    return SubtitleLook(
      shown: name == 'sub-visibility' ? value == 'yes' : shown,
      size: name == 'sub-font-size' ? number ?? size : size,
      outline: name == 'sub-border-size' ? number ?? outline : outline,
      position: name == 'sub-pos' ? number ?? position : position,
      colour: name == 'sub-color' ? _colour(value) ?? colour : colour,
      back: name == 'sub-back-color' ? _colour(value) ?? back : back,
    );
  }

  /// #RRGGBB or #AARRGGBB.
  static Color? _colour(String value) {
    final hex = value.replaceFirst('#', '');
    final number = int.tryParse(hex, radix: 16);
    return number == null
        ? null
        : Color(hex.length > 6 ? number : 0xFF000000 | number);
  }
}

/// The picture of a [TizenPlayer] with its subtitles.
class TizenPicture extends StatelessWidget {
  const TizenPicture(this.player, {super.key});
  final TizenPlayer player;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: ListenableBuilder(
      listenable: Listenable.merge([player.picture, player.look]),
      builder: (context, _) {
        final picture = player.picture.value, look = player.look.value;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (picture != null)
              Center(
                child: AspectRatio(
                  aspectRatio: picture.shape,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Texture(textureId: picture.id),
                      if (look.shown)
                        ValueListenableBuilder<AssOverlay?>(
                          valueListenable: player.ass,
                          builder: (_, overlay, _) => overlay == null
                              ? const SizedBox.shrink()
                              : AssLayer(overlay),
                        ),
                    ],
                  ),
                ),
              ),
            if (look.shown)
              ValueListenableBuilder<String>(
                valueListenable: player.line,
                builder: (_, text, _) =>
                    text.isEmpty ? const SizedBox.shrink() : _Line(text, look),
              ),
          ],
        );
      },
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.text, this.look);
  final String text;
  final SubtitleLook look;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = box.maxHeight / 720;
      final edge = look.outline * scale;
      return Align(
        alignment: Alignment(0, (look.position / 50 - 1).clamp(-1, 1)),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 48 * scale,
            vertical: 22 * scale,
          ),
          child: ColoredBox(
            color: look.back,
            child: Text(
              text,
              textAlign: TextAlign.center,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: 'NotoSansJP',
                fontSize: look.size * scale,
                height: 1.25,
                color: look.colour,
                shadows: [
                  if (edge > 0)
                    for (final way in const [
                      Offset(1, 1),
                      Offset(-1, 1),
                      Offset(1, -1),
                      Offset(-1, -1),
                      Offset(0, 1.4),
                      Offset(0, -1.4),
                      Offset(1.4, 0),
                      Offset(-1.4, 0),
                    ])
                      Shadow(offset: way * edge * .7, blurRadius: edge * .5),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
