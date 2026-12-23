import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'data/app_log.dart';

// The full mpv libraries check HTTPS certificates, but their TLS library cannot
// read Android's certificate store, so every https stream failed. Collect the
// system and user-added CAs into one PEM file that mpv can load.
//
// An older Android (a TV on Android 9) has no newer roots at all, such as
// ISRG Root X2 that Let's Encrypt's current chains end at: the core found
// film and series copies but the player could not load one of them. The
// Mozilla roots the core ships are added to the file, and to Dart's own
// checks, so the player trusts what the core trusts.
const _caDirs = [
  '/apex/com.android.conscrypt/cacerts',
  '/system/etc/security/cacerts',
  '/data/misc/user/0/cacerts-added',
];
final _pem = RegExp(
  r'-----BEGIN CERTIFICATE-----[\s\S]+?-----END CERTIFICATE-----',
);

Future<Map<String, String>>? _options;

/// Whether the file was built without the roots [tlsOptions] was asked to
/// add, because the core did not answer.
bool _incomplete = false;

/// mpv properties that point certificate checks at the device's CAs. Empty
/// when no certificates could be read.
///
/// The file is built once and used again while it is whole: Android clears
/// the cache folder when storage runs low (a TV often has little), and the
/// core may have been too busy to give its roots. Kept as they were, either
/// would leave the player unable to load any stream until a restart.
///
/// [bundled] gives the roots shipped with the app as PEM; empty or failing
/// leaves the device's alone.
Future<Map<String, String>> tlsOptions({
  List<String> dirs = _caDirs,
  Directory? cache,
  Future<String> Function()? bundled,
  bool trustInDart = false,
}) async {
  // The browser plays the stream itself and has its own certificates.
  if (kIsWeb) return const {};
  final known = _options;
  if (known != null) {
    final options = await known;
    final path = options['tls-ca-file'];
    final whole = path != null && !_incomplete && await File(path).exists();
    // Another caller may have started a new build meanwhile.
    if (whole || !identical(_options, known)) return await _options!;
  }
  return await (_options = _build(
    dirs,
    cache ?? Directory.systemTemp,
    bundled,
    trustInDart,
  ));
}

Future<Map<String, String>> _build(
  List<String> dirs,
  Directory cache,
  Future<String> Function()? bundled,
  bool trustInDart,
) async {
  final certs = <String>{};
  _incomplete = bundled != null;
  for (final path in dirs) {
    try {
      final dir = Directory(path);
      if (!await dir.exists()) continue;
      await for (final f in dir.list()) {
        if (f is! File) continue;
        try {
          certs.addAll(
            _pem.allMatches(await f.readAsString()).map((m) => m[0]!),
          );
        } catch (caught) {
          logCaught('tls_ca', caught);
          /* An unreadable entry is skipped. */
        }
      }
    } catch (caught) {
      logCaught('tls_ca', caught);
      /* A missing or private folder is skipped. */
    }
  }
  if (bundled != null) {
    try {
      final pem = await bundled();
      final roots = _pem.allMatches(pem).map((m) => m[0]!).toList();
      certs.addAll(roots);
      if (roots.isNotEmpty) _incomplete = false;
      if (trustInDart && roots.isNotEmpty) {
        // Quality lists and other fetches made in Dart check the same way.
        try {
          SecurityContext.defaultContext.setTrustedCertificatesBytes(
            utf8.encode(roots.join('\n')),
          );
        } catch (caught) {
          logCaught('tls_ca', caught);
          /* Dart keeps the device's roots. */
        }
      }
    } catch (caught) {
      logCaught('tls_ca', caught);
      /* Without the core's roots the device's stay. */
    }
  }
  if (certs.isEmpty) return const {};
  try {
    final file = File('${cache.path}/otakase-cacert.pem');
    await file.writeAsString('${certs.join('\n')}\n', flush: true);
    return {'tls-ca-file': file.path};
  } catch (caught) {
    logCaught('tls_ca', caught);
    return const {};
  }
}

/// Forget the cached options. Tests only.
void resetTlsOptions() {
  _options = null;
  _incomplete = false;
}
