import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../core.dart';
import 'log_privacy.dart';
import 'models.dart';

/// What the app did, kept in two small files that survive a crash. Every
/// line is written at once and with private data already taken out (see
/// [scrubLog]). It leaves the device only in a report the viewer sends.
class AppLog {
  AppLog({this.maxBytes = 160 * 1024, DateTime Function()? now})
    : now = now ?? DateTime.now;
  static AppLog instance = AppLog();

  /// Where the log moves to the older file, so at most twice this is kept.
  final int maxBytes;
  final DateTime Function() now;

  Directory? _dir;
  String _name = 'app';
  RandomAccessFile? _file;
  int _size = 0;

  /// Lines from before the files opened, or all of them where there are none.
  final _waiting = <String>[];
  final _repeats = <String, ({DateTime at, int count})>{};

  static const _names = ['app', 'launcher'];

  /// Starts writing under [dir]. The desktop launcher is its own process, so
  /// it keeps its own files by [name].
  void open(Directory dir, {String name = 'app'}) {
    try {
      dir.createSync(recursive: true);
      _dir = dir;
      _name = name;
      _openFile();
    } catch (_) {
      _file = null;
      return;
    }
    final early = _waiting.toList();
    _waiting.clear();
    early.forEach(_write);
  }

  File _at(String name, {bool old = false}) =>
      File('${_dir!.path}${Platform.pathSeparator}$name${old ? '.1' : ''}.log');

  void _openFile() {
    final file = _file = _at(_name).openSync(mode: FileMode.append);
    _size = file.lengthSync();
  }

  /// Adds one line. The same line again within a minute is only counted.
  void add(String area, String text) {
    final clean = scrubLog(text.trim());
    final key = '$area: $clean';
    final at = now();
    final last = _repeats[key];
    if (last != null && at.difference(last.at) < const Duration(minutes: 1)) {
      _repeats[key] = (at: last.at, count: last.count + 1);
      return;
    }
    if (_repeats.length > 200) _repeats.clear();
    _repeats[key] = (at: at, count: 0);
    final more = last == null || last.count == 0
        ? ''
        : ' (and ${last.count} more like it)';
    final stamp = at.toUtc().toIso8601String().replaceFirst('T', ' ');
    final cut = clean.length > 4000 ? '${clean.substring(0, 4000)}…' : clean;
    _write('${stamp.substring(0, 23)} $area: $cut$more\n');
  }

  void _write(String line) {
    if (_file == null) {
      _waiting.add(line);
      if (_waiting.length > 400) _waiting.removeAt(0);
      return;
    }
    try {
      if (_size > maxBytes) {
        _file!.closeSync();
        _file = null;
        final old = _at(_name, old: true);
        if (old.existsSync()) old.deleteSync();
        _at(_name).renameSync(old.path);
        _openFile();
      }
      final before = _file!.positionSync();
      _file!.writeStringSync(line);
      _size += _file!.positionSync() - before;
    } catch (_) {
      // A full disk must not stop the app.
      _file = null;
    }
  }

  /// Everything kept, oldest first. The launcher's part comes before.
  String read() {
    if (_dir == null) return _waiting.join();
    final out = StringBuffer();
    for (final name in _names.reversed) {
      final part = StringBuffer();
      for (final old in [true, false]) {
        try {
          final file = _at(name, old: old);
          if (file.existsSync()) {
            part.write(
              utf8.decode(file.readAsBytesSync(), allowMalformed: true),
            );
          }
        } catch (_) {
          /* The other parts still help. */
        }
      }
      if (part.isEmpty) continue;
      if (name != 'app') out.writeln('-- $name');
      out.write(part);
      if (name != 'app') out.writeln('-- app');
    }
    out.write(_waiting.join());
    return out.toString();
  }

  void close() {
    try {
      _file?.closeSync();
    } catch (_) {}
    _file = null;
    _dir = null;
  }
}

/// Adds a line to the app log.
void appLog(String area, String text) => AppLog.instance.add(area, text);

/// Notes an error the app dealt with on its own, so a report still says it
/// happened.
void logCaught(String area, Object error) {
  if (error is CoreFailure && error.code == 'cancelled') return;
  appLog(area, 'caught ${_kind(error)}');
}

