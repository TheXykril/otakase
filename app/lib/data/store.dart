import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../words/words.dart';
import 'app_log.dart';
import 'models.dart';

const sourceNames = [
  'anikoto',
  'megavid',
  'animex',
  'kickassanime',
  'anizone',
  'reanime',
  'nyaa',
];
// Evens out loudness while playing so dialogue stays clear next to loud
// effects and music. In order: fold surround tracks down to stereo with the
// centre (dialogue) channel forward and the LFE left out, pull back wide
// stereo music a little, trim deep bass, lift the speech band, squash loud
// peaks, then level the result over about a second. A plain loudness leveller
// lets a single bang or a loud score set the gain, which drops nearby voices
// far below the rest of the film. Uses the signal at each boundary so gain
// stays level after seeks.
const volumeLeveller =
    'lavfi=[aresample=ochl=stereo:clev=1.414:slev=0.5:lfe_mix_level=0,stereotools=slev=0.5,lowshelf=f=150:g=-8,equalizer=f=2500:t=o:w=2:g=4,acompressor=threshold=-30dB:ratio=6:attack=3:release=200:knee=6:link=maximum,dynaudnorm=f=150:g=7:p=0.95:m=8:b=1]';

/// The mpv `af` value for the viewer's NormalizeVolume setting.
String audioFilter(AppStore store) =>
    store.flag('NormalizeVolume') ? volumeLeveller : '';

/// The mpv `hwdec` value for the viewer's VideoDecoding setting. Phones decode
/// straight to the screen. TVs copy each decoded frame back first: several TV
/// chips draw directly decoded video as a grid of blocks.
String videoDecoder(
  AppStore store, {
  required bool tv,
  required bool computer,
}) => switch (store.text('VideoDecoding')) {
  'software' => 'no',
  _ when computer => computerDecoder,
  'direct' => 'mediacodec',
  'copy' => 'mediacodec-copy',
  _ => tv ? 'mediacodec-copy' : 'mediacodec',
};

/// Whatever mpv trusts on the graphics card it finds, or the processor.
const computerDecoder = 'auto-safe';

const settingDefaults = <String, dynamic>{
  // The language the app speaks, by its code; empty until one is picked.
  'Language': '',
  'AniListUsername': '',
  'MyAnimeListUsername': '',
  'SubOrDub': 'sub',
  'SubsLanguage': 'english',
  // A second language shown small over the first subtitles.
  'SecondSubtitle': 'off',
  'AudioLanguages': 'japanese,chinese,english',
  'AutoAudioFallback': true,
  'SubStyle': 'soft',
  'SubtitleFont': 'Noto Sans JP',
  'SubtitleSize': 44,
  'SubtitleColour': '#FFFFFF',
  'SubtitleBackground': '#00000000',
  'SubtitleOutline': 2,
  'SubtitlePosition': 100,
  'HideEpisodeSpoilers': false,
  'NextEpisodePrompt': false,
  // Asks at night when episodes play on and nobody touches anything.
  'AskAwake': true,
  // Leaving the app on a phone moves the video to a small window.
  'SmallWindow': true,
  // When the evening ends, in minutes past midnight.
  'Bedtime': 23 * 60 + 45,
  'SkipOp': true,
  // Openings play the first time and are skipped from then on.
  'OpeningOnce': true,
  'SkipEd': true,
  'SkipRecap': true,
  'NormalizeVolume': true,
  'SkipFiller': true,
  'SkipDelay': 0,
  'IntroDBSkipTimes': true,
  'AnimeSkipTimes': true,
  'ScoreOnCompletion': true,
  'DiscordPresence': true,
  'Quality': 'best',
  // Sharper lines for drawn pictures, and what this device keeps up with.
  'SharperPicture': 'off',
  'SharperLimits': <String, dynamic>{},
  'SharperOffered': false,
  'VideoDecoding': 'auto',
  'Renderer': 'auto',
  'ResumePlayback': true,
  'PercentageToMarkComplete': 85,
  'Provider': 'stacked',
  'ProviderOrder': sourceNames,
  'DisabledProviders': <String>[],
  'TorrentSources': true,
  'TorrentOnMobileData': false,
  // The next episodes are saved by night and thrown out once seen.
  'NightPacking': false,
  // Titles no source can play are greyed; on, browse lists leave them out.
  'HideUnplayable': false,
  // Search leaves out what is finished, until a title is typed.
  'SearchHideSeen': true,
  // Sources a network's DNS hides are looked up through public DNS.
  'DNSWorkaround': true,
  'CheckUpdates': true,
  // Updates also offer test builds of the next version (the "dev"
  // pre-release). The Discord bot's /beta switches it too.
  'DevBuilds': false,
  'KeepScreenOn': false,
  // The TV or cast device this phone controls pauses while the phone rings.
  'PauseOnCall': false,
  // Also when it rings without a sound, which takes a permission.
  'PauseOnSilentCall': false,
  'EpisodeAlerts': false,
  // Notifications from Otakase and new versions also pop up on the device.
  'NoticePopups': true,
  // Phones on the same Discord account control TVs through the bot when
  // the local network can't reach them.
  'RemoteAnywhere': true,
  'SyncAniListMAL': true,
  'DiscordShareWatching': false,
  'DiscordShareRatings': 'ask',
  // What the profile shows: anime, movies (films and series) or both.
  // Anime until the viewer picks, so an existing profile looks the same.
  'Content': 'anime',
  // Genres the profile likes; Home has a row of shows, films and series
  // from them.
  'Genres': <String>[],
  // Notes that explain a part of the app and were not seen yet, and whether
  // the tour of Home comes next.
  'Notes': <String>[],
  'Tour': false,
  'MovieLanguages': ['english', 'lithuanian'],
  'DiscordWatchWithMe': false,
};

