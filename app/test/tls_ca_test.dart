import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/tls_ca.dart';

const cert = '-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----';

void main() {
  tearDown(resetTlsOptions);

  test('device CAs are joined into one file for mpv', () async {
    final tmp = await Directory.systemTemp.createTemp('ca');
    final system = await Directory('${tmp.path}/system').create();
    // Android stores each CA as PEM followed by a text dump.
    await File('${system.path}/a.0')
        .writeAsString('$cert\nCertificate:\n  Data');
    await File('${system.path}/b.0')
        .writeAsString(cert.replaceAll('MIIB', 'MIIC'));
    final options = await tlsOptions(
      dirs: [system.path, '${tmp.path}/missing'],
      cache: tmp,
    );
    final file = File(options['tls-ca-file']!);
    final text = await file.readAsString();
    expect('BEGIN CERTIFICATE'.allMatches(text), hasLength(2));
    expect(text, isNot(contains('Certificate:')));
    await tmp.delete(recursive: true);
  });

  test('no readable CAs leave mpv defaults alone', () async {
    final tmp = await Directory.systemTemp.createTemp('ca');
    expect(await tlsOptions(dirs: ['${tmp.path}/none'], cache: tmp), isEmpty);
    await tmp.delete(recursive: true);
  });

  test('the roots shipped with the app join the device ones', () async {
    final tmp = await Directory.systemTemp.createTemp('ca');
    final system = await Directory('${tmp.path}/system').create();
    await File('${system.path}/a.0').writeAsString(cert);
    final newer = cert.replaceAll('MIIB', 'MIID');
    final options = await tlsOptions(
      dirs: [system.path],
      cache: tmp,
      bundled: () async => '$newer\n$cert\n',
    );
    final text = await File(options['tls-ca-file']!).readAsString();
    expect('BEGIN CERTIFICATE'.allMatches(text), hasLength(2));
    expect(text, contains('MIID'));
    await tmp.delete(recursive: true);
  });

  test('a core that cannot give its roots leaves the device ones', () async {
    final tmp = await Directory.systemTemp.createTemp('ca');
    final system = await Directory('${tmp.path}/system').create();
    await File('${system.path}/a.0').writeAsString(cert);
    final options = await tlsOptions(
      dirs: [system.path],
      cache: tmp,
      bundled: () async => throw Exception('no core'),
    );
    final text = await File(options['tls-ca-file']!).readAsString();
    expect('BEGIN CERTIFICATE'.allMatches(text), hasLength(1));
    await tmp.delete(recursive: true);
  });

  test('a file Android cleared from the cache is made again', () async {
    final tmp = await Directory.systemTemp.createTemp('ca');
    final system = await Directory('${tmp.path}/system').create();
    await File('${system.path}/a.0').writeAsString(cert);
    Future<Map<String, String>> options() => tlsOptions(
      dirs: [system.path],
      cache: tmp,
      bundled: () async => cert.replaceAll('MIIB', 'MIID'),
    );
    final file = File((await options())['tls-ca-file']!);
    await file.delete();
    expect((await options())['tls-ca-file'], file.path);
    expect(await file.readAsString(), contains('MIID'));
    await tmp.delete(recursive: true);
  });

  test('roots the core could not give are asked for again', () async {
    final tmp = await Directory.systemTemp.createTemp('ca');
    final system = await Directory('${tmp.path}/system').create();
    await File('${system.path}/a.0').writeAsString(cert);
    var asked = 0;
    Future<Map<String, String>> options() => tlsOptions(
      dirs: [system.path],
      cache: tmp,
      bundled: () async => ++asked == 1
          ? throw Exception('busy')
          : cert.replaceAll('MIIB', 'MIID'),
    );
    await options();
    final path = (await options())['tls-ca-file']!;
    expect(await File(path).readAsString(), contains('MIID'));
    await options();
    expect(asked, 2, reason: 'a whole file is used again');
    await tmp.delete(recursive: true);
  });
}
