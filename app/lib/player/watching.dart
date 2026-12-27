import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core.dart';
import '../data/app_log.dart';
import '../data/episode_completion.dart';
import '../data/episode_metadata.dart';
import '../data/evening.dart';
import '../data/lit_windows.dart' show Playing;
import '../data/models.dart';
import '../data/play_request.dart';
import '../data/watch_stats.dart';
import '../services.dart';
import 'next_up.dart';
import 'other_audio.dart';
import 'progress.dart';
import 'resume_guard.dart';
import 'skips.dart';
import '../words/words.dart';

/// Shown when every copy of a film or series episode failed to play.
String get noOtherTitleCopy =>
    tr('No copy of this title would play. Try again later.');

/// How long a copy plays before other copies are looked for.
const _otherAudioDelay = Duration(seconds: 4);

/// Whether [m] is a file on this device. The core serves it to a cast
/// device from here.
bool isLocalCopy(PlayableMedia m) => !m.url.startsWith('http');

/// What plays, how far it is and what of it counts as watched: the same for
/// the player on this screen and for a cast to another one.
mixin Watching {
  AppServices get services;

  /// Whether this was closed: nothing found later is for it any more.
  bool get gone;

  /// Something that is shown changed.
  void redraw();

  /// What the viewer is told went wrong, '' while nothing did.
  String get error;

  late Anime anime;
  late int episode;

  /// What plays when this is a film, series episode or download; null for
  /// an anime episode. It changes as the next episode starts.
  PlayRequest? request;
  bool get isTitle => request != null;

  /// The mode an anime episode is played in: the one it opened with, or the
  /// dub or sub the viewer switched to.
  String audioMode = 'sub';

  /// The copy the request found.
  PlayableMedia? media;
  PlaybackSource? source;

  /// Which stream of [source] plays.
  int copy = 0;

  /// A copy found for an audio switch, opened in place of a new search.
  PlayableMedia? pendingMedia;
  PlaybackSource? pendingSource;

  /// Sources and copies that would not play.
  final failedSources = <String>{};

  /// The external subtitle track last picked, which a cast takes along.
  Json? externalTrack;
  bool skipEpisodeSubtitles = false;

  late final watchProgress = PlayerProgress(services);
  late final skips = PlayerSkips(services)
    ..together = (() => together)
    ..led = (() => led);
  List<SkipSpan> get spans => skips.spans;
  SkipSpan? get active => skips.active;

  /// Whether this follows a friend's playback or a watch party.
  bool get together => led || !isTitle && services.party.active;
  bool get led => services.litWindows.seat != null;

  /// The up-next countdown, and the title it leads to.
  final upcoming = NextUp();
  PlayRequest? get upNext => upcoming.title;
  int get countdownSeconds => upcoming.seconds.value;

  /// The evening as it goes on, null when this plays by itself.
  Evening? evening;

  /// The course the up-next countdown leads to, when another one is next.
  Evening? nextCourse;

  List<int> episodes = [];

  /// Something is being looked for or opened.
  bool busy = true;

  /// Playback came to the end.
  bool finished = false;

  /// The profile is being left: nothing is kept from here on.
  bool profileStopped = false;

  /// Whether a title has begun to play.
  bool started = false;
  int savedResume = 0;
  Duration duration = Duration.zero;

  /// Where the seek bar is. Kept apart from the rest so a position event
  /// redraws the controls only.
  final positionValue = ValueNotifier(Duration.zero);
  Duration get position => positionValue.value;
  set position(Duration value) => positionValue.value = value;
  Duration playbackPosition = Duration.zero;

  /// Where the viewer really is while the picture fell back by itself.
  final fall = Fall();

  /// Where the viewer last seeked to, till playback passes it.
  Duration? seekRequest;
  var settle = SeekSettle();

  /// The title, and its episode when it has one: "Frieren · Episode 7".
  String get fullTitle => isTitle
      ? [
          request!.title,
          request!.subtitle,
        ].where((s) => s.isNotEmpty).join(' · ')
      : tr('{title} · Episode {episode}', {
          'title': anime.title,
          'episode': episode,
        });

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

  /// The anime episode after this one.
  int get episodeAfter =>
      episodes.where((e) => e > episode).firstOrNull ?? episode + 1;

  /// What the up-next card leads to.
  String get nextName =>
      nextCourse?.dish.name ??
      (isTitle
          ? upNext?.subtitle ?? ''
          : tr('Episode {episode}', {'episode': episodeAfter}));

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

  /// The same for anime [episode].
  void startEpisode(int target) {
    savedResume = 0;
    upcoming.cancelled = false;
    episode = target;
    watchProgress.played = false;
    skipEpisodeSubtitles = false;
    failedSources.clear();
  }

  /// Whether a download is playing, so its subtitle files can be cast too.
  bool get castsFile => media != null && isLocalCopy(media!);

  /// Whether the copy's own audio is already in the first subtitle language,
  /// such as a Lithuanian dub, so no subtitles are wanted.
  bool get dubbedTitle {
    final m = media;
    if (m == null || m.audioLanguage.isEmpty) return false;
    final first = services.store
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

  /// Time to find a copy, counted again each time the search moves on.
  Duration get searchLimit => isTitle
      // One film source may take 45 s to match and 95 s to resolve.
      ? const Duration(minutes: 2, seconds: 30)
      : services.store.flag('TorrentSources')
      // A torrent search waits on other viewers for up to three minutes.
      ? const Duration(minutes: 3, seconds: 30)
      : const Duration(seconds: 90);

  /// Looks the show up when it cannot be told to every signed-in tracker
  /// yet.
  Future<void> linkTrackers() async {
    if (isTitle ||
        services.auth.accounts.length <= 1 ||
        anime.id > 0 && anime.malId > 0) {
      return;
    }
    try {
      anime = await services.catalog
          .detail(anime, adult: services.store.adultAllowed)
          .timeout(const Duration(seconds: 4));
      services.tracking.remember(anime);
    } catch (caught) {
      logCaught('player', caught);
      services.tracking.lastError = tr(
        'Unable to link this title to both trackers. Retry from Show details.',
      );
    }
  }

  /// Works out where an anime episode goes on: the furthest spot known here
  /// or on a tracker, or the start once it was watched.
  Future<void> findEpisodeSpot() async {
    final before = services.store.entry(anime);
    savedResume = math.max(savedResume, before?.resumeFor(episode) ?? 0);
    final synced = await services.tracking.resume(anime);
    savedResume = math.max(savedResume, synced.forEpisode(episode));
    if ((before?.watched.contains(episode) ?? false) ||
        episode <= services.tracking.progress(anime)) {
      savedResume = 0;
    }
  }

  /// What the opening playing is known by: the show and its episode, or the
  /// season of a series. A film has none.
  ({String show, int episode})? get openingOf {
    if (!isTitle) return (show: anime.key, episode: episode);
    final show = statsKey, season = number(request!.remote?['season']);
    final n = number(request!.remote?['episode']);
    return show == null || n <= 0 ? null : (show: '$show:$season', episode: n);
  }

  /// Where this show's or film's watch stats are kept; null for a file.
  String? get statsKey {
    if (!isTitle) return anime.key;
    final item = request!.item;
    return item == null ? null : titleStatsKey(item.kind, item.trakt);
  }

  int get watchedPercent => services.store.integer('PercentageToMarkComplete');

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

  /// What the evening has after this film or episode, or null at its end.
  Evening? get afterThis => evening?.after(
    season: number(request?.remote?['season']),
    episode: isTitle ? number(request?.remote?['episode']) : episode,
    at: eveningClock(),
  );

  /// Whether [next] is another course and not one more episode of this show.
  bool isCourse(Evening next) => next.course != evening!.course || !hasNext;

  /// An evening was asked for as a whole, so it goes on by itself.
  bool get asksBeforeNext =>
      evening == null && services.store.flag('NextEpisodePrompt');

  /// The next episode after [target], itself included, that is no filler,
  /// marking those left out as watched. Null when only filler was left.
  Future<int?> pastFiller(int target) async {
    // A bounded lookup avoids runaway requests when metadata is incomplete.
    for (var i = 0; i < 12 && target <= anime.airedEpisodes; i++) {
      if (!await services.catalog.isFiller(anime.malId, target)) break;
      await services.store.markWatched(anime, target, true);
      target++;
    }
    return anime.airedEpisodes > 0 && target > anime.airedEpisodes
        ? null
        : target;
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
    await _saveSpot(
      completed: completed,
      leaving: leaving,
      toNext: toNext,
      quiet: quiet,
    );
    if (!quiet) await watchProgress.flushHistory();
  }

  Future<void> _saveSpot({
    required bool completed,
    required bool leaving,
    required bool toNext,
    required bool quiet,
  }) async {
    if (busy || duration <= Duration.zero) return;
    final at = fall.from ?? playbackPosition;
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

  /// What friends see at this profile's window, and where this is.
  Playing atWindow({required bool playing, double speed = 1}) {
    final ready = !busy && duration > Duration.zero;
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
      playing: playing,
      speed: speed,
      position: playbackPosition.inMilliseconds / 1000,
      duration: ready ? duration.inMilliseconds / 1000 : 0,
      secret:
          !isTitle &&
          (anime.isAdult ||
              (services.tracking.mergedCached(anime)?.isPrivate ?? false)),
    );
  }

  /// Whether another copy may be tried; a download has none.
  bool get hasOtherCopy => !isTitle || (media?.copy ?? '').isNotEmpty;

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
    services.store.health(key, status);
  }

  /// Audio other copies have, found in the background once playback
  /// starts, and what they were looked up for.
  List<OtherAudio> otherAudio = const [];
  String _otherAudioFor = '';
  RequestScope _otherAudioScope = RequestScope();
  bool switchingAudio = false;

  /// Looks for audio other copies have, quietly, once the episode or title
  /// plays: other sources' languages for a film or series episode, the dub
  /// (or sub) for an anime episode. Reopening the same copy (a quality
  /// change) keeps what was found.
  Future<void> findOtherAudio() async {
    final String key;
    if (isTitle) {
      final playing = media?.language ?? '';
      if (request!.otherLanguages == null || playing.isEmpty) {
        _otherAudioScope.cancel();
        _otherAudioFor = '';
        otherAudio = const [];
        return;
      }
      key = 'title:${identityHashCode(request)}:$playing';
    } else {
      final from = source;
      if (from == null) return;
      key = 'anime:${anime.key}:$episode:${from.mode}';
    }
    if (key == _otherAudioFor) return;
    _otherAudioScope.cancel();
    final lookup = _otherAudioScope = RequestScope();
    _otherAudioFor = key;
    otherAudio = const [];
    if (!gone) redraw();
    // The copy gets the connection to itself while it starts.
    await Future<void>.delayed(_otherAudioDelay);
    if (gone || _otherAudioFor != key) return;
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
        final copy = await services.resolver.resolve(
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
      if (gone || _otherAudioFor != key) return;
      otherAudio = found;
      redraw();
    } catch (caught) {
      logCaught('player', caught);
      // Nothing else carries it, or the lookup was dropped: no choice shows.
    }
  }

  void stopLookingForAudio() => _otherAudioScope.cancel();

  /// Finds [other]'s copy, which the next open plays in place of a new
  /// search. Gives false when it is no longer [wanted].
  Future<bool> findAudioCopy(
    OtherAudio other,
    RequestScope scope, {
    required bool Function() wanted,
  }) async {
    if (isTitle) {
      final found = await request!.openLanguage!(other.language, scope);
      if (!wanted()) return false;
      pendingMedia = found;
      return true;
    }
    final found = await services.resolver.resolve(
      anime,
      episode,
      scope: scope,
      status: (_) {},
      mode: other.mode,
      firstProvider: other.provider,
      allowAudioFallback: false,
      exclude: {...failedSources, ...torrentSources},
    );
    if (!wanted()) return false;
    pendingSource = found;
    audioMode = other.mode;
    return true;
  }

  /// The name of the episode and a still of it, for as long as the viewer
  /// does not hide them.
  Json get _ofEpisode {
    if (isTitle ||
        anime.airedEpisodes == 1 ||
        services.store.flag('HideEpisodeSpoilers')) {
      return const {};
    }
    final art = anime.episodeArt
        .where((e) => episodeNumber(e) == episode)
        .firstOrNull;
    return {
      if (episodeName(art?['title'] as String? ?? '', episode) case final name
          when name.isNotEmpty)
        'episode_name': name,
      if (art?['thumbnail'] case final String still when still.isNotEmpty)
        'still': still,
    };
  }

  /// What a phone remote or a watch party is told about it.
  Json basicStatus({required bool playing, required int volume}) => {
    'has_player': true,
    if (isTitle) 'kind': 'movie',
    'anilist_id': isTitle ? 0 : anime.id,
    'loaded': !busy && duration > Duration.zero,
    'title': isTitle ? fullTitle : anime.title,
    'adult': !isTitle && anime.isAdult,
    'episode': isTitle ? request!.number : episode,
    'episodes': isTitle
        ? request!.pick == null
              ? 0
              : request!.count
        : anime.airedEpisodes,
    'position': position.inSeconds,
    'duration': duration.inSeconds,
    'playing': playing,
    'volume': volume,
    'cover': isTitle
        ? request!.cover
        : anime.coverLarge.isNotEmpty
        ? anime.coverLarge
        : anime.cover,
    'banner': isTitle ? request!.item?.fanart ?? '' : anime.banner,
    ..._ofEpisode,
    // What another device needs to open the page of it.
    if (isTitle) 'start': ?request!.remote else 'mode': audioMode,
    'spans': [
      for (final s in spans) {'type': s.type, 'start': s.start, 'end': s.end},
    ],
    'skip': active?.label,
    'can_next': canNext,
    'can_previous': canPrevious,
  };
}
