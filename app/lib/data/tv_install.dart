import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../cast/cast.dart' show holdMulticast;
import '../core.dart';
import 'app_log.dart';
import 'app_updates.dart';
import 'models.dart';
import 'stay_awake.dart';
import '../words/words.dart';

/// A TV in this home that takes Otakase.
class HomeTV {
  HomeTV.fromJson(Json json)
    : samsung = json['kind'] == 'samsung',
      address = json['address'] as String? ?? '',
      name = json['name'] as String? ?? '',
      maker = json['maker'] as String? ?? '',
      year = (json['year'] as num?)?.toInt() ?? 0,
      tooOld = json['too_old'] == true;

  /// A Samsung TV, else one with Android.
  final bool samsung;
  final String address, name, maker;

  /// The year of its model, or 0 when it does not say.
  final int year;
  final bool tooOld;

  String get kind => samsung
      ? 'Samsung'
      : maker.isEmpty
      ? 'Android TV'
      : maker;
  String get label => name.isEmpty ? tr('TV without a name') : name;
}

/// Where the core stands with a TV. The same names as in setup.go of
/// internal/samsungtv and internal/androidtv, which say what each one means.
enum TVStep {
  look,
  off,
  lost,
  allow,
  refused,
  apps,
  settings,
  build,
  wireless,
  usb,
  pair,
  code,
  check,
  window,
  fill,
  developer,
  address,
  restart,
  starting,
  account,
  install,
  replace,
  done,
  failed,
}

class TVStatus {
  TVStatus.fromJson(Json json)
    : step = TVStep.values.asNameMap()[json['step']] ?? TVStep.failed,
      tv = HomeTV.fromJson({
        ...(json['tv'] as Map? ?? {}).cast(),
        'kind': json['kind'],
      }),
      own = json['own'] as String? ?? '',
      typed = json['typed'] as String? ?? '',
      byHand = json['by_hand'] == true,
      fills = json['fills'] == true,
      account = json['account'] == true,
      file = json['file'] == true,
      again = json['again'] == true,
      older = json['older'] == true,
      newer = json['newer'] == true,
      progress = (json['progress'] as num?)?.toDouble() ?? 0,
      error = json['error'] as String? ?? '',
      detail = json['detail'] as String? ?? '';
  final TVStep step;
  final HomeTV tv;

  /// The address to type on a Samsung TV, and a wrong one typed there.
  final String own, typed;

  /// The phone does not press the TV's keys; it can fill in Developer Mode's
  /// window.
  final bool byHand, fills;

  /// A Samsung sign-in is needed; the app file is.
  final bool account, file;

  /// The TV was off and on, but did not restart.
  final bool again;

  /// An Android TV with the menus from before Google TV.
  final bool older;

  /// The TV had a newer Otakase already.
  final bool newer;
  final double progress;
  final String error, detail;
}

/// The app for Samsung TVs that comes with the newest release.
class SamsungPackage extends UpdatePlatform {
  File? file;

  @override
  String get fileName => 'otakase-samsung-tv.tpk';

  /// Nothing of it is on this phone, so every release is new.
  @override
  Future<InstalledApp> installed() async => const InstalledApp('', 0);

  @override
  Future<File> createDownload() async {
    final folder = Directory('${(await getTemporaryDirectory()).path}/samsung');
    await folder.create(recursive: true);
    return file = File('${folder.path}/$fileName');
  }

  @override
  Future<void> validate(File file, AppUpdate update) async {}
  @override
  Future<bool> channelAllowed() async => true;

  // The core brings it to the TV; no update page shows it.
  @override
  Future<bool> install(File file, AppUpdate update) async => false;
  @override
  String get idleText => '';
  @override
  String get readyText => '';
  @override
  String get installLabel => '';
  @override
  String get installingText => '';
  @override
  String get footnote => '';
}

Future<Json> _send(CoreClient core, String operation, Json more) =>
    core.request({
      'operation': 'tv_install_$operation',
      if (more.isNotEmpty) 'tv_install': more,
    });

/// The Samsung and Android TVs on this network, with or without Otakase.
Future<List<HomeTV>> tvsAtHome(CoreClient core) async {
  final own = await TVInstall._ask('address') ?? '';
  final data = await _send(core, 'find', {'own': own});
  return [
    for (final tv in data['tvs'] as List? ?? const [])
      HomeTV.fromJson((tv as Map).cast()),
  ];
}

/// Puts Otakase on a TV. The core does the work; this starts it, keeps up
/// with it, and brings it the app and the Samsung sign-in. An Android TV gets
/// this phone's own app, a Samsung TV one that is downloaded for it.
class TVInstall extends ChangeNotifier {
  TVInstall(
    this.core, {
    AppUpdates? package,
    bool Function()? devBuilds,
    StayAwake? awake,
  }) : awake = awake ?? StayAwake.instance,
       package =
           package ??
           AppUpdates(platform: SamsungPackage(), devBuilds: devBuilds) {
    this.package.addListener(_packageChanged);
  }
  static const _channel = MethodChannel('otakase/tv_install');

  /// How often the core is asked where it stands.
  static const every = Duration(seconds: 1);

  final CoreClient core;
  final AppUpdates package;
  final StayAwake awake;

  /// The TVs at home, or null while the phone looks for them.
  List<HomeTV>? found;

  /// Why there is no TV: `no_network`, or `lost` for one that did not
  /// answer.
  String problem = '';

  /// Where the core stands, once a TV is chosen.
  TVStatus? status;

  /// The app for a Samsung TV, once it is on this phone.
  String? file;

  Timer? _timer;
  bool _asking = false, _closed = false;
  String _told = '';

