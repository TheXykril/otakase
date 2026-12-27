import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/stay_awake.dart';

void main() {
  test('screen stays on while work runs or the setting is on', () async {
    final calls = <(bool, WorkNote?)>[];
    final awake = StayAwake(
      apply: (screen, work) async {
        calls.add((screen, work));
      },
    );

    final update = workNote('Downloading the Otakase update', progress: .414);
    awake.busy('update', true, said: update);
    expect(calls.last, (true, update));
    expect(update.percent, 41);

    final saving = workNote('Saving 2 episodes', downloads: true);
    awake.busy('downloads', true, said: saving);
    awake.busy('update', false);
    expect(calls.last, (true, saving));

    awake.busy('downloads', false);
    expect(calls.last, (false, null));

    awake.always = true;
    expect(calls.last, (true, null));
    // Everybody fell asleep, and the setting is read again after that.
    awake
      ..night = true
      ..always = true;
    expect(calls.last, (false, null));
    awake.night = false;
    expect(calls.last, (true, null));
    awake.always = false;
    expect(calls.last, (false, null));

    // A paused cast.
    awake.busy('cast', true, said: workNote('Casting to TV'), screen: false);
    expect(calls.last, (false, workNote('Casting to TV')));
  });

  test('repeated states are not sent again', () async {
    var count = 0;
    final awake = StayAwake(apply: (_, _) async => count++);
    for (final progress in [.411, .414]) {
      awake.busy(
        'downloads',
        true,
        said: workNote('Saving 1 episode', progress: progress),
      );
    }
    awake.always = true;
    expect(count, 1);
  });
}
