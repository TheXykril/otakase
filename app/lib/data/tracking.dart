import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core.dart';
import 'app_log.dart';
import 'auth.dart';
import 'catalog.dart';
import 'models.dart';
import 'synced_resume.dart';
import 'tracker_merge.dart';
import 'store.dart';
import '../words/words.dart';

export 'tracker_merge.dart';

Map<String, String> get anilistStatuses => {
  'ALL': tr('All titles'),
  'CURRENT': tr('Watching'),
  'PLANNING': tr('Planning'),
  'COMPLETED': tr('Completed'),
  'PAUSED': tr('Paused'),
  'DROPPED': tr('Dropped'),
  'REPEATING': tr('Rewatching'),
};
Map<String, String> get malStatuses => {
  'ALL': tr('All titles'),
  'watching': tr('Watching'),
  'plan_to_watch': tr('Planning'),
  'completed': tr('Completed'),
  'on_hold': tr('On hold'),
  'dropped': tr('Dropped'),
};
String malStatus(String status) =>
    const {
      'CURRENT': 'watching',
      'PLANNING': 'plan_to_watch',
      'COMPLETED': 'completed',
      'PAUSED': 'on_hold',
      'DROPPED': 'dropped',
      'REPEATING': 'watching',
    }[status] ??
    status;

class CombinedAccountPage {
  const CombinedAccountPage(
    this.entries, {
    this.notLoaded = const [],
    this.anilist = const [],
    this.mal = const [],
  });
  final List<ListEntry> entries;
  final List<String> notLoaded;
  final List<ListEntry> anilist, mal;
}

