import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../desktop/desktop_core.dart';
import '../desktop/popups.dart';
import '../host.dart';
import 'account.dart' show accountHosts, unreachable;
import 'app_log.dart';
import 'discord.dart' show DiscordService, appVersion;
import 'models.dart';
import 'release_notes.dart';
import 'store.dart';

// Notifications from Otakase: the account server lists them
// (worker/account/src/notices.js), the open app asks about once an hour. All
// of them stay in the inbox behind the bell; the new ones also pop up, on
// phones from a job that runs twice a day (Notices.kt) and on computers while
// the app runs. TVs only have the inbox.
//
// Each one pops up once at most. An id is marked as handled before it shows,
// for the whole device and across windows and profiles, and one that is not
// recent is marked without showing: after an install or an update nobody
// gets a pile of old news.

/// Set by main(): tests and the website's demo ask for nothing.
bool noticesEnabled = false;

/// How old a notification may be and still pop up: a computer that was off
/// over the weekend still tells.
const popupAge = Duration(days: 3);

/// The same right after an install or an update.
const freshPopupAge = Duration(days: 1);

/// At most this many pop up at once; the inbox has the rest.
const popupsAtOnce = 3;

/// A phone or TV has the app behind another one, where nobody sees what it
/// would ask the server for.
bool outOfSight() =>
    Host.smallDevice &&
    switch (SchedulerBinding.instance.lifecycleState) {
      AppLifecycleState.hidden || AppLifecycleState.paused => true,
      _ => false,
    };

class Notice {
  Notice.fromJson(Json j)
    : id = j['id'] as String? ?? '',
      title = j['title'] as String? ?? '',
      text = j['text'] as String? ?? '',
      at = number(j['at']),
      expires = number(j['expires']),
      action = (j['action'] as Map?)?.cast<String, dynamic>() ?? const {};
  final String id, title, text;

  /// When it was sent and when it leaves the inbox, in milliseconds.
  final int at, expires;

  /// What its button does: kind (link, show or update), label, and url or
  /// anilist_id.
  final Json action;
  DateTime get sent => DateTime.fromMillisecondsSinceEpoch(at);
}

/// Marks a notification as handled. True for the first caller only.
typedef NoticeClaim = Future<bool> Function(String id);

/// Claims as empty files made in one step, so two windows of the app can't
/// both get one. Without the folder nothing pops up: silence beats repeats.
NoticeClaim folderClaims(Future<Directory> Function() folder) => (id) async {
  if (!RegExp(r'^[\w.-]{1,64}$').hasMatch(id)) return false;
  try {
    final dir = await folder();
    await dir.create(recursive: true);
    await File('${dir.path}${Platform.pathSeparator}$id')
        .create(exclusive: true);
    return true;
  } on PathExistsException {
    return false;
  } on FileSystemException catch (caught) {
    logCaught('notices', caught);
    return false;
  }
};

class Notices extends ChangeNotifier {
  Notices({
    required this.client,
    required this.preferences,
    required this.store,
    required this.discord,
    required this.claim,
    SystemPopups? popups,
    this.version = appVersion,
    this.behind = outOfSight,
    DateTime Function()? now,
  }) : popups = popups ?? SystemPopups.instance,
       now = now ?? DateTime.now {
    _read = (preferences.getStringList(_readKey) ?? const []).toSet();
    _removed = (preferences.getStringList(_removedKey) ?? const []).toSet();
    try {
      load(jsonDecode(preferences.getString(_listKey) ?? '[]') as List);
    } catch (caught) {
      logCaught('notices', caught);
    }
    _lookForUpdated();
  }
  final http.Client client;
  final SharedPreferences preferences;
  final AppStore store;
  final DiscordService discord;
  final NoticeClaim claim;
  final SystemPopups popups;
  final String version;
  final bool Function() behind;
  final DateTime Function() now;

  static const _listKey = 'Notices.list',
      _readKey = 'Notices.read',
      _removedKey = 'Notices.removed',
      _versionKey = 'Notices.version',
      _askedKey = 'Notices.asked',
      _updatedKey = 'Notices.updated';
  static const _device = MethodChannel('otakase/device');
  static const every = Duration(hours: 1);

  List<Notice> _items = const [];
  late Set<String> _read, _removed;
  Timer? _timer;
  DateTime? _checked;
  Future<void>? _running;
  bool _closed = false;

