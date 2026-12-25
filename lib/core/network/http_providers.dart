import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/retry.dart';
import 'package:podcast_core/podcast_core.dart';

/// Identifies the app to podcast hosts (some reject generic agents).
const kUserAgent =
    'PodcastApp/2.0 (Android; +https://github.com/tanakaderoy/Flutter_PodCast)';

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

/// Builds the HTTP client: User-Agent + 2 retries on 5xx/socket errors.
/// Size caps and timeouts are applied per call (`cappedGet`).
http.Client createHttpClient() => UserAgentClient(
  RetryClient(
    http.Client(),
    retries: 2,
    when: (r) => r.statusCode >= 500,
    whenError: (e, _) => e is SocketException || e is http.ClientException,
  ),
);

/// The one shared HTTP client.
final httpClientProvider = Provider<http.Client>((ref) {
  final client = createHttpClient();
  ref.onDispose(client.close);
  return client;
});

/// The Apple storefront of the device's region, for charts and search.
/// Follows the system language settings while the app runs.
final storefrontProvider = Provider<String>((ref) {
  final binding = WidgetsBinding.instance;
  final observer = _LocaleObserver(ref.invalidateSelf);
  binding.addObserver(observer);
  ref.onDispose(() => binding.removeObserver(observer));
  return storefrontFor([
    for (final locale in binding.platformDispatcher.locales) locale.countryCode,
  ]);
});

final class _LocaleObserver with WidgetsBindingObserver {
  _LocaleObserver(this.onChanged);

  final void Function() onChanged;

  @override
  void didChangeLocales(List<Locale>? locales) => onChanged();
}

final itunesApiProvider = Provider<ItunesApi>(
  (ref) => ItunesClient(
    ref.watch(httpClientProvider),
    country: ref.watch(storefrontProvider),
  ),
);
