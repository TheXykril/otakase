import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_log.dart';
import '../core.dart';
import '../desktop/desktop_core.dart';
import 'models.dart';
import '../host.dart';
import '../words/words.dart';

/// Marks a download as [DownloadItem.packed].
const packedMeta = {'packed': true};

/// An episode or a film saved for watching offline.
class DownloadItem {
  DownloadItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.label,
    required this.base,
    this.poster = '',
    this.path = '',
    this.state = 'queued',
    this.bytes = 0,
    this.total = 0,
    this.parts = 0,
    this.partsTotal = 0,
    this.error = '',
    this.created = 0,
    this.subtitles = const [],
    this.coreId = 0,
    this.meta = const {},
  });

  /// anime, movie or show.
  final String kind;
  final String id, title, label, base, poster;
  String path, state, error;
  int bytes, total, parts, partsTotal, created, coreId;

  /// Saved subtitle files beside the video, as {path, label, language}.
  List<Json> subtitles;

  /// What was saved, so playing it offline still counts on the trackers:
  /// {anime, episode} for an anime episode, {title, season, episode,
  /// runtime} for a film or series episode. Empty for older downloads.
  final Json meta;

  /// Saved by a bento, which deletes it once it was watched.
  bool get packed => meta['packed'] == true;
  bool get running => state == 'running' || state == 'queued';

  /// Stopped by the viewer to go on later.
  bool get paused => state == 'paused';
  bool get done => state == 'done';
  double get progress => partsTotal > 0
      ? parts / partsTotal
      : total > 0
      ? (bytes / total).clamp(0, 1).toDouble()
      : 0;

  /// "Severance S1 E4", "Frieren, episode 7" or the name of a film.
  String get name {
    final episode = number(meta['episode']);
    return meta['anime'] is Map && episode > 0
        ? tr('{title}, episode {episode}', {'title': title, 'episode': episode})
        : kind == 'movie' || label.isEmpty
        ? title
        : '$title $label';
  }

  factory DownloadItem.fromJson(Json j) => DownloadItem(
    id: j['id'] as String? ?? '',
    kind: j['kind'] as String? ?? 'anime',
    title: j['title'] as String? ?? '',
    label: j['label'] as String? ?? '',
    base: j['base'] as String? ?? '',
    poster: j['poster'] as String? ?? '',
    path: j['path'] as String? ?? '',
    state: j['state'] as String? ?? 'failed',
    bytes: number(j['bytes']),
    total: number(j['total']),
    parts: number(j['parts']),
    partsTotal: number(j['parts_total']),
    error: j['error'] as String? ?? '',
    created: number(j['created']),
    subtitles: (j['subtitles'] as List? ?? [])
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList(),
    meta: (j['meta'] as Map?)?.cast<String, dynamic>() ?? const {},
  );
  Json toJson() => {
    'id': id,
    'kind': kind,
    'title': title,
    'label': label,
    'base': base,
    'poster': poster,
    'path': path,
    'state': state,
    'bytes': bytes,
    'total': total,
    'parts': parts,
    'parts_total': partsTotal,
    'error': error,
    'created': created,
    'subtitles': subtitles,
    if (meta.isNotEmpty) 'meta': meta,
  };
}

/// [error] in plain words. Older cores passed a bare HTTP status through
/// ("the server answered 429"); those read like the current wording.
String downloadErrorText(String error) {
  final status = int.tryParse(
    RegExp(r'^the server answered (\d+)$').firstMatch(error)?.group(1) ?? '',
  );
  if (status == null) return error.isEmpty ? tr('Failed') : trHeard(error);
  return switch (status) {
    429 => tr('The source is busy. Try again in a few minutes.'),
    401 || 403 => tr(
      'The source refused the download. Try again, or download from another copy.',
    ),
    404 || 410 => tr(
      'The source no longer has this copy. Try again to find another one.',
    ),
    >= 500 => tr('The source is having trouble. Try again later.'),
    _ => tr(
      'The source did not send the video (error {status}). Try again later.',
      {'status': status},
    ),
  };
}

String _cleanName(String name) => name
    .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .replaceAll(RegExp(r'[. ]+$'), '');

/// A file name that every system accepts, with [label] after it. A long
/// name is cut before the label, so two episodes never share a file, and by
/// its size on disk, where a Japanese letter takes three bytes.
String safeFileName(String name, {String label = ''}) {
  final cleaned = _cleanName(name), tail = _cleanName(label);
  final end = tail.isEmpty ? '' : ' - $tail';
  final kept = StringBuffer();
  var room = 180 - utf8.encode(end).length;
  for (final rune in cleaned.runes.take(120)) {
    final letter = String.fromCharCode(rune);
    room -= utf8.encode(letter).length;
    if (room < 0) break;
    kept.write(letter);
  }
  final short = _cleanName('$kept');
  return '${short.isEmpty ? 'Otakase' : short}$end';
}

