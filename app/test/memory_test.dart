import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/memory.dart';

void main() {
  test('a cache keeps only its newest answers', () {
    final cache = <String, int>{};
    for (var i = 0; i < 5; i++) {
      remember(cache, '$i', i, max: 3);
    }
    expect(cache.keys, ['2', '3', '4']);
    remember(cache, '2', 9, max: 3);
    remember(cache, '5', 5, max: 3);
    expect(cache, {'4': 4, '2': 9, '5': 5});
  });
}
