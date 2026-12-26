import 'dart:async';

import 'data/tv_remote.dart';
import 'ui/remote_now_playing.dart';
import 'ui/cast_screen.dart';
import 'ui/community_page.dart' show communityMessage;
import 'ui/play_on.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import 'cast/cast.dart';
import 'core.dart';
import 'data/app_log.dart';
import 'data/episode_completion.dart';
import 'data/evening.dart';
import 'data/external_subtitles.dart';
import 'data/hls_quality.dart';
import 'data/lit_windows.dart';
import 'data/models.dart';
import 'data/movies.dart' show languageTitle;
import 'data/nap.dart';
import 'data/play_request.dart';
import 'data/trakt.dart' show MediaTitle;
import 'desktop/desktop_core.dart';
import 'desktop/player_bar.dart';
import 'desktop/small_window.dart';
import 'desktop/window_frame.dart';
import 'data/store.dart';
import 'data/subtitle_fallback.dart';
import 'services.dart';
import 'tls_ca.dart';
import 'ui/components.dart';
import 'ui/gold.dart';
import 'ui/screen_orientation.dart';
import 'ui/skip_marker.dart';
import 'ui/tour.dart';
import 'ui/player_keys.dart';
import 'ui/phone_player.dart';
import 'ui/playback_report.dart';
import 'ui/player_notes.dart';
import 'ui/watch_party_page.dart';
import 'ui/mpv.dart';
import 'host.dart';
import 'data/watch_stats.dart';
import 'data/whole_story.dart';
import 'player/awake.dart';
import 'player/cast.dart';
import 'player/copy_load.dart';
import 'player/ending.dart';
import 'ui/end_screen.dart';
import 'ui/evening_dishes.dart' show eveningPlayer;
import 'ui/kitchen_closed.dart' show kitchenClosedRoute;
import 'ui/movies_pages.dart' show TitlePage;
import 'ui/nap_page.dart' show napRoute;
import 'ui/rate_prompt.dart';
import 'ui/settings.dart' show settingLabel, settingValue, settingValueNames;
import 'ui/sharper_compare.dart';
import 'ui/show_page.dart';
import 'ui/small_player.dart';
import 'ui/still_awake.dart';
import 'ui/still_cover.dart';
import 'ui/whole_story_page.dart';
import 'player/next_up.dart';
import 'player/openings.dart';
import 'player/other_audio.dart';
import 'player/resume_guard.dart';
import 'player/playback_log.dart';
import 'player/progress.dart';
import 'player/second_subtitles.dart';
import 'player/sharper.dart';
import 'player/skips.dart';
import 'player/small_window.dart';
import 'player/still_picture.dart';
import 'player/system_volume.dart';
import 'player/track_labels.dart';