/// Saves streams to the device through the core and keeps the list of saved
/// files. The list is the device's, shared by its profiles.
class DownloadManager extends ChangeNotifier {
  DownloadManager({
    required this.core,
    required this.preferences,
    required this.client,
    Future<String> Function()? folder,
  }) : _folder = folder ?? defaultDownloadFolder {
    _read();
  }
  final CoreClient core;
  final SharedPreferences preferences;
  final http.Client client;
  final Future<String> Function() _folder;
  final List<DownloadItem> items = [];
  Timer? _poll;
  bool _disposed = false, _refreshing = false;
  static const key = 'downloads.v1';

  void _read() {
    try {
      for (final j in (jsonDecode(
        preferences.getString(key) ?? '[]',
      ) as List).whereType<Map>()) {
        final item = DownloadItem.fromJson(j.cast<String, dynamic>());
        // A download the app was closed during stops there; the part file
        // is kept, so starting it again resumes where it can.
        if (item.running) {
          item.state = 'failed';
          item.error = tr('Stopped when the app closed.');
        }
        items.add(item);
      }
    } catch (caught) {
      logCaught('downloads', caught);
      /* A damaged list starts empty; the files stay on disk. */
    }
  }

  Future<void> _persist() => preferences.setString(
    key,
    jsonEncode([for (final i in items) i.toJson()]),
  );

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    super.dispose();
  }

  DownloadItem? find(String id) => items.where((i) => i.id == id).firstOrNull;

  /// Starts saving [stream]. [id] names what it is, such as
  /// anime:al:21:ep3, so the same episode is not saved twice.
  Future<DownloadItem> start({
    required String id,
    required String kind,
    required String title,
    required String label,
    required ResolvedStream stream,
    String poster = '',
    int quality = 0,
    Json meta = const {},
  }) async {
    if (stream.torrent) {
      throw CoreFailure(
        'unsupported',
        tr('Torrent copies cannot be downloaded yet. Try another copy.'),
      );
    }
    final existing = find(id);
    if (existing != null && (existing.running || existing.done)) {
      return existing;
    }
    final folder = await _folder();
    final name = safeFileName(title, label: label);
    final dir = '$folder${Host.pathSeparator}${safeFileName(title)}';
    // The sub and the dub of an episode have the same name; the second one
    // gets a number.
    var base = '$dir${Host.pathSeparator}$name';
    for (var n = 2; items.any((i) => i.id != id && i.base == base); n++) {
      base = '$dir${Host.pathSeparator}$name ($n)';
    }
    final headers = Map<String, String>.of(stream.headers);
    if (stream.referrer.isNotEmpty) headers['Referer'] = stream.referrer;
    final d = await core.request({
      'operation': 'download_start',
      'url': stream.url,
      'headers': headers,
      'hls': stream.hls,
      'path': base,
      'quality': quality,
    });
    final item = DownloadItem(
      id: id,
      kind: kind,
      title: title,
      label: label,
      base: base,
      poster: poster,
      state: 'running',
      created: DateTime.now().millisecondsSinceEpoch,
      coreId: number(d['id']),
      meta: meta,
    );
    items.removeWhere((i) => i.id == id);
    items.insert(0, item);
    _notify();
    await _persist();
    unawaited(_saveSubtitles(item, stream, headers));
    _poll ??= Timer.periodic(const Duration(seconds: 1), (_) => refresh());
    return item;
  }

  /// Copies the stream's subtitles next to the video: local files as they
  /// are, web ones fetched now while their links still work.
  Future<void> _saveSubtitles(
    DownloadItem item,
    ResolvedStream stream,
    Map<String, String> headers,
  ) async {
    final saved = <Json>[];
    var n = 0;
    for (final track in stream.subtitles.take(6)) {
      final url = track['url'] as String? ?? '';
      if (url.isEmpty) continue;
      final language = track['language'] as String? ?? '';
      final ext =
          RegExp(
            r'\.(srt|vtt|ass|ssa)(\?|$)',
            caseSensitive: false,
          ).firstMatch(url)?.group(1)?.toLowerCase() ??
          'srt';
      final path =
          '${item.base}.${n++}${language.isEmpty ? '' : '.${safeFileName(language)}'}.$ext';
      try {
        if (url.startsWith('http')) {
          final response = await client
              .get(Uri.parse(url), headers: headers)
              .timeout(const Duration(seconds: 20));
          if (response.statusCode != 200) continue;
          await File(path).writeAsBytes(response.bodyBytes);
        } else {
          await File(url.replaceFirst('file://', '')).copy(path);
        }
        saved.add({
          'path': path,
          'label': track['label'] as String? ?? language,
          'language': language,
        });
      } catch (caught) {
        logCaught('downloads', caught);
        /* The video is still worth having without this track. */
      }
    }
    item.subtitles = saved;
    await _persist();
  }

  Future<void> refresh() async {
    // On a slow device an answer can take longer than the timer. A second
    // one would find a download that just finished gone from the core.
    if (_refreshing) return;
    _refreshing = true;
    try {
      await _refresh();
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _refresh() async {
    final running = items.where((i) => i.running && i.coreId > 0).toList();
    if (running.isEmpty) {
      _poll?.cancel();
      _poll = null;
      return;
    }
    Json d;
    try {
      d = await core.request({
        'operation': 'download_status',
      }, timeout: const Duration(seconds: 5));
    } catch (caught) {
      logCaught('downloads', caught);
      return;
    }
    final byId = {
      for (final s in (d['downloads'] as List? ?? []).whereType<Map>())
        number(s['id']): s.cast<String, dynamic>(),
    };
    var changed = false;
    for (final item in running) {
      // Paused while the core was asked.
      if (!item.running) continue;
      final s = byId[item.coreId];
      if (s == null) {
        item.state = 'failed';
        item.error = tr('The download stopped.');
        changed = true;
        continue;
      }
      item
        ..bytes = number(s['bytes'])
        ..total = number(s['total'])
        ..parts = number(s['parts'])
        ..partsTotal = number(s['parts_total']);
      final state = s['state'] as String? ?? 'running';
      if (state != 'running') {
        item.state = state;
        item.error = s['error'] as String? ?? '';
        item.path = s['path'] as String? ?? '';
        changed = true;
        unawaited(
          core
              .request({'operation': 'download_forget', 'id': item.coreId})
              .then((_) {}, onError: (_) {}),
        );
      }
    }
    _notify();
    if (changed) await _persist();
  }

  /// How many bytes still fit on the device, or null when it cannot tell.
  Future<int?> freeSpace() async {
    try {
      final d = await core.request({
        'operation': 'download_space',
        'path': await _folder(),
      }, timeout: const Duration(seconds: 5));
      return number(d['free']);
    } catch (caught) {
      logCaught('downloads', caught);
      return null;
    }
  }

  /// Stops [item] and keeps what is saved of it. Starting it again goes on
  /// from there.
  Future<void> pause(DownloadItem item) async {
    if (!item.running) return;
    item.state = 'paused';
    _notify();
    await _stop(item);
    await _persist();
  }

  Future<void> _stop(DownloadItem item) async {
    if (item.coreId <= 0) return;
    try {
      await core.request({'operation': 'download_cancel', 'id': item.coreId});
    } catch (caught) {
      logCaught('downloads', caught);
      /* The list goes on without it. */
    }
  }

  /// Stops the download if it is running, then deletes the item and its
  /// files.
  Future<void> remove(DownloadItem item) async {
    if (item.running) await _stop(item);
    items.remove(item);
    _notify();
    await _persist();
    final dir = Directory(File(item.base).parent.path);
    // The dot keeps "Episode 1" from taking "Episode 10" along.
    final prefix = '${File(item.base).uri.pathSegments.last}.';
    try {
      await for (final f in dir.list()) {
        final name = f.uri.pathSegments.last;
        if (f is File && name.startsWith(prefix)) await f.delete();
      }
      if (await dir.exists() && await dir.list().isEmpty) await dir.delete();
    } catch (caught) {
      logCaught('downloads', caught);
      /* Files the system holds open go when it lets them. */
    }
  }
}

/// The folder downloads go to: the app's own Movies folder on Android, the
/// viewer's Videos folder on a desktop.
Future<String> defaultDownloadFolder() async {
  if (Host.android) {
    final dir = await CoreClient.channel.invokeMethod<String>('downloadsDir');
    if (dir == null) throw CoreFailure('storage', tr('No download folder.'));
    return dir;
  }
  final home = Host.environment[Host.windows ? 'USERPROFILE' : 'HOME'] ?? '';
  final sep = Host.pathSeparator;
  if (isDesktop && home.isNotEmpty) {
    final videos = Directory('$home$sep${Host.macOS ? 'Movies' : 'Videos'}');
    return '${videos.path}${sep}Otakase';
  }
  return '${Directory.systemTemp.path}${sep}Otakase';
}