/// Whether the saved 'HiddenContinue' value [hidden] keeps this spot off
/// Continue watching; see [AppStore.continueHidden].
bool continueHiddenIn(Object? hidden, String key, int episode, int updated) {
  if (hidden is! Map || hidden[key] is! Map) return false;
  final h = hidden[key] as Map;
  return number(h['episode']) == episode &&
      (updated <= number(h['updated']) || updated < number(h['at']));
}

/// The language picked at this device's first start.
const deviceLanguageKey = 'language';

/// The language the app spoke last. Android's notifications and widgets read
/// it while the app is closed.
const spokenLanguageKey = 'language.last';

/// The language of a profile that picked [own]. One that picked none is
/// spoken to like the first person here, or in the device's language.
AppLanguage languageFor(SharedPreferences preferences, Object? own) =>
    AppLanguage.of('$own') ??
    AppLanguage.of('${preferences.getString(deviceLanguageKey)}') ??
    AppLanguage.ofDevice;

class AppStore extends ChangeNotifier {
  AppStore(this.preferences, {this.namespace = ''}) {
    try {
      _values.addAll(
        (jsonDecode(
          preferences.getString('${namespace}settings.v1') ?? '{}',
        ) as Map).cast<String, dynamic>(),
      );
    } catch (caught) {
      logCaught('store', caught);
      /* A damaged preference falls back to defaults. */
    }
    _values.remove('AdultContent');
    _values.remove('ContinueWatchingAdult');
    // Own-mpv playback and an automatic fallback switch nothing read.
    _values.remove('ExternalMpv');
    _values.remove('MpvPath');
    _values.remove('AutoFallback');
    // 'ask' opened a track menu at every episode start; it is gone.
    if (_values['SubStyle'] == 'ask') _values['SubStyle'] = 'soft';
    // List caches used to ride in the settings blob, so every refresh
    // rewrote all settings and rebuilt the app. They have their own keys.
    final caches = _values.keys.where(isCacheKey).toList();
    if (caches.isNotEmpty) {
      for (final key in caches) {
        unawaited(setCache(key, _values.remove(key)));
      }
      unawaited(
        preferences.setString('${namespace}settings.v1', jsonEncode(_values)),
      );
    }
    try {
      for (final entry in readRows(
        jsonDecode(preferences.getString('${namespace}history.v1') ?? '[]'),
        WatchEntry.fromJson,
        area: 'store',
      )) {
        _history[entry.anime.key] = entry;
      }
    } catch (caught) {
      logCaught('store', caught);
      /* Keep settings usable when old history is invalid. */
    }
  }
  final SharedPreferences preferences;
  final String namespace;
  final Json _values = {};
  final Map<String, WatchEntry> _history = {};

