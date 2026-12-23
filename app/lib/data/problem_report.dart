import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core.dart';
import '../desktop/desktop_core.dart' show isDesktop;
import '../host.dart';
import '../services.dart';
import 'account.dart' show accountHosts, unreachable;
import 'app_log.dart';
import 'crash_reports.dart';
import 'discord.dart' show appVersion, clipRunes;
import 'log_privacy.dart';
import 'models.dart';

/// A problem the viewer reports: their words, what the app is and the log.
/// The account server files it where the maintainers work, and nobody else
/// can read it.
class ProblemReport {
  ProblemReport({
    required this.title,
    required this.text,
    this.details = '',
    this.log = '',
    this.crash = false,
    this.device = '',
    String? id,
  }) : id = id ?? _newId();

  /// Stays the same when sending is tried again, so one report is filed once.
  final String id;
  final String title, text, details, log, device;
  final bool crash;

  static String _newId() => List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Json toJson() => {
    'id': id,
    'title': clipRunes(title.trim(), 100),
    'text': clipRunes(text.trim(), 4000),
    'details': clipRunes(details, 8000),
    'log': log,
    'crash': crash,
    'version': appVersion,
    'os': Host.name,
    'tv': Host.tv,
    'device': device,
  };
}

class ReportFailure implements Exception {
  const ReportFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Sends [report] and returns its number.
Future<int> sendReport(
  http.Client client,
  ProblemReport report, {
  List<String> hosts = accountHosts,
}) async {
  final body = jsonEncode(report.toJson());
  for (final host in hosts) {
    final http.Response response;
    try {
      response = await client
          .post(
            Uri.parse('$host/report'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': 'Otakase/$appVersion',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 60));
    } catch (e) {
      if (!unreachable(e)) rethrow;
      continue;
    }
    Json answer = {};
    try {
      answer = (jsonDecode(response.body) as Map).cast<String, dynamic>();
    } catch (e) {
      logCaught('report', e);
    }
    if (response.statusCode ~/ 100 == 2) return number(answer['number']);
    throw ReportFailure(
      response.statusCode == 404
          ? 'Reports cannot be sent right now. Try again later.'
          : answer['error']?.toString() ??
                'The report was not sent. Try again later.',
    );
  }
  throw const ReportFailure(
    'The report could not be sent. Check your connection and try again.',
  );
}

/// The most log text one report carries. The newest part is kept.
const maxReportLog = 240 * 1024;

/// How long one part may take; the report goes without a part that hangs.
const _partLimit = Duration(seconds: 5);

/// Everything the app and its core logged, crashes first, with the viewer's
/// own names taken out on top of what never got into the log.
Future<String> collectLog(AppServices services) async {
  final crashes = await CrashReports.load(services.core)
      .timeout(_partLimit, onTimeout: () => const CrashReports());
  var core = '';
  try {
    final d = await services.core.request({
      'operation': 'core_log',
    }, timeout: _partLimit);
    core = d['log'] as String? ?? '';
  } catch (e) {
    logCaught('report', e);
  }
  return hideNames(
    joinLogs(
      crashes: scrubLog(crashes.text),
      core: scrubLog(core),
      app: AppLog.instance.read(),
    ),
    await privateNames(services),
  );
}

/// Puts the parts together within [limit], dropping the oldest lines of the
/// core's and the app's log first.
String joinLogs({
  required String crashes,
  required String core,
  required String app,
  int limit = maxReportLog,
}) {
  final parts = <String>[];
  var left = limit;
  void part(String name, String text, int most, {bool newest = true}) {
    if (text.trim().isEmpty) return;
    final room = min(left, most);
    var kept = text.trimRight();
    if (kept.length > room) {
      if (newest) {
        kept = kept.substring(kept.length - room);
        kept = '[older lines cut]\n${kept.substring(kept.indexOf('\n') + 1)}';
      } else {
        kept = '${kept.substring(0, room)}\n[cut]';
      }
    }
    left -= kept.length;
    parts.add('===== $name =====\n$kept');
  }

  part('Crashes', crashes, limit ~/ 4, newest: false);
  part('Core', core, limit ~/ 3);
  part('App', app, limit);
  return parts.join('\n\n');
}

/// Names that say who the viewer is.
Future<Set<String>> privateNames(AppServices services) async {
  final names = <String>{
    for (final a in services.auth.accounts.values) a.username,
    services.trakt.username,
    services.discord.name,
    services.tvRemote.name,
    for (final tv in services.tvRemote.paired) tv.name,
    for (final p in services.profiles?.profiles ?? const []) p.name,
    for (final a in services.profiles?.accounts?.manager.accounts ?? const [])
      a.name,
    ?services.profiles?.accounts?.manager.device.name,
  };
  // Names the app gives by itself say nothing, and are words the log needs.
  return names
      .where(
        (n) => !RegExp(
          r'^(otakase|android( tv)?|tv|phone|computer|profile \d+)$',
          caseSensitive: false,
        ).hasMatch(n.trim()),
      )
      .toSet();
}

/// The model and system version, as Android tells them.
Future<String> deviceModel() async {
  if (isDesktop) return '';
  try {
    final d = await const MethodChannel('otakase/device')
        .invokeMapMethod<String, dynamic>('crashReport')
        .timeout(_partLimit);
    return d?['device'] as String? ?? '';
  } catch (e) {
    logCaught('report', e);
    return '';
  }
}

const _askedKey = 'crash.asked';

/// A crash worth asking about: new since the last time, recent, and one the
/// viewer saw. Android closing the app in the background is not.
CrashEntry? crashToAskAbout(
  CrashReports crashes, {
  required DateTime? asked,
  required DateTime now,
}) {
  for (final entry in crashes.entries) {
    final at = entry.at;
    if (at == null ||
        asked != null && !at.isAfter(asked) ||
        now.difference(at) > const Duration(days: 3)) {
      continue;
    }
    final seen =
        !entry.text.startsWith('Closed while') &&
            !entry.text.contains('\nClosed while') ||
        entry.text.contains('on screen');
    if (seen) return entry;
  }
  return null;
}

/// The crash to ask the viewer about now, asked only once.
Future<CrashEntry?> newCrash(
  CoreClient core,
  SharedPreferences preferences,
) async {
  final now = DateTime.now();
  final asked = preferences.getInt(_askedKey);
  final entry = crashToAskAbout(
    await CrashReports.load(core),
    asked: asked == null ? null : DateTime.fromMillisecondsSinceEpoch(asked),
    now: now,
  );
  if (entry != null) {
    await preferences.setInt(_askedKey, now.millisecondsSinceEpoch);
  }
  return entry;
}
