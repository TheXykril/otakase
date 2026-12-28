import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' show ClientException;

import 'data/app_log.dart';
import 'data/models.dart';
import 'data/store.dart';
import 'desktop/desktop_core.dart';
import 'words/words.dart';
import 'host.dart';
import 'playback/tizen.dart';

class CoreFailure implements Exception {
  const CoreFailure(this.code, this.message);
  final String code, message;
  @override
  String toString() => '$code: $message';
}

/// What a person reads when something fails: the message alone, without
/// Dart's "Bad state:" or "Exception:" prefixes or a core error code. An
/// error from the network or the system itself says what to do instead. What
/// the core and Android say comes in English and is put in the viewer's
/// language here.
String errorMessage(Object error) {
  var text = switch (error) {
    CoreFailure e => e.message,
    StateError e => e.message,
    ArgumentError e => '${e.message}',
    PlatformException e => e.message ?? _unknownError,
    TimeoutException _ => tr('This took too long. Try again.'),
    SocketException _ || HttpException _ || TlsException _ => _noConnection,
    ClientException _ || WebSocketException _ => _noConnection,
    FileSystemException e => e.osError?.message ?? e.message,
    FormatException _ || Error _ || MissingPluginException _ => _unknownError,
    _ => error.toString(),
  };
  for (var again = true; again;) {
    again = false;
    for (final prefix in ['Exception: ', 'Bad state: ']) {
      if (text.startsWith(prefix)) {
        text = text.substring(prefix.length);
        again = true;
      }
    }
  }
  return trHeard(text);
}

String get _noConnection =>
    tr('Could not connect. Check your connection and try again.');
String get _unknownError => tr('Something went wrong. Try again.');

class RequestScope {
  bool cancelled = false;
  final Set<int> handles = {};
  void cancel() {
    cancelled = true;
    for (final id in handles.toList()) {
      unawaited(CoreClient.cancelHandle(id));
    }
  }

  void check() {
    if (cancelled) throw CoreFailure('cancelled', tr('Request cancelled.'));
  }
}