  /// Shows a line in the app when the system can't show a pop-up.
  void Function(String text)? fallback;

  List<Notice> get items {
    final at = now().millisecondsSinceEpoch;
    return [
      for (final n in _items)
        if (n.expires > at && !_removed.contains(n.id)) n,
    ];
  }

  /// Takes the ones called [ids] out of the inbox, or puts them back.
  Future<void> remove(Set<String> ids, {bool back = false}) async {
    back
        ? _removed.removeAll(ids)
        : _removed.addAll([
            for (final n in _items)
              if (ids.contains(n.id)) n.id,
          ]);
    if (!_closed) notifyListeners();
    await preferences.setStringList(_removedKey, _removed.toList());
  }

  /// The same for the news of the version that runs.
  void removeUpdated({bool back = false}) {
    _saveUpdated({..._updated, 'removed': !back});
    if (!_closed) notifyListeners();
  }

  bool isRead(Notice n) => _read.contains(n.id);
  int get unread =>
      items.where((n) => !isRead(n)).length + (updatedUnread ? 1 : 0);

  /// How long the news of a new version stays behind the bell.
  static const updatedKept = Duration(days: 14);

  Json _updated = const {};

  /// What the version that runs brought.
  String get changes => _updated['notes'] as String? ?? '';

  /// Keeps [notes] on the version that runs, which is no news without them.
  void learnChanges(String notes) {
    if (_updated['version'] != version ||
        notes == changes ||
        releaseNotes(notes).isEmpty) {
      return;
    }
    _saveUpdated({..._updated, 'notes': notes});
    if (!_closed) notifyListeners();
  }

  /// When this device got the version it runs, while that is news and there
  /// is something to read about it.
  DateTime? get updated {
    final at = DateTime.fromMillisecondsSinceEpoch(number(_updated['at']));
    return _updated['version'] == version &&
            _updated['removed'] != true &&
            changes.isNotEmpty &&
            now().difference(at) < updatedKept
        ? at
        : null;
  }

  bool get updatedUnread => updated != null && _updated['read'] != true;

  /// Notes a version that took the place of the one before it.
  void _lookForUpdated() {
    try {
      _updated = jsonDecode(preferences.getString(_updatedKey) ?? '{}') as Json;
    } catch (caught) {
      logCaught('notices', caught);
    }
    final before = preferences.getString(_versionKey);
    if (before == null ||
        before == version ||
        _updated['version'] == version ||
        version.startsWith('0.0.')) {
      return;
    }
    _saveUpdated({'version': version, 'at': now().millisecondsSinceEpoch});
  }

  void _saveUpdated(Json updated) {
    _updated = updated;
    unawaited(preferences.setString(_updatedKey, jsonEncode(updated)));
  }

  @visibleForTesting
  void load(List list) => _items = [
    for (final j in list.whereType<Map>())
      if (Notice.fromJson(j.cast<String, dynamic>()) case final n
          when n.id.isNotEmpty && n.title.isNotEmpty)
        n,
  ];

  /// Checks now and every hour from here on, except out of sight.
  void start() {
    if (_closed || _timer != null) return;
    _timer = Timer.periodic(every, (_) {
      if (!behind()) unawaited(refresh());
    });
    unawaited(refresh());
  }

  /// The app came back to the front.
  void resumed() {
    if (_timer == null) return;
    final last = _checked;
    if (last == null ||
        now().difference(last).abs() > const Duration(minutes: 15)) {
      unawaited(refresh());
    }
  }

  String get _query => Uri(
    queryParameters: {
      'os': Host.tv ? 'tv' : Host.name,
      'v': version,
      // A build made by hand has no version to compare.
      if (store.flag('CheckUpdates') && !version.startsWith('0.0.'))
        'updates': '1',
      if (store.flag('DevBuilds')) 'dev': '1',
    },
  ).query;

