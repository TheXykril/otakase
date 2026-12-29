import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core.dart';
import 'app_log.dart';
import 'account.dart';
import 'models.dart';
import 'profiles.dart';
import '../words/words.dart';

// Settings, profiles, per-show choices and resume spots follow the account.
//
// The device stays the source: everything is saved here first and copied to
// the account in the background. For each profile and kind the device keeps
// the copy it last exchanged with the server; a field that differs from it
// changed here and goes up stamped with the time it was noticed. The server
// keeps the newer change per field, so two devices editing different
// settings never undo each other.

/// Parts of the sync a device can switch off.
enum SyncPart { profiles, settings, shows, logins }

extension SyncPartText on SyncPart {
  String get label => switch (this) {
    SyncPart.profiles => tr('Profiles and locks'),
    SyncPart.settings => tr('Settings'),
    SyncPart.shows => tr('Show choices and resume spots'),
    SyncPart.logins => tr('AniList, MAL and Trakt logins'),
  };
}

/// Settings that belong to this device only.
const deviceOnlySettings = {
  'KeepScreenOn',
  'PauseOnCall',
  'PauseOnSilentCall',
  'EpisodeAlerts',
  'NoticePopups',
  'TorrentOnMobileData',
  'NightPacking',
  'VideoDecoding',
  'Renderer',
  'SharperPicture',
  'SharperLimits',
  'SharperOffered',
  'CheckUpdates',
  'DevBuilds',
  'ContentAsked',
  'Notes',
  'Tour',
  'DownloadSpots',
  'DiscordInbox',
  'DiscordNews',
  'DiscordClub',
  'Milestone',
  'AniSkipSubmitter',
  'SkipVotes',
};

/// Caches and bookkeeping, by prefix: never synced.
const _cachePrefixes = ['ListCache.', 'PublicListCache.', 'ListSync'];

/// Per-show choices: sources that worked, the local list, scores, hidden
/// Continue watching items and remembered tracks.
const _showKeys = {
  'WorkingSources',
  'PlayedMovieSources',
  'LocalList',
  'HiddenContinue',
  'ShowTracks',
};
const _showPrefixes = [
  'LocalStatus.',
  'LocalScore.',
  'TitleScore.',
  'ListCategory.',
];

/// Which synced kind a setting key goes in, or null for none.
String? settingKind(String key) {
  if (deviceOnlySettings.contains(key) ||
      _cachePrefixes.any(key.startsWith) ||
      key == 'AdultContent' ||
      key == 'ContinueWatchingAdult') {
    return null;
  }
  if (_showKeys.contains(key) || _showPrefixes.any(key.startsWith)) {
    return 'shows';
  }
  return 'settings';
}

/// The time a changed resume spot goes up with: when it was watched, and
/// always after the copy last exchanged for it ([known]). A removed spot
/// takes [at], the time the change was noticed.
int resumeStamp(Object? value, Object? known, int at) {
  if (value is! Map) return at;
  final watched = number(value['updated']);
  if (watched <= 0) return at;
  return max(watched, number(known) + 1);
}

/// Whether [value] is what was last exchanged. An older app sends a spot back
/// without the time episodes were taken back, which is no change to send
/// again, or the two would go on for ever.
bool sameSynced(Object? sent, Object? value) {
  sent = _watchedPart(sent);
  value = _watchedPart(value);
  if (sent is Map && value is Map && !sent.containsKey('unwatched')) {
    value = {...value}..remove('unwatched');
  }
  return jsonEncode(sent) == jsonEncode(value);
}

/// A resume spot without its show's description and episode pictures. The
/// server takes 64 KB for all spots together, and one long show's pictures are
/// 7 KB. Both stay as empty fields, since an older app sends a spot that lacks
/// them back as changed.
Object? lightSpot(Object? spot) {
  if (spot case {'anime': final Map anime}) {
    return {
      ...spot,
      'anime': {...anime, 'description': '', 'streamingEpisodes': const []},
    };
  }
  return spot;
}