class CoreClient {
  static const channel = MethodChannel('otakase/core');
  // Desktop has no Android host; the core runs as the otakase-core helper.
  // A Samsung TV loads it as a library.
  static Future<void> cancelHandle(int id) => isDesktop
      ? DesktopCore.instance.cancel(id)
      : Host.tizen
      ? TizenCore.cancel(id)
      : channel.invokeMethod<void>('cancel', id);
  Future<bool> isTV() async =>
      Host.tizen ||
      !isDesktop && (await channel.invokeMethod<bool>('device') ?? false);
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    scope?.check();
    final json = jsonEncode({'version': 1, ...input});
    final id = isDesktop
        ? await DesktopCore.instance.start(json)
        : await _start(json, scope);
    if (id == null) {
      throw const CoreFailure('invalid_handle', 'No request handle.');
    }
    scope?.handles.add(id);
    onHandle?.call(id);
    if (scope?.cancelled == true) await cancel(id);
    try {
      final raw =
          await (isDesktop
                  ? DesktopCore.instance.result(id)
                  : Host.tizen
                  ? TizenCore.result(id)
                  : channel.invokeMethod<String>('result', id))
              .timeout(
                timeout,
                onTimeout: () {
                  unawaited(cancel(id));
                  throw CoreFailure('timeout', tr('Source request timed out.'));
                },
              );
      scope?.check();
      final response = (jsonDecode(raw!) as Map).cast<String, dynamic>();
      if (response['error'] case final Map error) {
        throw CoreFailure(error['code'] as String, error['message'] as String);
      }
      return (response['data'] as Map).cast<String, dynamic>();
    } finally {
      scope?.handles.remove(id);
    }
  }

  /// How long a request waits for a place when the core is full.
  static const busyWait = Duration(seconds: 15);

  /// Starts a request on the phone or TV. The core holds a limited number
  /// at once and refuses the next one; a slow device with several lookups
  /// open would fail to play for that alone, so it waits for a place.
  static Future<int?> _start(String json, RequestScope? scope) async {
    final waited = Stopwatch()..start();
    while (true) {
      try {
        return await (Host.tizen
            ? TizenCore.start(json)
            : channel.invokeMethod<int>('start', json));
      } on PlatformException catch (e) {
        if (e.code != 'busy') rethrow;
        if (waited.elapsed >= busyWait) {
          appLog('core', 'too many requests at once, gave up waiting');
          throw CoreFailure('busy', tr('The app is busy. Try again.'));
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
      scope?.check();
    }
  }

  Future<void> cancel(int id) => cancelHandle(id);
  Future<void> stopPlayback() async {
    await request({'operation': 'stop'});
  }

  /// Whether the device is on a metered connection such as mobile data.
  /// Hosts that cannot tell say no.
  Future<bool> metered() async {
    try {
      return await channel.invokeMethod<bool>('metered') ?? false;
    } catch (caught) {
      logCaught('core', caught);
      return false;
    }
  }

  /// Progress of the torrent being played, or null when none is.
  Future<TorrentProgress?> torrentProgress() async {
    try {
      final d = await request({
        'operation': 'torrent',
      }, timeout: const Duration(seconds: 5));
      return d['active'] == true ? TorrentProgress.fromJson(d) : null;
    } catch (caught) {
      logCaught('core', caught);
      return null;
    }
  }
}

class TorrentProgress {
  TorrentProgress.fromJson(Json json)
    : completed = number(json['completed']),
      length = number(json['length']),
      peers = number(json['peers']);
  final int completed, length, peers;
}

/// Sources that download the episode from other viewers while it plays.
const torrentSources = {'nyaa', 'sukebei'};

class ResolvedStream {
  ResolvedStream.fromJson(Json json)
    : url = json['url'] as String,
      hls = json['hls'] == true,
      headers = Map<String, String>.from(json['headers'] as Map? ?? {}),
      referrer = json['referrer'] as String? ?? '',
      subtitle = json['subtitle'] as String? ?? '',
      torrent = json['torrent'] == true,
      subtitles = (json['subtitles'] as List? ?? [])
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList();
  final String url, referrer, subtitle;
  final bool hls, torrent;
  final Map<String, String> headers;
  final List<Json> subtitles;
}

class PlaybackSource {
  const PlaybackSource({
    required this.provider,
    required this.showId,
    required this.mode,
    required this.streams,
  });
  final String provider, showId, mode;
  final List<ResolvedStream> streams;
}

class SourceResolver {
  SourceResolver(this.core, this.store, {this.report});
  final Future<void> Function(
    String provider,
    bool ok,
    String kind,
    String error,
  )?
  report;
  final CoreClient core;
  final AppStore store;

  /// Hears what playback found out: a show that played, or one no source
  /// has at all.
  void Function(Anime anime, bool playable)? learned;
  final Map<String, String> _matches = {};
  Future<Json>? _coreOrder;
  Future<Json> _sources() => _coreOrder ??= _loadOrder();
  Future<Json> _loadOrder() async {
    try {
      return await core.request({'operation': 'providers'});
    } catch (caught) {
      logCaught('core', caught);
      _coreOrder = null;
      rethrow;
    }
  }

  /// Every general source, in the order they are tried.
  Future<List<String>> providerOrder() async =>
      ((await _sources())['providers'] as List).cast<String>();

  /// Sources that carry only 18+ titles. Empty unless the viewer's AniList
  /// allows 18+ content.
  Future<List<String>> adultOrder() async {
    if (!store.adultAllowed) return [];
    return ((await _sources())['adult'] as List? ?? []).cast<String>();
  }

  /// The sources tried for a show. An 18+ show is only carried by the 18+
  /// sources, so with 18+ allowed it goes to those alone; every other show
  /// never reaches them. Torrent sources follow the
  /// viewer's settings and connection.
  Future<List<String>> sourcesFor(Anime anime) async {
    final adult = anime.isAdult ? await adultOrder() : const <String>[];
    final order = adult.isNotEmpty ? adult : await providerOrder();
    if (!order.any(torrentSources.contains)) return order;
    final allowed =
        store.flag('TorrentSources') &&
        (store.flag('TorrentOnMobileData') || !await core.metered());
    return allowed
        ? order
        : order.where((p) => !torrentSources.contains(p)).toList();
  }

  Future<PlaybackSource> resolve(
    Anime anime,
    int episode, {
    required RequestScope scope,
    required void Function(String) status,
    Set<String> exclude = const {},
    String? mode,
    String? onlyProvider,
    bool allowAudioFallback = true,
    String? firstProvider,
  }) async {
    final order = (await sourcesFor(anime))
        .where((p) => onlyProvider == null || p == onlyProvider)
        .toList();
    scope.check();
    // A source known to carry this audio goes before the remembered one.
    final remembered = firstProvider ?? store.preferredSource(anime);
    final providers = [
      if (order.contains(remembered) && !exclude.contains(remembered))
        remembered!,
      ...order.where((p) => p != remembered && !exclude.contains(p)),
    ];
    if (providers.isEmpty) {
      throw CoreFailure(
        'no_stream',
        tr('This episode is unavailable. Try another copy.'),
      );
    }
    final modes = [mode ?? store.text('SubOrDub')];
    if (allowAudioFallback && store.flag('AutoAudioFallback')) {
      modes.add(modes.first == 'sub' ? 'dub' : 'sub');
    }
    // Whether every source said it has no such show, rather than failing.
    var missingEverywhere = true;
    // Every source is asked for the chosen audio before any falls back to
    // the other: a dub on the second source beats a sub on the first.
    for (final audio in modes) {
      for (final provider in providers) {
        scope.check();
        status(tr('Finding a copy · {audio}', {'audio': audio.toUpperCase()}));
        var kind = 'search';
        try {
          final key = '$provider:${anime.key}:$audio';
          var id = _matches[key];
          if (id == null) {
            final match = await core.request(
              {
                'operation': 'match',
                'provider': provider,
                'mode': audio,
                'titles': anime.titles.isEmpty ? [anime.title] : anime.titles,
                'mal_id': anime.malId,
                'anilist_id': anime.id,
                'episodes': anime.episodes,
              },
              scope: scope,
              timeout: const Duration(seconds: 30),
            );
            id = (match['show'] as Map?)?['id'] as String?;
            if (id == null || id.isEmpty) {
              throw CoreFailure('not_found', tr('No matching show.'));
            }
            _matches[key] = id;
            unawaited(report?.call(provider, true, kind, '') ?? Future.value());
          }
          kind = 'episode';
          final torrent = torrentSources.contains(provider);
          final data = await core.request(
            {
              'operation': 'resolve',
              'provider': provider,
              'mode': audio,
              'show_id': id,
              'episode': episode,
              if (torrent) 'quality': int.tryParse(store.text('Quality')) ?? 0,
            },
            scope: scope,
            // A torrent waits for other viewers to answer, release by
            // release; the core gives up on its own first.
            timeout: torrent
                ? const Duration(minutes: 3, seconds: 10)
                : const Duration(seconds: 40),
          );
          final streams = (data['streams'] as List? ?? [])
              .whereType<Map>()
              .map((m) => ResolvedStream.fromJson(m.cast<String, dynamic>()))
              .toList();
          if (streams.isEmpty) {
            throw CoreFailure('no_stream', tr('No stream for this episode.'));
          }
          // Diagnostics shows Working once the player has played from it.
          unawaited(report?.call(provider, true, kind, '') ?? Future.value());
          scope.check();
          learned?.call(anime, true);
          return PlaybackSource(
            provider: provider,
            showId: id,
            mode: audio,
            streams: streams,
          );
        } on CoreFailure catch (e) {
          if (e.code == 'cancelled') rethrow;
          if (kind != 'search' || e.code != 'not_found') {
            missingEverywhere = false;
          }
          unawaited(
            report?.call(
                  provider,
                  e.code == 'not_found' || e.code == 'no_results',
                  kind,
                  e.message,
                ) ??
                Future.value(),
          );
          // Not having this one show or episode says nothing of the source.
          if (e.code != 'not_found' &&
              e.code != 'no_results' &&
              e.code != 'no_stream') {
            store.health(provider, 'Unavailable');
          }
        } catch (e) {
          scope.check();
          missingEverywhere = false;
          unawaited(
            report?.call(provider, false, kind, e.toString()) ?? Future.value(),
          );
          store.health(provider, 'Unavailable');
        }
      }
    }
    // Only a search over every source tells; one source left out may have it.
    if (missingEverywhere && exclude.isEmpty && onlyProvider == null) {
      learned?.call(anime, false);
    }
    throw CoreFailure(
      'no_stream',
      tr('This episode is unavailable. Try another copy.'),
    );
  }

  /// Whether any source can play [anime]: each is asked for the first
  /// episode, the source that played it before first, then the ones that
  /// answer with a single request. True as soon as one has it; false when
  /// every source answered that it has not; null when one could not be
  /// asked, since it may have the show.
  Future<bool?> available(Anime anime, RequestScope scope) async {
    final order = await sourcesFor(anime);
    final remembered = store.preferredSource(anime);
    int rank(String p) => p == remembered
        ? 0
        : p == 'megavid'
        ? 1
        : p == 'animex'
        ? 2
        : torrentSources.contains(p)
        ? 4
        : 3;
    final ranked = [...order]
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : order.indexOf(a).compareTo(order.indexOf(b));
      });
    var unknown = false;
    for (final provider in ranked) {
      scope.check();
      try {
        final d = await core.request(
          {
            'operation': 'available',
            'provider': provider,
            'mode': 'sub',
            'titles': anime.titles.isEmpty ? [anime.title] : anime.titles,
            'mal_id': anime.malId,
            'anilist_id': anime.id,
            'episodes': anime.episodes,
          },
          scope: scope,
          timeout: const Duration(seconds: 30),
        );
        if (d['available'] == true) return true;
      } on CoreFailure catch (e) {
        if (e.code == 'cancelled') rethrow;
        unknown = true;
      } catch (caught) {
        logCaught('core', caught);
        scope.check();
        unknown = true;
      }
    }
    return unknown || ranked.isEmpty ? null : false;
  }

  /// The names on one page of a source's own list of shows, by one of its
  /// orders or by a search word. Every show on it can
  /// be played from that source.
  Future<List<String>> catalog(
    String provider, {
    String sort = '',
    String query = '',
    int page = 1,
    RequestScope? scope,
  }) async {
    final d = await core.request(
      {
        'operation': 'catalog',
        'provider': provider,
        'mode': 'sub',
        'sort': sort,
        'query': query,
        'page': page,
      },
      scope: scope,
      timeout: const Duration(seconds: 30),
    );
    return [
      for (final s in (d['shows'] as List? ?? []).whereType<Map>())
        for (final n in [s['title'], s['alt_title']])
          if (n is String && n.trim().isNotEmpty) n,
    ];
  }

  Future<List<SkipSpan>> skips(
    PlaybackSource source,
    int episode,
    RequestScope scope,
  ) async {
    try {
      final data = await core.request(
        {
          'operation': 'skip',
          'provider': source.provider,
          'mode': source.mode,
          'show_id': source.showId,
          'episode': episode,
        },
        scope: scope,
        timeout: const Duration(seconds: 15),
      );
      final spans = <SkipSpan>[];
      for (final entry in {'intro': 'op', 'outro': 'ed'}.entries) {
        final v = (data[entry.key] as List? ?? []).map(number).toList();
        if (v.length == 2 && v[1] > v[0] && v[0] >= 0) {
          spans.add(SkipSpan(entry.value, v[0].toDouble(), v[1].toDouble()));
        }
      }
      return spans;
    } catch (caught) {
      logCaught('core', caught);
      return [];
    }
  }

  Future<List<int>> episodes(PlaybackSource source, RequestScope scope) async {
    try {
      final d = await core.request(
        {
          'operation': 'episodes',
          'provider': source.provider,
          'mode': source.mode,
          'show_id': source.showId,
        },
        scope: scope,
        timeout: const Duration(seconds: 15),
      );
      return (d['episodes'] as List? ?? [])
          .map((v) => int.tryParse(v.toString()) ?? 0)
          .where((v) => v > 0)
          .toList()
        ..sort();
    } catch (caught) {
      logCaught('core', caught);
      return [];
    }
  }
}