/// The one player for everything: anime episodes, films, series episodes
/// and downloads. What a title has no data for stays hidden: films have no
/// skip times, episode list, markers or watch party, so those buttons and
/// keys never show for them.
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.services,
    required Anime this.anime,
    required this.episode,
    required this.isTV,
    required this.mode,
    this.startAt = 0,
    this.castTo,
    this.evening,
  }) : request = null;

  /// A film, a series episode or a download: the request finds the copy and
  /// keeps the watch history.
  const PlayerPage.title({
    super.key,
    required this.services,
    required PlayRequest this.request,
    required this.isTV,
    this.startAt = 0,
    this.castTo,
    this.evening,
  }) : anime = null,
       episode = 0,
       mode = 'sub';
  final AppServices services;

  /// Where to start, in seconds, when a phone handed the episode over;
  /// 0 resumes as usual.
  final int startAt;

  /// A cast device picked before the player opened: it casts right away.
  final CastDevice? castTo;

  /// The evening this is a course of: what comes after it is on its menu.
  final Evening? evening;
  final Anime? anime;
  final PlayRequest? request;
  final int episode;
  final bool isTV;
  final String mode;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> with WidgetsBindingObserver {
  /// The player opened last. One that closes slowly must not end the feed
  /// of the copy the next one already plays.
  static _PlayerPageState? latest;

  late final Player player;
  late final PlaybackLog playbackLog;
  late final VideoController video;
  late int episode;
  late Anime anime;
  late final PlayerProgress watchProgress;

  /// What plays when this is a film, series episode or download; null for
  /// an anime episode. It changes as the next episode starts.
  PlayRequest? request;
  bool get isTitle => request != null;

  /// The copy the request found.
  PlayableMedia? media;

  /// The mode an anime episode is played in: the one it opened with, or the
  /// dub or sub the viewer switched to.
  late String audioMode = widget.mode;

  /// A copy found for an audio switch, opened in place of a new search.
  PlayableMedia? pendingMedia;
  PlaybackSource? pendingSource;

  /// The language last picked from another copy, picked first among the
  /// tracks while it plays.
  String? wantedAudio;

  /// The audio language playing when the stream dropped, picked first
  /// while it reconnects, on the same copy or another.
  String? reconnectAudio;

  /// Audio other copies have, found in the background once playback
  /// starts, and what they were looked up for.
  List<OtherAudio> otherAudio = const [];
  String otherAudioKey = '';
  RequestScope otherAudioScope = RequestScope();
  bool switchingAudio = false;

  /// A title counted as watched (the percentage rule or its end), and
  /// whether Trakt was told it stopped, so later events do not put it back
  /// in Trakt's paused list.
  bool started = false;

  /// Whether this copy has played far enough to tell Diagnostics its source
  /// works on this device.
  bool playedFromSource = false;

  /// Where the title's copy started; a spot saved from playing counts as
  /// watched up to it.
  Duration startedAt = Duration.zero;

  /// The up-next countdown, and the title it leads to.
  final upcoming = NextUp();

  /// The evening as it goes on, null when this plays by itself.
  Evening? evening;

  /// The course the up-next countdown leads to, when another one is next.
  Evening? nextCourse;

  /// The end screen of a film, a show's last episode or the newest episode
  /// out: what it shows now (null while playing) and what it says.
  EndStage? endStage;
  EndingInfo? endInfo;
  Future<EndingInfo>? endLoading;
  String endFor = '';

  /// Whether 完 was shown as the credits started, and whether the viewer
  /// went back to watching them full screen.
  bool endStamped = false, creditsDismissed = false;
  int endScore = 0;
  Timer? scorePicked;

  /// The phone remote's part in the end screen's score: asked and waiting,
  /// skipped (nothing within ten seconds), or null when the TV asks itself.
  String? phoneScore;
  String phoneScoreFor = '';
  Timer? endTimer;
  bool? lastKnown;
  String lastFor = '', stampFor = '';

  /// The TV's own volume, which phone remotes show and move on Android.
  final systemVolume = SystemVolume();
  PlayRequest? get upNext => upcoming.title;
  int get countdownSeconds => upcoming.seconds.value;

  /// The audio and subtitles playing when the same copy is opened again
  /// (a quality change or a dropped stream), so they come back.
  ({AudioTrack audio, SubtitleTrack subtitle, Json? external})? keepTracks;

  void rememberTracks() => keepTracks = (
    audio: player.state.track.audio,
    subtitle: player.state.track.subtitle,
    external: externalTrack,
  );

  Future<void> restoreTracks(
    ({AudioTrack audio, SubtitleTrack subtitle, Json? external}) keep,
    int g,
  ) async {
    final tracks = player.state.tracks;
    // Only a real track comes back: "auto" would mark audio as picked and
    // keep the preferred language from being chosen.
    final audio = realTrackId(keep.audio.id)
        ? tracks.audio.where((t) => t.id == keep.audio.id)
        : const <AudioTrack>[];
    if (audio.isNotEmpty) {
      audioSelected = true;
      await player.setAudioTrack(audio.first);
    }
    if (!mounted || g != generation) return;
    if (keep.external case final track?) {
      subSelected = true;
      await externalSubtitle(track, g, ++subtitleRequest, manual: false);
      return;
    }
    final subtitle = keep.subtitle.id == 'no'
        ? SubtitleTrack.no()
        : tracks.subtitle.where((t) => t.id == keep.subtitle.id).firstOrNull;
    if (subtitle != null) {
      subSelected = true;
      subtitleRequest++;
      await player.setSubtitleTrack(subtitle);
    }
  }

  /// The video is in its small window: over other apps on a phone, on top of
  /// the other windows on a computer.
  bool get small => smallWindow.value;

  void smallChanged() {
    if (!mounted) return;
    if (small) {
      final here = ModalRoute.of(context);
      if (panelOpen) Navigator.popUntil(context, (route) => route == here);
      letGo();
    }
    setState(() {
      overlay = jumpNote = false;
      marking = markingExisting = null;
    });
    if (isDesktop) surface.requestFocus();
  }

  /// The shape of the picture, wide over high.
  Size get pictureSize {
    final video = player.state.videoParams;
    final width = video.dw ?? 0, height = video.dh ?? 0;
    return width > 0 && height > 0
        ? Size(width.toDouble(), height.toDouble())
        : const Size(16, 9);
  }

  Future<void> toggleSmallWindow() async {
    if (isDesktop) {
      final window = DesktopSmallWindow.instance;
      if (small) return window.leave();
      if (casting) return;
      return window.enter(pictureSize.aspectRatio);
    }
    if (await PhoneSmallWindow.instance.enter() || !mounted) return;
    flash.show(
      'Turn on picture in picture for Otakase in your phone settings',
      long: true,
    );
  }

  /// Closes the video and puts the app out of the way.
  void closeSmallWindow() {
    fullscreen = false;
    unawaited(DesktopSmallWindow.instance.leave(minimize: true));
    Navigator.pop(context);
  }

  /// Where the picture was on the phone's screen before it got small.
  Rect smallFrom = Rect.zero;

  /// Tells the phone whether the video may go on when the app is left, and
  /// what the buttons of the small window are.
  void offerSmallWindow() {
    final window = PhoneSmallWindow.instance;
    if (!window.supported) return;
    if (casting) return window.withdraw(this);
    final size = pictureSize;
    if (!small) {
      final screen =
          MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
      smallFrom = Alignment.center.inscribe(
        applyBoxFit(BoxFit.contain, size, screen).destination,
        Offset.zero & screen,
      );
    }
    window.offer(
      this,
      SmallWindowOffer(
        leaving:
            widget.services.store.flag('SmallWindow') &&
            isPlaying &&
            !busy &&
            error.isEmpty &&
            endStage == null &&
            !covered &&
            (panelOpen || ModalRoute.of(context)?.isCurrent != false),
        playing: isPlaying,
        next: countdownSeconds > 0,
        width: size.width.round(),
        height: size.height.round(),
        picture: smallFrom,
      ),
      smallButton,
    );
  }

  void smallButton(String button) {
    if (busy || endStage != null) return;
    unawaited(switch (button) {
      'back' => skipBy(-10),
      'forward' => skipBy(10),
      'next' => next(),
      'pause' => pausePlayback(),
      _ => resumePlayback(),
    });
  }

  /// Notices when nobody is awake any more; null when it isn't to.
  NightWatch? night;

  /// Whether it asks, or has stopped the player.
  bool get covered => night != null && night!.phase != NightPhase.watching;

  /// Notices a picture that stands still here, before it burns in.
  late final stillPicture = StillPicture(still: () => stands)
    ..addListener(stillChanged);

  /// Paused, at the end or stopped by an error, with nothing about to change.
  /// A phone that steers a cast shows no picture, and may turn its screen off.
  bool get stands =>
      mounted &&
      !steering &&
      (!isPlaying || error.isNotEmpty) &&
      !busy &&
      !small &&
      !covered &&
      countdownSeconds == 0 &&
      (panelOpen || ModalRoute.of(context)?.isCurrent != false);

  void stillChanged() {
    if (!mounted) return;
    if (stillPicture.covered && panelOpen) {
      final here = ModalRoute.of(context);
      Navigator.popUntil(context, (route) => route == here);
    }
    widget.services.awake.night =
        stillPicture.covered || night?.phase == NightPhase.stopped;
    setState(() {});
  }

  void showPicture() {
    stillPicture.wake();
    showControls();
  }

  /// What the black says over a picture that stands still.
  ({String title, String line}) get stillWords {
    final part = isTitle ? request!.subtitle : 'Episode $episode';
    final at = DesktopPlayerBar.time(position);
    return (
      title: anime.title,
      line: error.isNotEmpty || endStage != null
          ? part
          : part.isEmpty
          ? 'Paused at $at'
          : '$part, paused at $at',
    );
  }

  /// The episode on screen for [night]: a film or a file has none to go back
  /// to.
  NapSpot? get nightSpot {
    final r = request;
    if (r != null && (r.item?.isShow != true || r.remote == null)) return null;
    final spot = NapSpot(
      season: r == null ? 0 : number(r.remote!['season']),
      episode: r == null ? episode : number(r.remote!['episode']),
      position: playbackPosition.inSeconds,
      length: duration.inSeconds,
      at: nightClock().millisecondsSinceEpoch,
    );
    return spot.copyWith(seen: seenSpot(spot));
  }

  bool seenSpot(NapSpot spot) {
    final services = widget.services;
    if (request?.item case final title?) {
      return services.movies.watched(
        title,
        season: spot.season,
        episode: spot.episode,
      );
    }
    return (services.store.entry(anime)?.watched.contains(spot.episode) ??
            false) ||
        spot.episode <= services.tracking.progress(anime);
  }

  /// Tells [night] that playback goes on, once a second.
  void nightTick() {
    final night = this.night;
    if (night == null || !settle.ran || casting || together) return;
    if (playbackPosition.inSeconds == nightSecond) return;
    nightSecond = playbackPosition.inSeconds;
    final left = duration - playbackPosition;
    night.playing(
      asks:
          player.state.playing &&
          endStage == null &&
          countdownSeconds == 0 &&
          // There is no room for the question in the small window.
          !small &&
          // A panel is closed for it. Anything else over the player stays.
          (panelOpen || ModalRoute.of(context)?.isCurrent != false) &&
          left > NightWatch.fadeFor + const Duration(seconds: 30),
    );
  }

  int nightSecond = -1;

  void nightChanged() {
    if (!mounted) return;
    switch (night!.phase) {
      case NightPhase.asking:
        final here = ModalRoute.of(context);
        if (panelOpen) Navigator.popUntil(context, (route) => route == here);
        hideTimer?.cancel();
        letGo();
        setState(() => overlay = false);
      case NightPhase.watching:
        setState(() {});
        // Nothing under the question takes focus before it is gone.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) surface.requestFocus();
        });
      case NightPhase.stopped:
        setState(() {});
    }
  }

  /// How loud it was before the fade.
  double? nightVolume;
  void fadeVolume(double share) {
    if (profileStopped || casting) return;
    final full = nightVolume ??= player.state.volume;
    if (share == 1) nightVolume = null;
    unawaited(player.setVolume(full * share));
  }

  /// Nobody is awake: keeps the night for tomorrow and lets the screen go
  /// dark.
  Future<void> stopForNight({required bool ended}) async {
    await pausePlayback();
    await save();
    final night = this.night;
    if (!mounted || profileStopped || night == null) return;
    widget.services.awake.night = true;
    final nap = Nap(
      anime: isTitle ? null : anime,
      title: request?.item,
      spots: night.spots,
      before: night.watch.before,
      screen: screenKind(tv: Host.tv, computer: isDesktop),
      ended: ended,
    );
    await Naps(widget.services).save(nap);
    night.onWoken = () {
      if (!mounted) return;
      replaceWith(napRoute(widget.services, nap, widget.isTV));
    };
  }

  bool profileStopped = false;
  late final Future<void> Function() profileStop;
  late final Future<void> Function(String, Json) commandHandler;
  late final Json Function() statusHandler;
  late final Playing Function() windowHandler;
  Timer? discordMeter;
  int savedResume = 0;
  var settle = SeekSettle();
  bool scrubbing = false;
  PlaybackSource? source;
  RequestScope scope = RequestScope();
  final subscriptions = <StreamSubscription<dynamic>>[];
  final surface = FocusNode(debugLabel: 'Playback surface');
  final playFocus = FocusNode(debugLabel: 'Play pause');
  final skipFocus = FocusNode(debugLabel: 'Skip segment');
  final nextFocus = FocusNode(debugLabel: 'Play next');
  final markerFocus = FocusNode(debugLabel: 'Skip marker');
  final errorFocus = FocusNode(debugLabel: 'Player error');
  final loadingFocus = FocusNode(debugLabel: 'Loading back');
  final noteFocus = FocusNode(debugLabel: 'Note over the picture');

  /// Where Up or Down goes from the picture: the first button of what is on
  /// screen, so a remote is never left on the picture behind an error.
  FocusNode get remoteTarget => error.isNotEmpty
      ? errorFocus
      : busy
      ? loadingFocus
      : marking != null
      ? markerFocus
      : widget.isTV && countdownSeconds > 0
      ? nextFocus
      : playFocus;

  /// Moves a TV remote to [node] once it is on screen. The picture keeps
  /// focus otherwise, and autofocus does nothing while it does.
  void focusOnTV(FocusNode node) {
    if (!widget.isTV) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || node.context == null || covered) return;
      // A panel opened over the player keeps the remote.
      if (ModalRoute.of(context)?.isCurrent == false) return;
      node.requestFocus();
    });
  }

  Timer? hideTimer, loadingTimer;
  final stall = PlaybackStallWatchdog();
  bool playRequested = false;

  /// The app is out of sight, where a phone or TV must not start to play.
  bool away = false;
  static bool outOfSight(AppLifecycleState? state) =>
      !isDesktop &&
      (state == AppLifecycleState.hidden || state == AppLifecycleState.paused);

  /// An episode was ready while [away]: it starts once the app is back.
  bool playWhenBack = false;
  int copy = 0, generation = 0;
  bool overlay = true,
      fullscreen = false,
      busy = true,
      panelOpen = false,
      finished = false,
      subSelected = false,
      audioSelected = false;
  String status = 'Finding an episode', _error = '';

  /// What the viewer is told went wrong, '' while nothing did.
  String get error => _error;
  set error(String text) {
    if (text.isNotEmpty) appLog('player', 'shown to the viewer: $text');
    _error = text;
    if (text.isNotEmpty) focusOnTV(errorFocus);
  }

  final failedSources = <String>{};
  bool retrying = false, reopenedCopy = false, streamDropped = false;

  /// Shown instead of the search and loading steps while a dropped stream
  /// comes back.
  static const reconnecting = 'Reconnecting';
  List<int> episodes = [];
  List<int> availableQualities = [];
  late final skips = PlayerSkips(widget.services)
    ..together = (() => together)
    ..led = (() => led);

  /// Whether this player follows a friend's or a watch party.
  bool get together => led || !isTitle && widget.services.party.active;
  bool get led => widget.services.litWindows.seat != null;

  /// Subtitles in a second language, over the first ones.
  late final secondSubtitles = SecondSubtitles(player, loadSecondFile);

  /// Sharper lines for drawn pictures; null for filmed ones and on TVs,
  /// whose chips are too slow for it.
  SharperPicture? sharper;
  List<SkipSpan> get spans => skips.spans;
  SkipSpan? get active => skips.active;

  /// The kind of span the viewer is marking, or null.
  String? marking;
  SkipSpan? markingExisting;
  Duration duration = Duration.zero;

  /// Where the seek bar is. Kept apart from the page state so a position
  /// event redraws the controls, not the whole player.
  final positionValue = ValueNotifier(Duration.zero);
  Duration get position => positionValue.value;
  set position(Duration value) => positionValue.value = value;
  Duration playbackPosition = Duration.zero;

  /// The resume point the current open was asked for. A copy that fails
  /// before it plays keeps it, so the next copy starts there too.
  Duration? requestedResume;

  /// Where the viewer last seeked to, till playback passes it.
  Duration? seekRequest;

  /// Player track ids of subtitle files this copy loaded.
  final fileSubtitleIds = <String>{};

  /// Where a reopen continues: the played position, else the point the
  /// failed open was going to resume from. Null lets [open] work it out.
  Duration? get resumePoint =>
      playbackPosition > Duration.zero ? playbackPosition : requestedResume;

  /// The device the episode plays on instead of this screen.
  late final cast = PlayerCast(
    widget.services.core,
    awake: (text, {screen = true}) =>
        widget.services.awake.busy('cast', text, screen: screen),
  );
  CastDevice? get castDevice => cast.device;
  CastStatus? get castStatus => cast.status;

  /// The external subtitle track last picked, which a cast takes along.
  Json? externalTrack;
  int subtitleRequest = 0;
  int? selectingTracks;
  bool skipEpisodeSubtitles = false;
  ({String provider, int copy})? unsubtitledCopy;
  bool get casting => cast.active;

  /// Whether this is a phone whose video shows on the cast device: it is held
  /// upright then and only steers.
  bool get steering => casting && !widget.isTV && !isDesktop;
  bool get isPlaying => casting ? !cast.paused : player.state.playing;
  bool get canNext => afterThis != null || hasNext;

  /// Whether the show itself goes on after this episode.
  bool get hasNext => isTitle
      ? upNext != null || request!.next != null
      : episodes.isNotEmpty
      ? episodes.any((e) => e > episode)
      : anime.airedEpisodes > episode;

  /// Whether an episode comes before this one: a series episode's request
  /// knows, an anime episode is any after the first.
  bool get canPrevious =>
      isTitle ? request!.previous?.call() != null : episode > 1;
  @override
  void initState() {
    super.initState();
    latest = this;
    smallWindow.addListener(smallChanged);
    widget.services.litWindows.addListener(companyChanged);
    // The video before this one left it small.
    if (isDesktop && small) {
      fullscreen = DesktopSmallWindow.instance.fromFullScreen;
      overlay = false;
    }
    unawaited(
      PhoneSmallWindow.instance.start().then((_) {
        if (mounted) setState(() {});
      }),
    );
    widget.services.availability.playerOpened();
    FullBleed.enter();
    WidgetsBinding.instance.addObserver(this);
    away = outOfSight(WidgetsBinding.instance.lifecycleState);
    request = widget.request;
    evening = widget.evening;
    anime = widget.anime ?? Anime(id: 0, title: request!.title);
    if (isTitle) status = 'Finding a copy';
    episode = widget.episode;
    if (!isTitle) widget.services.tracking.remember(anime);
    watchProgress = PlayerProgress(widget.services);
    profileStop = stopForProfileSwitch;
    widget.services.stopPlayback = profileStop;
    commandHandler = control;
    widget.services.playerCommand = commandHandler;
    statusHandler = remoteStatus;
    widget.services.playerStatus = statusHandler;
    windowHandler = atWindow;
    widget.services.atWindow = windowHandler;
    // Pictures of the pages below make room for the video.
    if (Host.android) PaintingBinding.instance.imageCache.clear();
    player = Player(
      configuration: const PlayerConfiguration(
        libass: true,
        libassAndroidFont: 'assets/fonts/NotoSansJP-Regular.otf',
        libassAndroidFontName: 'Noto Sans JP',
        logLevel: MPVLogLevel.warn,
      ),
    );
    playbackLog = PlaybackLog(player);
    video = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        hwdec: Host.android
            ? videoDecoder(widget.services.store, tv: widget.isTV)
            : 'mediacodec',
        enableHardwareAcceleration: true,
      ),
    );
    if (player.isMpv &&
        !hasRemote &&
        !Host.x11 &&
        (!isTitle || request!.drawn)) {
      sharper = SharperPicture(
        player: player,
        controller: video,
        store: widget.services.store,
        screen: () =>
            WidgetsBinding
                .instance
                .platformDispatcher
                .implicitView
                ?.display
                .size ??
            Size.zero,
        onTooSlow: () =>
            tell('This copy is too large for sharper lines on this device.'),
      );
      offerSharper();
    }
    if (widget.services.store.flag('AskAwake')) {
      night = NightWatch(
        here: () => nightSpot,
        before: () => isTitle ? 0 : widget.services.tracking.progress(anime),
        watched: seenSpot,
        volume: fadeVolume,
        stop: stopForNight,
      )..addListener(nightChanged);
    }
    discordMeter = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!profileStopped && !busy && duration > Duration.zero && isTitle) {
        showPresence();
        // Films and series count towards Otakase watch time on Discord and
        // show in Who's watching too, by name: they have no AniList id.
        final r = request!;
        widget.services.discord.observe(
          Anime(
            id: 0,
            title: [r.title, r.subtitle].where((s) => s.isNotEmpty).join(' · '),
          ),
          0,
          (casting ? position : player.state.position).inMilliseconds / 1000,
        );
      } else if (!profileStopped && !busy && duration > Duration.zero) {
        unawaited(widget.services.party.playing(anime, episode));
        widget.services.discord.observe(
          anime,
          episode,
          (casting ? position : player.state.position).inMilliseconds / 1000,
        );
        unawaited(
          widget.services.presence.episode(
            anime,
            episode,
            paused: !isPlaying,
            position:
                (casting ? position : player.state.position).inMilliseconds /
                1000,
            duration: duration.inMilliseconds / 1000,
            joinUrl: widget.services.party.watchWithMe
                ? widget.services.party.joinUrl ?? ''
                : '',
          ),
        );
      }
    });
    subscriptions.addAll([
      widget.services.litWindows.notes.listen(noteWindow),
      player.stream.position.listen((p) {
        if (!casting) tick(p);
      }),
      player.stream.duration.listen((d) {
        if (!mounted || d <= Duration.zero || casting) return;
        final changed = duration == Duration.zero;
        setState(() => duration = d);
        if (changed) tellLed();
        if (changed && !busy) unawaited(loadSkips(generation));
      }),
      player.stream.completed.listen((done) {
        if (done && !casting) playbackEnded();
      }),
      player.stream.videoParams.map((_) => pictureSize).distinct().listen((
        size,
      ) {
        if (!mounted) return;
        setState(() {});
        if (isDesktop && small) {
          unawaited(DesktopSmallWindow.instance.reshape(size.aspectRatio));
        }
      }),
      player.stream.error.listen((message) {
        if (!casting &&
            player.state.duration == Duration.zero &&
            !message.toLowerCase().contains('sub')) {
          unawaited(recoverPlayback(message, reopen: false));
        }
      }),
      player.stream.tracks.listen((_) {
        if (busy) return;
        unawaited(preferredTracks(generation));
        unawaited(showSecondSubtitles());
      }),
      player.stream.track.listen((track) async {
        if (await secondSubtitles.giveUp(track.subtitle.id)) {
          await showSecondSubtitles();
        }
      }),
      player.stream.playing.listen((playing) {
        if (mounted) {
          if (playing) stillPicture.wake();
          if (!quiet) showControls();
          watchForStall();
          if (isTitle && !busy && !casting && started) {
            scrobble(playing ? 'start' : 'pause');
            showPresence();
          }
          if (!playing && !busy && !casting) {
            unawaited(save().then((_) => watchProgress.flush()));
          }
        }
      }),
    ]);
    // The spot is kept every few seconds in memory; the history is written
    // and the app hears of it on pause, on leaving and at the end.
    watchProgress.every(
      const Duration(seconds: 5),
      () => unawaited(save(quiet: true)),
    );
    if (widget.castTo case final CastDevice to) cast.begin(to);
    unawaited(
      open(
        resumeFrom: widget.startAt > 0
            ? Duration(seconds: widget.startAt)
            : null,
      ),
    );
  }

  /// How the phone was last asked to be held.
  bool? upright;

  /// Turns the phone sideways for the picture, and upright while the video
  /// shows on a cast device.
  void turnScreen() {
    if (upright == steering || !identical(latest, this)) return;
    upright = steering;
    unawaited(
      steering
          ? SystemChrome.setEnabledSystemUIMode(
              SystemUiMode.manual,
              overlays: [SystemUiOverlay.bottom],
            )
          : SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    if (widget.isTV) return;
    unawaited(
      SystemChrome.setPreferredOrientations(
        steering
            ? const [DeviceOrientation.portraitUp]
            : const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ],
      ),
    );
  }

  void setAway(bool now) {
    if (now == away) return;
    away = now;
    if (now) {
      // A cast goes on with the next episode while the phone sleeps.
      if (!casting) upcoming.hold();
      return;
    }
    upcoming.release();
    if (playWhenBack) unawaited(resumePlayback());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setAway(outOfSight(state));
    if (state == AppLifecycleState.resumed) {
      stillPicture.wake();
      night
        ?..touch()
        ..stir();
    }
    if (state == AppLifecycleState.resumed &&
        isTitle &&
        started &&
        !busy &&
        !casting &&
        player.state.playing) {
      scrobble('start');
    }
    if (state != AppLifecycleState.resumed) {
      final leaving =
          !casting &&
          (state == AppLifecycleState.hidden ||
              state == AppLifecycleState.paused);
      unawaited(save(leaving: leaving).then((_) => watchProgress.flush()));
      // A cast plays on with this screen off. A computer window that only
      // lost focus (inactive) or was minimised keeps playing, as films do;
      // a phone or TV leaving the app pauses.
      if (!casting && !isDesktop && leaving && !playWhenBack) {
        unawaited(pausePlayback());
      }
      // A computer keeps playing, but another device should still be able
      // to pick a title up from here.
      if (isTitle && leaving && isDesktop && !casting) scrobble('pause');
    }
  }

  /// The Discord status for a film or series episode.
  void showPresence() {
    final r = request;
    if (r == null || busy || duration <= Duration.zero) return;
    unawaited(
      widget.services.presence.movie(
        r.title,
        r.subtitle,
        paused: !isPlaying,
        position:
            (casting ? position : player.state.position).inMilliseconds / 1000,
        duration: duration.inMilliseconds / 1000,
      ),
    );
  }

  double get percent => duration.inMilliseconds <= 0
      ? 0
      : playbackPosition.inMilliseconds * 100 / duration.inMilliseconds;

  /// Tells Trakt a title started, paused or stopped.
  void scrobble(String action) =>
      watchProgress.scrobble(request, action, playbackPosition, percent);

  /// Tells Trakt the title is done, once.
  void sendStop() => watchProgress.sendStop(request);

  /// Starts [next] from its own beginning: nothing of the last title's
  /// watch state carries over.
  void startTitle(PlayRequest next) {
    request = next;
    anime = Anime(id: 0, title: next.title);
    media = null;
    watchProgress.reset();
    started = false;
    upcoming.reset();
    savedResume = 0;
    skipEpisodeSubtitles = false;
    failedSources.clear();
  }

  /// Whether [m] is a file on this device. The core serves it to a cast
  /// device from here.
  static bool local(PlayableMedia m) => !m.url.startsWith('http');

  /// Whether a download is playing, so its subtitle files can be cast too.
  bool get castsFile => media != null && local(media!);

  /// Whether the copy's own audio is already in the first subtitle language,
  /// such as a Lithuanian dub, so no subtitles are wanted.
  bool get dubbedTitle {
    final m = media;
    if (m == null || m.audioLanguage.isEmpty) return false;
    final first = widget.services.store
        .text('SubsLanguage')
        .toLowerCase()
        .split(',')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .firstOrNull;
    if (first == null) return false;
    return m.audioLanguage
        .split(',')
        .any((code) => languageMatches(code.trim(), '', first));
  }

  bool? subsLifted;

  /// Whether the desktop control bar shows.
  bool get barShown =>
      isDesktop &&
      overlay &&
      !small &&
      !busy &&
      error.isEmpty &&
      endStage == null;

  /// Moves subtitles above the desktop control bar while it shows.
  void liftSubtitles(bool up) {
    if (!isDesktop || subsLifted == up) return;
    subsLifted = up;
    final base = widget.services.store.integer('SubtitlePosition');
    unawaited(
      property('sub-pos', (up ? math.max(0, base - 16) : base).toString()),
    );
  }

  Future<void> property(String name, String value) async {
    await player.mpvSet(name, value);
  }

  Future<void> configure() async {
    final s = widget.services.store;
    if (softwareDecoding) await property('hwdec', 'no');
    await property('sub-visibility', 'yes');
    await property('secondary-sub-visibility', 'no');
    await secondSubtitles.reset();
    await property('sub-font', s.text('SubtitleFont'));
    await property('sub-font-size', s.integer('SubtitleSize').toString());
    await property('sub-color', s.text('SubtitleColour'));
    await property('sub-back-color', s.text('SubtitleBackground'));
    await property('sub-border-size', s.integer('SubtitleOutline').toString());
    await property('sub-pos', s.integer('SubtitlePosition').toString());
    subsLifted = null;
    await property('af', audioFilter(s));
    // Keep what was already watched to a bounded amount: a long film on a
    // computer otherwise grew the player's memory for its whole length.
    if (isDesktop) await property('demuxer-max-back-bytes', '20MiB');
    for (final e in androidPlayback.entries) {
      if (Host.android) await property(e.key, e.value);
    }
    final tls = await tlsOptions(
      // A desktop player keeps its system's own certificate checks.
      bundled: Host.android
          ? () async =>
                (await widget.services.core.request({
                      'operation': 'root_certificates',
                    }))['pem']
                    as String? ??
                ''
          : null,
      trustInDart: Host.android,
    );
    for (final e in tls.entries) {
      await property(e.key, e.value);
    }
    // Soft tracks keep their ASS styling. Never rasterize or convert them.
    await property(
      'sub-ass-override',
      s.text('SubStyle') == 'soft' ? 'no' : 'yes',
    );
  }

  Future<void> configureQuality(
    ResolvedStream stream,
    Map<String, String> headers,
  ) async {
    final quality = widget.services.store.text('Quality');
    if (quality == 'best' || quality == 'worst') {
      await property('hls-bitrate', quality == 'best' ? 'max' : 'min');
    }
    final height = int.tryParse(quality.replaceAll('p', ''));
    if (height != null) await property('hls-bitrate', 'max');
    availableQualities = [];
    if (!(stream.hls || stream.url.contains('.m3u8'))) return;
    final choices = await fetchHlsVariants(
      widget.services.catalog.client,
      stream.url,
      headers,
    );
    availableQualities = hlsHeights(choices);
    // Without a readable master the default quality stays.
    if (choices.isNotEmpty && height != null) {
      await property('hls-bitrate', hlsBitrate(quality, choices));
    }
  }

  /// Shows [text] under the loading seal. While a dropped stream is being
  /// brought back the screen keeps saying so instead of listing each step.
  void showStatus(String text) {
    if (text != status) appLog('player', text);
    if (!mounted) return;
    setState(() => status = streamDropped ? reconnecting : text);
  }

  /// Shows how much of a torrent copy has arrived while the player waits for
  /// its first frames.
  void watchLoading(int g) {
    loadingTimer?.cancel();
    showStatus('Loading');
    loadingTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted || g != generation || !busy) {
        timer.cancel();
        return;
      }
      final p = await widget.services.core.torrentProgress();
      if (p == null || !mounted || g != generation || !busy) return;
      final mb = p.completed ~/ (1 << 20);
      showStatus(mb > 0 ? 'Loading · $mb MB' : 'Loading');
    });
  }

  /// Watches the start of playback. Each step has its own time limit, but
  /// a player that never answers (seen on Android TV) would leave the
  /// loading screen up for good, so the whole start has one too.
  Timer? startTimer;

  /// Copies dropped in a row because they did not start in time.
  int startTimeouts = 0;

  /// Time to find a copy, counted again each time the search moves on.
  Duration get searchLimit => isTitle
      // One film source may take 45 s to match and 95 s to resolve.
      ? const Duration(minutes: 2, seconds: 30)
      : widget.services.store.flag('TorrentSources')
      // A torrent search waits on other viewers for up to three minutes.
      ? const Duration(minutes: 3, seconds: 30)
      : const Duration(seconds: 90);

  /// Time for a found copy to open, load its tracks and be ready to play.
  static const copyLimit = Duration(seconds: 60);

  /// Time for clearing up the last copy before a new one is looked for. A
  /// player or core that stopped answering must not hold up the search.
  static const stepLimit = Duration(seconds: 5);

  /// Set once a copy failed to start: hardware decoding is off for the rest
  /// of this player.
  bool softwareDecoding = false;

  Future<void> bounded(Future<void> step) =>
      step.timeout(stepLimit, onTimeout: () {}).catchError((Object _) {});

  void watchStart(int g, Duration limit, {required bool searching}) {
    startTimer?.cancel();
    startTimer = Timer(limit, () => unawaited(startTimedOut(g, searching)));
  }

  Future<void> startTimedOut(int g, bool searching) async {
    if (!mounted || g != generation || !busy || casting) return;
    appLog(
      'player',
      'start timed out while ${searching ? 'looking for a copy' : 'opening copy $copy'}, time-outs so far $startTimeouts',
    );
    // Leave the stuck attempt behind. Nothing below waits on the player,
    // which may be the part that stopped answering.
    generation++;
    scope.cancel();
    loadingTimer?.cancel();
    stall.cancel();
    // Cut the copy's feed too: a decoder left running on it kept a TV at
    // full CPU and held up the next show. The source's next stream may
    // come through the same feed, so then it is left open.
    final sameSource = copy + 1 < (source?.streams.length ?? 0);
    if (searching || startTimeouts > 0 || !sameSource) {
      unawaited(widget.services.core.stopPlayback().catchError((Object _) {}));
    }
    unawaited(player.stop().catchError((Object _) {}));
    startTimeouts++;
    // A hardware decoder that never delivers a frame (seen on Android TV)
    // is the likely hold-up, so this player decodes in software from now
    // on.
    // One that had its length was past that: it waited on subtitles.
    if (!searching &&
        Host.android &&
        !softwareDecoding &&
        player.state.duration == Duration.zero) {
      softwareDecoding = true;
      unawaited(
        property('hwdec', 'no').timeout(stepLimit).catchError((Object _) {}),
      );
    }
    // A copy that opened but never started: the next copy may play. A
    // search that hung would most likely hang again, so it stops there.
    if (!searching && startTimeouts < 2) {
      showStatus('Trying another copy');
      await tryAnotherCopy(automatic: true, resumeFrom: resumePoint);
      return;
    }
    startTimeouts = 0;
    if (!mounted) return;
    setState(() {
      busy = false;
      overlay = true;
      error = isTitle
          ? 'This title took too long to start. Try another copy.'
          : 'This episode took too long to start. Try another copy.';
    });
  }

  Future<void> open({
    int? mirror,
    Duration? resumeFrom,
    bool reopening = false,
    String? onlyProvider,
  }) async {
    marking = null;
    letGo();
    closeOpeningNote();
    if (profileStopped) return;
    appLog(
      'player',
      'open ${isTitle ? '"${request!.title}" ${request!.subtitle}' : '"${anime.title}" episode $episode, AniList ${anime.id}'}'
          '${mirror == null ? '' : ', copy $mirror'}'
          '${resumeFrom == null ? '' : ', from ${resumeFrom.inSeconds} s'}'
          '${reopening ? ', again' : ''}',
    );
    final g = ++generation;
    final keep = keepTracks;
    keepTracks = null;
    scope.cancel();
    scope = RequestScope();
    final requestScope = scope;
    unsubtitledCopy = null;
    stall.cancel();
    playRequested = false;
    playedFromSource = false;
    reopenedCopy = reopening;
    upcoming.hide();
    requestedResume = resumeFrom != null && resumeFrom > Duration.zero
        ? resumeFrom
        : null;
    playbackPosition = Duration.zero;
    seekRequest = null;
    settle = SeekSettle();
    setState(() {
      busy = true;
      error = '';
      skips.reset();
      finished = false;
      // A reconnect while the controls were hidden keeps them hidden: they
      // come back only when the viewer reaches for them.
      quietUntil = streamDropped && !overlay ? DateTime(9999) : null;
      overlay = quietUntil == null;
      duration = Duration.zero;
      position = Duration.zero;
      if (streamDropped) {
        status = reconnecting;
      } else if (isTitle && (mirror == null || source == null)) {
        status = 'Finding a copy';
      }
    });
    watchStart(g, searchLimit, searching: true);
    subSelected = false;
    subtitleRequest++;
    audioSelected = false;
    if (!isTitle &&
        widget.services.auth.accounts.length > 1 &&
        (anime.id <= 0 || anime.malId <= 0)) {
      try {
        anime = await widget.services.catalog
            .detail(anime, adult: widget.services.store.adultAllowed)
            .timeout(const Duration(seconds: 4));
        widget.services.tracking.remember(anime);
      } catch (caught) {
        logCaught('player', caught);
        widget.services.tracking.lastError = 'Unable to link this title to both trackers. Retry from Show details.';
      }
    }
    if (resumeFrom != null) {
      savedResume = resumeFrom.inSeconds;
    } else if (isTitle) {
      // Known once the copy reports its length.
      savedResume = 0;
    } else {
      final historyBeforeOpen = widget.services.store.entry(anime);
      savedResume = math.max(
        savedResume,
        historyBeforeOpen?.resumeFor(episode) ?? 0,
      );
      final synced = await widget.services.tracking.resume(anime);
      savedResume = math.max(savedResume, synced.forEpisode(episode));
      if ((historyBeforeOpen?.watched.contains(episode) ?? false) ||
          episode <= widget.services.tracking.progress(anime)) {
        savedResume = 0;
      }
    }
    if (!mounted || g != generation) return;
    try {
      await bounded(player.stop());
      await bounded(clearSubtitleFiles());
      if (!mounted || g != generation) return;
      if (isTitle && (mirror == null || source == null)) {
        final picked = pendingMedia;
        pendingMedia = null;
        // A copy already found may play through a feed the core opened for
        // it, which this would close.
        if (picked == null) await bounded(widget.services.core.stopPlayback());
        final found =
            picked ??
            await request!.open(failedSources, requestScope, (s) {
              if (g != generation) return;
              watchStart(g, searchLimit, searching: true);
              showStatus(s);
            });
        if (!mounted || g != generation) return;
        // A copy that already failed must not open again: the player would
        // go back to finding a copy for good.
        if (found.copy.isNotEmpty && failedSources.contains(found.copy)) {
          throw const CoreFailure('no_stream', noOtherTitleCopy);
        }
        media = found;
        source = mediaSource(found);
        if (casting && local(found)) {
          // A download plays on this screen only.
          await stopCast(resumeHere: false);
          if (!mounted || g != generation) return;
        }
      } else if (mirror == null || onlyProvider != null) {
        final picked = onlyProvider == null ? pendingSource : null;
        pendingSource = null;
        if (picked == null) await bounded(widget.services.core.stopPlayback());
        source =
            picked ??
            await widget.services.resolver.resolve(
              anime,
              episode,
              scope: requestScope,
              exclude: onlyProvider == null ? failedSources : const {},
              mode: onlyProvider == null ? audioMode : 'sub',
              onlyProvider: onlyProvider,
              allowAudioFallback: onlyProvider == null,
              status: (s) {
                if (g != generation) return;
                watchStart(g, searchLimit, searching: true);
                showStatus(s);
              },
            );
      }
      if (!mounted || g != generation) return;
      copy = mirror != null && mirror < source!.streams.length ? mirror : 0;
      final stream = source!.streams[copy];
      if (casting) {
        if (externalTrack != null &&
            !externalSubtitleTracks(stream)
                .any((t) => t['url'] == externalTrack!['url'])) {
          externalTrack = null;
        }
        if (isTitle && resumeFrom == null) {
          savedResume = widget.services.store.flag('ResumePlayback')
              ? request!.resumeAt?.call(0) ?? 0
              : 0;
        }
        await castCurrent(
          start:
              resumeFrom != null || widget.services.store.flag('ResumePlayback')
              ? savedResume.toDouble()
              : 0,
        );
        if (!mounted || g != generation) return;
        // A device that refused it leaves the episode on this screen.
        if (casting) {
          playbackPosition = Duration(seconds: savedResume);
          settle.seek(playbackPosition);
          startedAt = playbackPosition;
          started = true;
          setState(() => busy = false);
          unawaited(loadEpisodes(g));
          unawaited(findOtherAudio());
          showControls();
          return;
        }
      }
      final initial = source!;
      final initialCopy = copy;
      final failure = await selectSubtitleCopy(
        initial: initial,
        initialCopy: initialCopy,
        // A title's copy carries its own subtitle files; there is no other
        // source to hunt through for one with working subtitles.
        enabled: !isTitle && !skipEpisodeSubtitles && audioMode != 'dub',
        scope: requestScope,
        openCopy: (candidate, index) => prepareCopy(candidate, index, g),
        nextSource: (tried) async {
          await bounded(player.stop());
          requestScope.check();
          await bounded(widget.services.core.stopPlayback());
          try {
            return await widget.services.resolver.resolve(
              anime,
              episode,
              scope: requestScope,
              status: (_) {
                if (g == generation) {
                  watchStart(g, searchLimit, searching: true);
                  showStatus('Finding a copy with subtitles');
                }
              },
              exclude: {...failedSources, ...tried, ...torrentSources},
              mode: 'sub',
              allowAudioFallback: false,
            );
          } on CoreFailure catch (e) {
            if (e.code == 'no_stream') return null;
            rethrow;
          }
        },
      );
      if (!mounted || g != generation) return;
      if (failure != null) {
        unsubtitledCopy = (provider: initial.provider, copy: initialCopy);
        setState(() {
          busy = false;
          error =
              'Subtitles could not be loaded from ${failure.host}. '
              'No other copy had working subtitles.';
        });
        return;
      }
      if (keep != null && mirror != null && mirror == initialCopy) {
        await restoreTracks(keep, g);
        if (!mounted || g != generation) return;
      }
      // The copy may list its tracks only after the first pick ran (the
      // track listener waits while loading): pick the audio again now.
      if (!audioSelected) {
        await preferredTracks(g);
        if (!mounted || g != generation) return;
      }
      if (isTitle) {
        final length = player.state.duration.inSeconds;
        final resume =
            resumeFrom?.inSeconds ??
            (widget.services.store.flag('ResumePlayback')
                ? request!.resumeAt?.call(length) ?? 0
                : 0);
        // Near the end the title starts over rather than ending at once.
        savedResume = resume > 0 && resume < length - 30 ? resume : 0;
      } else {
        // So does an episode, and one past the end of a shorter copy.
        final length = player.state.duration.inSeconds;
        final last = resumeFrom == null ? length - 30 : length;
        if (length > 0 && savedResume >= last) savedResume = 0;
      }
      if (savedResume > 0 &&
          (resumeFrom != null ||
              isTitle ||
              widget.services.store.flag('ResumePlayback'))) {
        await player.seek(Duration(seconds: savedResume));
        playbackPosition = Duration(seconds: savedResume);
        settle.seek(playbackPosition);
      }
      startedAt = Duration(seconds: savedResume);
      if (!mounted || g != generation) return;
      startTimer?.cancel();
      startTimeouts = 0;
      setState(() => busy = false);
      if (away && !casting) {
        playWhenBack = true;
      } else {
        await resumePlayback();
      }
      if (!mounted || g != generation) return;
      unawaited(showSecondSubtitles());
      if (isTitle) {
        started = true;
        scrobble('start');
      }
      unawaited(loadEpisodes(g));
      unawaited(loadSkips(g));
      unawaited(findOtherAudio());
      if (!quiet) showControls();
    } on CopyRefused {
      if (!mounted || g != generation) return;
      appLog('player', 'copy $copy of ${source?.provider} was refused');
      startTimer?.cancel();
      // A brief network drop refuses a good copy too: once more, then on.
      if (!reopening) {
        keepTracks = keep;
        await open(mirror: copy, resumeFrom: resumePoint, reopening: true);
      } else {
        await tryAnotherCopy(automatic: true, resumeFrom: resumePoint);
      }
    } on CoreFailure catch (e) {
      if (e.code == 'cancelled') return;
      logCaught('player', e);
      if (mounted && g == generation) {
        setState(() {
          busy = false;
          error = isTitle ? e.message : 'This episode could not be opened.';
        });
      }
    } catch (caught) {
      logCaught('player', caught);
      if (mounted && g == generation) {
        setState(() {
          busy = false;
          error = isTitle
              ? 'This title could not be opened.'
              : 'This episode could not be opened.';
        });
      }
    }
  }

  Future<SubtitleCopyCheck> prepareCopy(
    PlaybackSource candidate,
    int index,
    int g,
  ) async {
    final requestScope = scope;
    await bounded(player.stop());
    requestScope.check();
    await bounded(clearSubtitleFiles());
    requestScope.check();
    source = candidate;
    copy = index;
    externalTrack = null;
    fileSubtitleIds.clear();
    subSelected = false;
    audioSelected = false;
    subtitleRequest++;
    setState(() {
      duration = Duration.zero;
      position = Duration.zero;
    });
    final stream = candidate.streams[index];
    if (stream.torrent) {
      // A torrent shows how much has arrived instead.
      startTimer?.cancel();
      watchLoading(g);
    } else {
      watchStart(g, copyLimit, searching: false);
      showStatus('Loading');
    }
    final headers = Map<String, String>.of(stream.headers);
    if (stream.referrer.isNotEmpty) headers['Referer'] = stream.referrer;
    await configure();
    await configureQuality(stream, headers);
    requestScope.check();
    final url = stream.url.startsWith('http')
        ? stream.url
        : Uri.file(stream.url.replaceFirst('file://', '')).toString();
    final loaded = CopyLoad(
      player.stream.duration,
      player.stream.error,
      limit: Duration(seconds: isTitle ? 25 : 20),
    );
    final bool opened;
    try {
      await player.open(Media(url, httpHeaders: headers), play: false);
      requestScope.check();
      opened = player.state.duration > Duration.zero || await loaded.done;
    } finally {
      loaded.close();
    }
    requestScope.check();
    // The copy opened, so what is left (its subtitles) has its own time.
    if (opened && !stream.torrent) watchStart(g, copyLimit, searching: false);
    if (skipEpisodeSubtitles) {
      subSelected = true;
      await player.setSubtitleTrack(SubtitleTrack.no());
    }
    final failure = await preferredTracks(g);
    return (selected: subSelected, failure: failure);
  }

  Future<void> loadEpisodes(int g) async {
    if (isTitle) return;
    final result = await widget.services.resolver.episodes(source!, scope);
    if (mounted && g == generation) setState(() => episodes = result);
  }

  /// Opening, ending and recap times: from the source and the skip time
  /// services for anime, from the request (TheIntroDB) for films and series
  /// episodes.
  Future<void> loadSkips(int g) async {
    final from = source;
    if (from == null) return;
    final title = isTitle;
    final found = title
        ? await skips.forTitle(request!, duration.inMilliseconds / 1000, scope)
        : await skips.forEpisode(
            from,
            anime,
            episode,
            scope,
            length: () => duration.inMilliseconds / 1000,
            stillWanted: () => mounted && g == generation,
          );
    if (found == null || !mounted || g != generation) return;
    if (title != isTitle) return;
    setState(() {
      skips
        ..spans = found
        ..song = openingOf;
    });
  }

  /// What the opening playing is known by: the show and its episode, or the
  /// season of a series. A film has none.
  ({String show, int episode})? get openingOf {
    if (!isTitle) return (show: anime.key, episode: episode);
    final show = statsKey, season = number(request!.remote?['season']);
    final n = number(request!.remote?['episode']);
    return show == null || n <= 0 ? null : (show: '$show:$season', episode: n);
  }

  Future<SubtitleFailure?> preferredTracks(int g) async {
    if (!mounted || g != generation || selectingTracks == g) return null;
    selectingTracks = g;
    try {
      return await pickPreferredTracks(g, subtitleRequest);
    } finally {
      if (selectingTracks == g) selectingTracks = null;
    }
  }

  Future<SubtitleFailure?> pickPreferredTracks(int g, int request) async {
    final s = widget.services.store;
    if (!audioSelected) {
      for (final language in [
        // The language that played before a reconnect, then one picked
        // from another copy, then the audio the source names (a
        // Lithuanian dub).
        ?reconnectAudio,
        ?wantedAudio,
        ...?media?.audioLanguage
            .split(',')
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty && isTitle),
        ...s.text('AudioLanguages').split(','),
      ]) {
        final matches = player.state.tracks.audio.where(
          (t) =>
              t.id != 'auto' &&
              t.id != 'no' &&
              languageMatches(t.language, t.title, language.trim()),
        );
        if (matches.isNotEmpty) {
          audioSelected = true;
          await player.setAudioTrack(matches.first);
          break;
        }
      }
    }
    if (subSelected ||
        source == null ||
        !mounted ||
        g != generation ||
        request != subtitleRequest ||
        casting) {
      return null;
    }
    if (isTitle && dubbedTitle) {
      subSelected = true;
      await player.setSubtitleTrack(SubtitleTrack.no());
      return null;
    }
    final stream = source!.streams[copy];
    SubtitleFailure? failure;
    final attempted = <Object?>{};
    void recordFailure(SubtitleFailure problem) {
      if (problem.host != null) failure ??= problem;
    }

    final preferences = s
        .text('SubsLanguage')
        .toLowerCase()
        .split(',')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty);
    for (final preferred in preferences) {
      if (preferred == 'none' || preferred == 'off') {
        subSelected = true;
        await player.setSubtitleTrack(SubtitleTrack.no());
        return null;
      }
      final candidates = <({SubtitleTrack? embedded, Json? external})>[
        for (final track in player.state.tracks.subtitle)
          if (track.id != 'auto' &&
              track.id != 'no' &&
              languageMatches(track.language, track.title, preferred))
            (embedded: track, external: null),
        for (final track in externalSubtitleTracks(stream))
          if (languageMatches(
            track['language'] as String?,
            track['label'] as String?,
            preferred,
          ))
            (embedded: null, external: track),
      ];
      for (final candidate in dialogueSubtitleOrder(
        candidates,
        language: (t) =>
            t.embedded?.language ?? t.external?['language'] as String?,
        label: (t) => t.embedded?.title ?? t.external?['label'] as String?,
      )) {
        if (candidate.embedded case final track?) {
          subSelected = true;
          await player.setSubtitleTrack(track);
          return null;
        }
        final track = candidate.external!;
        if (!attempted.add(track['url'])) continue;
        if (await externalSubtitle(
          track,
          g,
          request,
          manual: false,
          onFailure: recordFailure,
        )) {
          subSelected = true;
          return null;
        }
        if (!mounted || g != generation || request != subtitleRequest) {
          return null;
        }
      }
    }
    // Some providers only return a single, unlabelled sidecar.
    final legacy = externalSubtitleTracks(stream)
        .where((t) => t['url'] == stream.subtitle && t['language'] == null)
        .firstOrNull;
    if (legacy != null &&
        attempted.add(legacy['url']) &&
        await externalSubtitle(
          legacy,
          g,
          request,
          manual: false,
          onFailure: recordFailure,
        )) {
      subSelected = true;
      return null;
    }
    return failure;
  }

  /// Shows the second subtitles this copy has in the language picked for
  /// them, if any.
  Future<void> showSecondSubtitles() async {
    final from = source;
    if (from == null || !mounted || casting || profileStopped) return;
    await secondSubtitles.show(
      widget.services.store.text('SecondSubtitle'),
      files: externalSubtitleTracks(from.streams[copy]),
      first: externalTrack,
    );
    if (mounted) setState(() {});
  }

  /// Puts a subtitle file into the player's tracks for the second
  /// subtitles; returns its track id.
  Future<String?> loadSecondFile(Json track) async {
    final g = generation;
    Directory? temporary;
    try {
      final subtitle = await readSubtitle(
        track['url'] as String? ?? '',
        Duration(seconds: Host.android ? 23 : 15),
      );
      final cache = await getTemporaryDirectory();
      temporary = await cache.createTemp('otakase-subtitle-');
      final file = File('${temporary.path}/second.${subtitle.extension}');
      await file.writeAsBytes(subtitle.bytes, flush: true);
      if (!mounted || g != generation) return null;
      await player.mpvCommand([
        'sub-add',
        file.path,
        'auto',
        track['label'] as String? ?? 'Subtitles',
        track['language'] as String? ?? 'auto',
      ]);
      final last =
          (int.tryParse(await player.mpvGet('track-list/count') ?? '') ?? 0) -
          1;
      final added = await player.mpvGet('track-list/$last/external-filename');
      if (!isActiveSubtitleFile(file, added ?? '')) return null;
      final id = await player.mpvGet('track-list/$last/id');
      if (!mounted || g != generation || id == null) return null;
      fileSubtitleIds.add(id);
      subtitleDirectories.add(temporary);
      temporary = null;
      return id;
    } catch (caught) {
      logCaught('player', caught);
      return null;
    } finally {
      if (temporary != null) await deleteSubtitleDirectory(temporary);
    }
  }

  /// Reads a subtitle file, from its site or from beside a download.
  Future<({List<int> bytes, String extension})> readSubtitle(
    String link,
    Duration timeout,
  ) => link.startsWith('http') || !isTitle
      ? downloadSubtitle(
          widget.services.catalog.client,
          source!.streams[copy],
          link,
          nativeCore: Host.android ? widget.services.core : null,
          scope: scope,
          timeout: timeout,
        )
      : localSubtitle(link);

  final subtitleDirectories = <Directory>{};

  Future<void> clearSubtitleFiles() async {
    final directories = subtitleDirectories.toList();
    subtitleDirectories.clear();
    await Future.wait(directories.map(deleteSubtitleDirectory));
  }

  Future<bool> externalSubtitle(
    Json track,
    int g,
    int request, {
    bool manual = true,
    void Function(SubtitleFailure)? onFailure,
  }) async {
    if (casting) {
      externalTrack = track;
      if (manual) unawaited(castCurrent(start: position.inSeconds.toDouble()));
      return true;
    }
    Directory? temporary;
    bool current() => mounted && g == generation && request == subtitleRequest;
    try {
      final subtitle = await readSubtitle(
        track['url'] as String? ?? '',
        !manual &&
                busy &&
                audioMode == 'sub' &&
                source?.mode == 'sub' &&
                !isTitle
            ? const Duration(seconds: 6)
            // A slow subtitle host must not hold a film back until the
            // start limit gives the whole copy up.
            : !manual && busy && isTitle
            ? const Duration(seconds: 12)
            : Duration(seconds: Host.android ? 23 : 15),
      );
      if (!current()) return false;
      final title = track['label'] as String? ?? 'Subtitles';
      final language = track['language'] as String?;
      if (Host.android && player.isMpv) {
        final File file;
        try {
          final cache = await getTemporaryDirectory();
          temporary = await cache.createTemp('otakase-subtitle-');
          file = File('${temporary.path}/track.${subtitle.extension}');
          await file.writeAsBytes(subtitle.bytes, flush: true);
        } on Exception {
          throw const SubtitleFailure('The subtitle file could not be saved.');
        }
        if (!current()) return false;
        await player.setSubtitleTrack(
          SubtitleTrack.uri(file.path, title: title, language: language),
        );
        final active =
            await player.mpvGet('current-tracks/sub/external-filename') ?? '';
        if (!isActiveSubtitleFile(file, active)) {
          throw const SubtitleFailure(
            'The player could not open this subtitle file.',
          );
        }
        if (!current()) return false;
        subtitleDirectories.add(temporary);
        temporary = null;
      } else {
        await player.setSubtitleTrack(
          SubtitleTrack.data(
            utf8.decode(subtitle.bytes, allowMalformed: true),
            title: title,
            language: language,
          ),
        );
      }
      if (!current()) return false;
      final sid = await player.mpvGet('sid');
      if (sid != null && sid != 'no') fileSubtitleIds.add(sid);
      if (!current()) return false;
      externalTrack = track;
      if (!busy) unawaited(showSecondSubtitles());
      return true;
    } catch (e) {
      if (e is SubtitleFailure && current()) onFailure?.call(e);
      if (manual && mounted && current()) {
        final message = e is SubtitleFailure
            ? e.message
            : 'The player could not open this subtitle file.';
        ScaffoldMessenger.of(context)
            .showSnackBar(placeNote(context, SnackBar(content: Text(message))));
      }
      return false;
    } finally {
      if (temporary != null) await deleteSubtitleDirectory(temporary);
    }
  }

  /// A subtitle file kept next to a download.
  Future<({List<int> bytes, String extension})> localSubtitle(
    String link,
  ) async {
    final path = link.replaceFirst('file://', '');
    final List<int> bytes;
    try {
      bytes = await File(path).readAsBytes();
    } on Exception {
      throw const SubtitleFailure('The subtitle file could not be read.');
    }
    try {
      final extension = subtitleExtension(bytes, Uri.file(path));
      return (
        bytes: extension == 'vtt' ? repairWebVtt(bytes) : bytes,
        extension: extension,
      );
    } on FormatException {
      throw const SubtitleFailure('The subtitle file is not readable.');
    }
  }

  void tick(Duration p) {
    if (profileStopped) return;
    if (!mounted ||
        busy ||
        (p == Duration.zero && player.state.completed && !casting)) {
      return;
    }
    // A dropping stream reports zero: keep the real spot for the reconnect.
    if (!casting && droppedToStart(p, playbackPosition, seekRequest)) return;
    if (!casting && droppedToEnd(p, playbackPosition, duration, seekRequest)) {
      appLog(
        'player',
        'nothing to play at ${playbackPosition.inSeconds} s, jump to the end ignored',
      );
      return;
    }
    final asked = seekRequest;
    if (asked != null && p > asked + const Duration(seconds: 5)) {
      seekRequest = null;
    }
    settle.sample(p);
    if (settle.ran) watchProgress.played = true;
    if (p != playbackPosition) {
      playbackPosition = p;
      watchForStall();
    }
    if (!playedFromSource &&
        !casting &&
        settle.ran &&
        p > startedAt + const Duration(seconds: 3)) {
      playedFromSource = true;
      noteSourceHealth('Working');
      // Whoever plays it on has made up their mind about that night.
      final show = isTitle ? request!.item?.key : anime.key;
      if (show != null) unawaited(Naps(widget.services).forget(show));
    }
    nightTick();
    if (isTitle) {
      skipCue(p);
      markWatched(p);
      return;
    }
    if (p > Duration.zero && source != null) {
      widget.services.discord.observe(anime, episode, p.inMilliseconds / 1000);
      unawaited(
        widget.services.discord.reportProvider(
          source!.provider,
          true,
          'playback',
          '',
        ),
      );
      unawaited(widget.services.store.rememberSource(anime, source!.provider));
    }
    skipCue(p);
    markWatched(p);
  }

  /// Playback is at [p]: skips the span it entered when automatic skipping
  /// is on, else offers the skip button. Anime, films and series episodes
  /// alike.
  void skipCue(Duration p) {
    final skip = skips.at(p.inMilliseconds / 1000);
    if (!scrubbing) position = p;
    if (skip.changed) setState(() {});
    if (lastOne && p > const Duration(seconds: 5)) unawaited(ending());
    // The credits of the last one play under the stats, never skipped.
    if (creditsMoment(p)) return;
    switch (skip.cue) {
      case SkipCue.skip:
        final span = active!, known = skips.known(span);
        unawaited(skipSpan(span));
        if (known != null) noteOpening(span, known);
      case SkipCue.offer when !panelOpen && !scrubbing && !covered:
        setState(() => overlay = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && active != null) skipFocus.requestFocus();
        });
      default:
    }
  }

  /// The opening that was just left out because the viewer knows it, while
  /// its note is up.
  ({SkipSpan span, KnownOpening known})? leftOut;
  Timer? leftOutTimer;

  void noteOpening(SkipSpan span, KnownOpening known) {
    leftOutTimer?.cancel();
    leftOutTimer = Timer(const Duration(seconds: 8), closeOpeningNote);
    setState(() => leftOut = (span: span, known: known));
    if (hasRemote && !overlay) focusOnTV(noteFocus);
  }

  void closeOpeningNote() {
    leftOutTimer?.cancel();
    if (leftOut == null || !mounted) return;
    final focused = noteFocus.hasFocus;
    setState(() => leftOut = null);
    if (focused) (overlay ? playFocus : surface).requestFocus();
  }

  /// Goes back to the opening that was left out.
  void playOpening() {
    final span = leftOut?.span;
    if (span == null) return;
    closeOpeningNote();
    final key = statsKey;
    if (key != null) {
      unawaited(
        WatchStats.of(widget.services.store)
            .skipped(key, (span.start - span.end).round()),
      );
    }
    unawaited(seekTo(Duration(milliseconds: (span.start * 1000).round())));
  }

  /// What a friend at the window did last, while its note is up.
  WindowNote? windowNote;
  Timer? windowNoteTimer;

  void noteWindow(WindowNote note) {
    if (!mounted) return;
    windowNoteTimer?.cancel();
    windowNoteTimer = Timer(const Duration(seconds: 8), closeWindowNote);
    setState(() => windowNote = note);
    if (note.news == WindowNews.knock && hasRemote && !overlay) {
      focusOnTV(noteFocus);
    }
  }

  void closeWindowNote() {
    windowNoteTimer?.cancel();
    if (windowNote == null || !mounted) return;
    final focused = noteFocus.hasFocus;
    setState(() => windowNote = null);
    if (focused) (overlay ? playFocus : surface).requestFocus();
  }

  /// Says once that this player follows a friend's.
  void tellLed() {
    final seat = widget.services.litWindows.seat;
    if (seat == null || seat.told) return;
    seat.told = true;
    noteWindow(WindowNote(WindowNews.along, seat.host));
  }

  /// Who watches along, as the button for them says it.
  late String company = sayCompany();

  String sayCompany() => switch (widget.services.litWindows.company) {
    [] => '',
    [final one] => 'With ${one.name}',
    final more => 'With ${more.length} friends',
  };

  void companyChanged() {
    final said = sayCompany();
    if (mounted && said != company) setState(() => company = said);
  }

  /// The way out of watching along, for the one who came and the one who has
  /// guests.
  Future<void> companyPanel() async {
    const alone = 'Watch alone', close = 'Close my curtain';
    final windows = widget.services.litWindows, led = this.led;
    panelOpen = true;
    final chosen = await chooseValue(context, company, [
      'Keep watching together',
      led ? alone : close,
    ]);
    panelOpen = false;
    if (chosen == alone) windows.getUp();
    if (chosen == close) {
      try {
        await windows.setOpen(false);
      } catch (e) {
        logCaught('lit_windows', e);
        if (mounted) communityMessage(context, errorMessage(e));
      }
    }
    if (mounted) showControls();
  }

  /// A line at the left of the picture with something to do about it.
  Widget? sideNote() {
    if (windowNote case final note?) {
      return WindowNoteCard(
        note: note,
        isTV: widget.isTV,
        focusNode: noteFocus,
        onWave: () {
          widget.services.litWindows.wave(note.who);
          closeWindowNote();
        },
      );
    }
    if (leftOut case (span: _, :final known)) {
      return OpeningNote(
        known: known,
        isTV: widget.isTV,
        focusNode: noteFocus,
        onPlay: playOpening,
      );
    }
    if (!sharperOffered || casting) return null;
    return SharperNote(
      quality: sharper!.quality,
      isTV: widget.isTV,
      onShow: () => unawaited(compareSharper()),
    );
  }

  /// Whether the note about a small copy is up.
  bool sharperOffered = false;
  Timer? sharperTimer;

  /// Says once on this device that a small copy can be sharper, when nothing
  /// else is on the picture.
  void offerSharper() {
    final store = widget.services.store;
    if (store.flag('SharperOffered') ||
        SharperMode.of(store) != SharperMode.off) {
      return;
    }
    sharperTimer = Timer(const Duration(seconds: 12), () {
      if (!mounted) return;
      final free =
          !busy &&
          !casting &&
          !small &&
          !covered &&
          !panelOpen &&
          !jumpNote &&
          leftOut == null &&
          windowNote == null &&
          active == null &&
          marking == null &&
          endStage == null &&
          countdownSeconds == 0 &&
          error.isEmpty &&
          player.state.playing;
      if (!free || sharper!.room < 1.5) return offerSharper();
      unawaited(store.set('SharperOffered', true));
      setState(() => sharperOffered = true);
      sharperTimer = Timer(const Duration(seconds: 12), closeSharperNote);
    });
  }

  void closeSharperNote() {
    sharperTimer?.cancel();
    if (sharperOffered && mounted) setState(() => sharperOffered = false);
  }

  /// Holds the picture still to look at it with and without sharper lines.
  Future<void> compareSharper() async {
    final sharper = this.sharper!, store = widget.services.store;
    closeSharperNote();
    final on = SharperMode.of(store) != SharperMode.off;
    final goOn = player.state.playing;
    panelOpen = true;
    await pausePlayback();
    if (!mounted) return;
    final keep = await Navigator.push<bool>(
      context,
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => SharperCompare(
          picture: Video(controller: video, controls: NoVideoControls),
          shape: pictureSize.aspectRatio,
          prepare: sharper.compare,
          show: sharper.show,
          on: on,
          isTV: widget.isTV,
        ),
      ),
    );
    panelOpen = false;
    if (keep != null && keep != on) {
      await setSharper(
        store,
        !keep
            ? SharperMode.off
            : sharper.room > 0
            ? SharperMode.small
            : SharperMode.always,
      );
    }
    await sharper.compared();
    if (!mounted) return;
    if (goOn) await resumePlayback();
    showControls();
  }

  /// A short line at the bottom, over the picture.
  void tell(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(placeNote(context, SnackBar(content: Text(text))));
  }

  /// Marks what is playing watched as soon as leaving it would, once it has
  /// played a moment there, instead of waiting for the player to close: an
  /// app that is killed or crashes near the end loses nothing.
  void markWatched(Duration p) {
    final marked = isTitle
        ? watchProgress.markedWatched
        : watchProgress.completed.contains(episode);
    if (marked ||
        !copyLengthOk ||
        !settle.playedFor(const Duration(seconds: 10)) ||
        !leavingCounts(
          p,
          duration,
          spans,
          percent: watchedPercent,
          nearEnd: isTitle,
        )) {
      return;
    }
    if (isTitle) watchProgress.markedWatched = true;
    unawaited(save(completed: true));
    if (isTitle) sendStop();
  }

  int get watchedPercent =>
      widget.services.store.integer('PercentageToMarkComplete');

  /// Whether playback stopped at the end: it played there, or the viewer
  /// skipped there and the player ended before reporting where it landed.
  /// A copy that never played has no end.
  bool get atEnd =>
      watchProgress.played &&
      (reachedEpisodeEnd(playbackPosition, duration) ||
          reachedEpisodeEnd(seekRequest ?? Duration.zero, duration));

  /// Whether this copy is about as long as the title usually runs; a short
  /// placeholder clip played to its end is no watched episode.
  /// Episode lengths vary more than film lengths, so for anime only a copy
  /// under a third of the usual length counts as cut short; for a film,
  /// under half.
  bool get copyLengthOk => copyLengthPlausible(
    duration,
    isTitle ? request!.length : anime.duration * 60 * 2 ~/ 3,
  );

  void playbackEnded() {
    if (!mounted || profileStopped || busy || finished) return;
    if (!copyLengthOk || !atEnd) {
      if (casting) {
        unawaited(save());
        scrobble('pause');
        setState(() {
          error = isTitle
              ? 'The cast stopped before the end.'
              : 'The cast stopped before the end of the episode.';
          overlay = true;
        });
      } else if (!copyLengthOk) {
        // A placeholder clip: the next copy starts the episode afresh.
        playbackPosition = Duration.zero;
        savedResume = 0;
        unawaited(recoverPlayback('This copy is far shorter than the episode'));
      } else {
        unawaited(recoverPlayback('Stream ended early'));
      }
      return;
    }
    finished = true;
    playRequested = false;
    stall.cancel();
    if (isTitle) {
      unawaited(titleEnded());
      return;
    }
    unawaited(save(completed: true));
    if (playQueue()) return;
    if (evening != null) {
      goOnEvening();
    } else if (lastOne) {
      unawaited(showEnding());
    } else {
      offerNext();
    }
  }

  /// A film or series episode reached its end, played or skipped to: it is
  /// watched and the next episode is offered.
  Future<void> titleEnded() async {
    if (!watchProgress.markedWatched) {
      watchProgress.markedWatched = true;
      await save(completed: true);
    }
    sendStop();
    if (playQueue()) return;
    if (!mounted) return;
    if (evening != null) {
      goOnEvening();
      return;
    }
    final next = request!.next?.call();
    if (next == null) {
      unawaited(showEnding());
      return;
    }
    upcoming.title = next;
    offerNext();
  }

  /// What the evening has after this film or episode, or null at its end.
  Evening? get afterThis => evening?.after(
    season: number(request?.remote?['season']),
    episode: isTitle ? number(request?.remote?['episode']) : episode,
    at: eveningClock(),
  );

  /// Whether [next] is another course and not one more episode of this show.
  bool isCourse(Evening next) => next.course != evening!.course || !hasNext;

  /// Offers what the evening has next. The kitchen closes after the last of
  /// it.
  void goOnEvening() {
    final next = afterThis;
    if (next == null) {
      return replaceWith(
        kitchenClosedRoute(widget.services, evening!, widget.isTV),
      );
    }
    final course = isCourse(next);
    setState(() {
      nextCourse = course ? next : null;
      if (isTitle && !course) upcoming.title = request!.next?.call();
    });
    offerNext();
  }

  Future<void> serve(Evening next) async {
    upcoming.stop();
    await pausePlayback();
    await save(leaving: true, toNext: true);
    await watchProgress.flush();
    if (!mounted || profileStopped) return;
    final device = casting ? cast.device : null;
    replaceWith(
      OtakaseRoute<void>(
        builder: (_) =>
            eveningPlayer(widget.services, next, widget.isTV, castTo: device),
      ),
    );
  }

  /// Puts [route] in place of the player, with whatever sheet lies on it.
  void replaceWith(Route<void> route) {
    final navigator = Navigator.of(context), mine = ModalRoute.of(context);
    navigator.popUntil((r) => r == mine);
    unawaited(navigator.pushReplacement(route));
  }

  /// What a phone remote queued on this TV plays once this ends, in place
  /// of the next episode or the end screen.
  bool playQueue() {
    final remote = widget.services.tvRemote;
    if (!mounted || !remote.hasQueued) return false;
    final label = remote.queued.first;
    if (!remote.playQueued()) return false;
    flash.show('Up next: $label');
    return true;
  }

  void watchForStall() {
    stall.cancel();
    if (!mounted ||
        busy ||
        casting ||
        !playRequested ||
        finished ||
        error.isNotEmpty) {
      return;
    }
    stall.arm(() {
      if (!scrubbing) {
        unawaited(recoverPlayback('Playback stopped making progress'));
      } else {
        watchForStall();
      }
    });
  }

  Future<void> recoverPlayback(String reason, {bool reopen = true}) async {
    if (!mounted ||
        profileStopped ||
        casting ||
        busy ||
        retrying ||
        finished ||
        error.isNotEmpty ||
        source == null) {
      return;
    }
    appLog('player', 'recovering from: $reason');
    retrying = true;
    final playing = player.state.track.audio;
    reconnectAudio = realTrackId(playing.id)
        ? audioLanguageKey(playing.language, playing.title)
        : null;
    // A copy that never started is still being found, not reconnected.
    streamDropped =
        duration > Duration.zero || playbackPosition > Duration.zero;
    final g = generation;
    // A copy that failed before it played keeps the spot it was opened at.
    final resume = resumePoint ?? Duration(seconds: savedResume);
    try {
      // The viewer may give up while this reconnects, when there is no spot
      // to go by any more: past the watched point it counts now.
      await save(leaving: true);
      if (!mounted || g != generation) return;
      if (reopen && !reopenedCopy) {
        rememberTracks();
        await open(mirror: copy, resumeFrom: resume, reopening: true);
        if (!mounted || generation != g + 1 || error.isEmpty) return;
      }
      if (!isTitle) {
        unawaited(
          widget.services.discord.reportProvider(
            source!.provider,
            false,
            'playback',
            reason,
          ),
        );
      }
      await tryAnotherCopy(automatic: true, resumeFrom: resume);
    } finally {
      retrying = false;
      streamDropped = false;
      reconnectAudio = null;
      // The reopened copy settles (stop, play) just after: stay hidden.
      if (quietUntil != null) {
        quietUntil = DateTime.now().add(const Duration(seconds: 3));
      }
      if (mounted) {
        if (player.state.completed &&
            !finished &&
            g != generation &&
            error.isEmpty) {
          playbackEnded();
        } else {
          watchForStall();
        }
      }
    }
  }

  /// Saves where playback is. A quiet save keeps the spot in memory only;
  /// any other save writes the history and tells the app. When [leaving],
  /// what is left may count as watched, [toNext] when it is left for the
  /// episode after it (see [leavingCounts]).
  Future<void> save({
    bool completed = false,
    bool leaving = false,
    bool toNext = false,
    bool quiet = false,
  }) async {
    if (profileStopped) return;
    await saveSpot(
      completed: completed,
      leaving: leaving,
      toNext: toNext,
      quiet: quiet,
    );
    if (!quiet && !isTitle) await watchProgress.flushHistory();
  }

  Future<void> saveSpot({
    required bool completed,
    required bool leaving,
    required bool toNext,
    required bool quiet,
  }) async {
    if (busy || duration <= Duration.zero) return;
    final at = playbackPosition;
    final counts =
        leaving &&
        watchProgress.played &&
        copyLengthOk &&
        leavingCounts(
          at,
          duration,
          spans,
          percent: watchedPercent,
          // Going on from a copy that failed says nothing about this one.
          toNext: toNext && error.isEmpty,
          nearEnd: isTitle,
        );
    if (isTitle) {
      if (counts) watchProgress.markedWatched = true;
      final saved = watchProgress.saveTitle(
        request!,
        at,
        duration,
        completed: completed,
      );
      if (counts) sendStop();
      return saved;
    }
    await watchProgress.saveEpisode(
      EpisodeSpot(
        anime: anime,
        episode: episode,
        at: at,
        length: duration,
        counts: counts,
      ),
      completed: completed,
      quiet: quiet,
    );
  }

  /// Till when a reconnect keeps the controls from showing by themselves.
  DateTime? quietUntil;

  bool get quiet {
    final until = quietUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  void showControls() {
    hideTimer?.cancel();
    if (!mounted || endStage != null || covered || stillPicture.covered) return;
    // On a computer it waits for its button, which a mouse has to reach.
    if (!isDesktop) closeJumpNote();
    setState(() => overlay = true);
    hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted &&
          !panelOpen &&
          !scrubbing &&
          active == null &&
          countdownSeconds == 0 &&
          marking == null &&
          !casting &&
          // With a screen reader on they stay: finding a button by ear
          // takes longer than this.
          !MediaQuery.accessibleNavigationOf(context) &&
          player.state.playing) {
        setState(() {
          overlay = false;
          jumpNote = !small && widget.services.store.noteWaits('player');
        });
        // Loading and error buttons stay on screen and keep the remote.
        if (!busy && error.isEmpty) surface.requestFocus();
      }
    });
  }

  /// The first video says how to jump in it once its controls are gone.
  bool jumpNote = false;
  void closeJumpNote() {
    if (!jumpNote) return;
    setState(() => jumpNote = false);
    unawaited(widget.services.store.noteSeen('player'));
  }

  /// Adds up quick repeated skips for [skipBy].
  final skipTally = SkipTally();
  DateTime lastHeldSkip = DateTime(0);
  static const heldEvery = Duration(milliseconds: 180);

  /// A skip the viewer made (keys, remote, buttons, double tap): seeks and
  /// shows the running total, so three quick +10s read "+30 s".
  Future<void> skipBy(int seconds, {bool held = false}) async {
    if (seconds == 0) return;
    // A held key repeats some 20 times a second: take a step every 180 ms
    // so holding speeds up through the tally instead of racing away.
    final now = DateTime.now();
    if (held && now.difference(lastHeldSkip) < heldEvery) return;
    lastHeldSkip = now;
    final target = skipTally.add(seconds, position, duration);
    if (quietSkips) {
      skipNote(skipTally.label, target);
    } else {
      showControls();
      flash.show(skipTally.label);
    }
    await seekTo(target);
  }

  /// On TV with the controls hidden, skips keep them hidden: only a small
  /// note at the top says how far and where (see [skipNote]).
  bool get quietSkips => widget.isTV && !overlay;

  /// The small note a quiet TV skip shows at the top: how far, where it
  /// landed and a thin line for the place in the episode.
  void skipNote(String label, Duration target) {
    flash.show(
      '$label  ·  ${DesktopPlayerBar.time(target)} / '
      '${DesktopPlayerBar.time(duration)}',
      progress: duration > Duration.zero
          ? target.inMilliseconds / duration.inMilliseconds
          : 0,
    );
  }

  Future<void> seek(int seconds) async {
    final target = Duration(
      milliseconds: (position.inMilliseconds + seconds * 1000).clamp(
        0,
        math.max(0, duration.inMilliseconds),
      ),
    );
    if (quietSkips) {
      skipNote(skipLabel(seconds), target);
    } else {
      showControls();
    }
    await seekTo(target);
  }

  Future<void> playPause() => isPlaying ? pausePlayback() : resumePlayback();

  /// A real TV: computers draw their screens with isTV on.
  bool get hasRemote => widget.isTV && !isDesktop;

  /// The speed to go back to once the picture or OK is let go, and the one it
  /// runs at until then.
  double? rateBefore, heldRate;

  /// OK is down on the picture. It pauses when let go at once and speeds up
  /// when held.
  bool okDown = false;

  /// Runs at double speed until [letGo]. Not in a watch party, where everyone
  /// keeps the same pace.
  void hold() {
    if (rateBefore != null ||
        !isPlaying ||
        casting ||
        together ||
        busy ||
        error.isNotEmpty ||
        endStage != null) {
      return;
    }
    closeJumpNote();
    final now = player.state.rate;
    setState(() {
      rateBefore = now;
      heldRate = now < 2 ? 2 : now + 1;
      overlay = false;
    });
    if (hasRemote) surface.requestFocus();
    unawaited(player.setRate(heldRate!));
  }

  void letGo() {
    final before = rateBefore;
    okDown = false;
    if (before == null) return;
    rateBefore = heldRate = null;
    unawaited(player.setRate(before));
    if (mounted) setState(() {});
  }

  Future<void> pausePlayback() async {
    playWhenBack = false;
    if (!casting) {
      playRequested = false;
      stall.cancel();
      return player.pause();
    }
    await castControl('pause');
  }

  Future<void> resumePlayback() async {
    playWhenBack = false;
    if (!casting) {
      playRequested = true;
      watchForStall();
      return player.play();
    }
    await castControl('play');
  }

  Future<void> skipSpan(SkipSpan span) {
    final key = statsKey;
    if (key != null) {
      final from = math.max(span.start, playbackPosition.inMilliseconds / 1000);
      unawaited(
        WatchStats.of(widget.services.store)
            .skipped(key, (span.end - from).round()),
      );
    }
    return seekTo(Duration(milliseconds: (span.end * 1000).round()));
  }

  /// Where this show's or film's watch stats are kept; null for a file.
  String? get statsKey {
    if (!isTitle) return anime.key;
    final item = request!.item;
    return item == null ? null : titleStatsKey(item.kind, item.trakt);
  }

  /// Moves playback here or on the cast device.
  Future<void> seekTo(Duration target) async {
    seekRequest = target;
    settle.seek(target);
    if (!casting) {
      await player.seek(target);
      watchForStall();
      return;
    }
    setState(() => position = target);
    await castControl('seek', target.inMilliseconds / 1000);
  }

  Future<void> castControl(String action, [double value = 0]) async {
    try {
      await cast.control(action, value);
      await pollCast();
    } catch (caught) {
      logCaught('player', caught);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          placeNote(
            context,
            const SnackBar(content: Text('The cast device did not answer.')),
          ),
        );
      }
    }
  }

  /// Picks a device and moves the episode there, or offers to stop.
  Future<void> castMenu() async {
    // A download is cast from this device; another Otakase streams the
    // same episode or film instead, when the download knows which it is.
    panelOpen = true;
    showControls();
    final target = await pickPlayTarget(
      context,
      widget.services,
      here: false,
      // Titles a TV cannot find stay on cast.
      otakase: !widget.isTV && (!isTitle || request!.remote != null),
      caster: cast.client,
    );
    panelOpen = false;
    if (!mounted) return;
    switch (target) {
      case PlayOnCast(:final device):
        await startCast(device);
      case PlayOnTV(:final tv):
        await handOff(tv);
      case PlayHere() || null:
        showControls();
    }
  }

  /// Moves this episode to an Otakase TV at the same spot, then turns this
  /// screen into its remote.
  Future<void> handOff(TVDevice tv) async {
    final at = position.inSeconds;
    flash.show('Sending to ${tv.name}…');
    try {
      final link = widget.services.controlTV(tv);
      await link.ready();
      await link.send(
        'start',
        args: isTitle
            ? {...request!.remote!, 'position': at}
            : {
                'anilist_id': anime.id,
                'episode': episode,
                'position': at,
                'mode': source?.mode ?? audioMode,
              },
      );
    } catch (e) {
      if (mounted) flash.show(errorMessage(e));
      return;
    }
    if (!mounted) return;
    await save();
    await player.pause();
    if (casting) await stopCast(resumeHere: false);
    if (!mounted) return;
    final navigator = Navigator.of(context);
    navigator.pop();
    unawaited(
      navigator.push(
        OtakaseRoute<void>(
          builder: (_) => RemoteNowPlaying(
            services: widget.services,
            starting: isTitle
                ? [
                    request!.title,
                    request!.subtitle,
                  ].where((s) => s.isNotEmpty).join(' · ')
                : anime.airedEpisodes == 1
                ? anime.title
                : '${anime.title} · Episode $episode',
          ),
        ),
      ),
    );
  }

  Future<void> startCast(CastDevice device) async {
    final at = position.inSeconds.toDouble();
    await save();
    cast.begin(device);
    playRequested = false;
    stall.cancel();
    await player.pause();
    if (!mounted) return;
    setState(() => overlay = true);
    if (source == null || busy) return; // open() casts once it resolves.
    await castCurrent(start: at);
  }

  /// Keep an explicit external choice, otherwise prefer dialogue for casting.
  String castSubtitle(ResolvedStream stream) => castSubtitleFor(
    stream,
    isTitle: isTitle,
    mode: source?.mode ?? audioMode,
    languages: widget.services.store.text('SubsLanguage'),
    externalTrack: externalTrack,
    skipEpisodeSubtitles: skipEpisodeSubtitles,
    castsFile: castsFile,
    subSelected: subSelected,
    dubbedTitle: dubbedTitle,
  );

  /// The subtitle files a cast can take along, by the id they are picked
  /// with.
  Map<String, Json> get castSubtitles => {
    if (source case final source?)
      for (final (i, track) in externalSubtitleTracks(
        source.streams[copy],
      ).indexed)
        if (!isTitle || castsFile || '${track['url']}'.startsWith('http'))
          'file:$i': track,
  };

  /// [castSubtitles] as a phone lists them, with Off first.
  List<Json> castSubtitleChoices() {
    final tracks = castSubtitles;
    if (tracks.isEmpty) return const [];
    final sent = castSubtitle(source!.streams[copy]);
    final labels = distinctLabels([
      for (final t in tracks.values)
        trackLabel(
          '',
          t['label'] as String?,
          t['language'] as String?,
          kind: 'Subtitles',
        ),
    ]);
    return [
      {'id': 'no', 'label': 'Off', 'on': sent.isEmpty},
      for (final (i, MapEntry(key: id, value: t)) in tracks.entries.indexed)
        {'id': id, 'label': labels[i], 'on': t['url'] == sent},
    ];
  }

  /// Casts again from the same spot with the subtitles [id], or without any.
  Future<void> pickCastSubtitle(String id) async {
    final track = castSubtitles[id];
    if (track == null && id != 'no') return;
    setState(() {
      externalTrack = track;
      skipEpisodeSubtitles = track == null;
    });
    await castCurrent(start: position.inSeconds.toDouble());
  }

  /// Sends the current copy of the episode to the cast device.
  Future<void> castCurrent({double start = 0}) async {
    if (!casting || source == null) return;
    final stream = source!.streams[copy];
    try {
      await cast.send(
        stream: stream,
        title: isTitle
            ? [
                request!.title,
                request!.subtitle,
              ].where((s) => s.isNotEmpty).join(' · ')
            : '${anime.title} · Episode $episode',
        subtitle: castSubtitle(stream),
        audio: isTitle ? '' : animeAudioCode(source!.mode),
        start: start,
        duration: duration.inMilliseconds / 1000,
        poll: () => unawaited(pollCast()),
      );
    } on CoreFailure catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(placeNote(context, SnackBar(content: Text(e.message))));
      cast.drop();
      setState(() {});
    }
  }

  Future<void> pollCast() async {
    if (!casting || !mounted) return;
    try {
      final s = await cast.read();
      if (s == null || !mounted || !casting) return;
      if (!s.active) {
        // Stopped from the browser page.
        await stopCast(remote: true);
        return;
      }
      final hadDuration = duration > Duration.zero;
      setState(() {
        if (s.duration > 0) {
          duration = Duration(milliseconds: (s.duration * 1000).round());
        }
      });
      if (!hadDuration && duration > Duration.zero) {
        unawaited(loadSkips(generation));
      }
      if (busy) return;
      if (s.state == 'playing' || s.state == 'paused') {
        tick(Duration(milliseconds: (s.position * 1000).round()));
        final playing = s.state == 'playing';
        if (isTitle && playing != cast.playing && started) {
          scrobble(playing ? 'start' : 'pause');
          showPresence();
        }
        cast.playing = playing;
      }
      if (cast.endedNow(s)) {
        final at = Duration(milliseconds: (s.position * 1000).round());
        if (at > Duration.zero) playbackPosition = at;
        playbackEnded();
      }
    } catch (caught) {
      logCaught('player', caught);
      // A missed poll is retried in a second.
    }
  }

  /// Opens this computer's firewall and starts the cast again where it was.
  Future<void> allowCast() async {
    final opened = await cast.allow();
    if (!mounted || !casting) return;
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        placeNote(
          context,
          const SnackBar(content: Text('The firewall was not opened.')),
        ),
      );
      return;
    }
    await castCurrent(start: position.inMilliseconds / 1000);
  }

  /// Ends the cast. Unless the screen is being left, the episode carries on
  /// here from where the device was.
  Future<void> stopCast({bool resumeHere = true, bool remote = false}) async {
    await cast.stop(remote: remote);
    if (!resumeHere || !mounted) return;
    await save();
    savedResume = position.inSeconds;
    setState(() {});
    if (source != null) {
      await open(mirror: copy, resumeFrom: isTitle ? position : null);
    }
  }

  Future<void> control(String action, Json args) async {
    if (!mounted || profileStopped) return;
    if (night case final night?) {
      if (night.phase == NightPhase.stopped) return night.stir();
      night
        ..wake()
        ..touch();
    }
    stillPicture.wake();
    final quiet = remoteKeepsControlsHidden(
      action,
      tv: widget.isTV,
      controlsShown: overlay,
    );
    switch (action) {
      case 'pause':
        await pausePlayback();
      case 'play':
        await resumePlayback();
      case 'toggle':
        await playPause();
      case 'skip':
        await seek(85);
      case 'seek':
        await skipBy(number(args['seconds']).clamp(-86400, 86400).toInt());
      case 'seek_to':
        // A watch party follows the host: an absolute position.
        final to = (args['position'] as num?)?.toDouble() ?? 0;
        final target = Duration(
          milliseconds: (to * 1000).round().clamp(
            0,
            math.max(0, duration.inMilliseconds),
          ),
        );
        if (quiet) {
          skipNote(
            skipLabel(((target - position).inMilliseconds / 1000).round()),
            target,
          );
        }
        await seekTo(target);
      case 'party_skip':
        // What a party voted to skip: the opening or ending when it is on,
        // else 85 s.
        final span = active;
        if (span != null) {
          if (quiet) {
            final target = Duration(milliseconds: (span.end * 1000).round());
            skipNote(
              skipLabel(((target - position).inMilliseconds / 1000).round()),
              target,
            );
          }
          await skipSpan(span);
        } else {
          await seek(85);
        }
      case 'speed':
        letGo();
        final speed = (args['speed'] as num?)?.toDouble() ?? 1;
        if (!casting) await player.setRate(speed.clamp(.25, 4));
      case 'volume':
        final level = number(args['volume']).clamp(0, 100).toDouble();
        if (casting) {
          await castControl('volume', level / 100);
        } else if (!await systemVolume.set(level.round())) {
          await player.setVolume(level);
        }
      case 'next':
        if (!busy) await next();
      case 'previous':
        if (busy) break;
        if (isTitle) {
          await switchTitle(request!.previous?.call());
        } else if (episode > 1) {
          await pickEpisode(episode - 1);
        }
      case 'episode':
        if (busy) break;
        if (isTitle) {
          final picked = number(args['episode']);
          await switchTitle(
            request!.pick?.call(picked),
            toNext: picked == request!.number + 1,
          );
        } else {
          await pickEpisode(number(args['episode']));
        }
      case 'subtitle':
        final id = '${args['id']}';
        if (casting) {
          if (!busy) await pickCastSubtitle(id);
          break;
        }
        for (final track in player.state.tracks.subtitle) {
          if (track.id != id) continue;
          subSelected = true;
          subtitleRequest++;
          externalTrack = null;
          await player.setSubtitleTrack(track);
        }
      case 'audio':
        final id = '${args['id']}';
        if (id.startsWith('copy:')) {
          final other = otherAudio
              .where((o) => 'copy:${o.language}' == id)
              .firstOrNull;
          if (other != null) await switchAudio(other);
          break;
        }
        for (final track in player.state.tracks.audio) {
          if (track.id != id) continue;
          audioSelected = true;
          await player.setAudioTrack(track);
        }
      case 'quality':
        final value = '${args['value']}';
        if (!busy && qualityChoices.contains(value)) await applyQuality(value);
      case 'stop':
        await save(leaving: true);
        if (!busy) scrobble('pause');
        await watchProgress.flush();
        if (casting) await stopCast(resumeHere: false);
        await player.stop();
        if (mounted) {
          // A panel or a question may be open over the player.
          final here = ModalRoute.of(context);
          Navigator.of(context)
            ..popUntil((route) => route == here || route.isFirst)
            ..pop();
        }
    }
    if (mounted && !quiet) showControls();
  }

  Json remoteStatus() => {...baseStatus(), ...remoteExtras()};

  Json baseStatus() => isTitle
      ? {
          'has_player': true,
          'kind': 'movie',
          'anilist_id': 0,
          'loaded': !busy && duration > Duration.zero,
          'position_ms':
              (casting ? position : player.state.position).inMilliseconds,
          'title': [
            request!.title,
            request!.subtitle,
          ].where((s) => s.isNotEmpty).join(' · '),
          'adult': false,
          'episode': request!.number,
          'episodes': request!.pick == null ? 0 : request!.count,
          'position': position.inSeconds,
          'duration': duration.inSeconds,
          'playing': isPlaying,
          'volume': remoteVolume(),
        }
      : animeStatus();

  /// The level a phone remote shows: the cast device's, else this
  /// device's own media volume on Android, else the player's.
  int remoteVolume() => casting
      ? volume.round()
      : systemVolume.current() ?? player.state.volume.round();

  /// What friends see at this profile's window, and where this player is.
  Playing atWindow() {
    final ready = !busy && duration > Duration.zero;
    final at = (casting ? position : player.state.position).inMilliseconds;
    final item = request?.item;
    final sent = request?.remote ?? const {};
    if (isTitle && item == null) {
      return Playing(kind: '', id: 0, title: request!.title, secret: true);
    }
    return Playing(
      kind: item?.kind ?? 'anime',
      id: item?.trakt ?? anime.id,
      title: item?.title ?? anime.title,
      season: number(sent['season']),
      episode: isTitle
          ? number(sent['episode'])
          : anime.format == 'MOVIE'
          ? 0
          : episode,
      art: item != null
          ? [
              item.fanart,
              item.poster,
            ].firstWhere((p) => p.isNotEmpty, orElse: () => '')
          : [
              anime.banner,
              anime.coverLarge,
              anime.cover,
            ].firstWhere((p) => p.isNotEmpty, orElse: () => ''),
      year: item?.year ?? 0,
      imdb: item?.imdb ?? '',
      tmdb: item?.tmdb ?? 0,
      playing: isPlaying,
      speed: casting ? 1 : player.state.rate,
      position: at / 1000,
      duration: ready ? duration.inMilliseconds / 1000 : 0,
      secret:
          !isTitle &&
          (anime.isAdult ||
              (widget.services.tracking.mergedCached(anime)?.isPrivate ??
                  false)),
    );
  }

  Json animeStatus() => {
    'has_player': true,
    'anilist_id': anime.id,
    'loaded': !busy && duration > Duration.zero,
    'position_ms': (casting ? position : player.state.position).inMilliseconds,
    'title': anime.title,
    'adult': anime.isAdult,
    'episode': episode,
    'episodes': anime.airedEpisodes,
    'position': position.inSeconds,
    'duration': duration.inSeconds,
    'playing': isPlaying,
    'volume': remoteVolume(),
  };

  /// Leaves this film or series episode for [target], keeping the spot of
  /// the one left, or counting it as watched when [target] is the one
  /// after it ([toNext]). Nothing happens without a target.
  Future<void> switchTitle(PlayRequest? target, {bool toNext = false}) async {
    if (target == null || !isTitle) return;
    upcoming.stop();
    await save(leaving: true, toNext: toNext);
    if (!busy) scrobble('pause');
    if (!mounted || profileStopped) return;
    setState(upcoming.hide);
    startTitle(target);
    await open();
  }

  /// The anime episode after this one.
  int get episodeAfter =>
      episodes.where((e) => e > episode).firstOrNull ?? episode + 1;

  Future<void> pickEpisode(int target) async {
    if (isTitle) return;
    if (target < 1 || anime.airedEpisodes > 0 && target > anime.airedEpisodes) {
      return;
    }
    await save(leaving: true, toNext: target == episodeAfter);
    await watchProgress.flush();
    if (!mounted || profileStopped) return;
    savedResume = 0;
    upcoming.cancelled = false;
    episode = target;
    watchProgress.played = false;
    skipEpisodeSubtitles = false;
    failedSources.clear();
    await open();
  }

  Future<void> next({bool automatic = false}) async {
    if (!canNext) return;
    upcoming.stop();
    if (afterThis case final next?) {
      if (isCourse(next)) return serve(next);
      evening = next;
    }
    if (isTitle) {
      await switchTitle(upNext ?? request!.next?.call(), toNext: true);
      return;
    }
    await save(leaving: true, toNext: true);
    var target = episodeAfter;
    if (automatic && finished && widget.services.store.flag('SkipFiller')) {
      // A bounded lookup avoids runaway requests when metadata is incomplete.
      for (var i = 0; i < 12 && target <= anime.airedEpisodes; i++) {
        if (!await widget.services.catalog.isFiller(anime.malId, target)) {
          break;
        }
        await widget.services.store.markWatched(anime, target, true);
        target++;
      }
      if (anime.airedEpisodes > 0 && target > anime.airedEpisodes) {
        // Only filler was left, so this was the end of the show.
        if (!mounted) return;
        setState(upcoming.hide);
        if (evening != null) {
          episode = target - 1;
          return goOnEvening();
        }
        endFor = endKey;
        endLoading = animeEnding(
          widget.services,
          anime,
          target - 1,
          open: openAnimeAtEnd,
          play: playPartAtEnd,
          whole: openWholeAtEnd,
        );
        return showEnding();
      }
    }
    if (!mounted) return;
    await watchProgress.flush();
    savedResume = 0;
    upcoming.cancelled = false;
    episode = target;
    watchProgress.played = false;
    skipEpisodeSubtitles = false;
    failedSources.clear();
    await open();
  }

  /// An evening was asked for as a whole, so it goes on by itself.
  bool get asksBeforeNext =>
      evening == null && widget.services.store.flag('NextEpisodePrompt');

  void offerNext() {
    if (!canNext) return;
    final offered = upcoming.offer(
      prompt: asksBeforeNext,
      done: () {
        if (!mounted) return;
        setState(() {});
        unawaited(next(automatic: true));
      },
    );
    if (offered) setState(() => overlay = true);
  }

  /// Looks for audio other copies have, quietly, once the episode or title
  /// plays: other sources' languages for a film or series episode, the dub
  /// (or sub) for an anime episode. Reopening the same copy (a quality
  /// change) keeps what was found.
  Future<void> findOtherAudio() async {
    final String key;
    if (isTitle) {
      final playing = media?.language ?? '';
      if (request!.otherLanguages == null || playing.isEmpty) {
        otherAudioScope.cancel();
        otherAudioKey = '';
        otherAudio = const [];
        return;
      }
      key = 'title:${identityHashCode(request)}:$playing';
    } else {
      final from = source;
      if (from == null) return;
      key = 'anime:${anime.key}:$episode:${from.mode}';
    }
    if (key == otherAudioKey) return;
    otherAudioScope.cancel();
    final lookup = otherAudioScope = RequestScope();
    otherAudioKey = key;
    if (mounted) setState(() => otherAudio = const []);
    // The copy gets the connection to itself while it starts.
    await Future<void>.delayed(otherAudioDelay);
    if (!mounted || otherAudioKey != key) return;
    try {
      final List<OtherAudio> found;
      if (isTitle) {
        final playing = media!.language;
        found = [
          for (final language in await request!.otherLanguages!(
            playing,
            lookup,
          ))
            OtherAudio(language: language),
        ];
      } else {
        final other = source!.mode == 'dub' ? 'sub' : 'dub';
        final copy = await widget.services.resolver.resolve(
          anime,
          episode,
          scope: lookup,
          status: (_) {},
          mode: other,
          allowAudioFallback: false,
          exclude: {...failedSources, ...torrentSources},
        );
        found = [
          if (copy.mode == other)
            OtherAudio(
              language: animeAudioLanguage(other),
              mode: other,
              provider: copy.provider,
            ),
        ];
      }
      if (!mounted || otherAudioKey != key) return;
      setState(() => otherAudio = found);
    } catch (caught) {
      logCaught('player', caught);
      // Nothing else carries it, or the lookup was dropped: no choice shows.
    }
  }

  /// How long a copy plays before other copies are looked for.
  static const otherAudioDelay = Duration(seconds: 4);

  /// Plays [other]'s copy from where this one is. The copy is found while
  /// this one keeps playing; when none plays, this one stays.
  Future<void> switchAudio(OtherAudio other) async {
    if (busy || switchingAudio) return;
    switchingAudio = true;
    final g = generation, requestScope = scope;
    final name = languageTitle(other.language);
    tell('Switching to $name');
    try {
      if (isTitle) {
        final found = await request!.openLanguage!(
          other.language,
          requestScope,
        );
        if (!mounted || g != generation) return;
        pendingMedia = found;
      } else {
        final found = await widget.services.resolver.resolve(
          anime,
          episode,
          scope: requestScope,
          status: (_) {},
          mode: other.mode,
          firstProvider: other.provider,
          allowAudioFallback: false,
          exclude: {...failedSources, ...torrentSources},
        );
        if (!mounted || g != generation) return;
        pendingSource = found;
        audioMode = other.mode;
      }
      wantedAudio = other.language;
      await save();
      if (!mounted || g != generation) {
        pendingMedia = null;
        pendingSource = null;
        return;
      }
      await open(resumeFrom: resumePoint);
    } catch (e) {
      if (e is CoreFailure && e.code == 'cancelled') return;
      if (mounted && g == generation) {
        tell('No $name copy played. This one keeps playing.');
      }
    } finally {
      switchingAudio = false;
    }
  }

  Future<void> trackPanel() async {
    panelOpen = true;
    showControls();
    final chosen = player.state.track;
    final fileSubtitleOn = chosen.subtitle.uri || chosen.subtitle.data;
    // A loaded subtitle file is also listed as a player track; its own row
    // stands for it.
    final subtitleRows = [
      for (final track in player.state.tracks.subtitle)
        if (!fileSubtitleIds.contains(track.id)) track,
    ];
    final files = source == null
        ? <Json>[]
        : externalSubtitleTracks(source!.streams[copy]);
    final labels = distinctLabels([
      for (final track in subtitleRows) subtitleLabel(track),
      for (final track in files)
        trackLabel(
          '',
          track['label'] as String?,
          track['language'] as String?,
          kind: 'Subtitles',
        ),
    ]);
    final wanted = widget.services.store.text('SecondSubtitle');
    final second = casting
        ? const <String, String>{}
        : secondChoices([
            for (final track in subtitleRows)
              if (realTrackId(track.id) &&
                  (fileSubtitleOn || track.id != chosen.subtitle.id))
                (language: track.language, title: track.title),
            for (final track in files)
              if (!fileSubtitleOn || track['url'] != externalTrack?['url'])
                (
                  language: track['language'] as String?,
                  title: track['label'] as String?,
                ),
          ]);
    // Turning the sound off is the mute key's job.
    final audioRows = [
      for (final track in player.state.tracks.audio)
        if (track.id != 'no') track,
    ];
    final audioLabels = distinctLabels(audioRows.map(audioLabel).toList());
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Subtitles & audio'),
        content: SizedBox(
          width: 560,
          height: 360,
          child: ListView(
            children: [
              Text('Subtitles', style: TextStyle(color: context.accentText)),
              for (final (i, track) in subtitleRows.indexed)
                ChoiceRow(
                  autofocus: i == 0,
                  selected: !fileSubtitleOn && track.id == chosen.subtitle.id,
                  title: Text(labels[i]),
                  onTap: () {
                    subSelected = true;
                    subtitleRequest++;
                    externalTrack = null;
                    Navigator.pop(dialog);
                    unawaited(player.setSubtitleTrack(track));
                  },
                ),
              for (final (i, track) in files.indexed)
                ChoiceRow(
                  selected:
                      fileSubtitleOn && externalTrack?['url'] == track['url'],
                  title: Text(labels[subtitleRows.length + i]),
                  onTap: () {
                    subSelected = true;
                    Navigator.pop(dialog);
                    unawaited(
                      externalSubtitle(track, generation, ++subtitleRequest),
                    );
                  },
                ),
              if (second.length > 1) ...[
                const Divider(),
                Text(
                  'Second subtitles',
                  style: TextStyle(color: context.accentText),
                ),
                for (final MapEntry(key: language, value: name)
                    in second.entries)
                  ChoiceRow(
                    key: ValueKey('second-subtitles-$language'),
                    selected: secondSubtitles.id == null
                        ? language == 'off'
                        : wanted
                              .split(',')
                              .any((w) => languageMatches(language, name, w)),
                    title: Text(name),
                    onTap: () {
                      Navigator.pop(dialog);
                      unawaited(
                        widget.services.store
                            .set('SecondSubtitle', language)
                            .then((_) => showSecondSubtitles()),
                      );
                    },
                  ),
              ],
              const Divider(),
              Text('Audio', style: TextStyle(color: context.accentText)),
              for (final (i, track) in audioRows.indexed)
                ChoiceRow(
                  selected: track.id == chosen.audio.id,
                  title: Text(audioLabels[i]),
                  onTap: () {
                    audioSelected = true;
                    Navigator.pop(dialog);
                    unawaited(player.setAudioTrack(track));
                  },
                ),
              for (final other in offeredAudio(
                otherAudio,
                player.state.tracks.audio,
              ))
                ChoiceRow(
                  key: ValueKey('other-audio-${other.language}'),
                  title: Text(other.label),
                  onTap: () {
                    Navigator.pop(dialog);
                    unawaited(switchAudio(other));
                  },
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Back'),
          ),
        ],
      ),
    );
    panelOpen = false;
    if (mounted) {
      playFocus.requestFocus();
      showControls();
    }
  }

  /// The skip times panel: where each span came from, votes, marking.
  Future<void> skipPanel() async {
    panelOpen = true;
    showControls();
    final choice = await showSkipTimesPanel(
      context,
      spans: spans,
      skipTimes: widget.services.skipTimes,
      canSubmit: anime.malId > 0 && duration > Duration.zero,
      isTV: widget.isTV,
    );
    panelOpen = false;
    if (!mounted) return;
    switch (choice) {
      case MarkSpan(:final type):
        setState(() {
          markerKey = GlobalKey();
          marking = type;
          markingExisting = spans.where((s) => s.type == type).firstOrNull;
        });
        focusOnTV(markerFocus);
      case WatchSpan(:final span):
        await seekTo(
          Duration(milliseconds: (math.max(0, span.start - 2) * 1000).round()),
        );
        // Watching a span on purpose: don't skip it.
        skips.keep(span);
      case null:
        playFocus.requestFocus();
    }
    showControls();
  }

  Future<String?> sendSpan(double start, double end) async {
    final type = marking;
    if (type == null) return 'Nothing is being marked.';
    final failure = await skips.submit(
      anime,
      episode,
      type,
      start,
      end,
      duration.inMilliseconds / 1000,
    );
    if (failure == null && mounted) setState(() {});
    return failure;
  }

  void closeMarker() {
    setState(() {
      marking = null;
      markingExisting = null;
    });
    playFocus.requestFocus();
    showControls();
  }

  Widget markerCard() => SkipMarkerCard(
    key: markerKey,
    focusNode: markerFocus,
    type: marking!,
    existing: markingExisting,
    position: () => position.inMilliseconds / 1000,
    duration: duration.inMilliseconds / 1000,
    seekTo: (seconds) async {
      skips.keepAll();
      await seekTo(Duration(milliseconds: (seconds * 1000).round()));
      if (!isPlaying) await resumePlayback();
    },
    send: sendSpan,
    onClose: closeMarker,
    isTV: widget.isTV,
  );

  /// Shown when every copy of a film or series episode failed to play.
  static const noOtherTitleCopy =
      'No copy of this title would play. Try again later.';

  /// Records in Diagnostics what this device's player did with the source
  /// of the current copy: a copy being found does not mean it plays here.
  void noteSourceHealth(String status) {
    appLog('player', 'source ${source?.provider ?? media?.copy}: $status');
    final String key;
    if (isTitle) {
      final name = (media?.copy ?? '').split(':').first;
      // A download has no source.
      if (name.isEmpty) return;
      key = 'movie:$name';
      if (status == 'Working') request?.onPlaying?.call(name);
    } else {
      final provider = source?.provider ?? '';
      if (provider.isEmpty) return;
      key = provider;
    }
    widget.services.store.health(key, status);
  }

  Future<void> tryAnotherCopy({
    bool automatic = false,
    Duration? resumeFrom,
  }) async {
    final g = generation;
    if (!automatic) startTimeouts = 0;
    resumeFrom ??= resumePoint ?? Duration.zero;
    await save();
    if (!mounted || g != generation) return;
    if (source != null && copy + 1 < source!.streams.length) {
      await open(
        mirror: copy + 1,
        resumeFrom: resumeFrom > Duration.zero ? resumeFrom : null,
      );
      return;
    }
    if (isTitle) {
      final name = media?.copy ?? '';
      if (name.isEmpty) {
        // A download has no other copy.
        if (mounted && g == generation) {
          setState(() {
            busy = false;
            error = 'This file could not be played.';
            overlay = true;
          });
        }
        return;
      }
      if (automatic && !playedFromSource) {
        noteSourceHealth('Unavailable (video would not load)');
      }
      if (!failedSources.add(name)) {
        // The same copy came back: every other copy has been tried.
        if (mounted && g == generation) {
          setState(() {
            busy = false;
            error = noOtherTitleCopy;
            overlay = true;
          });
        }
        return;
      }
      source = null;
      if (mounted && g == generation) {
        await open(resumeFrom: resumeFrom > Duration.zero ? resumeFrom : null);
      }
      return;
    }
    if (automatic && !playedFromSource) noteSourceHealth('Unavailable');
    if (source != null) failedSources.add(source!.provider);
    if (failedSources.length >=
        (await widget.services.resolver.sourcesFor(anime)).length) {
      if (automatic) {
        if (mounted && g == generation) {
          setState(() {
            busy = false;
            error = 'This episode could not be played.';
            overlay = true;
          });
        }
        return;
      }
      failedSources.clear();
    }
    if (mounted && g == generation) {
      // Zero would wipe the episode's saved resume point.
      await open(resumeFrom: resumeFrom > Duration.zero ? resumeFrom : null);
    }
  }

  Future<void> qualityPanel() async {
    const another = 'Try another copy', sharp = 'Sharper picture';
    final values = [
      ...qualityChoices,
      if (sharper != null && !casting && !busy) sharp,
      if (hasOtherCopy) another,
    ];
    panelOpen = true;
    final chosen = await chooseQuality(
      (labels, selected) =>
          chooseValue(context, 'Quality', labels, selected: selected),
      values,
      widget.services.store.text('Quality'),
    );
    panelOpen = false;
    if (chosen == sharp && mounted) {
      await sharperPanel();
    } else if (chosen == another && mounted) {
      await tryAnotherCopy(resumeFrom: resumePoint);
    } else if (chosen != null && mounted) {
      await applyQuality(chosen);
    } else if (mounted) {
      showControls();
    }
  }

  /// Which copies get sharper lines, or a look at what it does first.
  Future<void> sharperPanel() async {
    const look = 'See the difference';
    final store = widget.services.store;
    if (SharperMode.of(store) == SharperMode.off) return compareSharper();
    panelOpen = true;
    final chosen = await chooseValue(context, settingLabel('SharperPicture'), [
      ...settingValueNames['SharperPicture']!.values,
      look,
    ], selected: settingValue(store, 'SharperPicture'));
    panelOpen = false;
    if (!mounted) return;
    if (chosen == look) return compareSharper();
    for (final MapEntry(:key, :value)
        in settingValueNames['SharperPicture']!.entries) {
      if (value == chosen) {
        await setSharper(store, SharperMode.values.byName(key));
      }
    }
    if (mounted) showControls();
  }

  /// Whether another copy may be tried; a download has none.
  bool get hasOtherCopy => !isTitle || (media?.copy ?? '').isNotEmpty;

  List<String> get qualityChoices => [
    'best',
    ...availableQualities.map((h) => '$h'),
    if (availableQualities.length > 1) 'worst',
  ];

  Future<void> applyQuality(String chosen) async {
    await save();
    await widget.services.store.set('Quality', chosen);
    rememberTracks();
    await open(mirror: copy, resumeFrom: resumePoint);
  }

  String subtitleLabel(SubtitleTrack track) =>
      trackLabel(track.id, track.title, track.language, kind: 'Subtitles');

  String audioLabel(AudioTrack track) => trackLabel(
    track.id,
    track.title,
    track.language,
    kind: 'Audio',
    fallback: loneAudioLanguage,
  );

  /// The language of a copy's only audio track when the file does not name
  /// it: what the copy was found as (an anime dub is English).
  String? get loneAudioLanguage {
    final real = player.state.tracks.audio.where(
      (t) => t.id != 'auto' && t.id != 'no',
    );
    if (real.length != 1) return null;
    if (isTitle) {
      final named = (media?.audioLanguage ?? '').split(',').first.trim();
      return named.isEmpty ? null : named;
    }
    return animeAudioLanguage(source?.mode ?? audioMode);
  }

  /// Where to next, for a phone remote: once the end screen offers picks,
  /// the phone lists them too, so they can be opened there.
  Json? endRemote() {
    final info = endInfo, stage = endStage;
    if (info == null ||
        info.picks.isEmpty ||
        (stage != EndStage.picks && stage != EndStage.caughtUp)) {
      return null;
    }
    return {
      'id': endKey,
      'title': info.title,
      'heading': info.caughtUp ? 'While you wait' : 'Where to next?',
      'adult': !isTitle && anime.isAdult,
      'picks': [for (final p in info.picks.take(12)) p.remote],
    };
  }

  /// What a phone remote shows beyond the basics: art, skip marks, the
  /// skip button and the track and quality choices.
  Json remoteExtras() {
    final tracks = player.state.tracks, chosen = player.state.track;
    return {
      'end': endRemote(),
      'cover': isTitle
          ? request!.cover
          : anime.coverLarge.isNotEmpty
          ? anime.coverLarge
          : anime.cover,
      'spans': [
        for (final s in spans) {'type': s.type, 'start': s.start, 'end': s.end},
      ],
      'skip': active?.label,
      'can_next': canNext,
      'can_previous': canPrevious,
      'subtitles': casting
          ? castSubtitleChoices()
          : [
              for (final t in tracks.subtitle)
                {
                  'id': t.id,
                  'label': subtitleLabel(t),
                  'on': t.id == chosen.subtitle.id,
                },
            ],
      'audio': [
        if (casting && otherAudio.isNotEmpty)
          {
            'id': 'playing',
            'label': languageTitle(
              isTitle
                  ? media?.language ?? ''
                  : animeAudioLanguage(source?.mode ?? audioMode),
            ),
            'on': true,
          },
        if (!casting)
          for (final t in tracks.audio)
            {'id': t.id, 'label': audioLabel(t), 'on': t.id == chosen.audio.id},
        for (final other in offeredAudio(
          otherAudio,
          casting ? const [] : tracks.audio,
        ))
          {'id': 'copy:${other.language}', 'label': other.label, 'on': false},
      ],
      // A cast device always gets the best one.
      if (!casting) 'qualities': qualityChoices,
      'quality': widget.services.store.text('Quality'),
    };
  }

  static const _okKeys = [LogicalKeyboardKey.select, LogicalKeyboardKey.enter],
      _playKeys = [
        ..._okKeys,
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.mediaPlayPause,
        LogicalKeyboardKey.mediaPlay,
      ],
      _backKeys = [
        LogicalKeyboardKey.goBack,
        LogicalKeyboardKey.browserBack,
        LogicalKeyboardKey.escape,
      ];

  KeyEventResult remote(FocusNode node, KeyEvent event) {
    if (covered) {
      // Back comes as a page to close as well, which wakes it too.
      if (_backKeys.contains(event.logicalKey)) return KeyEventResult.ignored;
      if (event is KeyDownEvent) night!.wake();
      return KeyEventResult.handled;
    }
    if (stillPicture.covered) {
      if (_backKeys.contains(event.logicalKey)) return KeyEventResult.ignored;
      if (event is KeyDownEvent) {
        if (_playKeys.contains(event.logicalKey) &&
            error.isEmpty &&
            endStage == null) {
          unawaited(resumePlayback());
        }
        showPicture();
      }
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent && okDown && _okKeys.contains(event.logicalKey)) {
      if (heldRate == null) {
        unawaited(playPause());
        showControls();
      }
      letGo();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // The end screen's buttons take the keys; Back leaves the player.
    if (endStage != null) return KeyEventResult.ignored;
    if (jumpNote) {
      closeJumpNote();
      if ([
        LogicalKeyboardKey.select,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.escape,
      ].contains(event.logicalKey)) {
        return KeyEventResult.handled;
      }
    }
    if (isDesktop) {
      final action = playerActionForEvent(event);
      if (action != null && desktopKey(action, event is KeyRepeatEvent)) {
        return KeyEventResult.handled;
      }
    }
    final key = event.logicalKey;
    // Back goes on to the system, which closes the controls or the player.
    // Showing the controls first would make every Back only hide them again.
    if (_backKeys.contains(key)) return KeyEventResult.ignored;
    if ([
      LogicalKeyboardKey.mediaPlayPause,
      LogicalKeyboardKey.space,
    ].contains(key)) {
      unawaited(playPause());
      showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlay) {
      unawaited(resumePlayback());
      showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPause ||
        key == LogicalKeyboardKey.mediaStop) {
      unawaited(pausePlayback());
      showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaTrackNext) {
      unawaited(next());
      return KeyEventResult.handled;
    }
    if (!isTitle &&
        widget.services.party.active &&
        HardwareKeyboard.instance.isAltPressed &&
        (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.keyN)) {
      widget.services.party.vote(
        key == LogicalKeyboardKey.keyN ? 'next' : 'skip',
      );
      return KeyEventResult.handled;
    }
    if (isDesktop && key == LogicalKeyboardKey.keyF) {
      unawaited(toggleFullscreen());
      return KeyEventResult.handled;
    }
    if (isDesktop && key == LogicalKeyboardKey.keyM) {
      toggleMute();
      return KeyEventResult.handled;
    }
    final held = event is KeyRepeatEvent;
    if (key == LogicalKeyboardKey.mediaRewind) {
      unawaited(skipBy(-10, held: held));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      unawaited(skipBy(10, held: held));
      return KeyEventResult.handled;
    }
    final hinted = !overlay && noteFocus.hasPrimaryFocus;
    if (hinted && _okKeys.contains(key)) return KeyEventResult.ignored;
    if (surface.hasPrimaryFocus || hinted) {
      // Nothing plays behind an error: every key goes to its buttons.
      if (widget.isTV && error.isNotEmpty) {
        errorFocus.requestFocus();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowRight) {
        unawaited(
          skipBy(key == LogicalKeyboardKey.arrowLeft ? -10 : 10, held: held),
        );
        return KeyEventResult.handled;
      }
      if (_okKeys.contains(key)) {
        if (hasRemote) {
          if (held && okDown) hold();
          if (!held) okDown = true;
        } else {
          unawaited(playPause());
          showControls();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.arrowUp) {
        showControls();
        remoteTarget.requestFocus();
        return KeyEventResult.handled;
      }
    }
    showControls();
    return KeyEventResult.ignored;
  }

  final flash = FlashText();
  GlobalKey<SkipMarkerCardState> markerKey = GlobalKey();

  static const _repeatable = {
    PlayerAction.seekBack,
    PlayerAction.seekForward,
    PlayerAction.stepBack,
    PlayerAction.stepForward,
    PlayerAction.volumeUp,
    PlayerAction.volumeDown,
    PlayerAction.volumeUpSmall,
    PlayerAction.volumeDownSmall,
    PlayerAction.frameBack,
    PlayerAction.frameForward,
    PlayerAction.slower,
    PlayerAction.faster,
    PlayerAction.subtitleEarlier,
    PlayerAction.subtitleLater,
  };

  /// Runs a desktop key (the old mpv keys); false lets the key go on to
  /// the focused button or the remote handling below.
  bool desktopKey(PlayerAction action, bool repeat) {
    if (repeat && !_repeatable.contains(action)) return true;
    switch (action) {
      case PlayerAction.fullscreen:
        unawaited(toggleFullscreen());
        return true;
      case PlayerAction.smallWindow:
        unawaited(toggleSmallWindow());
        return true;
      case PlayerAction.leaveFullscreen:
        if (small) {
          unawaited(toggleSmallWindow());
          return true;
        }
        if (fullscreen) {
          unawaited(toggleFullscreen());
          return true;
        }
        // Windowed, Esc leaves the player as it goes back a page
        // everywhere else on a computer. A marker or menu open closes
        // first, the way Back does.
        if (marking != null) return false;
        unawaited(Navigator.maybePop(context));
        return true;
      case PlayerAction.quit:
        unawaited(control('stop', {}));
        return true;
      case PlayerAction.keys:
        if (!small) unawaited(keysPanel());
        return true;
      case PlayerAction.markOpening || PlayerAction.markEnding when small:
        return true;
      default:
    }
    if (busy || error.isNotEmpty) return false;
    // Films and series have no skip marking, AniSkip votes or watch party:
    // those keys do nothing for them.
    if (isTitle &&
        const {
          PlayerAction.markOpening,
          PlayerAction.markEnding,
          PlayerAction.sendMarks,
          PlayerAction.forgetMarks,
          PlayerAction.upvoteSkip,
          PlayerAction.downvoteSkip,
          PlayerAction.partySkip,
          PlayerAction.partyNext,
        }.contains(action)) {
      return false;
    }
    switch (action) {
      case PlayerAction.playPause:
        unawaited(playPause());
        showControls();
      case PlayerAction.seekBack || PlayerAction.seekForward:
        unawaited(
          skipBy(action == PlayerAction.seekBack ? -10 : 10, held: repeat),
        );
      case PlayerAction.stepBack || PlayerAction.stepForward:
        unawaited(skipBy(action == PlayerAction.stepBack ? -1 : 1));
      case PlayerAction.volumeUp ||
          PlayerAction.volumeDown ||
          PlayerAction.volumeUpSmall ||
          PlayerAction.volumeDownSmall:
        final step = switch (action) {
          PlayerAction.volumeUp => 5,
          PlayerAction.volumeDown => -5,
          PlayerAction.volumeUpSmall => 2,
          _ => -2,
        };
        final level = (volume + step).clamp(0, 100).round();
        unawaited(control('volume', {'volume': level}));
        flash.show('Volume $level%');
      case PlayerAction.mute:
        final mute = volume > 0;
        toggleMute();
        flash.show(mute ? 'Muted' : 'Sound on');
      case PlayerAction.skipSegment:
        final span = active;
        if (span == null) return false;
        unawaited(skipSpan(span));
        showControls();
      case PlayerAction.previousEpisode:
        if (!canPrevious) {
          flash.show(
            isTitle && request!.previous == null
                ? 'Films have no episodes'
                : 'This is the first episode',
          );
        } else {
          unawaited(control('previous', {}));
        }
      case PlayerAction.nextEpisode:
        if (!canNext) {
          flash.show(isTitle ? 'Nothing plays next' : 'No next episode yet');
        } else {
          unawaited(control('next', {}));
        }
      case PlayerAction.markOpening || PlayerAction.markEnding:
        markKey(action == PlayerAction.markOpening ? 'op' : 'ed');
      case PlayerAction.sendMarks:
        final card = markerKey.currentState;
        if (marking == null || card == null) {
          flash.show('Mark the opening (Alt+O) or ending (Alt+E) first');
        } else {
          unawaited(card.submit());
        }
      case PlayerAction.forgetMarks:
        if (marking != null) {
          closeMarker();
          flash.show('Marks forgotten');
        }
      case PlayerAction.upvoteSkip || PlayerAction.downvoteSkip:
        unawaited(voteKey(up: action == PlayerAction.upvoteSkip));
      case PlayerAction.partySkip || PlayerAction.partyNext:
        if (!widget.services.party.active) return false;
        widget.services.party.vote(
          action == PlayerAction.partyNext ? 'next' : 'skip',
        );
        flash.show(
          action == PlayerAction.partyNext ? 'Voted next' : 'Voted skip',
        );
      default:
        if (casting) {
          flash.show('Not while casting');
          return true;
        }
        unawaited(mediaKey(action));
    }
    return true;
  }

  /// Keys that work on the picture or sound itself (this screen only).
  Future<void> mediaKey(PlayerAction action) async {
    final note = switch (action) {
      PlayerAction.nextSubtitle => await player.cycleSubtitles(),
      PlayerAction.previousSubtitle => await player.cycleSubtitles(back: true),
      PlayerAction.toggleSubtitles => await player.toggleSubtitles(),
      PlayerAction.nextAudio => await player.cycleAudio(),
      PlayerAction.subtitleEarlier => await player.shiftSubtitles(-.1),
      PlayerAction.subtitleLater => await player.shiftSubtitles(.1),
      PlayerAction.slower ||
      PlayerAction.faster ||
      PlayerAction.halfSpeed ||
      PlayerAction.doubleSpeed ||
      PlayerAction.normalSpeed => await player.changeSpeed(action),
      PlayerAction.screenshot => await player.saveScreenshot(
        isTitle ? request!.title : '${anime.title} E$episode',
      ),
      _ => '',
    };
    switch (action) {
      case PlayerAction.nextSubtitle ||
          PlayerAction.previousSubtitle ||
          PlayerAction.toggleSubtitles:
        subSelected = true;
      case PlayerAction.nextAudio:
        audioSelected = true;
      case PlayerAction.frameBack || PlayerAction.frameForward:
        await player.stepFrame(back: action == PlayerAction.frameBack);
      case PlayerAction.previousChapter || PlayerAction.nextChapter:
        await player.stepChapter(
          action == PlayerAction.previousChapter ? -1 : 1,
        );
      default:
    }
    if (note.isNotEmpty && mounted) flash.show(note);
  }

  /// Alt+O / Alt+E: the first press marks where the span starts, the next
  /// one where it ends, as in the old mpv player.
  void markKey(String type) {
    if (anime.malId <= 0 || duration <= Duration.zero) {
      flash.show('Skip times cannot be sent for this show');
      return;
    }
    if (marking == type) {
      markerKey.currentState?.setEnd(position.inMilliseconds / 1000);
      flash.show('${skipKindName(type)} ends here');
      return;
    }
    setState(() {
      markerKey = GlobalKey();
      marking = type;
      markingExisting = null;
    });
    flash.show('${skipKindName(type)} starts here');
    showControls();
  }

  /// Alt+U / Alt+D: votes on the skip playing now, else the episode's
  /// first AniSkip time.
  Future<void> voteKey({required bool up}) async {
    final note = await skips.vote(up: up);
    if (mounted) flash.show(note);
  }

  Future<void> keysPanel() async {
    panelOpen = true;
    await showPlayerKeys(
      context,
      party: !isTitle && widget.services.party.active,
      episodes: !isTitle || request!.previous != null,
    );
    panelOpen = false;
    if (mounted) showControls();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (stillPicture.covered || night?.phase == NightPhase.stopped) {
      widget.services.awake.night = false;
    }
    stillPicture.dispose();
    night?.dispose();
    flash.dispose();
    positionValue.dispose();
    discordMeter?.cancel();
    unawaited(widget.services.discord.stopWatching());
    unawaited(widget.services.presence.clear());
    generation++;
    scope.cancel();
    otherAudioScope.cancel();
    hideTimer?.cancel();
    watchProgress.cancel();
    stall.cancel();
    upcoming.stop();
    endTimer?.cancel();
    loadingTimer?.cancel();
    startTimer?.cancel();
    cast.dispose();
    if (!profileStopped) {
      unawaited(keepScore());
      final close = request?.onClose;
      // Saved first: a title left near its end is done, not paused.
      final saved = save(leaving: true);
      if (!busy) scrobble('pause');
      unawaited(
        saved.then((_) async {
          await watchProgress.flush();
          await close?.call();
        }),
      );
    }
    if (identical(widget.services.stopPlayback, profileStop)) {
      widget.services.stopPlayback = null;
    }
    if (identical(widget.services.playerCommand, commandHandler)) {
      widget.services.playerCommand = null;
    }
    if (identical(widget.services.playerStatus, statusHandler)) {
      widget.services.playerStatus = null;
    }
    if (identical(widget.services.atWindow, windowHandler)) {
      widget.services.atWindow = null;
    }
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    smallWindow.removeListener(smallChanged);
    widget.services.litWindows.removeListener(companyChanged);
    PhoneSmallWindow.instance.withdraw(this);
    if (isDesktop && small) {
      // The next video stays small.
      if (identical(latest, this)) {
        unawaited(DesktopSmallWindow.instance.leave(fullScreen: false));
      }
    } else if (fullscreen) {
      unawaited(setDesktopFullScreen(false));
    }
    surface.dispose();
    playFocus.dispose();
    skipFocus.dispose();
    nextFocus.dispose();
    markerFocus.dispose();
    errorFocus.dispose();
    loadingFocus.dispose();
    noteFocus.dispose();
    secondSubtitles.close();
    sharperTimer?.cancel();
    sharper?.close();
    leftOutTimer?.cancel();
    windowNoteTimer?.cancel();
    final availability = widget.services.availability;
    final core = widget.services.core;
    unawaited(
      closePlayer()
          .then((_) async {
            await clearSubtitleFiles();
            if (!profileStopped && identical(latest, this)) {
              await core.stopPlayback();
            }
          })
          .whenComplete(() {
            if (identical(latest, this)) latest = null;
          }),
    );
    availability.playerClosed();
    // A player that opened over this one keeps the screen as it set it.
    if (latest == null || identical(latest, this)) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: [SystemUiOverlay.bottom],
        ),
      );
      if (!widget.isTV) ScreenOrientation.restore();
    }
    FullBleed.leave();
    super.dispose();
  }

  /// Closes the player. On Android its picture is let go first: the
  /// player library frees the surface while the video output still draws
  /// into it and only ends that output five seconds later, which can take
  /// the whole app down.
  Future<void> closePlayer() async {
    playbackLog.close();
    if (Host.android) {
      // Without a window to keep, a picture size that arrives while a video
      // is still starting cannot bring the output back after this.
      await bounded(property('force-window', 'no'));
      await bounded(player.stop());
      await bounded(property('vo', 'null'));
    }
    await player.dispose();
  }

  Future<void> stopForProfileSwitch() async {
    if (profileStopped) return;
    hideTimer?.cancel();
    watchProgress.cancel();
    stall.cancel();
    upcoming.stop();
    loadingTimer?.cancel();
    discordMeter?.cancel();
    await widget.services.discord.stopWatching();
    if (identical(widget.services.playerCommand, commandHandler)) {
      widget.services.playerCommand = null;
    }
    if (identical(widget.services.playerStatus, statusHandler)) {
      widget.services.playerStatus = null;
    }
    if (identical(widget.services.atWindow, windowHandler)) {
      widget.services.atWindow = null;
    }
    generation++;
    scope.cancel();
    playRequested = false;
    await player.pause();
    if (casting) await stopCast(resumeHere: false);
    await keepScore();
    await save(leaving: true);
    if (!busy) scrobble('pause');
    await watchProgress.flush().timeout(
      const Duration(seconds: 5),
      onTimeout: () {},
    );
    profileStopped = true;
    await player.stop();
    await widget.services.core.stopPlayback();
  }

  double lastVolume = 100;

  /// How loud it plays, 0 to 100, here or on the cast device.
  double get volume =>
      casting ? (castStatus?.volume ?? 1) * 100 : player.state.volume;

  void toggleMute() {
    final mute = volume > 0;
    if (mute) lastVolume = volume;
    final level = mute ? 0.0 : lastVolume;
    unawaited(
      casting ? castControl('volume', level / 100) : player.setVolume(level),
    );
    showControls();
  }

  Future<void> toggleFullscreen() async {
    if (small) {
      setState(() => fullscreen = true);
      return DesktopSmallWindow.instance.leave(fullScreen: true);
    }
    final on = await setDesktopFullScreen(!fullscreen);
    if (mounted) setState(() => fullscreen = on);
    showControls();
  }

  /// The desktop controls, with the skip button and next-episode card above
  /// the bar.
  Widget desktopControls(BuildContext context) {
    liftSubtitles(true);
    return Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder<Duration>(
          valueListenable: positionValue,
          builder: (context, position, _) => DesktopPlayerBar(
            title: anime.title,
            subtitle: isTitle
                ? titleLine
                : 'Ep $episode · ${source?.mode.toUpperCase() ?? audioMode.toUpperCase()}',
            position: position,
            duration: duration,
            buffered: player.state.buffer,
            playing: isPlaying,
            buffering: casting
                ? castStatus?.state == 'buffering' ||
                      castStatus?.state == 'loading'
                : player.state.buffering,
            silent: volume == 0,
            fullscreen: fullscreen,
            trackLabel: isTitle
                ? 'Tracks'
                : source?.mode.toUpperCase() ?? audioMode.toUpperCase(),
            centerLabel: isTitle ? request!.subtitle : 'Episode $episode',
            stripes: spans,
            playFocus: playFocus,
            onBack: () => Navigator.pop(context),
            onPlayPause: () {
              unawaited(playPause());
              showControls();
            },
            casting: casting,
            onCast: () => unawaited(castMenu()),
            onSeekBy: (seconds) => unawaited(skipBy(seconds)),
            onSeekKey: (seconds, held) =>
                unawaited(skipBy(seconds, held: held)),
            onSeekStart: (_) {
              scrubbing = true;
              hideTimer?.cancel();
            },
            onSeekChanged: (v) => position = Duration(milliseconds: v.round()),
            onSeekEnd: (v) {
              scrubbing = false;
              unawaited(seekTo(Duration(milliseconds: v.round())));
              showControls();
            },
            onNext: canNext ? () => unawaited(next()) : null,
            onMute: toggleMute,
            onTracks: () => unawaited(trackPanel()),
            onQuality: () => unawaited(qualityPanel()),
            onSkipTimes: isTitle ? null : () => unawaited(skipPanel()),
            extras: [
              if (company.isNotEmpty)
                (
                  key: const Key('player-company'),
                  icon: LucideIcons.users,
                  tooltip: company,
                  onPressed: () => unawaited(companyPanel()),
                ),
              if (!casting)
                (
                  key: const Key('player-small'),
                  icon: LucideIcons.pictureInPicture2,
                  tooltip: 'Small window',
                  onPressed: () => unawaited(toggleSmallWindow()),
                ),
            ],
            onFullscreen: () => unawaited(toggleFullscreen()),
          ),
        ),
        if (sideNote() case final note?)
          Positioned(left: 40, bottom: 170, child: note),
        Positioned(
          right: 40,
          bottom: 170,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (active != null) skipButton(),
              if (countdownSeconds > 0) nextCard(context),
            ],
          ),
        ),
      ],
    );
  }

  /// The second subtitles follow what both say now and stay over the first.
  Widget secondLine() => StreamBuilder<List<String>>(
    stream: player.stream.subtitle,
    initialData: player.state.subtitle,
    builder: (context, said) {
      final store = widget.services.store, track = player.state.track.subtitle;
      final position = store.integer('SubtitlePosition');
      final video = player.state;
      return SecondSubtitleLine(
        first: said.data!.first,
        second: said.data!.last,
        picture: Size(
          (video.width ?? 0).toDouble(),
          (video.height ?? 0).toDouble(),
        ),
        size: store.integer('SubtitleSize'),
        lift: (100 - position + (barShown ? 16 : 0)) / 100,
        styled: track.codec == 'ass',
        alone: track.id == 'no',
      );
    },
  );

  Widget skipButton() => Align(
    alignment: Alignment.centerRight,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: PlayerChip(
        icon: LucideIcons.chevronsRight,
        label: active!.type == 'op' ? 'Skip opening' : active!.label,
        focusNode: skipFocus,
        onPressed: () {
          unawaited(skipSpan(active!));
          playFocus.requestFocus();
          showControls();
        },
        isTV: widget.isTV,
      ),
    ),
  );

  /// The title's second line: the episode and where it plays from.
  String get titleLine => [
    request?.subtitle ?? '',
    media?.label ?? '',
  ].where((s) => s.isNotEmpty).join(' · ');

  /// Phones show the error buttons small, so they fit beside the picture.
  ButtonSize get errorSize => widget.isTV ? ButtonSize.md : ButtonSize.sm;

  /// Where the last double tap landed, across the screen.
  double? doubleTapAt;

  void doubleTapSeek() {
    final width = MediaQuery.sizeOf(context).width;
    final at = doubleTapAt;
    if (at == null || busy || error.isNotEmpty || width <= 0) return;
    final side = doubleTapSeconds(at, width);
    if (side == 0) return;
    closeJumpNote();
    unawaited(skipBy(side));
  }

  void cancelNext() => setState(upcoming.cancel);

  String get nextName =>
      nextCourse?.dish.name ??
      (isTitle ? upNext?.subtitle ?? '' : 'Episode $episodeAfter');

  /// Phones get one slim line: a mono kicker with the countdown, what plays
  /// next, a small Play next and a close icon.
  Widget phoneNextCard(BuildContext context) {
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          asksBeforeNext
              ? 'UP NEXT'
              : '${nextCourse?.kind.label.toUpperCase() ?? 'UP NEXT'}'
                    ' · ${countdownSeconds}S',
          style: mono.copyWith(
            fontSize: 11,
            letterSpacing: 1.2,
            color: context.accentText,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          nextName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: fgBright,
          ),
        ),
      ],
    );
    final buttons = [
      AppButton(
        label: 'Play next',
        variant: ButtonVariant.primary,
        size: ButtonSize.sm,
        autofocus: isTitle,
        onPressed: () => next(),
      ),
      AppButton(
        label: 'Cancel',
        icon: LucideIcons.x,
        iconOnly: true,
        variant: ButtonVariant.text,
        size: ButtonSize.sm,
        onPressed: cancelNext,
      ),
    ];
    final look = BoxDecoration(
      color: panel.withValues(alpha: .92),
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(KageRadius.md),
    );
    if (steering) {
      // A line of its own on the cast screen, two with large text.
      return Container(
        key: const Key('player-next'),
        padding: const EdgeInsets.fromLTRB(12, 3, 4, 3),
        decoration: look,
        child: MediaQuery.textScalerOf(context).scale(10) > 13
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  words,
                  Row(children: buttons),
                ],
              )
            : Row(
                children: [
                  Expanded(child: words),
                  const SizedBox(width: 10),
                  ...buttons,
                ],
              ),
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        key: const Key('player-next'),
        constraints: const BoxConstraints(maxWidth: 300),
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: look,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: words),
            const SizedBox(width: 10),
            ...buttons,
          ],
        ),
      ),
    );
  }

  /// Redraws on its own each second of the countdown.
  Widget nextCard(BuildContext context) => ValueListenableBuilder(
    valueListenable: upcoming.seconds,
    builder: (context, _, _) => nextCardBody(context),
  );

  Widget nextCardBody(BuildContext context) => !widget.isTV
      ? phoneNextCard(context)
      : Align(
          alignment: Alignment.centerRight,
          child: Container(
            key: const Key('player-next'),
            // Sized to what it says, up to a readable width.
            constraints: BoxConstraints(maxWidth: widget.isTV ? 440 : 360),
            margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            padding: EdgeInsets.all(widget.isTV ? 12 : 10),
            decoration: BoxDecoration(
              color: panel,
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(KageRadius.md),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (nextCourse?.dish.cover ?? anime.cover case final cover
                    when cover.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(KageRadius.md),
                    child: widget.isTV
                        ? CoverImage(cover, width: 54, height: 81)
                        : CoverImage(cover, width: 40, height: 60),
                  ),
                  SizedBox(width: widget.isTV ? 16 : 12),
                ],
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nextCourse == null
                            ? 'Next · $nextName'
                            : '${nextCourse!.kind.label} · $nextName',
                        style: uiStyle(
                          context,
                          size: 15,
                          weight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: widget.isTV ? 6 : 2),
                      Text(
                        asksBeforeNext
                            ? 'Continue the story?'
                            : 'Playing in $countdownSeconds seconds',
                        style: uiStyle(
                          context,
                          size: 15,
                          color: widget.isTV ? fg : muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        minHeight: 2,
                        value: countdownSeconds / 10,
                        color: context.accent,
                        backgroundColor: line,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          AppButton(
                            label: 'Play next',
                            variant: ButtonVariant.primary,
                            size: ButtonSize.sm,
                            autofocus: isTitle,
                            focusNode: nextFocus,
                            onPressed: () => next(),
                            isTV: widget.isTV,
                          ),
                          AppButton(
                            label: 'Cancel',
                            variant: ButtonVariant.text,
                            size: ButtonSize.sm,
                            onPressed: cancelNext,
                            isTV: widget.isTV,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

  /// Which episode or title the end screen is for.
  String get endKey => isTitle
      ? 'title:${identityHashCode(request)}'
      : 'anime:${anime.key}:$episode';

  /// Whether nothing plays after this: a film, a show's last episode or the
  /// newest episode out.
  bool get lastOne {
    // The next course follows where the end screen would be.
    if (evening != null) return false;
    if (!isTitle) return !canNext;
    // A title builds its next request to tell; once per title is enough.
    if (lastFor != endKey || lastKnown == null) {
      lastFor = endKey;
      lastKnown = request!.next?.call() == null;
    }
    return lastKnown!;
  }

  /// What the end screen says, looked up once while the last one plays.
  Future<EndingInfo> ending() {
    if (endFor != endKey || endLoading == null) {
      endFor = endKey;
      endLoading = isTitle
          ? titleEnding(widget.services, request!, open: openTitleAtEnd)
          : animeEnding(
              widget.services,
              anime,
              episode,
              open: openAnimeAtEnd,
              play: playPartAtEnd,
              whole: openWholeAtEnd,
            );
    }
    return endLoading!;
  }

  Future<EndingInfo> endingOrPlain() async {
    try {
      return await ending().timeout(const Duration(seconds: 8));
    } catch (caught) {
      logCaught('player', caught);
      return EndingInfo(title: isTitle ? request!.title : anime.title);
    }
  }

  /// The credits of a finished show's last episode or of a film start: 完
  /// lands, the show is marked complete, and the picture moves to the
  /// corner beside the stats. True while the credits belong to the end
  /// screen, so they are never skipped automatically.
  bool creditsMoment(Duration p) {
    if (stampFor != endKey) {
      // Another episode or title: its credits are its own.
      stampFor = endKey;
      endStamped = false;
      creditsDismissed = false;
    }
    if (endStamped) return true;
    if (endStage != null ||
        creditsDismissed ||
        casting ||
        !lastOne ||
        !copyLengthOk ||
        !finalCredits(p, duration, spans)) {
      return false;
    }
    // Just skipped to: wait a moment, in case the viewer is passing by.
    if (!settle.playedFor(const Duration(seconds: 3))) return true;
    endStamped = true;
    unawaited(startCredits());
    return true;
  }

  Future<void> startCredits() async {
    final key = endKey;
    final info = await endingOrPlain();
    if (!mounted || key != endKey || finished || endStage != null) return;
    if (info.caughtUp || !info.canScore) {
      // The newest episode out, or a file: its credits play as usual and
      // the end screen waits for the real end.
      creditsDismissed = true;
      endStamped = false;
      return;
    }
    // Watched to the credits counts as watched, as leaving here would.
    if (isTitle) {
      if (!watchProgress.markedWatched) {
        watchProgress.markedWatched = true;
        unawaited(save(completed: true));
        sendStop();
      }
    } else {
      unawaited(save(completed: true));
    }
    hideTimer?.cancel();
    setState(() {
      endInfo = info;
      endScore = currentScore();
      endStage = EndStage.stamp;
      overlay = false;
    });
    scoreOnPhone(info);
    endTimer?.cancel();
    endTimer = Timer(KageMotion.stampHold, () {
      if (mounted && endStage == EndStage.stamp) {
        setState(() => endStage = EndStage.credits);
      }
    });
  }

  /// The last one ended: 完 and the stats, then where to next; the newest
  /// episode out shows when the next comes; with nothing to offer, a short
  /// quiet end goes back to the page.
  Future<void> showEnding() async {
    final key = endKey;
    final info = await endingOrPlain();
    if (!mounted || key != endKey) return;
    endScoreAsked();
    hideTimer?.cancel();
    final EndStage stage;
    if (info.caughtUp) {
      stage = EndStage.caughtUp;
    } else if (endStamped || !info.canScore) {
      stage = afterStats(info);
    } else {
      stage = EndStage.stamp;
    }
    setState(() {
      endInfo = info;
      // One picked beside the credits may still be on its way.
      if (!endStamped) endScore = currentScore();
      endStage = stage;
      overlay = false;
    });
    night?.ended();
    if (stage == EndStage.stamp) scoreOnPhone(info);
    if (stage != EndStage.stamp) return;
    endStamped = true;
    endTimer?.cancel();
    endTimer = Timer(KageMotion.stampHold, () {
      if (mounted && endStage == EndStage.stamp) {
        setState(
          () => endStage = info.hasStats ? EndStage.stats : afterStats(info),
        );
      }
    });
  }

  /// With a phone remote on this TV, the score is asked on the phone and
  /// the end screen only says so; no answer in ten seconds skips it.
  void scoreOnPhone(EndingInfo info) {
    if (phoneScoreFor == endKey) return;
    phoneScoreFor = endKey;
    phoneScore = null;
    final remote = widget.services.tvRemote;
    if (!info.canScore || !remote.phoneConnected) return;
    setState(() => phoneScore = 'waiting');
    final key = endKey;
    unawaited(
      remote.askScore(info.title, endScore).then((score) {
        if (!mounted || key != endKey) return;
        setState(() => phoneScore = score == null ? 'skipped' : 'done');
        if (score != null) unawaited(scoreAtEnd(score));
      }),
    );
  }

  EndStage afterStats(EndingInfo info) =>
      info.picks.isEmpty ? EndStage.quiet : EndStage.picks;

  /// The end screen asks for the score itself, so the score dialog does not
  /// follow once the player closes.
  void endScoreAsked() {
    if (endInfo?.canScore != true) return;
    widget.services.ratingDue = null;
    widget.services.titleRatingDue = null;
  }

  int currentScore() {
    if (!isTitle) return animeScore(widget.services, anime);
    final item = request!.item;
    return item == null ? 0 : widget.services.movies.score(item);
  }

  /// − or + on the end screen. The score is kept once the presses stop, or as
  /// the player closes.
  void stepScore(int by) {
    setState(() => endScore = scoreAfter(endScore, by));
    scorePicked?.cancel();
    scorePicked = Timer(const Duration(seconds: 1), keepScore);
  }

  Future<void> keepScore() async {
    if (scorePicked == null) return;
    scorePicked?.cancel();
    scorePicked = null;
    await scoreAtEnd(endScore);
  }

  Future<void> scoreAtEnd(int score) async {
    if (mounted && score != endScore) setState(() => endScore = score);
    try {
      if (!isTitle) {
        await saveAnimeScore(widget.services, anime, score);
      } else if (request!.item case final item?) {
        await widget.services.movies.rate(item, score);
      }
      if (mounted) flash.show('Scored $score / 10');
    } catch (caught) {
      logCaught('player', caught);
      if (mounted) flash.show('The score was not saved');
    }
  }

  /// Skip credits: straight to what comes next.
  void skipCredits() {
    finished = true;
    playRequested = false;
    stall.cancel();
    unawaited(pausePlayback());
    unawaited(showEnding());
  }

  void creditsFullScreen() {
    creditsDismissed = true;
    setState(() => endStage = null);
    showControls();
  }

  void leaveEnd() {
    endScoreAsked();
    unawaited(Navigator.maybePop(context));
  }

  void openAnimeAtEnd(Anime a) {
    endScoreAsked();
    unawaited(
      Navigator.pushReplacement(
        context,
        OtakaseRoute<void>(
          builder: (_) =>
              ShowPage(services: widget.services, anime: a, isTV: widget.isTV),
        ),
      ),
    );
  }

  void playPartAtEnd(Anime a, int episode) {
    endScoreAsked();
    unawaited(
      Navigator.pushReplacement(
        context,
        OtakaseRoute<void>(
          builder: (_) => PlayerPage(
            services: widget.services,
            anime: a,
            episode: episode,
            isTV: widget.isTV,
            mode: audioMode,
          ),
        ),
      ),
    );
  }

  void openWholeAtEnd(WholeStory story) {
    endScoreAsked();
    final navigator = Navigator.of(context);
    unawaited(
      navigator.pushReplacement(
        OtakaseRoute<void>(
          builder: (_) => WholeStoryPage(
            services: widget.services,
            story: story,
            from: anime,
            isTV: widget.isTV,
            onOpen: (a) => navigator.push(
              OtakaseRoute<void>(
                builder: (_) => ShowPage(
                  services: widget.services,
                  anime: a,
                  isTV: widget.isTV,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void openTitleAtEnd(MediaTitle t) {
    endScoreAsked();
    unawaited(
      Navigator.pushReplacement(
        context,
        OtakaseRoute<void>(
          builder: (_) =>
              TitlePage(services: widget.services, title: t, isTV: widget.isTV),
        ),
      ),
    );
  }

  /// A film plays again from the start; a show is not, its page is a
  /// press away.
  VoidCallback? get watchAgain {
    final film = isTitle
        ? request!.item != null && !request!.item!.isShow
        : anime.format == 'MOVIE';
    if (!film) return null;
    return () {
      endScoreAsked();
      final again = isTitle
          ? PlayerPage.title(
              services: widget.services,
              request: request!,
              isTV: widget.isTV,
            )
          : PlayerPage(
              services: widget.services,
              anime: anime,
              episode: episode,
              isTV: widget.isTV,
              mode: audioMode,
            );
      unawaited(
        Navigator.pushReplacement(
          context,
          OtakaseRoute<void>(builder: (_) => again),
        ),
      );
    };
  }

  /// The picture, full size while playing; in the corner while the credits
  /// of the last one play beside the stats.
  Widget endVideo(Widget picture) => Positioned.fill(
    child: LayoutBuilder(
      builder: (context, box) {
        final small = endStage == EndStage.credits && !this.small;
        final full = Offset.zero & box.biggest;
        return Stack(
          children: [
            if (small) EndBackdrop(art: endInfo?.art ?? '', shade: .86),
            AnimatedPositioned.fromRect(
              rect: small ? EndCreditsPanel.creditsPicture(box.biggest) : full,
              duration: KageMotion.shrink,
              curve: KageMotion.move,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  small ? KageRadius.tile : 0,
                ),
                child: picture,
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget endScreen(EndStage stage) {
    final info = endInfo ?? EndingInfo(title: anime.title);
    final isTV = widget.isTV;
    return Positioned.fill(
      child: AnimatedSwitcher(
        duration: KageMotion.slow,
        child: EndFocus(
          key: ValueKey(stage),
          child: switch (stage) {
            EndStage.stamp => EndStamp(info: info),
            EndStage.credits => EndCreditsPanel(
              info: info,
              isTV: isTV,
              score: endScore,
              onStep: stepScore,
              scoreNote: phoneScore == 'waiting'
                  ? 'Rate it on your phone'
                  : null,
              scoreShown: phoneScore != 'skipped',
              onSkip: skipCredits,
              onFullScreen: creditsFullScreen,
            ),
            EndStage.stats => EndStatsView(
              info: info,
              isTV: isTV,
              score: endScore,
              onStep: stepScore,
              scoreNote: phoneScore == 'waiting'
                  ? 'Rate it on your phone'
                  : null,
              scoreShown: phoneScore != 'skipped',
              onNext: info.picks.isEmpty
                  ? null
                  : () => setState(() => endStage = EndStage.picks),
              onBack: leaveEnd,
            ),
            EndStage.picks => EndPicksView(
              info: info,
              isTV: isTV,
              heading: info.caughtUp ? 'While you wait' : 'Where to next?',
              onAgain: info.caughtUp ? null : watchAgain,
              onBack: leaveEnd,
            ),
            EndStage.caughtUp => EndCaughtUpView(
              info: info,
              isTV: isTV,
              alertsOn: widget.services.store.flag('EpisodeAlerts'),
              onAlerts: isTitle
                  ? null
                  : () async {
                      await widget.services.store.set('EpisodeAlerts', true);
                      if (mounted) setState(() {});
                    },
              onWait: info.picks.isEmpty
                  ? null
                  : () => setState(() => endStage = EndStage.picks),
              onBack: leaveEnd,
            ),
            EndStage.quiet => EndQuietView(
              title: info.title,
              isTV: isTV,
              onDone: leaveEnd,
            ),
          },
        ),
      ),
    );
  }

  /// The small window's part of the page.
  Widget smallPlayer() {
    final ended = endStage != null && endStage != EndStage.credits;
    final plays = !busy && error.isEmpty && !ended;
    final span = active;
    return SmallPlayer(
      position: positionValue,
      duration: duration,
      loading: busy,
      error: error,
      ended: ended,
      controls: !isDesktop
          ? null
          : SmallControls(
              shown: overlay,
              title: isTitle
                  ? [
                      anime.title,
                      request!.subtitle,
                    ].where((s) => s.isNotEmpty).join(', ')
                  : '${anime.title}, episode $episode',
              playing: isPlaying,
              onBig: () => unawaited(toggleSmallWindow()),
              onClose: closeSmallWindow,
              onPlayPause: plays ? () => unawaited(playPause()) : null,
              onSeekBy: plays ? (s) => unawaited(skipBy(s)) : null,
              offer: !plays
                  ? null
                  : countdownSeconds > 0
                  ? (
                      icon: LucideIcons.skipForward,
                      label: 'Play next',
                      onPressed: () => unawaited(next()),
                    )
                  : span != null
                  ? (
                      icon: LucideIcons.chevronsRight,
                      label: span.type == 'op' ? 'Skip opening' : span.label,
                      onPressed: () => unawaited(skipSpan(span)),
                    )
                  : null,
            ),
    );
  }

  /// This phone while it steers a cast.
  Widget castScreen() => ValueListenableBuilder<Duration>(
    valueListenable: positionValue,
    builder: (context, _, _) => CastScreen(
      status: remoteStatus(),
      device: castDevice!,
      cast: castStatus,
      // After an error nothing is left to resume, so Play casts again.
      send: (action, {args = const {}}) =>
          action == 'play' && castStatus?.state == 'error'
          ? castCurrent(start: position.inSeconds.toDouble())
          : control(action, args),
      offer: sideNote() ?? (countdownSeconds > 0 ? nextCard(context) : null),
      onBack: () => unawaited(Navigator.maybePop(context)),
      onStop: () => unawaited(stopCast()),
      onDevices: () => unawaited(castMenu()),
      onOtherCopy: hasOtherCopy
          ? () => unawaited(tryAnotherCopy(resumeFrom: resumePoint))
          : null,
      onSkipTimes: isTitle ? null : () => unawaited(skipPanel()),
      company: company,
      onCompany: company.isEmpty ? null : () => unawaited(companyPanel()),
    ),
  );

  @override
  Widget build(BuildContext context) {
    turnScreen();
    offerSmallWindow();
    return page(context);
  }

  Widget page(BuildContext context) => PopScope(
    canPop:
        !covered &&
        !stillPicture.covered &&
        (endStage != null ||
            marking == null &&
                !jumpNote &&
                (!overlay || busy || error.isNotEmpty)),
    onPopInvokedWithResult: (popped, result) {
      if (!popped && covered) {
        night!
          ..wake()
          ..stir();
      } else if (!popped && stillPicture.covered) {
        showPicture();
      } else if (popped && endStage != null) {
        endScoreAsked();
      } else if (!popped && marking != null) {
        closeMarker();
      } else if (!popped && jumpNote) {
        closeJumpNote();
      } else if (!popped) {
        setState(() => overlay = false);
        surface.requestFocus();
        if (steering) {
          // Leaving ends the cast, so it takes a second Back soon after.
          flash.show('Go back again to stop casting', long: true);
          hideTimer?.cancel();
          hideTimer = Timer(const Duration(seconds: 4), showControls);
        }
      }
    },
    child: Scaffold(
      backgroundColor: bgDeep,
      body: Focus(
        skipTraversal: true,
        onKeyEvent: remote,
        // With a mouse, moving it brings the controls back and keeps them up,
        // and the pointer hides with them.
        child: MouseRegion(
          onHover: isDesktop ? (_) => showControls() : null,
          onExit: isDesktop && small
              ? (_) => setState(() => overlay = false)
              : null,
          cursor: isDesktop && !small && !overlay && !busy && error.isEmpty
              ? SystemMouseCursors.none
              : MouseCursor.defer,
          child: NightCover(
            night: night,
            isTV: widget.isTV,
            child: Stack(
              fit: StackFit.expand,
              children: [
                endVideo(
                  Semantics(
                    container: true,
                    button: true,
                    label: overlay ? 'Hide controls' : 'Show controls',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // Phones seek 10 s with a double tap on either side; the
                      // middle third stays a plain tap.
                      onDoubleTapDown: isDesktop || widget.isTV
                          ? null
                          : (d) => doubleTapAt = d.localPosition.dx,
                      onDoubleTap: isDesktop
                          ? () => unawaited(toggleFullscreen())
                          : widget.isTV
                          ? null
                          : doubleTapSeek,
                      onLongPressStart: (_) => hold(),
                      onLongPressEnd: (_) => letGo(),
                      onLongPressCancel: letGo,
                      onTap: () {
                        if (overlay) {
                          setState(() => overlay = false);
                          surface.requestFocus();
                        } else {
                          showControls();
                        }
                      },
                      child: PlayerSurface(
                        focusNode: surface,
                        // The picture never takes taps itself, so a tap anywhere
                        // on it reaches the detector above (on the web the video
                        // is a page element that would otherwise keep them).
                        child: IgnorePointer(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Video(
                                controller: video,
                                controls: NoVideoControls,
                              ),
                              if (secondSubtitles.id != null &&
                                  !busy &&
                                  !casting &&
                                  endStage == null)
                                secondLine(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (small)
                  smallPlayer()
                else ...[
                  if (steering) ...[
                    if (!busy && error.isEmpty && endStage == null)
                      BlockSemantics(child: castScreen()),
                  ] else if (casting && !busy && error.isEmpty)
                    CastPanel(
                      status: castStatus,
                      deviceName: castDevice!.name,
                      isTV: widget.isTV,
                      onStop: () => unawaited(stopCast()),
                      onAllow: () => unawaited(allowCast()),
                    ),
                  if (marking != null && !busy && error.isEmpty)
                    Positioned(
                      top: isDesktop ? 72 : 88,
                      right: 24,
                      left: widget.isTV || isDesktop ? null : 16,
                      bottom: 16,
                      child: SafeArea(
                        child: Align(
                          alignment: Alignment.topRight,
                          child: SingleChildScrollView(child: markerCard()),
                        ),
                      ),
                    ),
                  if (!isTitle)
                    PartyOverlay(
                      party: widget.services.party,
                      controls: overlay && !busy,
                      isTV: widget.isTV,
                    ),
                  if (heldRate case final rate?)
                    HeldSpeed(rate, isTV: widget.isTV),
                  if (sideNote() case final note?
                      when !overlay && !steering && !busy && endStage == null)
                    Positioned(
                      left: widget.isTV ? 48 : 16,
                      right: 16,
                      bottom: widget.isTV ? 48 : 16,
                      child: SafeArea(
                        top: false,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: note,
                        ),
                      ),
                    ),
                ],
                ValueListenableBuilder<String>(
                  valueListenable: flash,
                  builder: (_, text, _) =>
                      PlayerFlash(text: text, progress: flash.progress),
                ),
                if (!small) ...[
                  if (busy)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            LoadingMark(size: widget.isTV ? 120 : 76),
                            const SizedBox(height: 24),
                            Text(status, style: uiStyle(context)),
                            const SizedBox(height: 16),
                            AppButton(
                              label: 'Back',
                              variant: ButtonVariant.text,
                              focusNode: loadingFocus,
                              onPressed: () => Navigator.pop(context),
                              isTV: widget.isTV,
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (error.isNotEmpty)
                    Center(
                      child: ColoredBox(
                        color: bgDeep90,
                        child: EmptyState(
                          error: true,
                          message: error,
                          action: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              if (unsubtitledCopy case final fallback?)
                                AppButton(
                                  label: 'Play without subtitles',
                                  variant: ButtonVariant.secondary,
                                  onPressed: () {
                                    skipEpisodeSubtitles = true;
                                    unawaited(
                                      open(
                                        onlyProvider: fallback.provider,
                                        mirror: fallback.copy,
                                      ),
                                    );
                                  },
                                  size: errorSize,
                                  isTV: widget.isTV,
                                ),
                              if (isTitle)
                                AppButton(
                                  label: 'Try again',
                                  icon: LucideIcons.refreshCw,
                                  filled: true,
                                  autofocus: true,
                                  focusNode: errorFocus,
                                  onPressed: () {
                                    failedSources.clear();
                                    source = null;
                                    unawaited(open(resumeFrom: resumePoint));
                                  },
                                  size: errorSize,
                                  isTV: widget.isTV,
                                ),
                              if (hasOtherCopy)
                                AppButton(
                                  label: 'Try another copy',
                                  // Anime has no Try again, so this leads there.
                                  variant: isTitle
                                      ? ButtonVariant.secondary
                                      : ButtonVariant.primary,
                                  autofocus: !isTitle,
                                  focusNode: isTitle ? null : errorFocus,
                                  onPressed: tryAnotherCopy,
                                  size: errorSize,
                                  isTV: widget.isTV,
                                ),
                              PlaybackReportButton(
                                services: widget.services,
                                isTV: widget.isTV,
                                title: anime.title,
                                episode: isTitle
                                    ? request!.subtitle
                                    : 'Episode $episode',
                                problem: error,
                                position: position,
                                provider: source?.provider ?? '',
                                variant: ButtonVariant.text,
                              ),
                              // Desktop hides the title bar behind the error,
                              // so there must be a way out besides Esc.
                              AppButton(
                                label: 'Back',
                                variant: ButtonVariant.text,
                                size: errorSize,
                                onPressed: () => Navigator.pop(context),
                                isTV: widget.isTV,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (barShown)
                    desktopControls(context)
                  else if (isDesktop)
                    Builder(
                      builder: (_) {
                        liftSubtitles(false);
                        return const SizedBox.shrink();
                      },
                    ),
                  if (overlay &&
                      !busy &&
                      error.isEmpty &&
                      !isDesktop &&
                      !steering &&
                      endStage == null)
                    ValueListenableBuilder<Duration>(
                      valueListenable: positionValue,
                      builder: (context, position, _) => PhonePlayerControls(
                        isTV: widget.isTV,
                        title: anime.title,
                        subtitle: isTitle
                            ? titleLine
                            : 'Episode $episode · ${source?.mode ?? audioMode}',
                        position: position,
                        duration: duration,
                        spans: spans,
                        playing: isPlaying,
                        buffering: casting
                            ? castStatus?.state == 'buffering'
                            : player.state.buffering,
                        playFocus: playFocus,
                        onBack: () => Navigator.pop(context),
                        onPlayPause: () {
                          unawaited(playPause());
                          showControls();
                        },
                        onSeekBy: (s) => unawaited(skipBy(s)),
                        onSeekKey: (s, held) =>
                            unawaited(skipBy(s, held: held)),
                        onSeekStart: (_) {
                          scrubbing = true;
                          hideTimer?.cancel();
                        },
                        onSeekChanged: (v) =>
                            position = Duration(milliseconds: v.round()),
                        onSeekEnd: (v) {
                          scrubbing = false;
                          unawaited(seekTo(Duration(milliseconds: v.round())));
                          showControls();
                        },
                        topActions: [
                          if (!casting && PhoneSmallWindow.instance.supported)
                            IconButton(
                              key: const Key('player-small'),
                              tooltip: 'Small window',
                              onPressed: () => unawaited(toggleSmallWindow()),
                              icon: const Icon(
                                LucideIcons.pictureInPicture2,
                                color: fgBright,
                              ),
                            ),
                          if (!widget.isTV)
                            IconButton(
                              key: const Key('player-cast'),
                              tooltip: 'Cast',
                              onPressed: () => unawaited(castMenu()),
                              icon: const Icon(
                                LucideIcons.cast,
                                color: fgBright,
                              ),
                            ),
                        ],
                        above: [
                          if (sideNote() case final note?)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  widget.isTV ? 48 : 16,
                                  8,
                                  16,
                                  8,
                                ),
                                child: note,
                              ),
                            ),
                          if (active != null) skipButton(),
                          if (countdownSeconds > 0) nextCard(context),
                        ],
                        actions: [
                          PlayerButton(
                            icon: LucideIcons.skipForward,
                            label: 'Next',
                            onPressed: canNext ? () => next() : null,
                          ),
                          PlayerButton(
                            icon: LucideIcons.captions,
                            label: 'Audio & subs',
                            onPressed: trackPanel,
                          ),
                          PlayerButton(
                            icon: LucideIcons.gauge,
                            label: 'Quality',
                            onPressed: qualityPanel,
                          ),
                          if (!isTitle)
                            PlayerButton(
                              icon: LucideIcons.chevronsRight,
                              label: 'Skip times',
                              onPressed: skipPanel,
                            ),
                          if (company.isNotEmpty)
                            PlayerButton(
                              key: const Key('player-company'),
                              icon: LucideIcons.users,
                              label: company,
                              onPressed: companyPanel,
                            ),
                        ],
                      ),
                    ),
                  if (jumpNote && !busy && error.isEmpty && endStage == null)
                    JumpNote(isTV: widget.isTV, onDone: closeJumpNote),
                  if (endStage case final stage?) endScreen(stage),
                ],
                StillCover(
                  picture: stillPicture,
                  words: () => stillWords,
                  isTV: widget.isTV,
                  onWake: showPicture,
                  focus: surface,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
