import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../data/app_log.dart';
import '../host.dart';

// Tiling compositors (Hyprland, sway, i3) put every new window in the
// tiling layout, so the launcher opened as a big tile instead of the small
// popup the old rofi menu was. These ask the compositor to float this
// app's own window (found by its process id), size it, centre it and focus
// it; nothing has to be added to the viewer's config.

/// The compositor the app runs under, when it is one that tiles.
enum Tiler { hyprland, sway, i3 }

Tiler? tilerFrom(Map<String, String> env, {bool? linux}) {
  if (!(linux ?? Host.linux)) return null;
  if ((env['HYPRLAND_INSTANCE_SIGNATURE'] ?? '').isNotEmpty) {
    return Tiler.hyprland;
  }
  if ((env['SWAYSOCK'] ?? '').isNotEmpty) return Tiler.sway;
  if ((env['I3SOCK'] ?? '').isNotEmpty) return Tiler.i3;
  return null;
}

/// Hyprland 0.55 and later (Lua config): each dispatcher is a Lua call,
/// sent one per `hyprctl dispatch`. It takes an action it does not know for
/// "toggle".
List<String> hyprlandLuaDispatches(
  int pid, {
  required Size? size,
  bool raise = false,
  String? workspace,
}) {
  final window = 'window = "pid:$pid"';
  if (size == null) {
    return ['hl.dsp.window.float({ action = "disable", $window })'];
  }
  return [
    'hl.dsp.window.float({ action = "enable", $window })',
    if (workspace != null)
      'hl.dsp.window.move({ workspace = ${jsonEncode(workspace)}, follow = false, $window })',
    'hl.dsp.window.resize({ x = ${size.width.round()}, y = ${size.height.round()}, $window })',
    'hl.dsp.window.center({ $window })',
    'hl.dsp.focus({ $window })',
    if (raise) 'hl.dsp.window.alter_zorder({ mode = "top", $window })',
  ];
}

/// Hyprland before 0.55 (hyprlang config): one `hyprctl --batch` line.
/// centerwindow works on the focused window, so focus comes first.
String hyprlandLegacyBatch(
  int pid, {
  required Size? size,
  bool raise = false,
  String? workspace,
}) {
  final w = 'pid:$pid';
  if (size == null) return 'dispatch settiled $w';
  return [
    'dispatch setfloating $w',
    if (workspace != null) 'dispatch movetoworkspacesilent $workspace,$w',
    'dispatch resizewindowpixel exact ${size.width.round()} ${size.height.round()},$w',
    'dispatch focuswindow $w',
    'dispatch centerwindow',
    if (raise) 'dispatch alterzorder top,$w',
  ].join(' ; ');
}

/// sway and i3 take the same command.
String swayCommand(int pid, {required Size? size, String? workspace}) {
  if (size == null) return '[pid=$pid] floating disable';
  return '[pid=$pid] floating enable, '
      '${workspace == null ? '' : 'move container to workspace ${jsonEncode(workspace)}, '}'
      'resize set ${size.width.round()} ${size.height.round()}, move position center, focus';
}

typedef CommandRunner = Future<ProcessResult> Function(
  String executable,
  List<String> args,
);

/// Captured before mapping, when the previous application still owns focus.
Future<String?> focusedTilerWorkspace({
  Map<String, String>? env,
  bool? linux,
  CommandRunner? run,
}) async {
  final tiler = tilerFrom(env ?? Host.environment, linux: linux);
  if (tiler == null) return null;
  final runner = run ?? Process.run;
  try {
    final result =
        await (tiler == Tiler.hyprland
                ? runner('hyprctl', ['-j', 'activeworkspace'])
                : runner(tiler == Tiler.sway ? 'swaymsg' : 'i3-msg', [
                    '-t',
                    'get_workspaces',
                  ]))
            .timeout(const Duration(milliseconds: 350));
    if (result.exitCode != 0) return null;
    final data = jsonDecode(result.stdout as String);
    if (tiler == Tiler.hyprland) {
      final id = data is Map ? data['id'] : null;
      return id is int && id > 0 ? '$id' : null;
    }
    if (data is! List) return null;
    for (final workspace in data.whereType<Map>()) {
      final name = workspace['name'];
      if (workspace['focused'] == true && name is String && name.isNotEmpty) {
        return name;
      }
    }
  } on Exception {
    return null;
  }
  return null;
}

