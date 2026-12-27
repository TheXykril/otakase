import 'dart:async';

import 'package:http/http.dart' as http;

import 'app_log.dart';
import 'connection.dart';

/// Keeps a request from waiting for ever, and asks again when a short
/// problem of the network or the server got in the way.
///
/// Only what reads is asked again. A login, a score or a watched episode is
/// sent once: the server may have taken it although its answer got lost.
class SteadyClient extends http.BaseClient {
  SteadyClient(
    this._inner, {
    this.retries = 2,
    this.answerTimeout = const Duration(seconds: 12),
    this.sendTimeout = const Duration(seconds: 30),
    this.quietTimeout = const Duration(seconds: 20),
    this.pause = const Duration(milliseconds: 400),
  });

  final http.Client _inner;

  /// How often a request that reads is asked again.
  final int retries;

  /// How long one try of a request that reads waits for its answer to start.
  final Duration answerTimeout;

  /// The same for one that is sent only once.
  final Duration sendTimeout;

  /// How long an answer may stop in the middle.
  final Duration quietTimeout;

  /// The wait before the second try. Each one after that waits longer.
  final Duration pause;

  /// A server that asks for a longer wait than this is not asked again.
  static const longestWait = Duration(seconds: 3);
  static const _passing = {502, 503, 504};

  bool _closed = false;

  static bool _reads(http.BaseRequest request) {
    if (request is! http.Request) return false;
    if (request.method == 'GET' || request.method == 'HEAD') return true;
    // AniList takes its questions as a POST, too.
    return request.method == 'POST' &&
        request.url.host == 'graphql.anilist.co' &&
        !request.body.contains('mutation');
  }

  static http.Request _copy(http.Request request) =>
      http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection
        ..bodyBytes = request.bodyBytes;

  /// How long to wait before asking again, or null when [response] is final.
  Duration? _again(http.StreamedResponse response, int attempt) {
    if (_passing.contains(response.statusCode)) {
      return pause * (1 + 2 * attempt);
    }
    if (response.statusCode != 429) return null;
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    if (seconds == null || seconds < 0) return null;
    final wait = Duration(seconds: seconds);
    return wait <= longestWait ? wait : null;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is! http.Request || request is http.Abortable) {
      return _inner.send(request);
    }
    if (!_reads(request)) {
      return _bounded(await _inner.send(request).timeout(sendTimeout));
    }
    // The Discord bot's inbox holds its answer back this many seconds until
    // there is news.
    final held = int.tryParse(request.url.queryParameters['wait'] ?? '') ?? 0;
    for (var attempt = 0; ; attempt++) {
      final last = attempt >= retries;
      Duration wait;
      try {
        final response = await _inner
            .send(_copy(request))
            .timeout(answerTimeout + Duration(seconds: held));
        Connection.instance.reached();
        final again = last ? null : _again(response, attempt);
        if (again == null) return _bounded(response);
        response.stream.listen(null, onError: (_) {}).cancel().ignore();
        wait = again;
      } catch (_) {
        if (_closed) rethrow;
        if (last) {
          Connection.instance.missed();
          rethrow;
        }
        wait = pause * (1 + 2 * attempt);
      }
      await Future<void>.delayed(wait);
      if (_closed) throw http.ClientException('Closed', request.url);
      appLog('http', 'asking ${request.url.host} again');
    }
  }

  http.StreamedResponse _bounded(http.StreamedResponse response) =>
      http.StreamedResponse(
        http.ByteStream(response.stream.timeout(quietTimeout)),
        response.statusCode,
        contentLength: response.contentLength,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );

  @override
  void close() {
    _closed = true;
    _inner.close();
  }
}
