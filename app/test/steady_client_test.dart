import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/steady_client.dart';

void main() {
  const quick = Duration(milliseconds: 1);
  final page = Uri.parse('https://example.com/list');
  final anilist = Uri.parse('https://graphql.anilist.co');

  SteadyClient client(MockClient inner) => SteadyClient(
    inner,
    pause: quick,
    answerTimeout: const Duration(milliseconds: 60),
    sendTimeout: const Duration(milliseconds: 60),
    quietTimeout: const Duration(milliseconds: 60),
  );

  test('a read is asked again after a short problem', () async {
    var asked = 0;
    final c = client(
      MockClient((r) async {
        asked++;
        if (asked == 1) throw http.ClientException('reset');
        if (asked == 2) return http.Response('busy', 503);
        return http.Response('fine', 200);
      }),
    );
    expect((await c.get(page)).body, 'fine');
    expect(asked, 3);
  });

  test('it gives up after three tries', () async {
    var asked = 0;
    final c = client(
      MockClient((r) async {
        asked++;
        return http.Response('busy', 503);
      }),
    );
    expect((await c.get(page)).statusCode, 503);
    expect(asked, 3);
  });

  test('a refusal is final', () async {
    var asked = 0;
    final c = client(
      MockClient((r) async {
        asked++;
        return http.Response('no', asked == 1 ? 404 : 200);
      }),
    );
    expect((await c.get(page)).statusCode, 404);
    expect(asked, 1);
  });

  test('a long wait asked for by the server is not sat out', () async {
    var asked = 0;
    final c = client(
      MockClient((r) async {
        asked++;
        return http.Response('slow down', 429, headers: {'retry-after': '60'});
      }),
    );
    expect((await c.get(page)).statusCode, 429);
    expect(asked, 1);
  });

  test('what changes something is sent once', () async {
    var asked = 0;
    final c = client(
      MockClient((r) async {
        asked++;
        throw http.ClientException('reset');
      }),
    );
    await expectLater(c.post(page, body: 'x'), throwsA(anything));
    expect(asked, 1);
    await expectLater(
      c.post(anilist, body: jsonEncode({'query': 'mutation{Save{id}}'})),
      throwsA(anything),
    );
    expect(asked, 2);
  });

  test('a question to AniList is asked again, with its text', () async {
    final heard = <String>[];
    final c = client(
      MockClient((r) async {
        heard.add(r.body);
        return http.Response('{}', heard.length == 1 ? 502 : 200);
      }),
    );
    final body = jsonEncode({'query': 'query{Viewer{id}}'});
    expect((await c.post(anilist, body: body)).statusCode, 200);
    expect(heard, [body, body]);
  });

  test('silence ends', () async {
    var asked = 0;
    final silent = client(
      MockClient((r) {
        asked++;
        return Completer<http.Response>().future;
      }),
    );
    await expectLater(silent.get(page), throwsA(isA<TimeoutException>()));
    expect(asked, 3);

    final stuck = client(
      MockClient.streaming(
        (r, _) async =>
            http.StreamedResponse(StreamController<List<int>>().stream, 200),
      ),
    );
    await expectLater(stuck.get(page), throwsA(isA<TimeoutException>()));
  });

  test('an answer the server holds back on purpose is waited for', () async {
    final c = client(
      MockClient((r) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return http.Response('news', 200);
      }),
    );
    expect((await c.get(page.replace(query: 'wait=1'))).body, 'news');
  });

  test('closing ends the tries', () async {
    var asked = 0;
    late final SteadyClient c;
    c = client(
      MockClient((r) async {
        asked++;
        c.close();
        throw http.ClientException('reset');
      }),
    );
    await expectLater(c.get(page), throwsA(isA<http.ClientException>()));
    expect(asked, 1);
  });
}
