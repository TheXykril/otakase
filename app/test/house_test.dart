import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/look_arrival.dart';

void main() {
  test('one falls through the thickest stroke', () {
    // A thin bar over the whole height, and a thick one beside it.
    final (at, far) = KanjiHole.thickest(
      (x, y) => x == 3 || (x >= 10 && x < 21 && y >= 8 && y < 24),
      32,
    );
    expect(at.$1, 15);
    expect(at.$2, inInclusiveRange(13, 18));
    expect(far, 6);
    expect(KanjiHole.thickest((_, _) => false, 8).$2, 0);
  });
}