  Future<Json> _fetch() async {
    final path = '/v1/notices?$_query';
    if (discord.viaAccount) {
      // Signed in, the answer has the tests sent to this account too.
      try {
        return await discord.request('GET', path);
      } catch (caught) {
        logCaught('notices', caught);
      }
    }
    Object? failed;
    for (final host in accountHosts) {
      try {
        final r = await client
            .get(
              Uri.parse('$host$path'),
              headers: {
                'Accept': 'application/json',
                'User-Agent': 'Otakase/$appVersion',
              },
            )
            .timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) {
          throw HttpException('Notifications: status ${r.statusCode}');
        }
        return (jsonDecode(utf8.decode(r.bodyBytes)) as Map)
            .cast<String, dynamic>();
      } catch (e) {
        failed = e;
        if (!unreachable(e)) break;
      }
    }
    throw failed ?? StateError('No server');
  }

  /// Asks for the list and pops up what is new. Failures wait for the next
  /// time.
  Future<void> refresh() =>
      _running ??= _refresh().whenComplete(() => _running = null);

  Future<void> _refresh() async {
    try {
      final answer = await _fetch();
      final list = answer['notices'];
      if (_closed || list is! List) return;
      _checked = now();
      load(list);
      // By the server's clock: the device's own can be wrong.
      final clock = number(answer['now']);
      final at = clock > 0 ? clock : now().millisecondsSinceEpoch;
      await preferences.setString(_listKey, jsonEncode(list));
      if (preferences.getString(_versionKey) == null) {
        // A fresh install has read what was sent before it.
        _read.addAll([
          for (final n in _items)
            if (at - n.at > freshPopupAge.inMilliseconds) n.id,
        ]);
      }
      // Only what is still listed needs remembering.
      final ids = {for (final n in _items) n.id};
      _read.retainAll(ids);
      await preferences.setStringList(_readKey, _read.toList());
      _removed.retainAll(ids);
      await preferences.setStringList(_removedKey, _removed.toList());
      if (!_closed) notifyListeners();
      if (Host.android) {
        if (!Host.tv) await _hand(list, at);
      } else if (isDesktop) {
        await popUp(at);
      }
      await preferences.setString(_versionKey, version);
    } catch (caught) {
      logCaught('notices', caught);
    }
  }

  /// Android shows them itself, so its background job and the open app share
  /// one memory of what was shown.
  Future<void> _hand(List list, int at) async {
    try {
      await _device.invokeMethod<void>('notices', {
        'on': store.flag('NoticePopups'),
        'updates': store.flag('CheckUpdates') && !version.startsWith('0.0.'),
        'dev': store.flag('DevBuilds'),
        'list': jsonEncode({'now': at, 'notices': list}),
      });
    } on MissingPluginException {
      // No Android host is attached.
    }
  }

  /// Pops up on a computer what is new and recent, oldest first.
  @visibleForTesting
  Future<void> popUp(int at) async {
    final age = preferences.getString(_versionKey) == version
        ? popupAge
        : freshPopupAge;
    final fresh = <Notice>[];
    for (final n in _items.reversed) {
      // Claimed even when it won't show, so it can't come up later.
      if (!await claim(n.id)) continue;
      if (_read.contains(n.id) || _removed.contains(n.id)) continue;
      if (n.expires <= at) continue;
      if (at - n.at > age.inMilliseconds) continue;
      fresh.add(n);
    }
    if (!store.flag('NoticePopups')) return;
    for (final n in fresh.skip(
      fresh.length > popupsAtOnce ? fresh.length - popupsAtOnce : 0,
    )) {
      if (!await popups.show(
        title: n.title,
        text: n.text,
        page: n.action['kind'] == 'update' ? 'update' : 'notices',
      )) {
        fallback?.call(n.title);
      }
    }
  }

  /// Saves a changed switch where the background job reads it, by running
  /// the check once more.
  void settingChanged() {
    if (_timer != null) unawaited(refresh());
  }

  /// Android 13 and later show nothing until the viewer allows it. Asked
  /// once on its own, and again when they turn a switch on.
  Future<void> askPermission({bool again = false}) async {
    if (!noticesEnabled || !Host.android || Host.tv) return;
    if (!again && (preferences.getBool(_askedKey) ?? false)) return;
    await preferences.setBool(_askedKey, true);
    try {
      await _device.invokeMethod<void>('noticePermission');
    } catch (caught) {
      logCaught('notices', caught);
    }
  }

  Future<void> markAllRead() {
    if (updatedUnread) {
      _saveUpdated({..._updated, 'read': true});
      if (!_closed) notifyListeners();
    }
    return _markRead(_items.map((n) => n.id));
  }

  Future<void> markRead(String id) => _markRead([id]);

  Future<void> _markRead(Iterable<String> ids) async {
    final before = _read.length;
    _read.addAll(ids);
    if (_read.length == before) return;
    if (!_closed) notifyListeners();
    await preferences.setStringList(_readKey, _read.toList());
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
