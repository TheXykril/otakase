import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core.dart' show CoreFailure, RequestScope, errorMessage;
import '../services.dart';
import 'app_log.dart';
import 'bento.dart';
import 'downloads.dart';
import 'picture_cache.dart';
import 'save.dart';
import '../words/words.dart';

/// Packing by night is on for this profile on this device.
const nightPackingKey = 'NightPacking';

/// How a compartment is getting on.
enum Packing { waiting, finding, saving, ready, failed, eaten }

/// Saves what is in the profile's box, a few things at a time, and knows what
/// is left of it.
class BentoKitchen extends ChangeNotifier {
  BentoKitchen(this.services) {
    services.downloads.addListener(_downloaded);
    services.store.addListener(notifyListeners);
    services.movies.addListener(notifyListeners);
  }
  final AppServices services;
  static const _atOnce = 2, _tries = 2;

  late Bento? _bento = _read();
  Bento? get bento => _bento;

  final _finding = <String, RequestScope>{};

  /// How often each was tried, and why the last time failed.
  final _tried = <String, int>{}, _problems = <String, String>{};
  bool _packing = false, _closed = false;
  Completer<void>? _done;

  /// Whether the device has no internet, as far as [look] knows.
  bool offline = false;

  String get _key => '${services.store.namespace}bento.v1';

  Bento? _read() {
    try {
      final raw = services.store.preferences.getString(_key);
      return raw == null ? null : Bento.fromJson(jsonDecode(raw));
    } catch (caught) {
      logCaught('bento', caught);
      return null;
    }
  }

  Future<void> _keep(Bento? next) async {
    _bento = next;
    notifyListeners();
    final preferences = services.store.preferences;
    if (next == null) {
      await preferences.remove(_key);
    } else {
      await preferences.setString(_key, jsonEncode(next.toJson()));
    }
  }

  @override
  void notifyListeners() {
    if (!_closed) super.notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _halt();
    services.downloads.removeListener(_downloaded);
    services.store.removeListener(notifyListeners);
    services.movies.removeListener(notifyListeners);
    super.dispose();
  }

  void _halt() {
    _packing = false;
    for (final scope in _finding.values) {
      scope.cancel();
    }
    _finding.clear();
    if (_done case final done? when !done.isCompleted) done.complete();
    _done = null;
  }

  // ---- What is in it ----------------------------------------------------

  /// The download of [bite], the finished one when both languages are saved.
  DownloadItem? saved(Bite bite) {
    DownloadItem? found;
    for (final d in services.downloads.items) {
      if (!bite.savedAs(d.id)) continue;
      if (d.done) return d;
      found ??= d;
    }
    return found;
  }

  bool eaten(Bite bite) {
    if (bite.anime case final anime?) {
      return services.store.entry(anime)?.watched.contains(bite.episode) ??
          false;
    }
    return services.movies.watched(
      bite.title!,
      season: bite.season,
      episode: bite.episode,
    );
  }

  Packing stateOf(Bite bite) {
    if (eaten(bite)) return Packing.eaten;
    final item = saved(bite);
    if (item != null && item.done) return Packing.ready;
    if (item != null && item.running) return Packing.saving;
    if (_finding.containsKey(bite.id)) return Packing.finding;
    if (_packing && (_tried[bite.id] ?? 0) < _tries) return Packing.waiting;
    return Packing.failed;
  }

  /// Why [bite] is not here.
  String problem(Bite bite) =>
      _problems[bite.id] ??
      switch (saved(bite)) {
        final d? when d.error.isNotEmpty => downloadErrorText(d.error),
        _ => tr('Not saved yet.'),
      };

  /// Where [bite] was left, in seconds.
  int spot(Bite bite) {
    if (bite.anime case final anime?) {
      return services.store.entry(anime)?.resumeFor(bite.episode) ?? 0;
    }
    final e = services.movies.entry(bite.title!);
    if (e == null || e.season != bite.season || e.episode != bite.episode) {
      return 0;
    }
    return e.resumeAt(bite.length);
  }

  List<Bite> get left => [
    for (final b in _bento?.bites ?? const <Bite>[])
      if (!eaten(b)) b,
  ];

  /// What to go on with: the one that was begun, else the next that is here.
  Bite? get next {
    final here = left.where((b) => stateOf(b) == Packing.ready);
    return here.where((b) => spot(b) > 0).firstOrNull ?? here.firstOrNull;
  }

  int get secondsLeft =>
      left.fold(0, (sum, b) => sum + (b.length - spot(b)).clamp(0, b.length));

  bool get packing =>
      _packing &&
      left.any(
        (b) => const {
          Packing.waiting,
          Packing.finding,
          Packing.saving,
        }.contains(stateOf(b)),
      );

  // ---- Packing ----------------------------------------------------------

  /// Packs [next] in place of the box before, whose files go unless they are
  /// in this one too.
  Future<void> pack(Bento next) async {
    _halt();
    final old = _bento;
    await _keep(next);
    for (final b in old?.bites ?? const <Bite>[]) {
      if (!next.bites.any((n) => n.id == b.id)) await _throwOut(b);
    }
    await resume();
  }

  Future<void> _throwOut(Bite bite) async {
    for (final d in services.downloads.items.toList()) {
      if (d.packed && bite.savedAs(d.id)) await services.downloads.remove(d);
    }
  }

