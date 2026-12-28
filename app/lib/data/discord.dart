import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core.dart';
import 'app_log.dart';
import '../host.dart';
import 'auth.dart';
import 'models.dart';
import 'store.dart';
import '../words/words.dart';

const discordBotUrl = 'https://bot.xyverion.com';
const discordInviteUrl = 'https://otakase.com/discord/';
// Passed in by the build scripts (scripts/). Other builds report a dev
// build.
const appVersion = String.fromEnvironment(
  'OTAKASE_VERSION',
  defaultValue: '0.0.0-dev',
);

class BotFailure implements Exception {
  const BotFailure(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => status == 401
      ? tr('This app is no longer linked to Discord. Sign in with Discord.')
      : tr('Discord bot: {message} (HTTP {status})', {
          'message': message,
          'status': status,
        });
}

class WatchMeter {
  double? _position;
  DateTime? _at;
  double _watched = 0;
  void observe(double position, DateTime now) {
    if (_position != null && _at != null) {
      final elapsed = now.difference(_at!).inMicroseconds / 1000000;
      final moved = position - _position!;
      if (moved > 0 && elapsed > 0 && moved <= elapsed * 4 + 2) {
        _watched += min(moved, elapsed);
      }
    }
    _position = position;
    _at = now;
  }

  void restart() {
    _position = null;
    _at = null;
  }

  int take() {
    final whole = _watched.truncate();
    _watched -= whole;
    return whole;
  }
}

class _ProviderReport {
  bool sent = false, ok = false;
  int failures = 0;
  DateTime? okAt;
}

String clipRunes(String text, int max) =>
    String.fromCharCodes(text.runes.take(max));
String cleanProviderError(String text) => clipRunes(
  text
      .replaceAll(RegExp('"[^"]*"|\'[^\']*\''), '…')
      .replaceAll(
        RegExp(r'\b[a-z][a-z0-9+.-]*://\S+', caseSensitive: false),
        '<url>',
      )
      .split(RegExp(r'\s+'))
      .where((s) => s.isNotEmpty)
      .join(' '),
  160,
);

/// The Otakase account with Discord attached, standing in for the old app
/// link: Discord calls go through the account server as the member.
abstract class DiscordBridge {
  /// Whether the account is signed in and has Discord attached.
  bool get ready;
  String get name;
  String get base;
  Future<String> token();