/// Floats this window at [size] in the middle of the screen, or puts it
/// back in the tiling layout when [size] is null. Does nothing outside a
/// tiling compositor. Returns true when the compositor took it.
///
/// The window may not be mapped yet right after it is shown, so it tries a
/// few times.
Future<bool> placeOnTiler({
  Size? size,
  bool raise = false,
  String? workspace,
  Map<String, String>? env,
  bool? linux,
  int? processId,
  CommandRunner? run,
  int attempts = 6,
  Duration wait = const Duration(milliseconds: 150),
}) async {
  final tiler = tilerFrom(env ?? Host.environment, linux: linux);
  if (tiler == null) return false;
  final id = processId ?? pid;
  final runner = run ?? Process.run;
  for (var i = 0; i < attempts; i++) {
    try {
      if (await _place(tiler, id, size, raise, workspace, runner)) return true;
    } catch (caught) {
      logCaught('tiling', caught);
      return false; // hyprctl or swaymsg missing: nothing to do.
    }
    if (i + 1 < attempts) await Future<void>.delayed(wait);
  }
  return false;
}

/// Hyprland handles its modifier drag before the window receives pointer
/// input. Keep the popup anchored by putting it back when its position settles.
class HyprlandLauncherAnchor {
  HyprlandLauncherAnchor({
    required this.processId,
    required this.restore,
    CommandRunner? run,
  }) : _run = run ?? Process.run;

  final int processId;
  final Future<void> Function(String? workspace) restore;
  final CommandRunner _run;
  Timer? _timer;
  Future<void>? _restoring;
  ({int x, int y, String? workspace})? _home, _displaced;
  bool _checking = false, _stopped = false;

  Future<void> start() async {
    await check();
    if (!_stopped && _home != null) {
      _timer = Timer.periodic(
        const Duration(milliseconds: 180),
        (_) => unawaited(check()),
      );
    }
  }

  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    await _restoring;
  }

  Future<void> check() async {
    if (_stopped || _checking) return;
    _checking = true;
    try {
      final result = await _run('hyprctl', [
        '-j',
        'clients',
      ]).timeout(const Duration(milliseconds: 500));
      if (_stopped || result.exitCode != 0) return;
      final clients = jsonDecode(result.stdout.toString());
      if (clients is! List) return;
      for (final client in clients.whereType<Map>()) {
        if (client['pid'] != processId || client['mapped'] != true) continue;
        final at = client['at'];
        final workspace = client['workspace'];
        final id = workspace is Map ? workspace['id'] : null;
        if (at is! List || at.length != 2 || at[0] is! int || at[1] is! int) {
          return;
        }
        final position = (
          x: at[0] as int,
          y: at[1] as int,
          workspace: id is int && id > 0 ? '$id' : null,
        );
        _home ??= position;
        if (position == _home) {
          _displaced = null;
        } else if (position == _displaced) {
          _displaced = null;
          await (_restoring = restore(_home!.workspace));
        } else {
          _displaced = position;
        }
        return;
      }
    } on Exception {
      // A compositor reload can interrupt the request. Retry on the next tick.
    } finally {
      _restoring = null;
      _checking = false;
    }
  }
}

bool _ok(ProcessResult r) {
  final out = '${r.stdout}'.trim().toLowerCase();
  return r.exitCode == 0 && (out.isEmpty || out.startsWith('ok'));
}