  /// The first entry with each AniList number, and with each MyAnimeList
  /// number below zero, and where it stands. Made again when asked for after
  /// a change: a Home asks for every show on a list of hundreds.
  Map<int, (int, WatchEntry)>? _numbers;
  final Map<String, String> providerHealth = {};

  /// Ticks when a source's health changes, for the pages that show it; the
  /// rest of the app does not rebuild for it.
  final ValueNotifier<int> healthChanged = ValueNotifier(0);

  /// Saved lists kept to show something before the network answers.
  static bool isCacheKey(String key) =>
      key.startsWith('ListCache.') || key.startsWith('PublicListCache.');

  /// A cached list, stored apart from settings.
  dynamic cache(String key) {
    final raw = preferences.getString('${namespace}cache.$key');
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (caught) {
      logCaught('store', caught);
      return null;
    }
  }

  /// Stores a cached list without touching settings or notifying the app;
  /// whoever shows it already holds the fresh copy.
  Future<void> setCache(String key, dynamic value) async {
    if (value == null) {
      await preferences.remove('${namespace}cache.$key');
    } else {
      await setCacheText(key, jsonEncode(value));
    }
  }

  /// Stores a cached list that is JSON already.
  Future<void> setCacheText(String key, String text) =>
      preferences.setString('${namespace}cache.$key', text);

  /// How long a playing episode's spot waits in memory before it is written.
  /// Pause, leaving the player and the episode ending write it at once.
  static const historyWriteDelay = Duration(seconds: 30);

  /// Ticks when the playing episode's spot moves. Only what shows that spot
  /// live listens here; the rest of the app hears once playback pauses or
  /// stops, so pages under the player don't rebuild while it plays.
  final ValueNotifier<int> historyProgress = ValueNotifier(0);
  Timer? _historyWrite;
  bool _unannounced = false, _settingsWait = false;
  bool _disposed = false;
  dynamic value(String key) => _values[key] ?? settingDefaults[key];

  /// Whether this profile picked a value itself instead of the default.
  bool isSet(String key) => _values.containsKey(key);
  bool _adultAllowed = false;
  bool get adultAllowed => _adultAllowed;
  void setAdultAllowed(bool allowed) {
    if (_adultAllowed == allowed) return;
    _adultAllowed = allowed;
    notifyListeners();
  }

  bool flag(String key) =>
      key == 'AdultContent' ? _adultAllowed : value(key) == true;
  String text(String key) => value(key)?.toString() ?? '';
  int integer(String key) => number(value(key));
  List<String> strings(String key) =>
      (value(key) as List? ?? []).whereType<String>().toList();
  String? preferredSource(Anime anime) {
    final choices = value('WorkingSources');
    return choices is Map ? choices[anime.key] as String? : null;
  }

  Future<void> rememberSource(Anime anime, String source) async {
    if (preferredSource(anime) == source) return;
    final choices = Map<String, dynamic>.from(
      value('WorkingSources') as Map? ?? {},
    );
    choices[anime.key] = source;
    await set('WorkingSources', choices);
  }

  bool visible(Anime a) => flag('AdultContent') || !a.isAdult;
  List<WatchEntry> get history =>
      _history.values.where((h) => visible(h.anime)).toList()
        ..sort((a, b) => b.updated.compareTo(a.updated));
  List<WatchEntry> get continuing => history
      .where(
        (h) =>
            !h.watched.contains(h.episode) &&
            !continueHidden(h.anime.key, h.episode, h.updated),
      )
      .toList();

  /// Whether the viewer took this off Continue watching. It comes back once
  /// another episode plays or the spot moves on.
  ///
  /// Another device holds its own copy of the same spot, often saved a
  /// little later (its own play, or a list refresh), so anything on that
  /// episode from before the moment it was taken off stays hidden too.
  bool continueHidden(String key, int episode, int updated) =>
      continueHiddenIn(value('HiddenContinue'), key, episode, updated);

