import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../cast/cast.dart';
import '../core.dart';
import '../data/app_log.dart';
import '../data/episode_completion.dart';
import '../data/external_subtitles.dart';
import '../data/lit_windows.dart' show Playing;
import '../data/models.dart';
import '../data/movies.dart';
import '../data/play_request.dart';
import '../data/stay_awake.dart' show workNote;
import '../data/to_play.dart';
import '../data/watch_stats.dart';
import '../services.dart';
import '../ui/evening_dishes.dart' show eveningPlay;
import '../ui/player_keys.dart' show SkipTally;
import 'cast.dart';
import 'lock_screen.dart';
import 'openings.dart';
import 'other_audio.dart';
import 'skips.dart';
import 'track_labels.dart';
import 'watching.dart';
import '../words/words.dart';

/// What plays on a cast device: it finds the copy, sends it there, follows it
/// and goes on with the next episode. It belongs to the app and not to a
/// page, so it goes on while something else is looked at and while the phone
/// sleeps.
class CastSession extends ChangeNotifier with Watching {
  CastSession(this.services, this._device);

  @override
  final AppServices services;

  /// The screen it plays on.
  CastDevice get device => _device;
  CastDevice _device;

  late final cast = PlayerCast(
    services.core,
    awake: (text, {screen = true}) =>
        // On a phone the controls on the lock screen are its notification.
        services.awake.busy(
          'cast',
          text != null,
          said: text == null || LockScreen.phone ? null : workNote(text),
          screen: screen,
        ),
  );
  CastStatus? get castStatus => cast.status;

  /// What happens until it plays, such as "Finding an episode".
  String status = '';

  @override
  String get error => _error;
  String _error = '';

  /// Nothing plays any more: the session is over.
  @override
  bool gone = false;

  @override
  void redraw() {
    if (!gone) notifyListeners();
  }

  /// What went wrong, here or on the device; '' while nothing did.
  String get problem => _error.isNotEmpty ? _error : castStatus?.error ?? '';

  /// Whether the device got what is to play. Until then it may still show
  /// what played before.
  bool _sent = false;

  /// Whether a subtitle track of the file itself was picked before the cast.
  bool _trackPicked = false;
  RequestScope _scope = RequestScope();
  int _generation = 0;
  Timer? _searchTimer, _reports, _noteTimer;
  final _tally = SkipTally();
  AppLifecycleListener? _lifecycle;

  bool get playing => !cast.paused;

  /// How loud the device is, 0 to 100, or null while nobody knows.
  int? get volume => switch (castStatus?.volume) {
    null => null,
    final level => (level * 100).round(),
  };

  /// The opening that was just left out because the viewer knows it, while
  /// its note is up.
  ({SkipSpan span, KnownOpening known})? leftOut;

  /// Starts [what] on [to] in place of whatever plays there. [from] is the
  /// player that had it so far: its copy goes on from the same spot.
  static Future<void> start(
    AppServices services,
    CastDevice to,
    ToPlay what, {
    Watching? from,
  }) {
    // Whoever hears of the cast asks at once what it plays.
    final session = services.casting.value ??= CastSession(services, to)
      .._take(what);
    return session.play(what, on: to, from: from);
  }

  void _take(ToPlay what) {
    request = what.request;
    anime = what.anime ?? Anime(id: 0, title: request!.title);
    episode = what.episode;
    audioMode = what.mode;
  }

  Future<void> play(ToPlay what, {CastDevice? on, Watching? from}) async {
    if (_reports != null) await _leave();
    if (gone) return;
    if (on != null && on.id != _device.id) {
      if (cast.active) await cast.stop();
      if (gone) return;
      _device = on;
    }
    watchProgress.reset();
    upcoming
      ..hide()
      ..reset();
    nextCourse = null;
    evening = what.evening;
    savedResume = 0;
    skipEpisodeSubtitles = _trackPicked = false;
    externalTrack = null;
    episodes = [];
    failedSources.clear();
    source = null;
    media = null;
    copy = 0;
    _take(what);
    if (!isTitle) services.tracking.remember(anime);
    if (!cast.active) cast.begin(_device);
    _watch();
    Duration? at;
    if (from != null) {
      audioMode = from.audioMode;
      evening = from.evening;
      episodes = from.episodes;
      failedSources.addAll(from.failedSources);
      externalTrack = from.externalTrack;
      skipEpisodeSubtitles = from.skipEpisodeSubtitles;
      if (!from.busy) {
        media = from.media;
        source = from.source;
        copy = from.copy;
        at = from.playbackPosition;
        watchProgress.played = from.watchProgress.played;
      }
    }
    await _open(
      mirror: source == null ? null : copy,
      resumeFrom:
          at ?? (what.startAt > 0 ? Duration(seconds: what.startAt) : null),
    );
  }

