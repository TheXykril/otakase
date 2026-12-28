import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide VideoTrack;
import 'package:otakase/playback/tizen_player.dart';
import 'package:otakase/player/copy_load.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Stands in for the TV: answers as its plugin does, and keeps what it was
/// asked.
class _TV extends VideoPlayerPlatform {
  final calls = <String>[];
  final opened = <DataSource>[];
  final events = <int, StreamController<VideoEvent>>{};
  final seeks = <Completer<void>>[];
  Duration position = Duration.zero;
  bool holdSeeks = false;

  @override
  Future<void> init() async => calls.add('init');
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    opened.add(options.dataSource);
    events[opened.length] = StreamController();
    return opened.length;
  }

  void loaded({Duration length = const Duration(minutes: 24)}) =>
      events[opened.length]!.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: length,
          size: const Size(1920, 800),
        ),
      );
  void refused() => events[opened.length]!.addError(
    PlatformException(code: 'Player error', message: 'Connection failed'),
  );
  void ended() => events[opened.length]!.add(
    VideoEvent(eventType: VideoEventType.completed),
  );

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async => calls.add('close $playerId');
  @override
  Future<void> play(int playerId) async => calls.add('play');
  @override
  Future<void> pause(int playerId) async => calls.add('pause');
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add('volume $volume');
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      calls.add('speed $speed');
  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Future<void> seekTo(int playerId, Duration position) {
    calls.add('seek ${position.inSeconds}');
    this.position = position;
    if (!holdSeeks) return Future.value();
    seeks.add(Completer());
    return seeks.last.future;
  }

  @override
  Future<List<VideoAudioTrack>> getAudioTracks(int playerId) async => const [
    VideoAudioTrack(id: '0', label: null, language: 'ja', isSelected: true),
    VideoAudioTrack(id: '1', label: null, language: 'und', isSelected: false),
  ];
  @override
  Future<void> selectAudioTrack(int playerId, String trackId) async =>
      calls.add('audio $trackId');
  @override
  Future<List<VideoTrack>> getVideoTracks(int playerId) async => const [
    VideoTrack(id: 'a', isSelected: true, bitrate: 6000000),
    VideoTrack(id: 'b', isSelected: false, bitrate: 1500000),
    VideoTrack(id: 'c', isSelected: false, bitrate: 3000000),
  ];
  @override
  Future<void> selectVideoTrack(int playerId, VideoTrack? track) async =>
      calls.add('quality ${track?.bitrate}');
}

