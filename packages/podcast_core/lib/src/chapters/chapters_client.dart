import 'package:http/http.dart' as http;

import '../net/capped_http.dart';
import '../net/safe_url.dart';
import '../result.dart';
import 'chapters_parser.dart';

/// Fetches and parses Podcasting 2.0 JSON chapters over HTTPS.
final class ChaptersClient {
  const ChaptersClient(
    this._client, {
    this.maxBytes = BodyLimits.apiBytes,
    this.timeout = const Duration(seconds: 15),
    this.parser = const ChaptersParser(),
  });

  final http.Client _client;
  final int maxBytes;
  final Duration timeout;
  final ChaptersParser parser;

  /// Downloads and parses JSON chapters from [url].
  ///
  /// Upgrades `http` URLs to `https` and rejects unsafe URLs with
  /// [ParseFailure].
  Future<Result<ChapterList>> fetch(String url) async {
    final uri = SafeUrl.parseHttps(url);
    if (uri == null) {
      return const Err(ParseFailure('Invalid chapters URL'));
    }
    final result = await cappedGet(
      _client,
      uri,
      maxBytes: maxBytes,
      timeout: timeout,
      headers: const {'Accept': 'application/json+chapters, application/json'},
    );
    switch (result) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final response):
        if (response.statusCode != 200) {
          return Err(HttpStatusFailure(response.statusCode, uri));
        }
        return parser.parseJson(response.body);
    }
  }
}