  /// Takes a show, film or series off Continue watching until it moves on.
  Future<void> hideContinue(String key, int episode, int updated) {
    final hidden = Map<String, dynamic>.from(
      value('HiddenContinue') as Map? ?? {},
    );
    hidden.remove(key);
    hidden[key] = {
      'episode': episode,
      'updated': updated,
      'at': DateTime.now().millisecondsSinceEpoch,
    };
    // Only the latest few matter; old ones have moved on long ago.
    while (hidden.length > 200) {
      hidden.remove(hidden.keys.first);
    }
    return set('HiddenContinue', hidden);
  }

  /// Shows a profile without AniList or MAL put on its own list, newest
  /// first, as status plus the show itself so Home can draw them.
  Future<void> setLocalStatus(Anime anime, String status) {
    final list = Map<String, dynamic>.from(value('LocalList') as Map? ?? {});
    list.remove(anime.key);
    list[anime.key] = {'status': status, 'anime': anime.toJson()};
    while (list.length > 500) {
      list.remove(list.keys.first);
    }
    return Future.wait([
      set('LocalList', list),
      set('LocalStatus.${anime.key}', status),
    ]);
  }

  List<Anime> localList(String status) {
    final list = value('LocalList');
    if (list is! Map) return const [];
    final shows = <Anime>[];
    for (final v in list.values.toList().reversed) {
      if (v is! Map || v['status'] != status || v['anime'] is! Map) continue;
      try {
        shows.add(Anime.fromJson((v['anime'] as Map).cast<String, dynamic>()));
      } catch (caught) {
        logCaught('store', caught);
        /* A damaged entry is skipped. */
      }
    }
    return shows;
  }

  WatchEntry? entry(Anime anime) {
    if (_history[anime.key] case final known?) return known;
    final numbers = _numbers ??= () {
      final found = <int, (int, WatchEntry)>{};
      for (final (i, h) in _history.values.indexed) {
        if (h.anime.id > 0) found.putIfAbsent(h.anime.id, () => (i, h));
        if (h.anime.malId > 0) found.putIfAbsent(-h.anime.malId, () => (i, h));
      }
      return found;
    }();
    final here = anime.id > 0 ? numbers[anime.id] : null;
    final there = anime.malId > 0 ? numbers[-anime.malId] : null;
    if (here == null || there == null) return (here ?? there)?.$2;
    return (here.$1 <= there.$1 ? here : there).$2;
  }

  Future<void> setWatchedProgress(Anime anime, int progress) async {
    final old = entry(anime);
    final now = DateTime.now().millisecondsSinceEpoch;
    _history.remove(old?.anime.key);
    _numbers = null;
    _history[anime.key] = WatchEntry(
      anime: anime,
      episode: progress + 1,
      position: 0,
      watched: List.generate(progress, (i) => i + 1),
      updated: now,
      unwatched: old?.watched.any((e) => e > progress) ?? false
          ? (from: progress + 1, at: now)
          : old?.unwatched,
    );
    notifyListeners();
    await _persist();
  }

  /// Takes a show back to [episode] at [position]. The [unwatched] episodes
  /// no longer count, on this profile's other devices either.
  Future<void> goBack(
    Anime anime,
    int episode, {
    required int position,
    required int duration,
    required Set<int> unwatched,
  }) async {
    final old = entry(anime);
    final now = DateTime.now().millisecondsSinceEpoch;
    _history.remove(old?.anime.key);
    _numbers = null;
    _history[old?.anime.key ?? anime.key] = WatchEntry(
      anime: old?.anime ?? anime,
      episode: episode,
      position: position,
      duration: duration,
      watched: [
        for (final e in old?.watched ?? const <int>[])
          if (!unwatched.contains(e)) e,
      ],
      resumes: {
        for (final MapEntry(:key, :value) in (old?.resumes ?? const {}).entries)
          if ((int.tryParse(key) ?? 0) < episode) key: value,
        if (position > 0) '$episode': position,
      },
      updated: now,
      unwatched: unwatched.isEmpty
          ? old?.unwatched
          : (from: unwatched.reduce(min), at: now),
    );
    notifyListeners();
    await _persist();
  }

  /// The saved settings as they are, for the account sync.
  Json syncedValues() => Map.of(_values);