Future<bool> _place(
  Tiler tiler,
  int id,
  Size? size,
  bool raise,
  String? workspace,
  CommandRunner run,
) async {
  switch (tiler) {
    case Tiler.hyprland:
      return _hyprland(
        run,
        lua: hyprlandLuaDispatches(
          id,
          size: size,
          raise: raise,
          workspace: workspace,
        ),
        legacy: hyprlandLegacyBatch(
          id,
          size: size,
          raise: raise,
          workspace: workspace,
        ),
      );
    case Tiler.sway || Tiler.i3:
      return _sway(
        run,
        tiler,
        swayCommand(id, size: size, workspace: workspace),
      );
  }
}

Future<bool> _hyprland(
  CommandRunner run, {
  required List<String> lua,
  required String legacy,
}) async {
  final first = await run('hyprctl', ['dispatch', lua.first]);
  if (_ok(first)) {
    for (final d in lua.skip(1)) {
      await run('hyprctl', ['dispatch', d]);
    }
    return true;
  }
  // An older Hyprland reads the classic dispatchers instead.
  final out = '${first.stdout}'.toLowerCase();
  if (out.contains('not found') || out.contains('no window')) {
    return false; // Lua config, window not mapped yet: try again.
  }
  final result = await run('hyprctl', ['--batch', legacy]);
  final text = '${result.stdout}'.toLowerCase();
  return result.exitCode == 0 &&
      !text.contains('no such window') &&
      !text.contains('not found');
}

Future<bool> _sway(CommandRunner run, Tiler tiler, String command) async {
  final r = await run(tiler == Tiler.sway ? 'swaymsg' : 'i3-msg', [command]);
  // An unmatched criteria reports success false.
  return r.exitCode == 0 &&
      !'${r.stdout}'.replaceAll(' ', '').contains('"success":false');
}

/// This window as a tiling compositor had it before it became the small
/// one.
typedef TiledWindow = ({
  bool floating,
  Rect place,
  String? workspace,

  /// The edge and title sway and i3 draw around it.
  String? frame,
});

/// Floats this window at [size] in the bottom right corner, [margin] from
/// the edges, and shows it on every workspace. Returns how it was before, or
/// null when no known tiling compositor took it.
Future<TiledWindow?> smallWindowOnTiler(
  Size size, {
  double margin = 24,
  Map<String, String>? env,
  bool? linux,
  int? processId,
  CommandRunner? run,
}) async {
  final tiler = tilerFrom(env ?? Host.environment, linux: linux);
  if (tiler == null) return null;
  final id = processId ?? pid, ask = _asking(run ?? _runQuickly);
  try {
    final hyprland = tiler == Tiler.hyprland;
    final (before, screen) = hyprland
        ? await _onHyprland(ask, id)
        : await _onSway(ask, tiler, id);
    if (before == null || screen == null) return null;
    final place = Rect.fromLTWH(
      screen.right - size.width - margin,
      screen.bottom - size.height - margin,
      size.width,
      size.height,
    );
    final took = hyprland
        ? await _hyprland(
            run ?? _runQuickly,
            lua: hyprlandSmallLua(id, place),
            legacy: hyprlandSmallLegacy(id, place),
          )
        : await _sway(run ?? _runQuickly, tiler, swaySmall(tiler, id, place));
    return took ? before : null;
  } catch (caught) {
    logCaught('tiling', caught);
    return null;
  }
}

/// Puts the small window back to how it was [before], on the workspace it
/// came from when [home].
Future<void> bigWindowOnTiler(
  TiledWindow before, {
  bool home = false,
  Map<String, String>? env,
  bool? linux,
  int? processId,
  CommandRunner? run,
}) async {
  final tiler = tilerFrom(env ?? Host.environment, linux: linux);
  if (tiler == null) return;
  final id = processId ?? pid, runner = run ?? _runQuickly;
  try {
    if (tiler == Tiler.hyprland) {
      await _hyprland(
        runner,
        lua: hyprlandBigLua(id, before, home: home),
        legacy: hyprlandBigLegacy(id, before, home: home),
      );
    } else {
      await _sway(runner, tiler, swayBig(tiler, id, before, home: home));
    }
  } catch (caught) {
    logCaught('tiling', caught);
  }
}

