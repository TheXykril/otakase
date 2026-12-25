import 'dart:io';

import '../host.dart';

/// Saves [png] in Pictures/Otakase on a computer, under [name] and the time.
Future<File> savePicture(String name, List<int> png) async {
  final home =
      Host.environment['HOME'] ?? Host.environment['USERPROFILE'] ?? '.';
  final dir = Directory(
    '$home${Host.pathSeparator}Pictures'
    '${Host.pathSeparator}Otakase',
  );
  await dir.create(recursive: true);
  final safe = name.replaceAll(RegExp(r'[^\w\- ]+'), '').trim();
  final stamp = DateTime.now()
      .toIso8601String()
      .replaceAll(RegExp(r'[:.]'), '-')
      .substring(0, 19);
  final file = File(
    '${dir.path}${Host.pathSeparator}${safe.isEmpty ? 'otakase' : safe} $stamp.png',
  );
  return file.writeAsBytes(png);
}