  /// The TV in question is a Samsung, or the only one at home is.
  bool get samsung => switch (found) {
    _ when status != null => status!.tv.samsung,
    [final only] => only.samsung,
    _ => false,
  };

  /// This Samsung TV needs an app that the newest release does not have.
  bool get unpublished =>
      samsung && file == null && package.phase == UpdatePhase.unpublished;

  /// The core waits for the app, and the download broke off.
  bool get stuck =>
      status?.file == true &&
      file == null &&
      (package.phase == UpdatePhase.failed || unpublished);

  /// From 0 to 1, over the download and the way to the TV.
  double get progress => !samsung
      ? status?.progress ?? 0
      : file == null
      ? .3 * (package.progress ?? 0)
      : .3 + .7 * (status?.progress ?? 0);

  void _changed() {
    if (_closed) return;
    final step = status?.step;
    awake.busy(
      'tv_install',
      step != null && step != TVStep.done && step != TVStep.failed,
      said: workNote(tr('Putting Otakase on your TV')),
    );
    notifyListeners();
  }

  /// Fetches the app, unless it is here already. A check that is running
  /// goes on to the download by itself, see [_packageChanged].
  Future<void> fetch() async {
    if (file != null || package.busy) return;
    if (package.phase != UpdatePhase.available) await package.check();
    if (!_closed) await package.download();
  }

  void _packageChanged() {
    if (package.phase == UpdatePhase.ready) {
      file = (package.platform as SamsungPackage).file?.path;
      unawaited(_bringFile());
    }
    if (package.phase == UpdatePhase.available &&
        status?.tv.samsung == true &&
        file == null) {
      unawaited(package.download());
    }
    _changed();
  }

  /// Lets the person pick an app file on the phone instead.
  Future<void> chooseFile() async {
    final chosen = await _channel.invokeMethod<String>('chooseFile');
    if (chosen == null || _closed) return;
    file = chosen;
    _changed();
    await _bringFile();
  }

  /// Hands the app to the core, once for every setup.
  Future<void> _bringFile() async {
    final path = file;
    if (path == null || status?.tv.samsung != true || _told == path) return;
    _told = path;
    await tell('file', path);
  }

  /// Asks Android for [what]; null where it does not know.
  static Future<String?> _ask(String what) async {
    try {
      return await _channel.invokeMethod<String>(what);
    } catch (caught) {
      logCaught('tv_install', caught);
      return null;
    }
  }

  Future<Json> _request(String operation, [Json more = const {}]) =>
      _send(core, operation, more);

  /// Looks for the TVs at home.
  Future<void> look() async {
    await leave();
    if (_closed) return;
    found = null;
    problem = '';
    _changed();
    try {
      found = await tvsAtHome(core);
    } catch (caught) {
      logCaught('tv_install', caught);
      found = [];
      if (caught is CoreFailure) problem = caught.code;
    }
    _changed();
  }

  /// Starts with the TV at [address].
  Future<void> choose(String address) async {
    try {
      final folder = await getApplicationSupportDirectory();
      // An Android TV announces what the person switches on there.
      final network = await holdMulticast(true);
      final data = await _request('start', {
        'address': address,
        'folder': folder.path,
        'app': await _ask('app') ?? '',
        'interface': ?network,
      });
      if (_closed) return await _letGo();
      status = TVStatus.fromJson(data);
      _told = '';
      _timer ??= Timer.periodic(every, (_) => refresh());
      if (samsung) {
        unawaited(_bringFile());
        unawaited(fetch());
      }
    } catch (caught) {
      logCaught('tv_install', caught);
      problem = 'lost';
      found ??= [];
      await holdMulticast(false);
    }
    _changed();
  }

  /// Asks the core where it stands.
  Future<void> refresh() async {
    if (_asking || status == null) return;
    _asking = true;
    try {
      _take(await _request('status'));
    } catch (caught) {
      _lost(caught);
    } finally {
      _asking = false;
    }
  }

  /// Tells the core what the person did.
  Future<void> tell(String action, [String value = '']) async {
    try {
      _take(await _request('do', {'action': action, 'value': value}));
    } catch (caught) {
      _lost(caught);
    }
  }

  void _take(Json data) {
    // An answer can come after the person went back to the start.
    if (status == null) return;
    status = TVStatus.fromJson(data);
    _changed();
  }

  void _lost(Object caught) {
    logCaught('tv_install', caught);
    if (caught is CoreFailure && caught.code == 'invalid_request') {
      // The core knows of no TV, so it was closed meanwhile.
      unawaited(look());
    }
  }

  /// Opens Samsung's sign-in page with [note] over it. The core hears from
  /// the page by itself. Throws when the page cannot open.
  Future<void> signIn(String note) async {
    final page = await _request('sign_in');
    await _channel.invokeMethod<bool>('signIn', {
      'page': page['address'],
      'note': note,
    });
    await refresh();
  }

  /// Lets go of the TV. What is done on the TV stays done.
  Future<void> leave() async {
    _timer?.cancel();
    _timer = null;
    if (status == null) return;
    status = null;
    _changed();
    await _letGo();
  }

  Future<void> _letGo() async {
    try {
      await _request('stop');
    } catch (caught) {
      logCaught('tv_install', caught);
    }
    await holdMulticast(false);
  }

  @override
  void dispose() {
    _closed = true;
    awake.busy('tv_install', false);
    package
      ..removeListener(_packageChanged)
      ..dispose();
    unawaited(leave().whenComplete(_tidy));
    super.dispose();
  }

  /// The TV has the app now; the phone needs no copy.
  Future<void> _tidy() async {
    try {
      if (file case final path?) await File(path).delete();
    } catch (caught) {
      logCaught('tv_install', caught);
    }
  }
}