/// A resume spot without its show, and its other episodes in one order. Two
/// devices can know the same show a little differently, and would send that
/// back and forth.
Object? _watchedPart(Object? spot) {
  if (spot is! Map || spot['anime'] is! Map) return spot;
  final resumes = spot['resumes'];
  return {
    ...spot,
    if (resumes is Map)
      'resumes': {
        for (final key in resumes.keys.toList()..sort()) key: resumes[key],
      },
  }..remove('anime');
}

/// How many resume spots travel: the most recent shows only.
const resumeShows = 30;

/// Device switches for each part, per account.
class SyncSwitches {
  SyncSwitches(this.preferences, this.account);
  final SharedPreferences preferences;
  final String account;
  bool on(SyncPart part) =>
      preferences.getBool('account.$account.sync.${part.name}') ?? true;
  Future<void> set(SyncPart part, bool value) =>
      preferences.setBool('account.$account.sync.${part.name}', value);
  Set<String> get kinds => {
    if (on(SyncPart.profiles)) ...['profile', 'look'],
    if (on(SyncPart.settings)) 'settings',
    if (on(SyncPart.shows)) ...['shows', 'resume'],
  };
}

/// The server's answer when a document is over its size.
const _tooBig = 413;

/// What is remembered as exchanged once a document arrived: its profile and
/// kind, then all its fields and their times.
typedef _Pending = (String, String, Json, Json);

/// Keeps one account's profiles on this device in step with the server.
class AccountSync extends ChangeNotifier {
  AccountSync({
    required this.session,
    required this.profiles,
    required this.preferences,
    this.pushDelay = const Duration(seconds: 10),
    this.resumeEvery = const Duration(minutes: 1),
    DateTime Function()? now,
  }) : now = now ?? DateTime.now,
       switches = SyncSwitches(preferences, session.id);
  final AccountSession session;
  final ProfileManager profiles;
  final SharedPreferences preferences;
  final SyncSwitches switches;
  final Duration pushDelay, resumeEvery;
  final DateTime Function() now;
  Timer? _timer;
  Future<void>? _running;
  bool _again = false, _pushResume = false, closed = false;
  DateTime _resumeSent = DateTime.fromMillisecondsSinceEpoch(0);
  String? lastError;
  DateTime? lastSynced;