class TrackingService extends ChangeNotifier {
  void Function()? onProgressWritten;
  TrackingService(this.auth, {DateTime Function()? now, this.store})
    : now = now ?? DateTime.now {
    auth.addListener(_scheduleCompletions);
    _scheduleCompletions();
  }
  final DateTime Function() now;
  final AppStore? store;
  final AuthService auth;
  String? lastError;
  bool closed = false;
  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }

  @override
  void dispose() {
    closed = true;
    _completionRetry?.cancel();
    auth.removeListener(_scheduleCompletions);
    super.dispose();
  }

  // Status is scoped to the tracker account and to each title. A successful
  // update for another title must not hide an earlier failure.
  final Map<String, int> _sending = {};
  final Map<String, Set<String>> _failed = {};
  final Map<String, DateTime> _lastSent = {};
  String _statusKey(String service) => '$service:${_identity(service)}';
  bool get sendingProgress => auth.accounts.keys.any(
    (service) => (_sending[_statusKey(service)] ?? 0) > 0,
  );
  DateTime? lastSentTo(String service) => _lastSent[_statusKey(service)];
  bool updateFailed(String service) =>
      _failed[_statusKey(service)]?.isNotEmpty ?? false;
  bool needsAttention(String service) =>
      updateFailed(service) || hasPendingCompletion(service);
  bool hasPendingCompletion(String service) => _pending.values.any(
    (job) =>
        job is Map &&
        job['service'] == service &&
        _current(job.cast<String, dynamic>()),
  );

  String progressStatus(String service) {
    final key = _statusKey(service);
    if ((_sending[key] ?? 0) > 0) {
      return tr('Sending update to {service}…', {'service': service});
    }
    if (updateFailed(service)) {
      return tr('Update needs attention · check connection or sign-in');
    }
    if (hasPendingCompletion(service)) {
      return tr(
        'Progress saved on this device · waiting to sync with {service}',
        {'service': service},
      );
    }
    final sent = _lastSent[key];
    if (sent == null) return tr('Connected · no updates sent this session');
    final minutes = now().difference(sent).inMinutes;
    final ago = minutes < 1
        ? tr('just now')
        : minutes < 60
        ? tr('{minutes} min ago', {'minutes': minutes})
        : tr('{hours} h ago', {'hours': minutes ~/ 60});
    return tr('Last update sent to {service} · {ago}', {
      'service': service,
      'ago': ago,
    });
  }

  int revision = 0;
  final Map<String, Future<void>> _writes = {};
  final Map<String, Anime> _shows = {};
  final Map<String, ListEntry?> _entries = {};
  String _entryKey(String service, Anime anime) =>
      service == 'MAL' ? 'MAL:mal:${anime.malId}' : 'AniList:${anime.key}';
  ListEntry? cached(String service, Anime anime) =>
      _entries[_entryKey(service, anime)];

  /// Every show on the lists of the signed-in trackers, as last loaded or
  /// changed here.
  Iterable<ListEntry> get listed => [
    for (final MapEntry(:key, :value) in _entries.entries)
      if (value != null && auth.signedIn(key.split(':').first)) value,
  ];

  Future<CombinedAccountPage> combinedList({required bool adult}) async {
    final pages = <String, AccountPage>{};
    await Future.wait(
      ['AniList', 'MAL'].map((service) async {
        try {
          pages[service] = await list(
            service,
            adult: adult,
            filterAdult: false,
          );
        } catch (caught) {
          logCaught('tracking', caught);
          // Each tracker can still supply the list when the other is down.
        }
      }),
    );
    return CombinedAccountPage(
      mergeTrackerLists(
        pages['AniList']?.entries ?? [],
        pages['MAL']?.entries ?? [],
      ).where((e) => adult || !e.anime.isAdult).toList(),
      anilist: pages['AniList']?.entries ?? [],
      mal: pages['MAL']?.entries ?? [],
      notLoaded: [
        for (final service in ['AniList', 'MAL'])
          if (!pages.containsKey(service) || pages[service]!.fromCache) service,
      ],
    );
  }

  Future<AccountPage> list(
    String service, {
    required bool adult,
    bool filterAdult = true,
  }) async {
    try {
      return await _list(service, adult: adult, filterAdult: filterAdult);
    } catch (caught) {
      logCaught('tracking', caught);
      final cached = cachedList(
        service,
        adult: adult,
        filterAdult: filterAdult,
      );
      if (cached != null) return cached;
      rethrow;
    }
  }

  String _identity(String service) =>
      '${auth.account(service)?.userId}:${auth.account(service)?.username}';
  AccountPage? cachedList(
    String service, {
    required bool adult,
    bool filterAdult = true,
  }) {
    final data = store?.cache('ListCache.$service');
    if (!auth.signedIn(service) ||
        data is! Map ||
        data['identity'] != _identity(service)) {
      return null;
    }
    try {
      final rows = [
        for (final e in readRows(
          data['entries'],
          ListEntry.fromJson,
          area: 'tracking',
        ))
          if (!filterAdult || adult || !e.anime.isAdult) e,
      ];
      for (final e in rows) {
        _entries[_entryKey(service, e.anime)] = e;
      }
      return AccountPage(rows, fromCache: true);
    } catch (caught) {
      logCaught('tracking', caught);
      return null;
    }
  }

  Future<AccountPage> _list(
    String service, {
    required bool adult,
    required bool filterAdult,
  }) async {
    final owner = _identity(service);
    if (!auth.signedIn(service) || closed) {
      throw LoginFailure(tr('Account signed out.'));
    }
    final rows = <String, ListEntry>{};
    if (service == 'AniList') {
      final account = auth.account(service)!;
      final d = await auth.graph(
        '''query(\$id:Int){MediaListCollection(userId:\$id,type:ANIME){lists{entries{status progress notes updatedAt private repeat startedAt{year month day} completedAt{year month day} score(format:POINT_100) media{$mediaFields}}}}}''',
        {'id': account.userId},
      );
      for (final group
          in (d['MediaListCollection'] as Map?)?['lists'] as List? ?? []) {
        for (final entry in readRows(
          (group as Map?)?['entries'],
          (e) => ListEntry(
            Anime.fromJson((e['media'] as Map).cast<String, dynamic>()),
            e['status'] as String,
            number(e['progress']),
            notes: e['notes'] as String? ?? '',
            score: (e['score'] as num? ?? 0).toDouble(),
            updatedAt: number(e['updatedAt']) > 0
                ? DateTime.fromMillisecondsSinceEpoch(
                    number(e['updatedAt']) * 1000,
                    isUtc: true,
                  )
                : null,
            isPrivate: e['private'] == true,
            repeat: number(e['repeat']),
            startedAt: FuzzyDate.fromJson(e['startedAt']),
            completedAt: FuzzyDate.fromJson(e['completedAt']),
          ),
          area: 'tracking',
        )) {
          final a = entry.anime;
          if (filterAdult && !adult && a.isAdult) continue;
          rows[a.key] = entry;
        }
      }
    } else {
      for (var offset = 0; ; offset += 100) {
        final d = await auth.mal('GET', '/users/@me/animelist', {
          'limit': '100',
          'offset': '$offset',
          'sort': 'list_updated_at',
          'nsfw': '$adult',
          'fields': 'list_status{comments,score,is_rewatching,updated_at,num_times_rewatched,start_date,finish_date},num_episodes,media_type,mean,average_episode_duration,start_season,nsfw,rating,alternative_titles,synopsis,status,genres',
        });
        for (final entry in readRows(d['data'], (e) {
          final s = (e['list_status'] as Map?) ?? {};
          return ListEntry(
            Anime.fromMal((e['node'] as Map).cast<String, dynamic>()),
            s['status'] as String? ?? 'watching',
            number(s['num_episodes_watched']),
            notes: s['comments'] as String? ?? '',
            score: number(s['score']) * 10.0,
            isRepeating: s['is_rewatching'] == true,
            updatedAt: DateTime.tryParse(s['updated_at'] as String? ?? ''),
            repeat: number(s['num_times_rewatched']),
            startedAt: FuzzyDate.parse(s['start_date'] as String?),
            completedAt: FuzzyDate.parse(s['finish_date'] as String?),
          );
        }, area: 'tracking')) {
          final a = entry.anime;
          if (filterAdult && !adult && a.isAdult) continue;
          rows[a.key] = entry;
        }
        if ((d['paging'] as Map?)?['next'] == null) break;
      }
    }
    if (closed || owner != _identity(service)) {
      throw LoginFailure(tr('Account changed.'));
    }
    for (final e in rows.values) {
      _entries[_entryKey(service, e.anime)] = e;
    }
    unawaited(_catchUp(service, rows.values));
    final page = AccountPage(rows.values.toList());
    if (store case final store?) {
      await store.setCacheText(
        'ListCache.$service',
        await _listText(owner, page.entries),
      );
    }
    return page;
  }

  /// A list as it is kept on the device; a long one is written out off the
  /// thread that draws the app.
  static Future<String> _listText(String owner, List<ListEntry> rows) async {
    String text() => jsonEncode({
      'identity': owner,
      'entries': [for (final e in rows) e.toJson()],
    });
    return rows.length < 50 ? text() : await Isolate.run(text);
  }

  Future<ListEntry?> entry(String service, Anime anime) async {
    ListEntry? result;
    if (service == 'AniList' && anime.id > 0) {
      final d = await auth.graph(
        '''query(\$id:Int){Media(id:\$id,type:ANIME){mediaListEntry{status progress notes updatedAt private repeat startedAt{year month day} completedAt{year month day} score(format:POINT_100)}}}''',
        {'id': anime.id},
      );
      final e = (d['Media'] as Map?)?['mediaListEntry'] as Map?;
      if (e != null) {
        result = ListEntry(
          anime,
          e['status'] as String,
          number(e['progress']),
          notes: e['notes'] as String? ?? '',
          score: (e['score'] as num? ?? 0).toDouble(),
          updatedAt: number(e['updatedAt']) > 0
              ? DateTime.fromMillisecondsSinceEpoch(
                  number(e['updatedAt']) * 1000,
                  isUtc: true,
                )
              : null,
          isPrivate: e['private'] == true,
          repeat: number(e['repeat']),
          startedAt: FuzzyDate.fromJson(e['startedAt']),
          completedAt: FuzzyDate.fromJson(e['completedAt']),
        );
      }
    } else if (service == 'MAL' && anime.malId > 0) {
      final d = await auth.mal('GET', '/anime/${anime.malId}', {
        'fields': 'my_list_status{comments,score,is_rewatching,updated_at,num_times_rewatched,start_date,finish_date}',
      });
      final e = d['my_list_status'] as Map?;
      if (e != null) {
        result = ListEntry(
          anime,
          e['status'] as String? ?? 'watching',
          number(e['num_episodes_watched']),
          notes: e['comments'] as String? ?? '',
          score: number(e['score']) * 10.0,
          isRepeating: e['is_rewatching'] == true,
          updatedAt: DateTime.tryParse(e['updated_at'] as String? ?? ''),
          repeat: number(e['num_times_rewatched']),
          startedAt: FuzzyDate.parse(e['start_date'] as String?),
          completedAt: FuzzyDate.parse(e['finish_date'] as String?),
        );
      }
    }
    _entries[_entryKey(service, anime)] = result;
    return result;
  }

  Iterable<String> services(Anime anime) => auth.accounts.keys
      .where((s) => s == 'AniList' ? anime.id > 0 : anime.malId > 0)
      .toList();
  Future<void> _each(Anime anime, Future<void> Function(String) action) async {
    if (!auth.hasAccounts) return;
    final statusKeys = {
      for (final service in auth.accounts.keys) service: _statusKey(service),
    };
    final supported = services(anime).toList();
    final failures = auth.accounts.keys
        .where((s) => !supported.contains(s))
        .toList();
    for (final service in failures) {
      _failed.putIfAbsent(statusKeys[service]!, () => {}).add(anime.key);
    }
    await Future.wait(
      services(anime).map((service) async {
        try {
          await action(service);
        } catch (caught) {
          logCaught('tracking', caught);
          _failed.putIfAbsent(statusKeys[service]!, () => {}).add(anime.key);
          failures.add(service);
        }
      }),
    );
    revision++;
    lastError = failures.isEmpty
        ? null
        : tr('{service} sync failed. Check Accounts and retry.', {
            'service': failures.join(tr(' and ')),
          });
    notifyListeners();
    if (lastError != null) throw LoginFailure(lastError!);
  }

  Future<void> _serial(Anime anime, Future<void> Function() action) {
    final previous = _writes[anime.key] ?? Future.value();
    final next = previous.catchError((Object _) {}).then((_) => action());
    _writes[anime.key] = next;
    return next;
  }

  Future<void> _save(
    String service,
    Anime anime, {
    String? status,
    int? progress,
    double? score,
    String? notes,
    int? repeat,
    FuzzyDate? startedAt,
    FuzzyDate? completedAt,
    bool omitRewatching = false,
  }) async {
    final key = _statusKey(service);
    _sending[key] = (_sending[key] ?? 0) + 1;
    notifyListeners();
    try {
      await _saveEntry(
        service,
        anime,
        status: status,
        progress: progress,
        score: score,
        notes: notes,
        repeat: repeat,
        startedAt: startedAt,
        completedAt: completedAt,
        omitRewatching: omitRewatching,
      );
      _lastSent[key] = now();
      _failed[key]?.remove(anime.key);
    } catch (caught) {
      logCaught('tracking', caught);
      _failed.putIfAbsent(key, () => {}).add(anime.key);
      rethrow;
    } finally {
      _sending[key] = (_sending[key] ?? 1) - 1;
      notifyListeners();
    }
  }

  Future<void> _saveEntry(
    String service,
    Anime anime, {
    String? status,
    int? progress,
    double? score,
    String? notes,
    int? repeat,
    FuzzyDate? startedAt,
    FuzzyDate? completedAt,
    bool omitRewatching = false,
  }) async {
    if (service == 'AniList') {
      await auth.graph(
        '''mutation(\$id:Int,\$status:MediaListStatus,\$progress:Int,\$score:Int,\$notes:String,\$repeat:Int,\$started:FuzzyDateInput,\$completed:FuzzyDateInput){SaveMediaListEntry(mediaId:\$id,status:\$status,progress:\$progress,scoreRaw:\$score,notes:\$notes,repeat:\$repeat,startedAt:\$started,completedAt:\$completed){id}}''',
        {
          'id': anime.id,
          'status': ?status,
          'progress': ?progress,
          if (score != null) 'score': score.round(),
          'notes': ?notes,
          'repeat': ?repeat,
          if (startedAt != null) 'started': startedAt.toJson(),
          if (completedAt != null) 'completed': completedAt.toJson(),
        },
      );
    } else {
      await auth.mal('PATCH', '/anime/${anime.malId}/my_list_status', {
        if (status != null) 'status': malStatus(status),
        if (!omitRewatching && status == 'REPEATING') 'is_rewatching': 'true',
        if (!omitRewatching && status != null && status != 'REPEATING')
          'is_rewatching': 'false',
        if (progress != null) 'num_watched_episodes': '$progress',
        if (score != null) 'score': '${(score / 10).round().clamp(0, 10)}',
        'comments': ?notes,
        if (repeat != null) 'num_times_rewatched': '$repeat',
        if (startedAt != null) 'start_date': startedAt.mal,
        if (completedAt != null) 'finish_date': completedAt.mal,
      });
    }
    final previous = cached(service, anime);
    _entries[_entryKey(service, anime)] = ListEntry(
      anime,
      status == null
          ? previous?.status ?? (service == 'MAL' ? 'watching' : 'CURRENT')
          : service == 'MAL'
          ? malStatus(status)
          : status,
      progress ?? previous?.progress ?? 0,
      notes: notes ?? previous?.notes ?? '',
      score: score ?? previous?.score ?? 0,
      updatedAt: now(),
      isPrivate: previous?.isPrivate ?? false,
      repeat: repeat ?? previous?.repeat ?? 0,
      startedAt: startedAt ?? previous?.startedAt ?? const FuzzyDate(),
      completedAt: completedAt ?? previous?.completedAt ?? const FuzzyDate(),
      isRepeating: status == null
          ? previous?.isRepeating ?? false
          : status == 'REPEATING',
    );
  }

  Future<bool> saveReconciled(
    String service,
    ListEntry desired, {
    SyncWritePart part = SyncWritePart.state,
  }) async {
    var written = false;
    await _serial(desired.anime, () async {
      final current = cached(service, desired.anime);
      if (part == SyncWritePart.repeat) {
        if (current == null ||
            normalizeTrackerEntry(current).status != desired.status ||
            current.progress != desired.progress ||
            current.score != desired.score ||
            current.repeat > desired.repeat) {
          return;
        }
        await auth.mal(
          'PATCH',
          '/anime/${desired.anime.malId}/my_list_status',
          {'num_times_rewatched': '${desired.repeat}'},
        );
        _entries[_entryKey(service, desired.anime)] = current.copyWith(
          repeat: desired.repeat,
          updatedAt: now(),
        );
        written = true;
        return;
      }
      if (current != null && incomingIsNewer(desired, current)) return;
      await _save(
        service,
        desired.anime,
        status: desired.status,
        progress: desired.progress,
        score: desired.score,
        repeat: part == SyncWritePart.completion ? null : desired.repeat,
        startedAt: desired.startedAt,
        completedAt: desired.completedAt,
        omitRewatching: part == SyncWritePart.completion,
      );
      written = true;
    });
    return written;
  }

  Future<Anime> identify(Anime anime, {required bool adult}) async {
    if (anime.id > 0) return anime;
    final d = await auth.graph(
      'query(\$mal:Int,\$adult:Boolean){Media(idMal:\$mal,type:ANIME,isAdult:\$adult){$mediaFields}}',
      {'mal': anime.malId, 'adult': adult ? null : false},
    );
    if (d['Media'] is! Map) return anime;
    return mergeAnimeMetadata(
      Anime.fromJson((d['Media'] as Map).cast<String, dynamic>()),
      anime,
    );
  }

  Future<void> update(
    Anime anime, {
    String? status,
    int? progress,
    double? score,
  }) => _serial(
    anime,
    () => _each(anime, (s) async {
      await _save(s, anime, status: status, progress: progress, score: score);
      if (progress != null && !closed) onProgressWritten?.call();
    }),
  );

  /// Takes [anime] back to [progress] watched episodes, left at [spot].
  /// Later ones still waiting to be sent are forgotten.
  Future<void> goBack(Anime anime, int progress, SyncedResume spot) =>
      _serial(anime, () async {
        await _forgetQueued(anime);
        await _each(anime, (service) async {
          final e = await entry(service, anime);
          if (e == null) return;
          final finished =
              progress < e.progress && e.status.toUpperCase() == 'COMPLETED';
          await _save(
            service,
            anime,
            progress: progress < e.progress ? progress : null,
            status: finished ? 'CURRENT' : null,
            completedAt: finished ? const FuzzyDate() : null,
            notes: withSyncedResumeTag(e.notes, spot),
          );
          if (!closed) onProgressWritten?.call();
        });
      });

  Future<void> _forgetQueued(Anime anime) async {
    if (store == null) return;
    for (final (name, queued) in [
      (_completionKey, _pending),
      (_resumeKey, _pendingResume),
    ]) {
      final before = queued.length;
      for (final service in services(anime)) {
        queued.remove('${_entryKey(service, anime)}:${_identity(service)}');
      }
      if (queued.length < before) await store!.set(name, queued);
    }
  }

  Future<SyncedResume> resume(Anime anime) async {
    var best = noResume;
    await Future.wait(
      services(anime).map((s) async {
        try {
          final e = await entry(s, anime).timeout(const Duration(seconds: 4));
          final p = parseSyncedResumeTag(e?.notes ?? '');
          if (p != null) best = laterSyncedResume(best, p);
        } catch (caught) {
          logCaught('tracking', caught);
          /* A tracker lookup never blocks playback. */
        }
      }),
    );
    return best;
  }

  ListEntry? mergedCached(Anime anime) {
    ListEntry? result;
    for (final service in services(anime)) {
      final entry = cached(service, anime);
      if (entry != null) {
        result = result == null
            ? normalizeTrackerEntry(entry)
            : mergeAnimeEntries(result, entry);
      }
    }
    return result;
  }

  int progress(Anime anime) => mergedCached(anime)?.progress ?? 0;

  /// Writes the resume tag to every tracker. One that cannot be reached
  /// keeps the spot queued and gets it once it answers again.
  Future<void> pushResume(Anime anime, SyncedResume p) => _serial(
    anime,
    () => _each(anime, (s) async {
      final key = '${_entryKey(s, anime)}:${_identity(s)}';
      try {
        await _writeResume(s, anime, p);
      } catch (caught) {
        logCaught('tracking', caught);
        await _queueResume(key, s, anime, p);
        rethrow;
      }
      await _dropResume(key);
    }),
  );

  Future<void> _writeResume(String service, Anime anime, SyncedResume p) async {
    final e = await entry(service, anime);
    if (e == null) return;
    final notes = withSyncedResumeTag(e.notes, p);
    if (notes != e.notes) await _save(service, anime, notes: notes);
  }

  static const _resumeKey = 'PendingResumeTags';
  Json get _pendingResume =>
      Map<String, dynamic>.from(store?.value(_resumeKey) as Map? ?? {});

  Future<void> _queueResume(
    String key,
    String service,
    Anime anime,
    SyncedResume p,
  ) async {
    if (store == null) return;
    final queued = _pendingResume;
    queued[key] = {
      'service': service,
      'identity': _identity(service),
      'anime': anime.toJson(),
      'episode': p.episode,
      'seconds': p.seconds,
    };
    await store!.set(_resumeKey, queued);
    _scheduleCompletions();
  }

  Future<void> _dropResume(String key) async {
    final queued = _pendingResume;
    if (store == null || queued.remove(key) == null) return;
    await store!.set(_resumeKey, queued);
  }

  /// Sends a queued resume tag, unless the device has moved on since: a
  /// finished episode writes its own tag, and a newer spot its own push.
  Future<void> _sendQueuedResume(String key, Anime anime) async {
    final job = _pendingResume[key] as Json?;
    if (job == null || closed || !_current(job)) return;
    var p = SyncedResume(number(job['episode']), number(job['seconds']));
    final local = store?.entry(anime);
    final stale =
        local != null &&
        (local.watched.contains(p.episode) || local.episode != p.episode);
    // The spot kept here may have moved on while the tracker was away.
    if (local != null && !stale && local.position > p.seconds) {
      p = SyncedResume(p.episode, local.position);
    }
    if (!stale && p.valid) {
      await _writeResume(job['service'] as String, anime, p);
    }
    await _dropResume(key);
    notifyListeners();
  }

  Future<void> finish(Anime anime, int episode, int total) => _serial(
    anime,
    () => _each(anime, (service) async {
      final e = await entry(service, anime);
      await _finishEntry(
        service,
        anime,
        e,
        max(episode, e?.progress ?? 0),
        total,
        episode,
      );
    }),
  );

  Future<void> _finishEntry(
    String s,
    Anime anime,
    ListEntry? e,
    int progress,
    int total,
    int episode,
  ) async {
    final complete = total > 0 && progress >= total;
    await _save(
      s,
      anime,
      progress: progress,
      status: complete
          ? 'COMPLETED'
          : (s == 'MAL'
                ? const {
                        'plan_to_watch': 'CURRENT',
                        'watching': 'CURRENT',
                        'on_hold': 'CURRENT',
                        'dropped': 'CURRENT',
                        'completed': 'COMPLETED',
                      }[e?.status] ??
                      'CURRENT'
                : e?.status == 'REPEATING'
                ? 'REPEATING'
                : e?.status == 'COMPLETED'
                ? 'COMPLETED'
                : 'CURRENT'),
      notes: syncedResumeAfterEpisode(e?.notes ?? '', episode, total),
    );
    if (!closed) onProgressWritten?.call();
  }

  static const _completionKey = 'PendingEpisodeCompletions';
  Timer? _completionRetry;
  Json get _pending =>
      Map<String, dynamic>.from(store?.value(_completionKey) as Map? ?? {});

  bool _current(Json job) {
    final service = job['service'] as String;
    return auth.signedIn(service) && job['identity'] == _identity(service);
  }

  void _scheduleCompletions() {
    if (closed ||
        _completionRetry != null ||
        ![
          ..._pending.values,
          ..._pendingResume.values,
        ].any((job) => job is Map && _current(job.cast<String, dynamic>()))) {
      return;
    }
    _completionRetry = Timer(const Duration(seconds: 30), () async {
      try {
        await retryQueued();
      } finally {
        _completionRetry = null;
        _scheduleCompletions();
      }
    });
  }

  /// Sends every queued completion and resume tag once; what still fails
  /// stays queued.
  @visibleForTesting
  Future<void> retryQueued() async {
    for (final item in _pending.entries) {
      final job = item.value as Json;
      if (closed || !_current(job)) continue;
      final anime = Anime.fromJson(job['anime'] as Json);
      try {
        await _serial(anime, () => _sendCompletion(item.key, anime));
      } catch (caught) {
        logCaught('tracking', caught);
        // Keep the queued write until the tracker is reachable.
      }
    }
    for (final item in _pendingResume.entries) {
      final job = (item.value as Map).cast<String, dynamic>();
      if (closed || !_current(job)) continue;
      final anime = Anime.fromJson(
        (job['anime'] as Map).cast<String, dynamic>(),
      );
      try {
        await _serial(anime, () => _sendQueuedResume(item.key, anime));
      } catch (caught) {
        logCaught('tracking', caught);
        // Kept until the tracker answers.
      }
    }
  }

  Future<void> _sendCompletion(String key, Anime anime) async {
    final job = _pending[key] as Json?;
    if (job == null || closed || !_current(job)) return;
    final service = job['service'] as String;
    final e = await entry(service, anime);
    if (closed || !_current(job)) return;
    final previous = e?.progress ?? 0;
    final progress = max(
      _filledUpTo(service, anime, e, previous),
      // A completion queued by an older version does not say which episode.
      number(job['episode'] ?? store!.entry(anime)?.contiguousAfter(previous)),
    );
    if (progress > previous) {
      await _finishEntry(service, anime, e, progress, anime.episodes, progress);
    }
    _failed[_statusKey(service)]?.remove(anime.key);
    final remaining = _pending..remove(key);
    await store!.set(_completionKey, remaining);
    notifyListeners();
    if (remaining.isEmpty && _pendingResume.isEmpty) {
      _completionRetry?.cancel();
      _completionRetry = null;
    }
  }

  /// Episodes up to here count as watched for [service]: its own progress,
  /// or further along when the other tracker already has more of a show
  /// both are watching, so one tracker that fell behind catches up instead
  /// of waiting for a gap that was filled elsewhere.
  int _filledUpTo(String service, Anime anime, ListEntry? e, int previous) {
    if (e != null && _watching(e) == false) return previous;
    var filled = previous;
    for (final other in services(anime)) {
      if (other == service) continue;
      final o = cached(other, anime);
      if (o == null || _watching(o) != true || o.isRepeating) continue;
      filled = max(filled, o.progress);
    }
    final total = anime.episodes;
    return total > 0 ? min(filled, total) : filled;
  }

  /// Queues what this device watched and [service] does not know of: an
  /// episode finished before the tracker was signed in here, on a device
  /// without it, or whose update was lost. Only for a first watch, and only
  /// when it was watched after the tracker's entry last changed, so a count
  /// lowered on the tracker stays lowered.
  Future<void> _catchUp(String service, Iterable<ListEntry> list) async {
    if (store == null) return;
    final queued = _pending;
    var found = false;
    for (final e in list) {
      final local = store!.entry(e.anime);
      if (local == null || _watching(e) != true) continue;
      final watched = local.watched.contains(local.episode)
          ? local.episode
          : local.episode - 1;
      final total = e.anime.episodes;
      final episode = total > 0 ? min(watched, total) : watched;
      if (episode <= e.progress ||
          !local.watched.contains(episode) ||
          local.updated <= (e.updatedAt?.millisecondsSinceEpoch ?? 0)) {
        continue;
      }
      _queueCompletion(queued, service, e.anime, episode);
      found = true;
    }
    if (!found) return;
    await store!.set(_completionKey, queued);
    _scheduleCompletions();
    await retryQueued();
  }

  /// Adds [episode] of [anime] to [queued] and returns its key. A later
  /// episode still waiting stays the one to send.
  String _queueCompletion(
    Json queued,
    String service,
    Anime anime,
    int episode,
  ) {
    final identity = _identity(service);
    final key = '${_entryKey(service, anime)}:$identity';
    queued[key] = {
      'service': service,
      'identity': identity,
      'anime': anime.toJson(),
      'episode': max(episode, number((queued[key] as Map?)?['episode'])),
    };
    return key;
  }

  /// Whether [e] is a first watch in progress (null when it is not on the
  /// list at all): a rewatch or a finished show keeps its own count.
  bool? _watching(ListEntry e) {
    final status = normalizeTrackerEntry(e).status;
    if (status == 'REPEATING' || e.isRepeating) return false;
    return status == 'CURRENT' || status == 'PLANNING' || status == 'PAUSED';
  }

  Future<void> _recordCompletion(Anime anime, int episode, int total) {
    if (store == null) return finish(anime, episode, total);
    return _serial(anime, () async {
      final queued = _pending;
      final keys = <String, String>{};
      for (final service in services(anime)) {
        keys[service] = _queueCompletion(queued, service, anime, episode);
      }
      if (keys.isEmpty) return;
      await store!.set(_completionKey, queued);
      _scheduleCompletions();
      await _each(anime, (service) async {
        final key = keys[service];
        if (key != null) await _sendCompletion(key, anime);
      });
    });
  }

  ResumePusher pusher() => ResumePusher(
    push: (key, p) => pushResume(_shows[key]!, p),
    finish: (key, ep, total) => _recordCompletion(_shows[key]!, ep, total),
    onError: (e) {
      logCaught('tracking', e);
      lastError = errorMessage(e);
      notifyListeners();
    },
  );
  void remember(Anime anime) => _shows[anime.key] = anime;
}