  /// Sends a playback heartbeat over the live connection.
  bool heartbeat(Json body);
}

/// Bot calls the account server passes on, by path.
bool bridgedPath(String path) => RegExp(
  r'^/v1/(rating|report|provider-report|parties|club|news|notices|party/start|party/[A-Za-z0-9_-]+/(rsvp|ws)|backup)(\?|$)',
).hasMatch(path);

class DiscordService extends ChangeNotifier {
  DiscordService({
    required this.client,
    required this.storage,
    required this.store,
    this.baseUrl = discordBotUrl,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final http.Client client;
  final TokenStore storage;
  final AppStore store;
  final String baseUrl;
  final DateTime Function() now;
  Json _link = {};
  bool closed = false, initialized = false;
  int _epoch = 0;
  Timer? _inboxTimer, _watchTimer;
  Future<void> _heartbeats = Future.value();
  Future<void>? _linkWrites;
  final _reports = <String, _ProviderReport>{};
  final meter = WatchMeter();
  Anime? _watching;
  int _episode = 0;
  DateTime? _observedAt;
  String? lastError;

  /// Shows a short line for a new item from Discord, set by the app shell.
  void Function(String text)? notify;

  /// What [item] says, with the name of who sent it.
  static String words(Json item) {
    final text = (item['text'] as String? ?? '').trim();
    final from = (item['from'] as String? ?? '').trim();
    if (from.isEmpty) return text;
    return text.isEmpty ? tr('From {name}', {'name': from}) : '$from: $text';
  }

  void _tell(Json item, String fallback) {
    final title = (item['title'] as String? ?? '').trim();
    final text = words(item);
    final line = [
      title.isEmpty ? fallback : title,
      text,
    ].where((s) => s.isNotEmpty).join(': ');
    notify?.call(line);
  }

  /// Set while the profile belongs to an Otakase account with Discord.
  DiscordBridge? _bridge;
  DiscordBridge? get bridge => _bridge;
  set bridge(DiscordBridge? value) {
    if (identical(value, _bridge)) return;
    _bridge = value;
    if (!closed) {
      notifyListeners();
      if (viaAccount) {
        // The account's live connection carries the inbox now.
        _inboxTimer?.cancel();
        unawaited(heartbeat(null, 0, 0));
      } else {
        _startLinked();
      }
    }
  }

  /// Discord reached through the Otakase account instead of the old link.
  bool get viaAccount => !closed && (_bridge?.ready ?? false);

  bool get linked =>
      viaAccount ||
      !closed && (_link['token'] as String? ?? '').trim().isNotEmpty;
  String get name =>
      viaAccount ? _bridge!.name : _link['discord_name'] as String? ?? '';

  /// Where a bot call for [path] goes and the bearer token it carries.
  Future<(String, String)> endpoint(String path) async {
    if (viaAccount && bridgedPath(path)) {
      return (_bridge!.base, await _bridge!.token());
    }
    return (baseUrl, linkToken);
  }

  /// The link's bearer token, for requests [request] can't make (WebSockets,
  /// uploads).
  String get linkToken => _link['token'] as String? ?? '';
  bool get revoked => _link['revoked'] == true;
  List<Json> get _saved => (store.value('DiscordInbox') as List? ?? [])
      .whereType<Map>()
      .map((m) => m.cast<String, dynamic>())
      .toList();

  /// Whether the app itself tells about this episode of an anime.
  bool Function(int anilistId, int episode)? toldAlready;

  static final _version = RegExp(r'^Otakase \S+ is out$');

  /// The app has its own news of episodes and of its versions.
  bool _doubled(Json item) => switch (item['kind']) {
    'airing' =>
      toldAlready?.call(number(item['anilist_id']), number(item['episode'])) ??
          false,
    'notice' => _version.hasMatch(item['title'] as String? ?? ''),
    _ => false,
  };

  /// How long messages stay. What a friend sent stays until it is removed.
  static const kept = Duration(days: 30);

  /// When [item] came. Older versions of the app kept the time as text.
  static DateTime cameAt(Json item) => switch (item['at']) {
    final String text => DateTime.tryParse(text)?.toLocal() ?? DateTime(1970),
    final at => DateTime.fromMillisecondsSinceEpoch(number(at)),
  };

  /// What came from Discord, without what the app tells about too.
  List<Json> get inbox {
    final since = now().subtract(kept);
    return [
      for (final item in _saved)
        if (!_doubled(item) &&
            (item['kind'] == 'queue' || cameAt(item).isAfter(since)))
          item,
    ];
  }

  /// Takes the ones called [ids] away for good.
  Future<void> removeFromInbox(Set<String> ids) async {
    await store.set('DiscordInbox', [
      for (final item in _saved)
        if (!ids.contains(item['id'])) item,
    ]);
    notifyListeners();
  }

  /// Puts [items] back that were taken away a moment ago.
  Future<void> putBack(List<Json> items) async {
    await store.set('DiscordInbox', [...items, ..._saved]);
    notifyListeners();
  }

  /// Items that came in since the list was last opened.
  List<Json> get fresh => [
    for (final item in inbox)
      if (item['seen'] == false) item,
  ];
  int get unread => fresh.length;

  Future<void> markInboxRead() async {
    if (closed || unread == 0) return;
    await store.set('DiscordInbox', [
      for (final item in _saved) {...item, 'seen': true},
    ]);
    notifyListeners();
  }

  /// The account behind [bridge] got or lost its Discord sign-in.
  void accountChanged() => notifyListeners();

  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }

  Future<void> initialize({bool background = true}) async {
    if (initialized || closed) return;
    initialized = true;
    try {
      _link = (jsonDecode(await storage.read('discord.link') ?? '{}') as Map)
          .cast<String, dynamic>();
    } catch (caught) {
      logCaught('discord', caught);
      _link = {};
    }
    if (closed) return;
    notifyListeners();
    if (background) {
      unawaited(refreshNews());
      _startLinked();
    }
  }

  void _startLinked() {
    if (!linked || viaAccount) return;
    unawaited(heartbeat(null, 0, 0));
    _scheduleInbox(Duration.zero);
  }

  Future<void> _saveLink(Json value) {
    _link = value;
    notifyListeners();
    return _linkWrites = (_linkWrites ?? Future<void>.value())
        .catchError((Object _) {})
        .then((_) async {
          if (!closed) {
            await storage.write(
              'discord.link',
              value.isEmpty ? null : jsonEncode(value),
            );
          }
        });
  }

  Future<Json> request(
    String method,
    String path, {
    Json? body,
    bool authenticated = true,
    bool revokeOnUnauthorized = true,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (closed) throw StateError(tr('Profile closed'));
    if (viaAccount && bridgedPath(path)) {
      return _accountRequest(method, path, body: body, timeout: timeout);
    }
    final token = authenticated ? _link['token'] as String? ?? '' : '';
    if (authenticated && token.isEmpty) {
      throw BotFailure(401, tr('Not linked'));
    }
    final r = http.Request(method, Uri.parse('$baseUrl$path'));
    r.headers.addAll({
      'Accept': 'application/json',
      'User-Agent': 'Otakase/$appVersion',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    });
    if (body != null) {
      r.headers['Content-Type'] = 'application/json';
      r.body = jsonEncode(body);
    }
    final response = await (() async => http.Response.fromStream(
      await client.send(r),
    ))().timeout(timeout);
    if (closed || authenticated && token != _link['token']) {
      throw StateError(tr('Profile link changed'));
    }
    if (response.statusCode == 401 &&
        token.isNotEmpty &&
        revokeOnUnauthorized) {
      _epoch++;
      _inboxTimer?.cancel();
      await _saveLink({'discord_name': name, 'revoked': true});
      throw BotFailure(401, tr('Link revoked'));
    }
    Json value = {};
    try {
      if (response.body.trim().isNotEmpty) {
        value = (jsonDecode(response.body) as Map).cast<String, dynamic>();
      }
    } catch (caught) {
      logCaught('discord', caught);
      if (response.statusCode ~/ 100 == 2) {
        throw FormatException(tr('Discord bot: unreadable answer'));
      }
    }
    if (response.statusCode ~/ 100 != 2) {
      throw BotFailure(
        response.statusCode,
        value['error']?.toString().trim() ?? tr('Request failed'),
      );
    }
    return {'_status': response.statusCode, ...value};
  }

  Future<Json> _accountRequest(
    String method,
    String path, {
    Json? body,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final bridge = _bridge!;
    final r = http.Request(method, Uri.parse('${bridge.base}$path'));
    r.headers.addAll({
      'Accept': 'application/json',
      'User-Agent': 'Otakase/$appVersion',
      'Authorization': 'Bearer ${await bridge.token()}',
    });
    if (body != null) {
      r.headers['Content-Type'] = 'application/json';
      r.body = jsonEncode(body);
    }
    final response = await (() async => http.Response.fromStream(
      await client.send(r),
    ))().timeout(timeout);
    Json value = {};
    try {
      if (response.body.trim().isNotEmpty) {
        value = (jsonDecode(response.body) as Map).cast<String, dynamic>();
      }
    } catch (caught) {
      logCaught('discord', caught);
      if (response.statusCode ~/ 100 == 2) {
        throw FormatException(tr('Discord bot: unreadable answer'));
      }
    }
    if (response.statusCode ~/ 100 != 2) {
      throw BotFailure(
        response.statusCode == 401 ? 403 : response.statusCode,
        value['error']?.toString().trim() ?? tr('Request failed'),
      );
    }
    return {'_status': response.statusCode, ...value};
  }

  Future<bool> unlink() async {
    _epoch++;
    _inboxTimer?.cancel();
    var online = true;
    try {
      if (linked) await request('POST', '/v1/unlink', body: {});
    } catch (caught) {
      logCaught('discord', caught);
      online = false;
    }
    await _saveLink({});
    return online;
  }

  Future<void> heartbeat(Anime? anime, int episode, int seconds) {
    final epoch = _epoch;
    final token = _link['token'];
    final payload = <String, dynamic>{
      'version': appVersion,
      'dev_build': appVersion
          .split('-')
          .skip(1)
          .join('-')
          .toLowerCase()
          .startsWith('dev'),
      'os': Host.goos,
      'share_watching': store.flag('DiscordShareWatching'),
      'watching': store.flag('DiscordShareWatching') && anime != null
          ? {
              'anilist_id': anime.id,
              'title': anime.title,
              'episode': episode,
              'episodes': anime.episodes,
            }
          : null,
      'watched_seconds': max(0, seconds),
    };
    if (viaAccount) {
      _bridge!.heartbeat(payload);
      return Future.value();
    }
    return _heartbeats = _heartbeats.catchError((Object _) {}).then((_) async {
      if (!linked || epoch != _epoch || token != _link['token']) return;
      try {
        final r = await request('POST', '/v1/heartbeat', body: payload);
        final renamed = r['discord_name'] as String? ?? '';
        if (renamed.isNotEmpty && renamed != name) {
          await _saveLink({..._link, 'discord_name': renamed});
        }
      } catch (e) {
        _error(e);
      }
    });
  }

  void observe(Anime anime, int episode, double position) {
    if (!linked) return;
    final first = _watching == null;
    final changed =
        _watching?.key != anime.key ||
        _watching?.title != anime.title ||
        _episode != episode;
    if (changed) meter.restart();
    _watching = anime;
    _episode = episode;
    _observedAt = now();
    meter.observe(position, now());
    if (first || changed) unawaited(heartbeat(anime, episode, meter.take()));
    _watchTimer ??= Timer.periodic(const Duration(seconds: 60), (_) {
      if (_watching == null) return;
      // A suspended app has not observed playback since its last heartbeat.
      if (_observedAt != null &&
          now().difference(_observedAt!) < const Duration(seconds: 65)) {
        unawaited(heartbeat(_watching, _episode, meter.take()));
      }
    });
  }

  Future<void> stopWatching() async {
    _watchTimer?.cancel();
    _watchTimer = null;
    if (_watching == null) return;
    _watching = null;
    meter.restart();
    await heartbeat(null, 0, meter.take());
  }

  void _scheduleInbox(Duration delay) {
    _inboxTimer?.cancel();
    if (!linked || viaAccount) return;
    final epoch = _epoch;
    _inboxTimer = Timer(delay, () async {
      if (!linked || epoch != _epoch) return;
      try {
        await pollInbox();
        lastError = null;
        _retry = 30;
      } catch (e) {
        _error(e);
        if (linked) {
          final wait = _retry;
          _retry = min(600, _retry * 2);
          _scheduleInbox(Duration(seconds: wait));
        }
        return;
      }
      if (linked && epoch == _epoch) _scheduleInbox(Duration.zero);
    });
  }

  int _retry = 30;
  Future<void> pollInbox() async {
    final epoch = _epoch;
    final r = await request(
      'GET',
      '/v1/inbox?wait=25',
      timeout: const Duration(seconds: 40),
    );
    if (epoch != _epoch) return;
    final items = (r['items'] as List? ?? [])
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();
    if (items.isEmpty) return;
    await handleInbox(items);
    if (closed || epoch != _epoch) return;
    await request(
      'POST',
      '/v1/inbox/ack',
      body: {'ids': items.map((i) => i['id'] as String? ?? '').toList()},
    );
  }

  /// Takes inbox items from the bot or the Otakase account.
  Future<void> handleInbox(List<Json> items) async {
    if (closed) throw StateError(tr('Profile closed'));
    final epoch = _epoch;
    var kept = _saved;
    for (final sent in items) {
      final item = {
        ...sent,
        'at': (DateTime.tryParse('${sent['at']}') ?? now())
            .millisecondsSinceEpoch,
        'seen': false,
      };
      final expiry = DateTime.tryParse(item['expires'] as String? ?? '');
      if (expiry != null && now().isAfter(expiry)) continue;
      // Sent again when the bot missed that it arrived.
      if (item['id'] case final String id when id.isNotEmpty) {
        kept.removeWhere((k) => k['id'] == id);
      }
      switch (item['kind']) {
        case 'queue':
          kept.removeWhere(
            (k) =>
                k['kind'] == 'queue' &&
                k['anilist_id'] == item['anilist_id'] &&
                k['imdb'] == item['imdb'],
          );
          kept.insert(0, item);
          _tell(item, tr('Sent to you'));
        case 'airing':
          // A new episode of a show followed with /follow in Discord.
          kept.removeWhere(
            (k) =>
                k['kind'] == 'airing' &&
                k['anilist_id'] == item['anilist_id'] &&
                k['episode'] == item['episode'],
          );
          kept.insert(0, item);
          if (!_doubled(item)) _tell(item, tr('New episode'));
        case 'notice':
          kept.insert(0, item);
          if (!_doubled(item)) _tell(item, tr('From Discord'));
        case 'setting':
          if (item['key'] == 'DevBuilds') {
            await store.set('DevBuilds', item['value'] == 'true');
          }
      }
    }
    if (closed || epoch != _epoch) throw StateError(tr('Profile closed'));
    await store.set('DiscordInbox', kept.take(50).toList());
    notifyListeners();
  }

  Future<void> refreshNews() async {
    final old = store.value('DiscordNews');
    final at = old is Map
        ? DateTime.tryParse(old['fetched_at'] as String? ?? '')
        : null;
    if (at != null && now().difference(at) < const Duration(hours: 6)) return;
    try {
      final r = viaAccount
          ? await _accountRequest('GET', '/v1/news')
          : await request('GET', '/v1/news', authenticated: false);
      if (!closed) {
        await store.set('DiscordNews', {
          ...r,
          'fetched_at': now().toUtc().toIso8601String(),
        });
      }
    } catch (e) {
      _error(e);
    }
  }

  bool ratingWanted(Anime anime, double score) {
    if (!linked ||
        anime.isAdult ||
        anime.id <= 0 ||
        !score.isFinite ||
        score < 0 ||
        score > 10 ||
        store.text('DiscordShareRatings').trim().toLowerCase() == 'never') {
      return false;
    }
    final news = store.value('DiscordNews');
    final at = news is Map
        ? DateTime.tryParse(news['fetched_at'] as String? ?? '')
        : null;
    return !(at != null &&
        now().difference(at) < const Duration(hours: 24) &&
        news['score_sharing'] == false);
  }

  Future<String> shareRating(
    Anime anime,
    double score, {
    String text = '',
  }) async {
    if (!ratingWanted(anime, score)) {
      throw StateError(tr('Score sharing unavailable'));
    }
    final r = await request(
      'POST',
      '/v1/rating',
      body: {
        'anilist_id': anime.id,
        'score': score,
        if (text.trim().isNotEmpty) 'text': clipRunes(text.trim(), 300),
      },
    );
    return r['url'] as String? ?? '';
  }

  Future<void> reportProvider(
    String provider,
    bool ok,
    String kind,
    String error,
  ) async {
    if (!linked || !const ['search', 'episode', 'playback'].contains(kind)) {
      return;
    }
    final s = _reports.putIfAbsent(provider, _ProviderReport.new);
    if (ok &&
            s.sent &&
            s.ok &&
            s.okAt != null &&
            now().difference(s.okAt!) < const Duration(hours: 1) ||
        !ok && (s.sent && !s.ok || s.failures >= 3)) {
      return;
    }
    s.sent = true;
    s.ok = ok;
    if (ok) {
      s.okAt = now();
    } else {
      s.failures++;
    }
    try {
      await request(
        'POST',
        '/v1/provider-report',
        body: {
          'provider': provider,
          'ok': ok,
          'kind': kind,
          if (!ok && error.isNotEmpty) 'error': cleanProviderError(error),
        },
      );
    } catch (e) {
      _error(e);
    }
  }

  void _error(Object e) {
    if (!closed) {
      logCaught('discord', e);
      lastError = errorMessage(e);
      notifyListeners();
    }
  }

  Future<void> close() async {
    if (closed) return;
    _epoch++;
    _inboxTimer?.cancel();
    await stopWatching();
    if (_linkWrites != null) await _linkWrites;
    closed = true;
    _watchTimer?.cancel();
    super.dispose();
  }
}
