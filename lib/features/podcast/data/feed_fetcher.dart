import 'package:http/http.dart' as http;
import 'package:podcast_core/podcast_core.dart';

/// Result of a conditional feed GET.
sealed class FeedResponse {
  const FeedResponse();
}

final class FeedNotModified extends FeedResponse {
  const FeedNotModified();
}

final class FeedBody extends FeedResponse {
  const FeedBody(this.body, {this.etag, this.lastModified});

  final String body;
  final String? etag;
  final String? lastModified;
}

/// Fetches RSS feeds (abstracted for tests).
abstract interface class FeedFetcher {
  Future<Result<FeedResponse>> fetch(
    String feedUrl, {
    String? etag,
    String? lastModified,
  });
}

/// HTTP implementation: HTTPS only, conditional GET, 30 s timeout, 10 MB cap.
final class HttpFeedFetcher implements FeedFetcher {
  const HttpFeedFetcher(this._client);

  final http.Client _client;

  static const timeout = Duration(seconds: 30);

  @override
  Future<Result<FeedResponse>> fetch(
    String feedUrl, {
    String? etag,
    String? lastModified,
  }) async {
    final uri = SafeUrl.parseHttps(feedUrl);
    if (uri == null) return const Err(ParseFailure('Unsupported feed URL'));
    final result = await cappedGet(
      _client,
      uri,
      maxBytes: BodyLimits.feedBytes,
      timeout: timeout,
      headers: {
        'Accept': 'application/rss+xml, application/xml;q=0.9, text/xml;q=0.8, */*;q=0.5',
        'If-None-Match': ?etag,
        'If-Modified-Since': ?lastModified,
      },
    );
    return switch (result) {
      Err(:final failure) => Err(failure),
      Ok(value: final r) when r.statusCode == 304 => const Ok(
        FeedNotModified(),
      ),
      Ok(value: final r) when r.statusCode == 200 => Ok(
        FeedBody(
          r.body,
          etag: r.headers['etag'],
          lastModified: r.headers['last-modified'],
        ),
      ),
      Ok(value: final r) when r.statusCode == 404 || r.statusCode == 410 =>
        const Err(NotFoundFailure('Feed')),
      Ok(value: final r) => Err(HttpStatusFailure(r.statusCode, uri)),
    };
  }
}