  /// A subtitle track of the file itself was picked in the player: a title
  /// then takes no subtitle file along.
  void keepTrack() => _trackPicked = true;

  void _watch() {
    if (_reports != null) return;
    services.availability.playerOpened();
    // The spot is kept every few seconds in memory; the history is written
    // and the app hears of it on pause, on leaving and at the end.
    watchProgress.every(
      const Duration(seconds: 5),
      () => unawaited(save(quiet: true)),
    );
    _reports = Timer.periodic(const Duration(seconds: 5), (_) => _report());
    // A phone may close the app behind a dark screen.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed) return;
        unawaited(save().then((_) => watchProgress.flush()));
      },
    );
  }

  /// Tells Discord, friends and a watch party what plays.
  void _report() {
    if (profileStopped || busy || duration <= Duration.zero) return;
    final at = position.inMilliseconds / 1000;
    if (isTitle) {
      _showPresence();
      services.discord.observe(Anime(id: 0, title: fullTitle), 0, at);
      return;
    }
    unawaited(services.party.playing(anime, episode));
    services.discord.observe(anime, episode, at);
    unawaited(
      services.presence.episode(
        anime,
        episode,
        paused: !playing,
        position: at,
        duration: duration.inMilliseconds / 1000,
        joinUrl: services.party.watchWithMe ? services.party.joinUrl ?? '' : '',
      ),
    );
  }

  void _showPresence() {
    final r = request;
    if (r == null || busy || duration <= Duration.zero) return;
    unawaited(
      services.presence.movie(
        r.title,
        r.subtitle,
        paused: !playing,
        position: position.inMilliseconds / 1000,
        duration: duration.inMilliseconds / 1000,
      ),
    );
  }

  static const _stepLimit = Duration(seconds: 5);
  static Future<void> _bounded(Future<void> step) =>
      step.timeout(_stepLimit, onTimeout: () {}).catchError((Object _) {});

  void _fail(String text) {
    appLog('cast', 'shown to the viewer: $text');
    _searchTimer?.cancel();
    busy = false;
    _error = text;
    // What played before must not go on under the name of this.
    if (!_sent && castStatus?.playing == true) {
      unawaited(cast.control('pause').catchError((Object _) {}));
    }
    redraw();
  }

  void _say(String text, int g) {
    if (gone || g != _generation) return;
    _searchTimer?.cancel();
    _searchTimer = Timer(searchLimit, () {
      if (gone || g != _generation) return;
      _generation++;
      _scope.cancel();
      unawaited(_bounded(services.core.stopPlayback()));
      _fail(
        isTitle
            ? tr('This title took too long to start. Try another copy.')
            : tr('This episode took too long to start. Try another copy.'),
      );
    });
    if (text == status) return;
    status = text;
    redraw();
  }

  Future<void> _open({
    int? mirror,
    Duration? resumeFrom,
    bool lookAgain = false,
  }) async {
    if (gone || profileStopped) return;
    appLog(
      'cast',
      'open ${isTitle ? '"$fullTitle"' : '"${anime.title}" episode $episode, AniList ${anime.id}'}'
          '${mirror == null ? '' : ', copy $mirror'}'
          '${resumeFrom == null ? '' : ', from ${resumeFrom.inSeconds} s'}',
    );
    final g = ++_generation;
    bool current() => !gone && g == _generation;
    _scope.cancel();
    final scope = _scope = RequestScope();
    closeOpeningNote();
    upcoming.hide();
    playbackPosition = position = resumeFrom ?? Duration.zero;
    seekRequest = null;
    settle = SeekSettle();
    busy = true;
    _sent = false;
    _error = '';
    finished = false;
    duration = Duration.zero;
    skips.reset();
    status = '';
    _say(isTitle ? tr('Finding a copy') : tr('Finding an episode'), g);
    // The core plays only on devices it found itself.
    final screen = services.screens.find(_device, again: lookAgain);
    await linkTrackers();
    if (resumeFrom != null) {
      savedResume = resumeFrom.inSeconds;
    } else if (!isTitle) {
      await findEpisodeSpot();
    }
    if (!current()) return;
    try {
      if (mirror == null || source == null) await _find(scope, g);
      if (!current()) return;
      copy = mirror != null && mirror < source!.streams.length ? mirror : 0;
      final stream = source!.streams[copy];
      if (externalTrack != null &&
          !externalSubtitleTracks(stream)
              .any((t) => t['url'] == externalTrack!['url'])) {
        externalTrack = null;
      }
      final resumes = services.store.flag('ResumePlayback');
      if (resumeFrom == null && isTitle) {
        savedResume = resumes ? request!.resumeAt?.call(0) ?? 0 : 0;
      } else if (resumeFrom == null && !resumes) {
        savedResume = 0;
      }
      _say('Looking for ${_device.screenName}', g);
      final there = await screen;
      if (!current()) return;
      if (there == null) {
        return _fail(
          '${_device.screenName} was not found. It has to be on, and on the '
          'same network as this device.',
        );
      }
      if (cast.device != there) cast.begin(_device = there);
      _say('Starting on ${_device.screenName}', g);
      await _send(start: savedResume.toDouble());
      if (!current()) return;
      _searchTimer?.cancel();
      playbackPosition = position = Duration(seconds: savedResume);
      settle.seek(playbackPosition);
      started = _sent = true;
      busy = false;
      redraw();
      if (!isTitle && episodes.isEmpty) unawaited(_loadEpisodes(g));
      unawaited(findOtherAudio());
    } on CoreFailure catch (e) {
      if (e.code == 'cancelled' || !current()) return;
      logCaught('cast', e);
      _fail(
        // What a source says about an episode helps nobody.
        isTitle || source != null
            ? errorMessage(e)
            : tr('This episode could not be opened.'),
      );
    } catch (caught) {
      if (!current()) return;
      logCaught('cast', caught);
      _fail(
        isTitle
            ? tr('This title could not be opened.')
            : tr('This episode could not be opened.'),
      );
    }
  }

  /// Finds a copy of what is to play.
  Future<void> _find(RequestScope scope, int g) async {
    if (isTitle) {
      final picked = pendingMedia;
      pendingMedia = null;
      // A copy already found may play through a feed the core opened for
      // it, which this would close.
      if (picked == null) await _bounded(services.core.stopPlayback());
      final found =
          picked ??
          await request!.open(failedSources, scope, (text) => _say(text, g));
      if (gone || g != _generation) return;
      // A copy that already failed must not open again: it would go back to
      // finding a copy for good.
      if (found.copy.isNotEmpty && failedSources.contains(found.copy)) {
        throw CoreFailure('no_stream', noOtherTitleCopy);
      }
      media = found;
      source = mediaSource(found);
      return;
    }
    final picked = pendingSource;
    pendingSource = null;
    if (picked == null) await _bounded(services.core.stopPlayback());
    final found =
        picked ??
        await services.resolver.resolve(
          anime,
          episode,
          scope: scope,
          exclude: failedSources,
          mode: audioMode,
          allowAudioFallback: true,
          status: (text) => _say(text, g),
        );
    if (gone || g != _generation) return;
    source = found;
  }

  Future<void> _loadEpisodes(int g) async {
    final found = await services.resolver.episodes(source!, _scope);
    if (gone || g != _generation) return;
    episodes = found;
    redraw();
  }

  /// Opening, ending and recap times, once the length is known.
  Future<void> _loadSkips(int g) async {
    final from = source;
    if (from == null) return;
    final title = isTitle;
    final found = title
        ? await skips.forTitle(request!, duration.inMilliseconds / 1000, _scope)
        : await skips.forEpisode(
            from,
            anime,
            episode,
            _scope,
            length: () => duration.inMilliseconds / 1000,
            stillWanted: () => !gone && g == _generation,
          );
    if (found == null || gone || g != _generation) return;
    skips
      ..spans = found
      ..song = openingOf;
    redraw();
  }

  /// The subtitle file the device gets with [stream].
  String _subtitle(ResolvedStream stream) => castSubtitleFor(
    stream,
    isTitle: isTitle,
    mode: source?.mode ?? audioMode,
    languages: services.store.text('SubsLanguage'),
    externalTrack: externalTrack,
    skipEpisodeSubtitles: skipEpisodeSubtitles,
    castsFile: castsFile,
    subSelected: _trackPicked,
    dubbedTitle: dubbedTitle,
  );

  /// Sends the copy to the device. Throws when the device refuses it.
  Future<void> _send({required double start}) {
    final stream = source!.streams[copy];
    return cast.send(
      stream: stream,
      title: fullTitle,
      subtitle: _subtitle(stream),
      audio: isTitle ? '' : animeAudioCode(source!.mode),
      start: start,
      duration: duration.inMilliseconds / 1000,
      poll: () => unawaited(poll()),
    );
  }

  /// Sends the same copy again from the same spot, as after a change of
  /// subtitles or of the device.
  Future<void> _sendAgain() async {
    try {
      await _send(start: position.inMilliseconds / 1000);
      _error = '';
    } on CoreFailure catch (e) {
      logCaught('cast', e);
      _error = errorMessage(e);
    }
    redraw();
  }

  /// What was told last, so that a second in which only the time went on
  /// redraws the time alone.
  Object? _told;

  Future<void> poll() async {
    if (gone) return;
    final CastStatus? s;
    try {
      s = await cast.read();
    } catch (caught) {
      logCaught('cast', caught);
      return; // The next one is a second away.
    }
    if (s == null || gone) return;
    // Stopped from the browser page or on the device.
    if (!s.active) return stop(remote: true);
    if (_sent) {
      final known = duration > Duration.zero;
      if (s.duration > 0) {
        duration = Duration(milliseconds: (s.duration * 1000).round());
      }
      if (!known && duration > Duration.zero) {
        unawaited(_loadSkips(_generation));
      }
      final at = Duration(milliseconds: (s.position * 1000).round());
      if (s.state == 'playing' || s.state == 'paused') {
        _tick(at);
        if (isTitle && s.playing != cast.playing && started) {
          scrobble(s.playing ? 'start' : 'pause');
          _showPresence();
        }
        cast.playing = s.playing;
      }
      if (cast.endedNow(s)) {
        if (at > Duration.zero) playbackPosition = at;
        await _ended();
      }
    }
    final told = (
      s.state,
      s.paused,
      s.volume,
      s.note,
      s.error,
      s.link,
      s.viewers,
      s.blocked,
      duration,
      active,
    );
    if (told == _told) return;
    _told = told;
    redraw();
  }

  void _tick(Duration p) {
    if (profileStopped) return;
    final asked = seekRequest;
    if (asked != null && p > asked + const Duration(seconds: 5)) {
      seekRequest = null;
    }
    settle.sample(p);
    if (settle.ran) watchProgress.played = true;
    playbackPosition = p;
    if (!isTitle && p > Duration.zero && source != null) {
      final provider = source!.provider;
      services.discord.observe(anime, episode, p.inMilliseconds / 1000);
      unawaited(
        services.discord.reportProvider(provider, true, 'playback', ''),
      );
      unawaited(services.store.rememberSource(anime, provider));
    }
    position = p;
    if (skips.at(p.inMilliseconds / 1000).cue == SkipCue.skip) {
      final span = active!, known = skips.known(span);
      unawaited(_skipSpan(span));
      if (known != null) _noteOpening(span, known);
    }
    markWatched(p);
  }

  Future<void> _skipSpan(SkipSpan span) {
    final key = statsKey;
    if (key != null) {
      final from = math.max(span.start, playbackPosition.inMilliseconds / 1000);
      unawaited(
        WatchStats.of(services.store).skipped(key, (span.end - from).round()),
      );
    }
    return seekTo(Duration(milliseconds: (span.end * 1000).round()));
  }

  void _noteOpening(SkipSpan span, KnownOpening known) {
    _noteTimer?.cancel();
    _noteTimer = Timer(const Duration(seconds: 8), closeOpeningNote);
    leftOut = (span: span, known: known);
    redraw();
  }

  void closeOpeningNote() {
    _noteTimer?.cancel();
    if (leftOut == null) return;
    leftOut = null;
    redraw();
  }

  /// Goes back to the opening that was left out.
  Future<void> playOpening() async {
    final span = leftOut?.span;
    if (span == null) return;
    closeOpeningNote();
    final key = statsKey;
    if (key != null) {
      unawaited(
        WatchStats.of(services.store)
            .skipped(key, (span.start - span.end).round()),
      );
    }
    await seekTo(Duration(milliseconds: (span.start * 1000).round()));
  }

  Future<void> _ended() async {
    if (busy || finished) return;
    if (!copyLengthOk || !atEnd) {
      unawaited(save());
      scrobble('pause');
      return _fail(
        isTitle
            ? tr('The cast stopped before the end.')
            : tr('The cast stopped before the end of the episode.'),
      );
    }
    finished = true;
    if (isTitle) {
      if (!watchProgress.markedWatched) {
        watchProgress.markedWatched = true;
        await save(completed: true);
      }
      sendStop();
    } else {
      await save(completed: true);
    }
    if (gone) return;
    if (evening != null) return _goOnEvening();
    if (isTitle) upcoming.title = request!.next?.call();
    if (isTitle ? upNext == null : !canNext) return stop();
    _offerNext();
  }

  Future<void> _goOnEvening() async {
    final next = afterThis;
    if (next == null) return stop();
    final course = isCourse(next);
    nextCourse = course ? next : null;
    if (isTitle && !course) upcoming.title = request!.next?.call();
    _offerNext();
  }

  void _offerNext() {
    upcoming.offer(
      prompt: asksBeforeNext,
      done: () => unawaited(next(automatic: true)),
    );
    redraw();
  }

  /// The viewer wants no next episode: the device has nothing more to do.
  Future<void> cancelNext() {
    upcoming.cancel();
    return stop();
  }

  /// Keeps where what plays now was left, before something else takes its
  /// place.
  Future<void> _leave({bool toNext = false}) async {
    upcoming.stop();
    final close = request?.onClose;
    await save(leaving: true, toNext: toNext);
    if (!busy) scrobble('pause');
    await watchProgress.flush();
    await close?.call();
  }

  Future<void> next({bool automatic = false}) async {
    if (gone || !canNext) return;
    if (afterThis case final next?) {
      if (isCourse(next)) return play(eveningPlay(services, next));
      evening = next;
    }
    if (isTitle) return _switchTitle(upNext ?? request!.next?.call(), true);
    await _leave(toNext: true);
    var target = episodeAfter;
    if (automatic && finished && services.store.flag('SkipFiller')) {
      final after = await pastFiller(target);
      if (gone) return;
      if (after == null) {
        // Only filler was left, so this was the end of the show.
        upcoming.hide();
        episode = anime.airedEpisodes;
        return evening == null ? stop() : _goOnEvening();
      }
      target = after;
    }
    if (gone) return;
    startEpisode(target);
    await _open();
  }

  Future<void> previous() async {
    if (gone || !canPrevious) return;
    if (isTitle) return _switchTitle(request!.previous?.call(), false);
    return pick(episode - 1);
  }

  /// Goes to episode [target] of the same show, or of the same season.
  Future<void> pick(int target) async {
    if (gone) return;
    if (isTitle) {
      return _switchTitle(
        request!.pick?.call(target),
        target == request!.number + 1,
      );
    }
    if (target < 1 || anime.airedEpisodes > 0 && target > anime.airedEpisodes) {
      return;
    }
    await _leave(toNext: target == episodeAfter);
    if (gone) return;
    startEpisode(target);
    await _open();
  }

  Future<void> _switchTitle(PlayRequest? target, bool toNext) async {
    if (target == null) return;
    await _leave(toNext: toNext);
    if (gone) return;
    upcoming.hide();
    startTitle(target);
    source = null;
    await _open();
  }

  Future<void> seekTo(Duration target) async {
    seekRequest = target;
    settle.seek(target);
    position = target;
    await _control('seek', target.inMilliseconds / 1000);
  }

  Future<void> _control(String action, [double value = 0]) async {
    try {
      await cast.control(action, value);
      await poll();
    } catch (caught) {
      logCaught('cast', caught);
      _tell('${_device.screenName} did not answer.');
    }
  }

  void _tell(String text) {
    if (!gone) services.castSays?.call(text);
  }

  /// Does what a button of the controls, a phone remote or a watch party
  /// asks for.
  Future<void> control(String action, [Json args = const {}]) async {
    if (gone || profileStopped) return;
    switch (action) {
      case 'pause':
        await _control('pause');
        await save();
        await watchProgress.flush();
      case 'play':
        await _control('play');
      case 'toggle':
        await control(playing ? 'pause' : 'play');
      case 'seek':
        final by = number(args['seconds']).clamp(-86400, 86400);
        await seekTo(_tally.add(by, position, duration));
      case 'skip':
        await seekTo(_within(position + const Duration(seconds: 85)));
      case 'seek_to':
        final to = (args['position'] as num?)?.toDouble() ?? 0;
        await seekTo(_within(Duration(milliseconds: (to * 1000).round())));
      case 'party_skip':
        final span = active;
        await (span == null ? control('skip') : _skipSpan(span));
      case 'volume':
        final level = number(args['volume']).clamp(0, 100);
        await _control('volume', level / 100);
      case 'next':
        if (!busy) await next();
      case 'previous':
        if (!busy) await previous();
      case 'episode':
        await pick(number(args['episode']));
      case 'subtitle':
        if (!busy) await _pickSubtitle('${args['id']}');
      case 'audio':
        final id = '${args['id']}';
        final other = otherAudio
            .where((o) => 'copy:${o.language}' == id)
            .firstOrNull;
        if (other != null) await _switchAudio(other);
      case 'stop':
        await stop();
    }
  }

  Duration _within(Duration to) => Duration(
    milliseconds: to.inMilliseconds.clamp(
      0,
      math.max(0, duration.inMilliseconds),
    ),
  );

  /// The subtitle files the device can get, by the id they are picked with.
  Map<String, Json> get _subtitles => {
    if (source case final source?)
      for (final (i, track) in externalSubtitleTracks(
        source.streams[copy],
      ).indexed)
        if (!isTitle || castsFile || '${track['url']}'.startsWith('http'))
          'file:$i': track,
  };

  List<Json> _subtitleChoices() {
    final tracks = _subtitles;
    if (tracks.isEmpty) return const [];
    final sent = _subtitle(source!.streams[copy]);
    final labels = distinctLabels([
      for (final t in tracks.values)
        trackLabel(
          '',
          t['label'] as String?,
          t['language'] as String?,
          kind: tr('Subtitles'),
        ),
    ]);
    return [
      {'id': 'no', 'label': tr('Off'), 'on': sent.isEmpty},
      for (final (i, MapEntry(key: id, value: t)) in tracks.entries.indexed)
        {'id': id, 'label': labels[i], 'on': t['url'] == sent},
    ];
  }

  Future<void> _pickSubtitle(String id) async {
    final track = _subtitles[id];
    if (track == null && id != 'no') return;
    externalTrack = track;
    skipEpisodeSubtitles = track == null;
    await _sendAgain();
  }

  /// Plays [other]'s copy from the same spot. This one goes on while it is
  /// looked for, and stays when there is none.
  Future<void> _switchAudio(OtherAudio other) async {
    if (busy || switchingAudio) return;
    switchingAudio = true;
    final g = _generation, name = languageTitle(other.language);
    _tell(tr('Switching to {name}', {'name': name}));
    try {
      final found = await findAudioCopy(
        other,
        _scope,
        wanted: () => !gone && g == _generation,
      );
      if (!found) return;
      final at = playbackPosition;
      await save();
      source = null;
      await _open(resumeFrom: at > Duration.zero ? at : null);
    } catch (e) {
      if (e is CoreFailure && e.code == 'cancelled') return;
      if (g == _generation) {
        _tell(
          tr('No {name} copy played. This one keeps playing.', {'name': name}),
        );
      }
    } finally {
      switchingAudio = false;
    }
  }

  /// Where to go on after something went wrong.
  Duration? get _spot => playbackPosition > Duration.zero
      ? playbackPosition
      : savedResume > 0
      ? Duration(seconds: savedResume)
      : null;

  /// Looks for the device again and starts once more from the same spot.
  Future<void> tryAgain() async {
    final at = _spot;
    await save();
    await _open(
      mirror: source == null ? null : copy,
      resumeFrom: at,
      lookAgain: true,
    );
  }

  Future<void> tryAnotherCopy() async {
    final at = _spot;
    await save();
    if (gone) return;
    if (source != null && copy + 1 < source!.streams.length) {
      return _open(mirror: copy + 1, resumeFrom: at);
    }
    if (isTitle) {
      final name = media?.copy ?? '';
      // A download has no other copy.
      if (media != null && name.isEmpty) {
        return _fail(tr('This file could not be played.'));
      }
      // The same copy came back: every other copy has been tried.
      if (name.isNotEmpty && !failedSources.add(name)) {
        return _fail(noOtherTitleCopy);
      }
    } else {
      if (source != null) failedSources.add(source!.provider);
      final all = await services.resolver.sourcesFor(anime);
      if (gone) return;
      if (failedSources.length >= all.length) failedSources.clear();
    }
    source = null;
    await _open(resumeFrom: at);
  }

  /// Opens this computer's firewall and starts the cast again where it was.
  Future<void> allow() async {
    final opened = await cast.allow();
    if (gone) return;
    if (!opened) return _tell(tr('The firewall was not opened.'));
    await _sendAgain();
  }

  /// Goes on at the same spot on another device.
  Future<void> moveTo(CastDevice to) async {
    if (gone || to.id == _device.id) return;
    await save();
    await cast.stop();
    if (gone) return;
    cast.begin(_device = to);
    // Whatever was being opened goes on and is sent to the new device.
    if (busy) return redraw();
    await _open(mirror: copy, resumeFrom: _spot);
  }

  /// What plays, from the spot it is at.
  ToPlay get now => isTitle
      ? ToPlay.title(request!, startAt: position.inSeconds, evening: evening)
      : ToPlay(
          anime,
          episode,
          mode: source?.mode ?? audioMode,
          startAt: position.inSeconds,
          evening: evening,
        );

  /// Ends the cast and gives what played, to go on at the same spot
  /// elsewhere.
  Future<ToPlay> letGo() async {
    final what = now;
    await _end();
    return what;
  }

  /// Ends the cast. [remote] when the device stopped by itself.
  Future<void> stop({bool remote = false}) async {
    if (gone) return;
    await _end(remote: remote);
    services.castOver?.call(this);
  }

  Future<void> _end({bool remote = false}) async {
    if (gone) return;
    final leaving = _leave();
    gone = true;
    _generation++;
    _scope.cancel();
    stopLookingForAudio();
    _searchTimer?.cancel();
    _reports?.cancel();
    _noteTimer?.cancel();
    _lifecycle?.dispose();
    watchProgress.cancel();
    if (_reports != null) services.availability.playerClosed();
    if (identical(services.casting.value, this)) services.casting.value = null;
    await cast.stop(remote: remote);
    await leaving;
    // Whatever plays by now has these for itself.
    if (services.casting.value != null || services.playerStatus != null) return;
    await services.discord.stopWatching();
    await services.presence.clear();
    await _bounded(services.core.stopPlayback());
  }

  /// Ends it for good, as the profile is left or the app closes.
  Future<void> close() async {
    await _end();
    profileStopped = true;
  }

  /// What friends see at this profile's window.
  Playing get inWindow => atWindow(playing: playing);

  /// What the controls show, in the words of the phone remote.
  Json toJson() => {
    ...basicStatus(playing: playing, volume: volume ?? 100),
    'position_ms': position.inMilliseconds,
    'subtitles': _subtitleChoices(),
    'audio': [
      if (otherAudio.isNotEmpty)
        {
          'id': 'playing',
          'label': languageTitle(
            isTitle
                ? media?.language ?? ''
                : animeAudioLanguage(source?.mode ?? audioMode),
          ),
          'on': true,
        },
      for (final other in offeredAudio(otherAudio, const []))
        {'id': 'copy:${other.language}', 'label': other.label, 'on': false},
    ],
  };
}