  String get _p => 'account.${session.id}';
  int get version => preferences.getInt('$_p.sync.version') ?? 0;

  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }

  // ---- What the device has now ------------------------------------------

  // Profiles go by the account's id for them from here on; this device can
  // have another one.
  Profile? _here(String profile) => profiles.inAccount(session.id, profile);

  Json _settings(Profile p) {
    final store = profiles.storeOf(p.id);
    if (store != null) return store.syncedValues();
    try {
      return (jsonDecode(
        preferences.getString('profile.${p.id}.settings.v1') ?? '{}',
      ) as Map).cast<String, dynamic>();
    } catch (caught) {
      logCaught('account_sync', caught);
      return {};
    }
  }

  List<WatchEntry> _history(Profile p) {
    final store = profiles.storeOf(p.id);
    if (store != null) return store.allHistory;
    try {
      return readRows(
        jsonDecode(preferences.getString('profile.${p.id}.history.v1') ?? '[]'),
        WatchEntry.fromJson,
        area: 'account_sync',
      );
    } catch (caught) {
      logCaught('account_sync', caught);
      return [];
    }
  }

  /// The fields of one kind for a profile, as they are on this device.
  Json current(String profile, String kind) {
    final p = _here(profile);
    if (p == null) return {if (kind == 'profile') '_deleted': true};
    switch (kind) {
      case 'profile':
        return {
          'name': p.name,
          'color': p.color,
          'lock': p.lockHash,
          'salt': p.lockSalt,
          'order': profiles.profiles.indexOf(p),
        };
      // Its own kind: an older app sends an unknown field of 'profile' back
      // as deleted, but skips a kind it does not know.
      case 'look':
        return {
          'mark': p.mark,
          if (p.mask.isNotEmpty) 'mask': p.mask,
          if (p.picture) 'picture': true,
          if (p.plain) 'plain': true,
        };
      case 'settings':
      case 'shows':
        return {
          for (final MapEntry(:key, :value) in _settings(p).entries)
            if (settingKind(key) == kind) key: value,
        };
      case 'resume':
        final list = _history(p)
          ..sort((a, b) => b.updated.compareTo(a.updated));
        return {
          for (final e in list.take(resumeShows))
            e.anime.key: lightSpot(e.toJson()),
        };
    }
    return {};
  }

  // ---- What was last exchanged -----------------------------------------

  Json _sent(String profile, String kind) {
    try {
      return (jsonDecode(
        preferences.getString('$_p.sent.$profile.$kind') ?? '{}',
      ) as Map).cast<String, dynamic>();
    } catch (caught) {
      logCaught('account_sync', caught);
      return {};
    }
  }

  Json _times(String profile, String kind) {
    try {
      return (jsonDecode(
        preferences.getString('$_p.times.$profile.$kind') ?? '{}',
      ) as Map).cast<String, dynamic>();
    } catch (caught) {
      logCaught('account_sync', caught);
      return {};
    }
  }

  Future<void> _remember(String profile, String kind, Json sent, Json times) =>
      Future.wait([
        preferences.setString('$_p.sent.$profile.$kind', jsonEncode(sent)),
        preferences.setString('$_p.times.$profile.$kind', jsonEncode(times)),
      ]);

  /// Fields that changed here since the last exchange.
  ///
  /// A resume spot is stamped with when it was watched, not when the change
  /// was noticed, so a spot left unsent on one device never beats a newer
  /// one from another. It still moves past the copy last exchanged, so the
  /// server takes a merge of the two.
  Map<String, (Object?, int)> _changes(String profile, String kind, int at) {
    final now_ = current(profile, kind);
    final sent = _sent(profile, kind);
    final known = kind == 'resume'
        ? _times(profile, kind)
        : const <String, dynamic>{};
    final out = <String, (Object?, int)>{};
    for (final MapEntry(:key, :value) in now_.entries) {
      if (!sent.containsKey(key) || !sameSynced(sent[key], value)) {
        out[key] = (
          value,
          kind == 'resume' ? resumeStamp(value, known[key], at) : at,
        );
      }
    }
    for (final key in sent.keys) {
      if (!now_.containsKey(key) && sent[key] != null) out[key] = (null, at);
    }
    return out;
  }

  /// Switches one part on or off for this device. Switched on again, the
  /// account is read from the start: what other devices changed meanwhile
  /// was passed over.
  Future<void> setPart(SyncPart part, bool on) async {
    await switches.set(part, on);
    if (!on) return;
    // A run in progress would write its own version over this.
    await _running;
    await preferences.setInt('$_p.sync.version', 0);
    await sync();
  }

  // ---- Running ----------------------------------------------------------

  /// Something changed on this device: send it after a short wait, so a
  /// burst of changes goes up in one call.
  void changed({bool resume = false}) {
    if (closed) return;
    if (resume) _pushResume = true;
    _timer?.cancel();
    _timer = Timer(pushDelay, () => unawaited(sync()));
  }

  /// Sends what waits now, as the app goes to the background.
  Future<void> flush() {
    _timer?.cancel();
    _pushResume = true;
    _resumeSent = DateTime.fromMillisecondsSinceEpoch(0);
    return sync();
  }

  /// Pulls changes, then pushes this device's. One run at a time.
  Future<void> sync() {
    if (closed || session.signedOut) return Future.value();
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = () async {
      try {
        do {
          _again = false;
          await _pull();
          await _push();
        } while (_again && !closed);
        lastError = null;
        lastSynced = now();
      } catch (e) {
        logCaught('accounts', e);
        lastError = errorMessage(e);
      } finally {
        _running = null;
        notifyListeners();
      }
    }();
  }

  Future<void> _pull() async {
    final kinds = switches.kinds;
    // What an older version of the app skipped is behind [version] already,
    // so a kind that is new here reads the account from the start once.
    final read = preferences.getStringList('$_p.sync.kinds') ?? const [];
    final since = kinds.every(read.contains) ? version : 0;
    final r = await session.request('GET', '/sync?since=$since');
    final docs = (r['docs'] as List? ?? []).whereType<Map>().toList();
    // Profiles first, so new ones exist before their settings arrive.
    docs.sort(
      (a, b) =>
          (a['kind'] == 'profile' ? 0 : 1) - (b['kind'] == 'profile' ? 0 : 1),
    );
    for (final raw in docs) {
      final doc = raw.cast<String, dynamic>();
      final kind = doc['kind'] as String? ?? '';
      final profile = doc['profile'] as String? ?? '';
      if (!kinds.contains(kind)) continue;
      await _apply(
        profile,
        kind,
        (doc['fields'] as Map? ?? {}).cast<String, dynamic>(),
        (doc['times'] as Map? ?? {}).cast<String, dynamic>(),
      );
    }
    await preferences.setInt('$_p.sync.version', number(r['version']));
    await preferences.setStringList('$_p.sync.kinds', kinds.toList());
  }

  /// Takes the fields from the server that are newer than this device's.
  Future<void> _apply(
    String profile,
    String kind,
    Json fields,
    Json times,
  ) async {
    final here = _here(profile);
    if (kind != 'profile' && here == null) return;
    // A profile that is not here was passed over while this device was full,
    // or by an older app that held fewer. Its times say nothing then.
    final missing =
        kind == 'profile' &&
        here == null &&
        !profiles.deletedSynced(session.id).contains(profile);
    final known = missing ? <String, dynamic>{} : _times(profile, kind);
    final sent = _sent(profile, kind);
    final local = _changes(profile, kind, now().millisecondsSinceEpoch);
    final take = <String, dynamic>{};
    for (final MapEntry(:key, :value) in fields.entries) {
      final t = number(times[key]);
      if (t <= number(known[key])) continue;
      // A change made here and not sent yet wins only when it is newer.
      // Resume spots are always merged: the newer spot wins inside the
      // merge and watched episodes from both stay.
      if (local.containsKey(key) &&
          local[key]!.$2 > t &&
          kind != 'profile' &&
          kind != 'look' &&
          kind != 'resume') {
        continue;
      }
      take[key] = value;
      known[key] = t;
      sent[key] = value;
    }
    if (take.isEmpty) return;
    switch (kind) {
      case 'profile':
        if (fields['_deleted'] == true) {
          if (here != null) await profiles.removeSynced(here.id);
          await _remember(profile, kind, sent, known);
          return;
        }
        await profiles.upsertSynced(session.id, profile, fields);
      case 'look':
        await profiles.applyLook(here!.id, take);
      case 'settings':
      case 'shows':
        await profiles.applySettings(here!.id, take);
      case 'resume':
        await profiles.applyResume(
          here!.id,
          readRows(
            take.values.toList(),
            WatchEntry.fromJson,
            area: 'account_sync',
          ),
        );
    }
    await _remember(profile, kind, sent, known);
  }

  Future<void> _push() async {
    final at = now().millisecondsSinceEpoch;
    final kinds = switches.kinds;
    final sendResume =
        _pushResume && now().difference(_resumeSent) >= resumeEvery;
    final docs = <Json>[];
    final pending = <_Pending>[];
    final ids = {
      for (final p in profiles.boundTo(session.id)) p.syncId,
      ...profiles.deletedSynced(session.id),
    };
    for (final profile in ids) {
      for (final kind in kinds) {
        if (kind == 'resume' && !sendResume) continue;
        final changes = _changes(profile, kind, at);
        if (changes.isEmpty) continue;
        final sent = _sent(profile, kind), times = _times(profile, kind);
        for (final MapEntry(:key, :value) in changes.entries) {
          sent[key] = value.$1;
          times[key] = value.$2;
        }
        docs.add({
          'profile': profile,
          'kind': kind,
          'fields': {for (final e in changes.entries) e.key: e.value.$1},
          'times': {for (final e in changes.entries) e.key: e.value.$2},
        });
        pending.add((profile, kind, sent, times));
      }
    }
    if (sendResume) {
      _pushResume = false;
      _resumeSent = now();
    } else if (_pushResume && !closed) {
      // Spots go up at most once a [resumeEvery]; the one held back now
      // follows when that time is up, not only with the next change.
      _timer?.cancel();
      _timer = Timer(
        resumeEvery - now().difference(_resumeSent),
        () => unawaited(sync()),
      );
    }
    if (docs.isEmpty) return;
    AccountFailure? refused;
    // The server takes up to 32 documents a call.
    for (var i = 0; i < docs.length; i += 32) {
      final end = min(i + 32, docs.length);
      try {
        await _send(docs.sublist(i, end), pending.sublist(i, end));
      } on AccountFailure catch (e) {
        if (e.status != _tooBig) rethrow;
        // One document that is too big has the whole call refused.
        for (var n = i; n < end; n++) {
          try {
            await _sendAlone(docs[n], pending[n]);
          } on AccountFailure catch (e) {
            if (e.status != _tooBig) rethrow;
            refused = e;
          }
        }
      }
    }
    if (refused != null) throw refused;
    await profiles.forgetDeleted(session.id);
  }

  Future<void> _send(List<Json> docs, List<_Pending> pending) async {
    final r = await session.request('POST', '/sync', body: {'docs': docs});
    final next = number(r['version']);
    if (next == version + 1 && number(r['changed']) > 0) {
      // Only our own push moved the version on: nothing new to pull.
      await preferences.setInt('$_p.sync.version', next);
    } else if (next != version) {
      _again = true;
    }
    for (final (profile, kind, sent, times) in pending) {
      await _remember(profile, kind, sent, times);
    }
  }

  /// Sends one document. Resume spots go up whole when the changed ones do
  /// not fit: heavy spots from an older app still fill the server's copy, and
  /// only newer light ones take their place.
  Future<void> _sendAlone(Json doc, _Pending pending) async {
    try {
      return await _send([doc], [pending]);
    } on AccountFailure catch (e) {
      if (e.status != _tooBig || pending.$2 != 'resume') rethrow;
    }
    final (profile, kind, sent, times) = pending;
    final fields = {...doc['fields'] as Map}, stamps = {...doc['times'] as Map};
    for (final MapEntry(:key, :value) in current(profile, kind).entries) {
      if (fields.containsKey(key)) continue;
      fields[key] = sent[key] = value;
      stamps[key] = times[key] = resumeStamp(value, times[key], 0);
    }
    await _send(
      [
        {...doc, 'fields': fields, 'times': stamps},
      ],
      [pending],
    );
  }

  /// First sign-in on a device: either this device's profiles join the
  /// account (their values win), or the account's profiles come here.
  Future<void> start({required bool upload}) async {
    if (upload) {
      for (final p in profiles.profiles.where((p) => p.account.isEmpty)) {
        await profiles.bind(p.id, session.id);
      }
    }
    // The first sync carries the resume spots as well.
    _pushResume = true;
    _resumeSent = DateTime.fromMillisecondsSinceEpoch(0);
    await sync();
  }

  @override
  void dispose() {
    closed = true;
    _timer?.cancel();
    super.dispose();
  }
}
