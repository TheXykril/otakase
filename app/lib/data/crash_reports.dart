import 'package:flutter/services.dart';

import 'app_log.dart';
import '../core.dart';
import '../desktop/desktop_core.dart' show isDesktop;

/// One time the app closed on an error, as Diagnostics shows it.
class CrashEntry {
  const CrashEntry({required this.reason, this.at, this.text = ''});

  /// What happened, in a few plain words ("crash", "out of memory").
  final String reason;
  final DateTime? at;

  /// The report itself, sent along with a problem report. Can be empty.
  final String text;
}

/// What Diagnostics knows about crashes: times the app closed and errors the
/// core caught without closing it.
class CrashReports {
  const CrashReports({
    this.entries = const [],
    this.recovered = '',
    this.closes = '',
  });

  /// Newest first.
  final List<CrashEntry> entries;
  final String recovered;

  /// Every time Android remembers the app closing, errors or not, one a line.
  final String closes;

  bool get isEmpty => entries.isEmpty && recovered.isEmpty;

  static const _device = MethodChannel('otakase/device');

  static Future<CrashReports> load(CoreClient core) async {
    final entries = <CrashEntry>[];
    var recovered = '', closes = '';
    try {
      final d = await core.request({'operation': 'crash_report'});
      final fatal = d['fatal'] as String? ?? '';
      if (fatal.isNotEmpty) {
        entries.add(
          CrashEntry(
            reason: 'core error',
            at: DateTime.tryParse(d['fatal_at'] as String? ?? '')?.toLocal(),
            text: fatal,
          ),
        );
      }
      recovered = d['recovered'] as String? ?? '';
    } catch (caught) {
      logCaught('crash_reports', caught);
    }
    if (!isDesktop) {
      try {
        final d = await _device.invokeMapMethod<String, dynamic>('crashReport');
        final java = d?['java'] as String?;
        if (java != null && java.isNotEmpty) {
          entries.add(
            CrashEntry(
              reason: 'app error',
              at: _time(d?['javaAt']),
              text: java,
            ),
          );
        }
        closes = [
          for (final c in (d?['closes'] as List?) ?? const [])
            if (c is Map) '${_time(c['at'])?.toUtc()}  ${c['text']}',
        ].join('\n');
        for (final e in (d?['exits'] as List?) ?? const []) {
          if (e is! Map) continue;
          final description = e['description'] as String? ?? '';
          final trace = e['trace'] as String? ?? '';
          entries.add(
            CrashEntry(
              reason: e['reason'] as String? ?? 'closed',
              at: _time(e['at']),
              text: [description, trace].where((s) => s.isNotEmpty).join('\n'),
            ),
          );
        }
      } catch (caught) {
        logCaught('crash_reports', caught);
      }
    }
    entries.sort(
      (a, b) => (b.at ?? DateTime(0)).compareTo(a.at ?? DateTime(0)),
    );
    return CrashReports(entries: entries, recovered: recovered, closes: closes);
  }

  /// Forgets the saved reports.
  static Future<void> clear(CoreClient core) async {
    try {
      await core.request({'operation': 'crash_report', 'clear': true});
    } catch (caught) {
      logCaught('crash_reports', caught);
    }
    if (!isDesktop) {
      try {
        await _device.invokeMethod<void>('clearCrashReport');
      } catch (caught) {
        logCaught('crash_reports', caught);
      }
    }
  }

  /// Everything as plain text, for the log of a problem report.
  String get text {
    final out = StringBuffer();
    for (final e in entries) {
      out.writeln('== ${e.reason}${e.at == null ? '' : ' at ${e.at}'}');
      if (e.text.isNotEmpty) out.writeln(e.text);
      out.writeln();
    }
    if (recovered.isNotEmpty) {
      out.writeln('== caught without closing');
      out.writeln(recovered);
    }
    if (closes.isNotEmpty) {
      out.writeln('== every close Android remembers');
      out.writeln(closes);
    }
    return out.toString().trim();
  }

  static DateTime? _time(Object? ms) =>
      ms is num ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : null;
}
