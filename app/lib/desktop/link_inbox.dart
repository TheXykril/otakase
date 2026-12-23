import 'dart:async';
import 'dart:io';

import '../data/app_log.dart';
import '../host.dart';
import 'file_lock.dart';

/// Windows and Linux start a new process for every otakase:// link. The app
/// that is already open owns the inbox, so the new process leaves the link
/// there and quits instead of opening a second window.
class LinkInbox {
  LinkInbox._(this._lock, this._directory);

  final RandomAccessFile _lock;
  final Directory _directory;
  StreamSubscription<FileSystemEvent>? _events;

  static File _link(Directory d) => File('${d.path}${Host.pathSeparator}link');

  /// The inbox under [support], or null when another process owns it. That
  /// one then gets [link].
  static Future<LinkInbox?> open(Directory support, {String? link}) async {
    final directory = await Directory(
      '${support.path}${Host.pathSeparator}links',
    ).create(recursive: true);
    final lock = await lockFile(
      File('${directory.path}${Host.pathSeparator}lock'),
    );
    if (lock != null) {
      // Left for an app that closed before it could read it.
      final old = _link(directory);
      if (await old.exists()) await old.delete();
      return LinkInbox._(lock, directory);
    }
    if (link != null) {
      // Renamed into place, so the owner never reads half of it.
      final part = File('${_link(directory).path}.$pid');
      await part.writeAsString(link, flush: true);
      await part.rename(_link(directory).path);
    }
    return null;
  }

  /// Calls [onLink] with each link another process leaves.
  void listen(void Function(String link) onLink) {
    _events = _directory.watch().listen(
      (_) => _read(onLink),
      onError: (Object e) => logCaught('links', e),
    );
    // One may have come in before the watch began.
    _read(onLink);
  }

  void _read(void Function(String link) onLink) {
    final file = _link(_directory);
    try {
      if (!file.existsSync()) return;
      final link = file.readAsStringSync();
      file.deleteSync();
      onLink(link);
    } on FileSystemException catch (e) {
      logCaught('links', e);
    }
  }

  Future<void> close() async {
    await _events?.cancel();
    await _lock.close();
  }
}