Future<ProcessResult> _runQuickly(String executable, List<String> args) =>
    Process.run(executable, args).timeout(const Duration(seconds: 2));

typedef _Ask = Future<Object?> Function(String executable, List<String> args);

_Ask _asking(CommandRunner run) => (executable, args) async {
  final result = await run(executable, args);
  return result.exitCode == 0 ? jsonDecode('${result.stdout}') : null;
};

Future<(TiledWindow?, Rect?)> _onHyprland(_Ask ask, int id) async {
  final clients = await ask('hyprctl', ['-j', 'clients']);
  final monitors = await ask('hyprctl', ['-j', 'monitors']);
  final window = _maps(clients)
      .where((c) => c['pid'] == id && c['mapped'] == true)
      .firstOrNull;
  final monitor = _maps(monitors)
      .where((m) => m['id'] == window?['monitor'])
      .firstOrNull;
  if (window == null || monitor == null) return (null, null);
  final at = _numbers(window['at']), size = _numbers(window['size']);
  final bars = _numbers(monitor['reserved']);
  final scale = _number(monitor['scale'], 1);
  final turned = _number(monitor['transform']).round().isOdd;
  final width = _number(monitor[turned ? 'height' : 'width']) / scale;
  final height = _number(monitor[turned ? 'width' : 'height']) / scale;
  if (at.length != 2 || size.length != 2 || width <= 0) return (null, null);
  final x = _number(monitor['x']), y = _number(monitor['y']);
  return (
    (
      floating: window['floating'] == true,
      place: Rect.fromLTWH(at[0], at[1], size[0], size[1]),
      workspace: switch (window['workspace']) {
        {'id': final int id} when id > 0 => '$id',
        _ => null,
      },
      frame: null,
    ),
    Rect.fromLTRB(
      x + (bars.length == 4 ? bars[0] : 0),
      y + (bars.length == 4 ? bars[1] : 0),
      x + width - (bars.length == 4 ? bars[2] : 0),
      y + height - (bars.length == 4 ? bars[3] : 0),
    ),
  );
}

Future<(TiledWindow?, Rect?)> _onSway(_Ask ask, Tiler tiler, int id) async {
  final program = tiler == Tiler.sway ? 'swaymsg' : 'i3-msg';
  // i3 does not tell which process a window belongs to. The one in use is
  // this one, as it was just asked for the small window.
  bool ours(Map node) => tiler == Tiler.sway
      ? node['pid'] == id
      : node['window'] != null && node['focused'] == true;
  final home = _nodes(await ask(program, ['-t', 'get_tree']))
      .where((n) => n['type'] == 'workspace' && _nodes(n).any(ours))
      .firstOrNull;
  final window = _nodes(home).where(ours).firstOrNull;
  final workspace = _maps(await ask(program, ['-t', 'get_workspaces']))
      .where((w) => w['focused'] == true)
      .firstOrNull;
  final place = _rect(window?['rect']), screen = _rect(workspace?['rect']);
  if (window == null || place == null || screen == null) return (null, null);
  return (
    (
      floating:
          window['type'] == 'floating_con' ||
          '${window['floating']}'.endsWith('_on'),
      place: place,
      workspace: home?['name'] as String?,
      frame: switch ((window['border'], window['current_border_width'])) {
        ('normal' || 'pixel', final int width) when width >= 0 =>
          '${window['border']} $width',
        (final String border, _) => border,
        _ => null,
      },
    ),
    screen,
  );
}

Iterable<Map> _maps(Object? list) =>
    list is List ? list.whereType<Map>() : const [];

Iterable<Map> _nodes(Object? node) sync* {
  if (node is! Map) return;
  yield node;
  for (final child in [
    ..._maps(node['nodes']),
    ..._maps(node['floating_nodes']),
  ]) {
    yield* _nodes(child);
  }
}

