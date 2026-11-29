import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/player/resume_guard.dart';

void main() {
  test('a dropped stream falling to zero keeps the played spot', () {
    const at = Duration(minutes: 12);
    expect(droppedToStart(Duration.zero, at, null), isTrue);
    expect(droppedToStart(const Duration(milliseconds: 400), at, null), isTrue);
    // Asked for: back to the start on purpose.
    expect(droppedToStart(Duration.zero, at, Duration.zero), isFalse);
    // A seek elsewhere does not excuse a fall to zero.
    expect(
      droppedToStart(Duration.zero, at, const Duration(minutes: 5)),
      isTrue,
    );
    // Early in the episode and ordinary progress are taken as they come.
    expect(
      droppedToStart(Duration.zero, const Duration(seconds: 3), null),
      isFalse,
    );
    expect(droppedToStart(const Duration(minutes: 13), at, null), isFalse);
  });
}