  /// Deletes the box with all that is in it.
  Future<void> clear() async {
    _halt();
    final old = _bento;
    await _keep(null);
    for (final b in old?.bites ?? const <Bite>[]) {
      await _throwOut(b);
    }
  }

  /// Goes on with what is not here yet, and is through when nothing more can
  /// be got.
  Future<void> resume() {
    if (_bento == null || _closed) return Future.value();
    if (_done case final done?) return done.future;
    _tried.clear();
    _problems.clear();
    _packing = true;
    final done = _done = Completer<void>();
    _step();
    return done.future;
  }

  void retry(Bite bite) {
    _tried.remove(bite.id);
    _problems.remove(bite.id);
    if (_done == null) {
      _packing = true;
      _done = Completer<void>();
      // Only this one; what failed before stays as it is.
      for (final b in left) {
        if (b.id != bite.id) _tried.putIfAbsent(b.id, () => _tries);
      }
    }
    _step();
  }

  /// Puts [bites] where [bite] was.
  Future<void> swap(Bite bite, List<Bite> bites) async {
    final box = _bento!;
    _finding.remove(bite.id)?.cancel();
    await _keep(
      Bento(
        [
          for (final b in box.bites)
            if (b.id == bite.id) ...bites else b,
        ],
        hours: box.hours,
        packed: box.packed,
      ),
    );
    await _throwOut(bite);
    if (bites.isEmpty) return _step();
    bites.forEach(retry);
  }

  void _downloaded() {
    if (_packing) _step();
    notifyListeners();
  }

  void _step() {
    if (!_packing || _closed) return;
    final open = left;
    var busy = _finding.length;
    for (final b in open) {
      if (stateOf(b) == Packing.saving) busy++;
    }
    for (final b in open) {
      if (busy >= _atOnce) break;
      if (stateOf(b) != Packing.waiting) continue;
      busy++;
      unawaited(_save(b));
    }
    if (busy == 0) {
      final done = _done;
      _packing = false;
      _done = null;
      done?.complete();
    }
    notifyListeners();
  }

  Future<void> _save(Bite bite) async {
    final scope = _finding[bite.id] = RequestScope();
    _tried.update(bite.id, (n) => n + 1, ifAbsent: () => 1);
    try {
      if (bite.anime case final anime?) {
        await saveAnime(
          services,
          anime,
          bite.episode,
          services.store.text('SubOrDub'),
          scope: scope,
          extra: packedMeta,
        );
      } else {
        await saveTitle(
          services,
          bite.title!,
          episode: bite.titleEpisode,
          scope: scope,
          extra: packedMeta,
        );
      }
      _problems.remove(bite.id);
      for (final url in {bite.picture, bite.cover}) {
        if (url.isNotEmpty) unawaited(keepPicture(url));
      }
      // Taken out while its copy was being looked for.
      if (scope.cancelled && !left.any((b) => b.id == bite.id)) {
        await _throwOut(bite);
      }
    } catch (e) {
      if (scope.cancelled) return;
      logCaught('bento', e);
      _problems[bite.id] = e is CoreFailure
          ? errorMessage(e)
          : tr('The download could not start. {reason}', {
              'reason': errorMessage(e),
            });
    } finally {
      if (identical(_finding[bite.id], scope)) {
        _finding.remove(bite.id);
        _step();
      }
    }
  }

  // ---- By night ---------------------------------------------------------

  /// The most that is packed without a trip.
  static const nightly = 4;

  /// So much stays free on the device.
  static const _spare = 3 << 30;

  /// Throws out what was seen and fills the box up with [bites], what comes
  /// next in the shows being watched. Through when they are saved.
  Future<void> refill(
    Future<List<Bite>> Function(Set<String> have, int room) bites,
  ) async {
    final box = _bento;
    for (final b in box?.bites ?? const <Bite>[]) {
      if (eaten(b)) await _throwOut(b);
    }
    final free = await services.downloads.freeSpace();
    final kept = left;
    final more = free != null && free < _spare
        ? const <Bite>[]
        : await bites({for (final b in kept) b.id}, nightly - kept.length);
    if (_closed) return;
    // Another one may have been packed while the shows were looked up.
    if (!identical(box, _bento)) return resume();
    final rest = left;
    final next = [
      ...rest,
      for (final b in more)
        if (!eaten(b)) b,
    ];
    if (next.isEmpty) return _keep(null);
    if (box == null || next.length != box.bites.length || more.isNotEmpty) {
      // A box for a trip stays one while something of it is left.
      final trip = rest.isNotEmpty && box!.trip;
      await _keep(
        Bento(
          next,
          hours: trip ? box.hours : 0,
          packed: trip ? box.packed : DateTime.now(),
        ),
      );
    }
    await resume();
  }

  /// Keeps the picture at a web address for when there is no internet.
  static Future<void> Function(String url) keepPicture = _keepPicture;
  static Future<void> _keepPicture(String url) async {
    try {
      await pictures.getSingleFile(url);
    } catch (caught) {
      logCaught('bento', caught);
    }
  }

  /// Whether the internet can be reached.
  static Future<bool> Function() online = _online;
  static Future<bool> _online() async {
    try {
      return (await InternetAddress.lookup('graphql.anilist.co')
              .timeout(const Duration(seconds: 6)))
          .isNotEmpty;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Finds out whether there is internet.
  Future<void> look() async {
    final found = await online();
    if (offline == !found) return;
    offline = !found;
    notifyListeners();
  }
}