/// Logs an error nothing caught, with where it came from.
void logUncaught(String area, Object error, StackTrace? stack) => appLog(
  area,
  'UNCAUGHT ${_kind(error)}\n${'${stack ?? ''}'.trim().split('\n').take(25).join('\n')}',
);

String _kind(Object error) {
  // Its text quotes what was being read, which can be anything.
  if (error is FormatException) {
    return 'FormatException: ${error.message} at ${error.offset ?? '?'}';
  }
  final text = '$error';
  final type = '${error.runtimeType}';
  return text.startsWith(type) ? text : '$type: $text';
}

/// Sends every error Flutter and Dart report to the log, on top of what
/// they did before.
void logUncaughtErrors() {
  final flutter = FlutterError.onError;
  FlutterError.onError = (details) {
    logUncaught(
      'flutter',
      '${details.exceptionAsString()} (${details.context ?? 'no context'})',
      details.stack,
    );
    flutter?.call(details);
  };
  final dart = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    logUncaught('dart', error, stack);
    return dart?.call(error, stack) ?? false;
  };
}

/// Logs the app going to the background and back, and the system asking for
/// memory: both often come right before a crash.
class LifecycleLog with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      appLog('app', 'now ${state.name}, ${memoryText()}');

  @override
  void didHaveMemoryPressure() =>
      appLog('app', 'the system is low on memory, ${memoryText()}');
}

/// How much memory the app uses, for the log.
String memoryText() {
  if (kIsWeb) return 'memory unknown';
  try {
    return 'using ${ProcessInfo.currentRss >> 20} MB';
  } catch (_) {
    return 'memory unknown';
  }
}

/// An HTTP client that logs requests that failed or were refused.
class LoggedClient extends http.BaseClient {
  LoggedClient(this.area, [http.Client? inner])
    : _inner = inner ?? http.Client();
  final String area;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final clock = Stopwatch()..start();
    try {
      final response = await _inner.send(request);
      if (response.statusCode >= 400) {
        appLog(
          area,
          '${request.method} ${request.url} answered ${response.statusCode} after ${clock.elapsedMilliseconds} ms',
        );
      }
      return response;
    } catch (e) {
      appLog(
        area,
        '${request.method} ${request.url} failed after ${clock.elapsedMilliseconds} ms: ${_kind(e)}',
      );
      rethrow;
    }
  }

  @override
  void close() => _inner.close();
}

/// The core, with each request it answers and how it went in the log.
class LoggedCore extends CoreClient {
  /// Asked over and over while something runs: only their failures count.
  static const _polled = {
    'torrent',
    'cast_status',
    'cast_control',
    'download_status',
    'presence_set',
    'presence_clear',
    'crash_report',
    'core_log',
    'available',
    'movie_available',
    'providers',
    'movie_providers',
  };

  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    final operation = '${input['operation']}';
    final clock = Stopwatch()..start();
    try {
      final data = await super.request(
        input,
        onHandle: onHandle,
        scope: scope,
        timeout: timeout,
      );
      if (!_polled.contains(operation)) {
        appLog(
          'core',
          '${_asked(input)} took ${clock.elapsedMilliseconds} ms${_found(data)}',
        );
      }
      return data;
    } catch (e) {
      if (e is! CoreFailure || e.code != 'cancelled') {
        appLog(
          'core',
          '${_asked(input)} failed after ${clock.elapsedMilliseconds} ms: ${_kind(e)}',
        );
      }
      rethrow;
    }
  }

  static String _asked(Json input) => [
    '${input['operation']}',
    for (final key in ['provider', 'mode', 'show_id', 'season', 'episode'])
      if (input[key] != null) '$key=${input[key]}',
    if (input['titles'] case [final Object title, ...]) 'title="$title"',
  ].join(' ');

  /// What a match or a stream lookup came back with.
  static String _found(Json data) {
    final one = data['stream'];
    final streams = [
      ...(data['streams'] as List? ?? const []),
      if (one is Map) one['stream'] is Map ? one['stream'] : one,
    ].whereType<Map>().where((s) => s['url'] is String);
    if (streams.isNotEmpty) {
      return ', ${streams.length} streams: ${streams.take(6).map((s) => s['url']).join(' ')}';
    }
    final show = data['show'] ?? data['movie'];
    if (show is Map && show['title'] != null) {
      return ', found "${show['title']}"';
    }
    return '';
  }
}