void main() {
  const url = 'http://127.0.0.1:4000/a/1/index.m3u8';
  late _TV tv;
  late Player player;

  // Not in setUp: there it would live outside the test's own clock.
  void tvTest(String name, WidgetTesterCallback body) =>
      testWidgets(name, (tester) async {
        tv = _TV();
        TizenPlayer.atHome = TizenPlayer.proven = false;
        player = Player(
          platformPlayer: TizenPlayer(
            video: tv,
            homeAddress: () async => '192.168.1.20',
          ),
        );
        await body(tester);
        await player.dispose();
      });

  Future<void> open(WidgetTester tester, {bool play = true}) async {
    await player.open(Media(url), play: play);
    tv.loaded();
    await tester.pump();
  }

  tvTest('a copy opens, plays and tells its tracks before its length', (
    tester,
  ) async {
    final order = <String>[];
    player.stream.tracks.listen((_) => order.add('tracks'));
    player.stream.duration.listen((d) => order.add('${d.inMinutes} min'));
    await player.open(Media(url), play: false);
    expect(tv.opened.single.uri, url);
    expect(player.state.buffering, isTrue);
    expect(player.state.duration, Duration.zero);
    tv.loaded();
    await tester.pump();
    expect(order, ['0 min', 'tracks', '24 min']);
    expect(player.state.buffering, isFalse);
    expect(player.state.track.audio.language, 'ja');
    expect(player.state.tracks.audio.map((t) => t.language), [
      null,
      null,
      'ja',
      null,
    ]);
    expect(tv.calls, isNot(contains('play')));

    await player.play();
    tv.position = const Duration(seconds: 3);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tv.calls, contains('play'));
    expect(player.state.position, const Duration(seconds: 3));
  });

  tvTest('a refused copy reads like one that mpv refuses', (tester) async {
    final load = CopyLoad(
      player.stream.duration,
      player.stream.error,
      limit: const Duration(seconds: 20),
    );
    await player.open(Media(url), play: false);
    tv.refused();
    await tester.pump();
    tv.refused();
    await expectLater(load.done, throwsA(isA<CopyRefused>()));
    load.close();
  });

  const home = 'http://192.168.1.20:4000/a/1/index.m3u8';

  tvTest('a TV that keeps 127.0.0.1 from its player gets the home address', (
    tester,
  ) async {
    final errors = <String>[];
    player.stream.error.listen(errors.add);
    await player.open(Media(url));
    tv.refused();
    await tester.pump();
    expect([for (final o in tv.opened) o.uri], [url, home]);
    expect(tv.calls, contains('close 1'));
    tv.loaded();
    await tester.pump();
    expect(player.state.duration, const Duration(minutes: 24));
    expect(tv.calls, contains('play'));
    expect(errors, isEmpty);

    // From then on every video asks there, once.
    await player.open(Media(url), play: false);
    expect(tv.opened.last.uri, home);
    tv.refused();
    await tester.pump();
    expect(tv.opened, hasLength(3));
    expect(errors, hasLength(1));
  });

  tvTest('an address that never answers is not asked again', (tester) async {
    await player.open(Media(url), play: false);
    await player.stop();
    await player.open(Media(url), play: false);
    expect([for (final o in tv.opened) o.uri], [url, home]);
  });

  tvTest('a video from elsewhere is asked for once', (tester) async {
    await player.open(Media('https://cdn.example/a.mp4'), play: false);
    tv.refused();
    await tester.pump();
    expect(tv.opened, hasLength(1));
  });

  tvTest('a picture that stands still counts as loading', (tester) async {
    await open(tester);
    tv.position = const Duration(seconds: 1);
    await tester.pump(const Duration(milliseconds: 300));
    expect(player.state.buffering, isFalse);
    // The stopwatch behind it runs on real time.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1100)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(player.state.buffering, isTrue);
    tv.position = const Duration(seconds: 2);
    await tester.pump(const Duration(milliseconds: 300));
    expect(player.state.buffering, isFalse);
  });

  tvTest('of many jumps only the newest waits, at normal speed', (
    tester,
  ) async {
    await open(tester);
    await player.setRate(1.5);
    tv
      ..calls.clear()
      ..holdSeeks = true;
    final jumps = [player.seek(const Duration(seconds: 10))];
    await tester.pump();
    jumps
      ..add(player.seek(const Duration(seconds: 20)))
      ..add(player.seek(const Duration(seconds: 30)));
    await tester.pump();
    expect(player.state.position, const Duration(seconds: 30));
    expect(tv.calls, ['speed 1.0', 'seek 10']);
    tv.seeks[0].complete();
    await tester.pump();
    tv.seeks[1].complete();
    await tester.pump();
    await Future.wait(jumps);
    expect(tv.calls, ['speed 1.0', 'seek 10', 'seek 30', 'speed 1.5']);
  });

  tvTest('the end, and the next video after it', (tester) async {
    await open(tester);
    tv.ended();
    await tester.pump();
    expect(player.state.completed, isTrue);
    expect(player.state.playing, isFalse);

    await player.open(Media(url), play: false);
    expect(tv.calls, contains('close 1'));
    expect(player.state.completed, isFalse);
    expect(player.state.duration, Duration.zero);
    // The first video has nothing to say any more.
    tv.events[1]!.add(VideoEvent(eventType: VideoEventType.completed));
    await tester.pump();
    expect(player.state.completed, isFalse);
  });

  tvTest('a lower quality is the best one that fits', (tester) async {
    final tizen = player.platform! as TizenPlayer;
    await tizen.setProperty('hls-bitrate', '3500000');
    await open(tester);
    expect(tv.calls, contains('quality 3000000'));
    await tizen.setProperty('hls-bitrate', 'min');
    expect(tv.calls.last, 'quality 1500000');
  });

  tvTest('text subtitles show in the viewer\'s own look', (tester) async {
    final tizen = player.platform! as TizenPlayer;
    await tizen.setProperty('sub-color', '#FFD700');
    await tizen.setProperty('sub-font-size', '36');
    await open(tester);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TizenPicture(tizen),
      ),
    );
    expect(find.byType(Texture), findsOneWidget);
    await player.setSubtitleTrack(
      SubtitleTrack.data('WEBVTT\n\n00:05.000 --> 00:07.000\nHello there\n'),
    );
    tv.position = const Duration(seconds: 1);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Hello there'), findsNothing);
    tv.position = const Duration(seconds: 6);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));
    final text = tester.widget<Text>(find.text('Hello there'));
    expect(text.style!.color, const Color(0xFFFFD700));
    expect(text.style!.fontSize, 36 * 600 / 720);
    await player.setSubtitleTrack(SubtitleTrack.no());
    await tester.pump();
    expect(find.text('Hello there'), findsNothing);
  });
}