double _number(Object? value, [double otherwise = 0]) =>
    value is num ? value.toDouble() : otherwise;

List<double> _numbers(Object? list) => list is List
    ? [for (final n in list.whereType<num>()) n.toDouble()]
    : const [];

Rect? _rect(Object? value) => value is Map
    ? Rect.fromLTWH(
        _number(value['x']),
        _number(value['y']),
        _number(value['width']),
        _number(value['height']),
      )
    : null;

String _size(Rect place) => '${place.width.round()} ${place.height.round()}';
String _spot(Rect place) => '${place.left.round()} ${place.top.round()}';
String _lua(Offset spot) => 'x = ${spot.dx.round()}, y = ${spot.dy.round()}';

@visibleForTesting
List<String> hyprlandSmallLua(int pid, Rect place) {
  final window = 'window = "pid:$pid"';
  return [
    'hl.dsp.window.float({ action = "enable", $window })',
    'hl.dsp.window.resize({ ${_lua(place.size.bottomRight(Offset.zero))}, $window })',
    'hl.dsp.window.move({ ${_lua(place.topLeft)}, $window })',
    'hl.dsp.window.pin({ action = "enable", $window })',
  ];
}

@visibleForTesting
List<String> hyprlandBigLua(int pid, TiledWindow before, {bool home = false}) {
  final window = 'window = "pid:$pid"', place = before.place;
  return [
    'hl.dsp.window.pin({ action = "disable", $window })',
    if (before.floating) ...[
      'hl.dsp.window.resize({ ${_lua(place.size.bottomRight(Offset.zero))}, $window })',
      'hl.dsp.window.move({ ${_lua(place.topLeft)}, $window })',
    ] else
      'hl.dsp.window.float({ action = "disable", $window })',
    if (before.workspace case final workspace? when home)
      'hl.dsp.window.move({ workspace = ${jsonEncode(workspace)}, follow = false, $window })',
  ];
}

@visibleForTesting
String hyprlandSmallLegacy(int pid, Rect place) => [
  'dispatch setfloating pid:$pid',
  'dispatch resizewindowpixel exact ${_size(place)},pid:$pid',
  'dispatch movewindowpixel exact ${_spot(place)},pid:$pid',
  'dispatch pin pid:$pid',
].join(' ; ');

@visibleForTesting
String hyprlandBigLegacy(int pid, TiledWindow before, {bool home = false}) => [
  // The same command takes the pin out again.
  'dispatch pin pid:$pid',
  if (before.floating) ...[
    'dispatch resizewindowpixel exact ${_size(before.place)},pid:$pid',
    'dispatch movewindowpixel exact ${_spot(before.place)},pid:$pid',
  ] else
    'dispatch settiled pid:$pid',
  if (before.workspace case final workspace? when home)
    'dispatch movetoworkspacesilent $workspace,pid:$pid',
].join(' ; ');

@visibleForTesting
String swaySmall(Tiler tiler, int pid, Rect place) =>
    '${tiler == Tiler.sway ? '[pid=$pid] ' : 'mark --add otakase, '}'
    'floating enable, sticky enable, border none, '
    'resize set ${_size(place)}, '
    'move absolute position ${_spot(place)}';

@visibleForTesting
String swayBig(Tiler tiler, int pid, TiledWindow before, {bool home = false}) {
  final sway = tiler == Tiler.sway, place = before.place;
  final commands = [
    'sticky disable',
    if (before.frame case final frame?) 'border $frame',
    if (before.workspace case final workspace? when home)
      'move container to workspace ${jsonEncode(workspace)}',
    if (before.floating) ...[
      'resize set ${_size(place)}',
      'move absolute position ${_spot(place)}',
    ] else
      'floating disable',
    if (!sway) 'unmark otakase',
  ];
  return '${sway ? '[pid=$pid]' : r'[con_mark="^otakase$"]'} '
      '${commands.join(', ')}';
}
