import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/downloads.dart';
import 'package:otakase/ui/downloads_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Starts downloads and answers their status when told to.
class FakeDownloads extends CoreClient {
  final paths = <String>[];
  final state = <int, String>{};
  Completer<void>? hold;
  int asked = 0;
  @override
  Future<Map<String, dynamic>> request(
    Map<String, dynamic> input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    switch (input['operation']) {
      case 'download_start':
        paths.add(input['path'] as String);
        state[paths.length] = 'running';
        return {'id': paths.length};
      case 'download_status':
        asked++;
        await hold?.future;
        return {
          'downloads': [
            for (final e in state.entries)
              {
                'id': e.key,
                'state': e.value,
                'path': '${paths[e.key - 1]}.mp4',
              },
          ],
        };
      case 'download_forget' || 'download_cancel':
        state.remove(input['id']);
    }
    return {};
  }
}

void main() {
  group('saved files', () {
    late Directory folder;
    late FakeDownloads core;
    late DownloadManager downloads;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      folder = await Directory.systemTemp.createTemp('otakase-downloads');
      core = FakeDownloads();
      downloads = DownloadManager(
        core: core,
        preferences: await SharedPreferences.getInstance(),
        client: MockClient((_) async => http.Response('', 404)),
        folder: () async => folder.path,
      );
      addTearDown(() async {
        downloads.dispose();
        await folder.delete(recursive: true);
      });
    });

    Future<DownloadItem> save(
      int episode, {
      String mode = 'sub',
      String title = 'Story',
    }) async {
      final item = await downloads.start(
        id: 'anime:al:1:$episode:$mode',
        kind: 'anime',
        title: title,
        label: 'Episode $episode',
        stream: ResolvedStream.fromJson({'url': 'https://cdn.example/a.mp4'}),
      );
      final file = File('${core.paths.last}.mp4');
      await file.create(recursive: true);
      await downloads.refresh();
      return item;
    }

    test('deleting episode 1 leaves episode 10', () async {
      final first = await save(1), tenth = await save(10);
      await downloads.remove(first);
      expect(await File('${first.base}.mp4').exists(), isFalse);
      expect(await File('${tenth.base}.mp4').exists(), isTrue);
    });

    test('the sub and the dub of an episode are two files', () async {
      final sub = await save(1), dub = await save(1, mode: 'dub');
      expect(dub.base, isNot(sub.base));
      await downloads.remove(sub);
      expect(await File('${dub.base}.mp4').exists(), isTrue);
    });

    test('episodes of a show with a very long name are apart', () async {
      final title = '長い題名の物語' * 30;
      final first = await save(1, title: title);
      final second = await save(2, title: title);
      expect(first.base, endsWith(' - Episode 1'));
      expect(second.base, endsWith(' - Episode 2'));
    });

    test('a slow answer does not fail a finished download', () async {
      final item = await downloads.start(
        id: 'anime:al:1:1:sub',
        kind: 'anime',
        title: 'Story',
        label: 'Episode 1',
        stream: ResolvedStream.fromJson({'url': 'https://cdn.example/a.mp4'}),
      );
      core.hold = Completer();
      final first = downloads.refresh(), second = downloads.refresh();
      core.state[1] = 'done';
      core.hold!.complete();
      await Future.wait([first, second]);
      expect(core.asked, 1);
      expect(item.done, isTrue);
    });

    test('a paused download keeps its place until it goes on', () async {
      final item = await save(1);
      // The core is being asked while it is paused.
      core.hold = Completer();
      final asking = downloads.refresh();
      await downloads.pause(item);
      core.hold!.complete();
      await asking;
      expect((item.state, item.running), ('paused', false));
      expect(core.state, isEmpty);
      final kept = DownloadManager(
        core: core,
        preferences: await SharedPreferences.getInstance(),
        client: MockClient((_) async => http.Response('', 404)),
      );
      addTearDown(kept.dispose);
      expect(kept.items.single.paused, isTrue);

      final again = await save(1);
      expect(again.running, isTrue);
      expect(core.paths.toSet(), hasLength(1));
      expect(downloads.items, [again]);
    });
  });

  test('failed downloads read in plain words', () {
    expect(
      downloadErrorText('the server answered 429'),
      'The source is busy. Try again in a few minutes.',
    );
    expect(downloadErrorText('the server answered 503'), contains('trouble'));
    expect(
      downloadErrorText('the server answered 404'),
      isNot(contains('404')),
    );
    expect(downloadErrorText(''), 'Failed');
    expect(
      downloadErrorText('Stopped when the app closed.'),
      'Stopped when the app closed.',
    );
  });

  test('only downloads that know what they saved offer Retry', () {
    DownloadItem item(Map<String, dynamic> meta) => DownloadItem(
      id: 'x',
      kind: 'anime',
      title: 'Story',
      label: 'Episode 1',
      base: '/tmp/Story',
      state: 'failed',
      meta: meta,
    );
    expect(canRetryDownload(item(const {})), isFalse);
    expect(
      canRetryDownload(
        item({
          'anime': {'id': 1, 'title': 'Story'},
          'episode': 1,
        }),
      ),
      isTrue,
    );
    expect(
      canRetryDownload(
        item({
          'title': {'kind': 'movie', 'trakt': 2, 'title': 'Film'},
        }),
      ),
      isTrue,
    );
  });
}
