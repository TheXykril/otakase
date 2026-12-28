import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../playback/tizen.dart';
import 'app_updates.dart';
import '../words/words.dart';
import 'discord.dart' show appVersion;

/// Updates on Samsung TVs. A TV lets no app install a package, so an update
/// brings the app's code only and the installed package starts it instead of
/// its own (app/tizen/Brain.cs). Now and then a release needs a new package.
class TizenUpdatePlatform extends UpdatePlatform {
  @override
  String get fileName => 'otakase-samsung-tv.zip';
  @override
  String get idleText => tr('Check for a new Otakase version.');
  @override
  String get readyText => tr('Update verified. Ready to install.');
  @override
  String get installLabel => tr('Close and update');
  @override
  String get installingText => tr(
    'Installing the update… Otakase closes when it is done. Open it again to use the new version.',
  );
  @override
  String get footnote =>
      tr('Your profiles, accounts and watch progress stay on this TV.');

  Directory get _folder => Directory('${TizenPaths.data}brain');

  @override
  Future<InstalledApp> installed() async =>
      InstalledApp(appVersion, versionCode(appVersion));

  @override
  Future<File> createDownload() async =>
      File('${(await _folder.create(recursive: true)).path}/download.zip');

  @override
  Future<bool> channelAllowed() async => true;

  /// Its signature is checked when it is unpacked.
  @override
  Future<void> validate(File file, AppUpdate update) async {}

  @override
  Future<bool> install(File file, AppUpdate update) async {
    final shell = await File('${TizenPaths.resource}shell-id').readAsString();
    final problem = await TizenCore.installUpdate(
      jsonEncode({
        'file': file.path,
        'data_dir': TizenPaths.data,
        'version': update.name,
        'shell': shell.trim(),
        'running': tizenBrain?.split('/').where((s) => s.isNotEmpty).last ?? '',
      }),
    );
    if (problem.isNotEmpty) {
      throw PlatformException(
        code: 'invalid_update',
        message: '${problem[0].toUpperCase()}${problem.substring(1)}.',
      );
    }
    await file.delete();
    exit(0);
  }
}
