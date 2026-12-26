import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/desktop/tiling.dart';

void main() {
  const size = Size(680, 560);

  test('finds the tiling compositor from the environment', () {
    expect(
      tilerFrom({'HYPRLAND_INSTANCE_SIGNATURE': 'abc'}, linux: true),
      Tiler.hyprland,
    );
    expect(tilerFrom({'SWAYSOCK': '/run/sway'}, linux: true), Tiler.sway);
    expect(tilerFrom({'I3SOCK': '/run/i3'}, linux: true), Tiler.i3);
    expect(tilerFrom({}, linux: true), isNull);
    expect(
      tilerFrom({'HYPRLAND_INSTANCE_SIGNATURE': 'abc'}, linux: false),
      isNull,
    );
  });

  test('Hyprland commands target this window by process id', () {
    expect(hyprlandLuaDispatches(42, size: size), [
      'hl.dsp.window.float({ action = "enable", window = "pid:42" })',
      'hl.dsp.window.resize({ x = 680, y = 560, window = "pid:42" })',
      'hl.dsp.window.center({ window = "pid:42" })',
      'hl.dsp.focus({ window = "pid:42" })',
    ]);
    expect(hyprlandLuaDispatches(42, size: null), [
      'hl.dsp.window.float({ action = "disable", window = "pid:42" })',
    ]);
    expect(
      hyprlandLegacyBatch(42, size: size),
      'dispatch setfloating pid:42 ; '
      'dispatch resizewindowpixel exact 680 560,pid:42 ; '
      'dispatch focuswindow pid:42 ; dispatch centerwindow',
    );
    expect(hyprlandLegacyBatch(42, size: null), 'dispatch settiled pid:42');
    expect(
      swayCommand(42, size: size),
      '[pid=42] floating enable, resize set 680 560, move position center, focus',
    );
  });

  test('Hyprland raises the popup above other floating windows', () {
    expect(
      hyprlandLuaDispatches(42, size: size, raise: true).last,
      'hl.dsp.window.alter_zorder({ mode = "top", window = "pid:42" })',
    );
    expect(
      hyprlandLegacyBatch(42, size: size, raise: true),
      endsWith('dispatch alterzorder top,pid:42'),
    );
  });

  test(
    'captures the focused workspace and moves the popup before centering',
    () async {
      Future<ProcessResult> respond(
        String command,
        List<String> args,
      ) async => ProcessResult(
        0,
        0,
        command == 'hyprctl'
            ? '{"id": 4}'
            : '[{"name":"one","focused":false},{"name":"work","focused":true}]',
        '',
      );
      final hypr = await focusedTilerWorkspace(
        env: {'HYPRLAND_INSTANCE_SIGNATURE': 'x'},
        linux: true,
        run: respond,
      );
      final sway = await focusedTilerWorkspace(
        env: {'SWAYSOCK': 'x'},
        linux: true,
        run: respond,
      );
      expect(hypr, '4');
      expect(sway, 'work');
      expect(
        hyprlandLuaDispatches(42, size: size, workspace: hypr)[1],
        contains('workspace = "4"'),
      );
      expect(
        hyprlandLegacyBatch(42, size: size, workspace: hypr),
        contains('movetoworkspacesilent 4,pid:42'),
      );
      expect(
        swayCommand(42, size: size, workspace: sway),
        contains('move container to workspace "work", resize set'),
      );
    },
  );

  test('a compositor drag is restored to the launcher workspace', () async {
    var x = 100;
    var workspace = 4;
    final restores = <String?>[];
    final anchor = HyprlandLauncherAnchor(
      processId: 42,
      run: (_, args) async => ProcessResult(
        0,
        0,
        '[{"pid":9,"mapped":true,"at":[30,60]},'
            '{"pid":42,"mapped":true,"at":[$x,200],"workspace":{"id":$workspace}}]',
        '',
      ),
      restore: (home) async => restores.add(home),
    );
    await anchor.check();
    x = 140;
    await anchor.check();
    x = 180;
    workspace = 5;
    await anchor.check();
    expect(restores, isEmpty);
    await anchor.check();
    expect(restores, ['4']);

    await anchor.stop();
    await anchor.check();
    await anchor.check();
    expect(restores, ['4']);
  });

  group('placeOnTiler', () {
    final calls = <List<String>>[];
    setUp(calls.clear);
    CommandRunner answer(String Function(List<String> args) out) =>
        (exe, args) async {
          calls.add([exe, ...args]);
          return ProcessResult(0, 0, out(args), '');
        };

    test('Lua Hyprland gets one dispatch per step', () async {
      final ok = await placeOnTiler(
        size: size,
        env: {'HYPRLAND_INSTANCE_SIGNATURE': 'x'},
        linux: true,
        processId: 7,
        run: answer((_) => 'ok'),
      );
      expect(ok, isTrue);
      expect(calls, hasLength(4));
      expect(
        calls.every((c) => c[0] == 'hyprctl' && c[1] == 'dispatch'),
        isTrue,
      );
    });

    test('older Hyprland falls back to the classic dispatchers', () async {
      final ok = await placeOnTiler(
        size: size,
        env: {'HYPRLAND_INSTANCE_SIGNATURE': 'x'},
        linux: true,
        processId: 7,
        run: answer(
          (args) => args.first == 'dispatch' ? 'Invalid dispatcher' : 'ok\nok',
        ),
      );
      expect(ok, isTrue);
      expect(calls.last, [
        'hyprctl',
        '--batch',
        hyprlandLegacyBatch(7, size: size),
      ]);
    });

    test('tries again while the window is not mapped yet', () async {
      var tries = 0;
      final ok = await placeOnTiler(
        size: size,
        env: {'HYPRLAND_INSTANCE_SIGNATURE': 'x'},
        linux: true,
        processId: 7,
        wait: Duration.zero,
        run: (exe, args) async {
          calls.add(args);
          tries++;
          return ProcessResult(0, 0, tries < 3 ? 'window not found' : 'ok', '');
        },
      );
      expect(ok, isTrue);
      expect(tries, 3 + 3); // two misses, then the four steps
    });

    test('does nothing outside a tiling compositor', () async {
      final ok = await placeOnTiler(
        size: size,
        env: const {},
        linux: true,
        run: answer((_) => 'ok'),
      );
      expect(ok, isFalse);
      expect(calls, isEmpty);
    });

    test('a missing hyprctl is not an error', () async {
      final ok = await placeOnTiler(
        size: size,
        env: {'HYPRLAND_INSTANCE_SIGNATURE': 'x'},
        linux: true,
        run: (exe, args) => throw const ProcessException('hyprctl', []),
      );
      expect(ok, isFalse);
    });

    test('sway floats by criteria', () async {
      await placeOnTiler(
        size: size,
        env: {'SWAYSOCK': 's'},
        linux: true,
        processId: 7,
        run: answer((_) => '[ { "success": true } ]'),
      );
      expect(calls.single, ['swaymsg', swayCommand(7, size: size)]);
    });
  });

  group('the small window', () {
    const screen = '{"x":0,"y":48,"width":1920,"height":1032}';
    const small = Rect.fromLTWH(1416, 786, 480, 270);
    final sent = <List<String>>[];
    setUp(sent.clear);

    CommandRunner sway({required String window, bool i3 = false}) =>
        (exe, args) async {
          expect(exe, i3 ? 'i3-msg' : 'swaymsg');
          if (args.last == 'get_tree') {
            return ProcessResult(
              0,
              0,
              '{"type":"root","nodes":[{"type":"workspace","name":"1",'
                  '"nodes":[{"type":"con","pid":3,"window":1,"focused":false},'
                  '$window]}]}',
              '',
            );
          }
          if (args.last == 'get_workspaces') {
            return ProcessResult(0, 0, '[{"focused":true,"rect":$screen}]', '');
          }
          sent.add(args);
          return ProcessResult(0, 0, '[{"success":true}]', '');
        };

    test('sway floats it in the corner and puts it back', () async {
      const env = {'SWAYSOCK': 's'};
      final run = sway(
        window:
            '{"type":"con","pid":7,"border":"normal","current_border_width":2,'
            '"rect":{"x":0,"y":48,"width":960,"height":1032}}',
      );
      final before = await smallWindowOnTiler(
        const Size(480, 270),
        env: env,
        linux: true,
        processId: 7,
        run: run,
      );
      expect(before!.floating, isFalse);
      expect(before.workspace, '1');
      expect(sent.single, [swaySmall(Tiler.sway, 7, small)]);
      expect(sent.single.single, contains('border none'));
      await bigWindowOnTiler(
        before,
        env: env,
        linux: true,
        processId: 7,
        run: run,
      );
      expect(sent.last, [
        '[pid=7] sticky disable, border normal 2, floating disable',
      ]);
      await bigWindowOnTiler(
        before,
        home: true,
        env: env,
        linux: true,
        processId: 7,
        run: run,
      );
      expect(sent.last.single, contains('move container to workspace "1"'));
    });

    test('i3 finds it by its focus, then by a mark', () async {
      const env = {'I3SOCK': 's'};
      final run = sway(
        i3: true,
        window:
            '{"type":"con","window":9,"focused":true,"floating":"user_on",'
            '"border":"none","rect":{"x":10,"y":60,"width":900,"height":600}}',
      );
      final before = await smallWindowOnTiler(
        const Size(480, 270),
        env: env,
        linux: true,
        run: run,
      );
      expect(before!.floating, isTrue);
      expect(sent.single.single, startsWith('mark --add otakase, '));
      await bigWindowOnTiler(before, env: env, linux: true, run: run);
      expect(sent.last, [
        '[con_mark="^otakase\$"] sticky disable, border none, '
            'resize set 900 600, move absolute position 10 60, unmark otakase',
      ]);
    });

    test('Hyprland places it on the monitor it is on', () async {
      const env = {'HYPRLAND_INSTANCE_SIGNATURE': 'x'};
      Future<ProcessResult> run(String exe, List<String> args) async {
        if (args.last == 'clients') {
          return ProcessResult(
            0,
            0,
            '[{"pid":7,"mapped":true,"monitor":1,"floating":false,'
                '"at":[2000,40],"size":[900,1000],"workspace":{"id":4}}]',
            '',
          );
        }
        if (args.last == 'monitors') {
          return ProcessResult(
            0,
            0,
            '[{"id":0,"x":0,"y":0,"width":1920,"height":1080,"scale":1},'
                '{"id":1,"x":1920,"y":0,"width":3840,"height":2160,"scale":2,'
                '"transform":0,"reserved":[0,40,0,0]}]',
            '',
          );
        }
        sent.add(args);
        return ProcessResult(0, 0, 'ok', '');
      }

      final before = await smallWindowOnTiler(
        const Size(480, 270),
        env: env,
        linux: true,
        processId: 7,
        run: run,
      );
      const place = Rect.fromLTWH(1920 + 1416, 786, 480, 270);
      expect(before!.workspace, '4');
      expect(sent.map((c) => c.last), hyprlandSmallLua(7, place));
      sent.clear();
      await bigWindowOnTiler(
        before,
        env: env,
        linux: true,
        processId: 7,
        run: run,
      );
      expect(sent.map((c) => c.last), hyprlandBigLua(7, before));
      expect(sent.last.last, contains('action = "disable"'));
    });

    test('other desktops are left to the window itself', () async {
      final before = await smallWindowOnTiler(
        const Size(480, 270),
        env: const {},
        linux: true,
        run: (exe, args) => fail('asked $exe'),
      );
      expect(before, isNull);
    });
  });
}
