import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/retry.dart';
import 'package:podcast_core/podcast_core.dart';

/// Identifies the app to podcast hosts (some reject generic agents).
const kUserAgent =
    'TanakaCast/2.0 (Android; +https://github.com/tanakaderoy/Flutter_PodCast)';

/// Adds the User-Agent header to every request.
final class UserAgentClient extends http.BaseClient {
  UserAgentClient(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['User-Agent'] = kUserAgent;
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

/// The one shared HTTP client: User-Agent + 2 retries on 5xx/socket errors.
/// Size caps and timeouts are applied per call (`cappedGet`).
final httpClientProvider = Provider<http.Client>((ref) {
  final client = UserAgentClient(
    RetryClient(
      http.Client(),
      retries: 2,
      when: (r) => r.statusCode >= 500,
      whenError: (e, _) => e is SocketException || e is http.ClientException,
    ),
  );
  ref.onDispose(client.close);
  return client;
});

final itunesApiProvider = Provider<ItunesApi>(
  (ref) => ItunesClient(ref.watch(httpClientProvider)),
);
