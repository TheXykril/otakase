import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/downloads.dart';
import 'package:otakase/data/episode_completion.dart';

void main() {
  const film = Duration(minutes: 120);
  bool leave(int minute, {bool toNext = false}) => leavingCounts(
    Duration(minutes: minute),
    film,
    const [],
    percent: 85,
    toNext: toNext,
    nearEnd: true,
  );

  test('a film left near its end is watched, skipped there or not', () {
    // 85% is minute 102, with 18 minutes still to go.
    expect(leave(105), isFalse);
    expect(leave(111), isTrue);
  });

  test('a series episode left for the next one is watched', () {
    expect(leave(30), isFalse);
    expect(leave(30, toNext: true), isTrue);
    expect(leave(0, toNext: true), isFalse);
  });

  test('a placeholder clip is far shorter than the episode', () {
    expect(copyLengthPlausible(const Duration(minutes: 1), 16 * 60), isFalse);
    expect(copyLengthPlausible(const Duration(minutes: 11), 16 * 60), isTrue);
    expect(copyLengthPlausible(const Duration(minutes: 1), 0), isTrue);
  });

  test('a download keeps what it is', () {
    final item = DownloadItem(
      id: 'anime:al:21:3:sub',
      kind: 'anime',
      title: 'One Piece',
      label: 'Episode 3',
      base: '/tmp/x',
      meta: {
        'anime': {'id': 21},
        'episode': 3,
      },
    );
    final back = DownloadItem.fromJson(item.toJson());
    expect(back.meta['episode'], 3);
    expect((back.meta['anime'] as Map)['id'], 21);
    final old = DownloadItem.fromJson({'id': 'x', 'kind': 'movie'});
    expect(old.meta, isEmpty);
  });
}