  /// Every show in this profile's history, hidden ones too.
  List<WatchEntry> get allHistory => _history.values.toList();

  /// Settings from the account: null removes a setting.
  Future<void> applyRemote(Json values) async {
    if (values.isEmpty) return;
    for (final MapEntry(:key, :value) in values.entries) {
      if (value == null) {
        _values.remove(key);
      } else {
        _values[key] = value;
      }
    }
    notifyListeners();
    await preferences.setString('${namespace}settings.v1', jsonEncode(_values));
  }

  /// Resume spots from another device: a show's newer spot wins, episodes
  /// watched anywhere stay watched.
  Future<void> applyResume(List<WatchEntry> entries) async {
    var changed = false;
    for (final e in entries) {
      final old = entry(e.anime);
      final merged = incomingResume(old, e);
      if (merged == null) continue;
      _history.remove(old?.anime.key);
      _numbers = null;
      _history[merged.anime.key] = merged;
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    await _persist();
  }

  /// Changes a setting. A [quiet] change, made over and over while
  /// something plays, waits in memory like a quiet [progress].
  Future<void> set(String key, dynamic val, {bool quiet = false}) async {
    _values[key] = val;
    if (quiet) {
      _settingsWait = true;
      _writeLater();
      return;
    }
    notifyListeners();
    // Android reads this one before Flutter starts, outside any profile.
    if (key == 'Renderer') await preferences.setString('Renderer', '$val');
    await _writeSettings();
  }

  Future<void> _writeSettings() {
    _settingsWait = false;
    return preferences.setString(
      '${namespace}settings.v1',
      jsonEncode(_values),
    );
  }

  void health(String name, String status) {
    if (providerHealth[name] == status) return;
    providerHealth[name] = status;
    healthChanged.value++;
  }

  /// Saves where an episode is. A quiet save, made while it plays, keeps
  /// the spot in memory, ticks [historyProgress] and writes it within
  /// [historyWriteDelay]; [flushHistory] writes and announces it sooner.
  Future<void> progress(
    Anime anime,
    int episode,
    int position,
    int duration, {
    bool completed = false,
    bool quiet = false,
  }) async {
    final old = entry(anime);
    _history.remove(old?.anime.key);
    _numbers = null;
    final watched = {...old?.watched ?? <int>[]};
    // Finishing an episode counts the ones before it too, as the trackers
    // do: they keep one number per show.
    if (completed) {
      watched.addAll([for (var i = 1; i <= episode; i++) i]);
    }
    final resumes = {...?old?.resumes};
    if (old != null && old.position > 0 && !old.watched.contains(old.episode)) {
      resumes.putIfAbsent('${old.episode}', () => old.position);
    }
    if (watched.contains(episode)) {
      resumes.remove('$episode');
    } else {
      resumes['$episode'] = position;
    }
    _history[anime.key] = WatchEntry(
      anime: anime,
      episode: episode,
      position: completed ? 0 : position,
      duration: duration,
      watched: watched.toList()..sort(),
      resumes: resumes,
      updated: DateTime.now().millisecondsSinceEpoch,
      unwatched: old?.unwatched,
    );
    if (quiet) {
      historyProgress.value++;
      _writeLater();
      return;
    }
    notifyListeners();
    await _persist();
  }

  void _writeLater() {
    _unannounced = true;
    _historyWrite ??= Timer(historyWriteDelay, _persist);
  }

  /// Writes and announces spots saved quietly during playback.
  Future<void> flushHistory() async {
    if (_disposed) return;
    if (_unannounced) notifyListeners();
    if (_historyWrite != null) await _persist();
  }

  @override
  void notifyListeners() {
    _unannounced = false;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_historyWrite != null) unawaited(_persist());
    historyProgress.dispose();
    healthChanged.dispose();
    super.dispose();
  }

  Future<void> markWatched(Anime anime, int episode, bool watched) async {
    final old = entry(anime);
    final list = {...old?.watched ?? <int>[]};
    if (watched) {
      list.add(episode);
    } else {
      list.remove(episode);
    }
    _history.remove(old?.anime.key);
    _numbers = null;
    _history[anime.key] = WatchEntry(
      anime: anime,
      episode: old?.episode ?? episode,
      position: old?.position ?? 0,
      duration: old?.duration ?? 0,
      watched: list.toList()..sort(),
      resumes: old?.resumes ?? const {},
      updated: DateTime.now().millisecondsSinceEpoch,
      unwatched: old?.unwatched,
    );
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() {
    _historyWrite?.cancel();
    _historyWrite = null;
    return Future.wait([
      if (_settingsWait) _writeSettings(),
      preferences.setString(
        '${namespace}history.v1',
        jsonEncode(_history.values.map((e) => e.toJson()).toList()),
      ),
    ]);
  }
}

/// What a show's entry becomes when [incoming] arrives from another device,
/// or null when nothing changes. The newer spot wins; episodes watched on
/// either device stay watched even when this device's spot is the newer one.
WatchEntry? incomingResume(WatchEntry? old, WatchEntry incoming) {
  if (old == null || old.updated < incoming.updated) {
    return mergeResume(old, incoming);
  }
  final back = _laterBack(old, incoming);
  final watched = {
    ..._takenBack(old, back).watched,
    ..._takenBack(incoming, back).watched,
  };
  final resumes = _openSpots({
    ..._takenBack(incoming, back).resumes,
    ...old.resumes,
  }, watched);
  if (watched.length == old.watched.length &&
      back == old.unwatched &&
      resumes.keys.every(old.resumes.containsKey)) {
    return null;
  }
  return WatchEntry(
    anime: old.anime,
    episode: old.episode,
    position: old.position,
    duration: old.duration,
    watched: watched.toList()..sort(),
    resumes: resumes,
    updated: old.updated,
    unwatched: back,
  );
}

/// [spots] without those of episodes watched to the end.
Map<String, int> _openSpots(Map<String, int> spots, Set<int> watched) => {
  for (final MapEntry(:key, :value) in spots.entries)
    if (!watched.contains(int.tryParse(key))) key: value,
};

/// The later of the times either device took episodes back.
Unwatched? _laterBack(WatchEntry? a, WatchEntry b) {
  final one = a?.unwatched, two = b.unwatched;
  if (one == null || two == null) return one ?? two;
  return one.at >= two.at ? one : two;
}

/// [e] without the episodes taken back in [back], when it is a copy from
/// before that.
WatchEntry _takenBack(WatchEntry e, Unwatched? back) {
  if (back == null ||
      e.updated > back.at ||
      (e.unwatched?.at ?? 0) >= back.at) {
    return e;
  }
  return WatchEntry(
    anime: e.anime,
    episode: e.episode,
    position: e.position,
    duration: e.duration,
    watched: [
      for (final n in e.watched)
        if (n < back.from) n,
    ],
    resumes: {
      for (final MapEntry(:key, :value) in e.resumes.entries)
        if ((int.tryParse(key) ?? 0) < back.from) key: value,
    },
    updated: e.updated,
    unwatched: e.unwatched,
  );
}

/// [newer] with the description and episode pictures [old] has, as spots
/// travel without them.
Anime _keepDetails(Anime? old, Anime newer) {
  if (old == null) return newer;
  final art = newer.episodeArt.isEmpty && old.episodeArt.isNotEmpty;
  final text = newer.description.isEmpty && old.description.isNotEmpty;
  if (!art && !text) return newer;
  return Anime.fromJson({
    ...newer.toJson(),
    if (art) 'streamingEpisodes': old.episodeArt,
    if (text) 'description': old.description,
  });
}

/// A newer resume spot from another device, keeping what this device knew:
/// watched episodes from both and spots of other episodes seen here.
WatchEntry mergeResume(WatchEntry? old, WatchEntry newer) {
  final back = _laterBack(old, newer);
  final here = old == null ? null : _takenBack(old, back);
  final there = _takenBack(newer, back);
  final watched = {...?here?.watched, ...there.watched};
  return WatchEntry(
    anime: _keepDetails(old?.anime, newer.anime),
    episode: newer.episode,
    position: newer.position,
    duration: newer.duration,
    watched: watched.toList()..sort(),
    resumes: _openSpots({...?here?.resumes, ...there.resumes}, watched),
    updated: newer.updated,
    unwatched: back,
  );
}
