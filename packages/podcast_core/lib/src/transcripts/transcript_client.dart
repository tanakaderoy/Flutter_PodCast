import 'package:http/http.dart' as http;

import '../models/transcript.dart';
import '../models/transcript_ref.dart';
import '../net/capped_http.dart';
import '../net/safe_url.dart';
import '../result.dart';
import 'transcript_parser.dart';

/// Fetches and parses Podcasting 2.0 transcripts using a size-capped HTTP GET.
final class TranscriptClient {
  TranscriptClient(
    this._client, {
    this.maxBytes = 5 * 1024 * 1024,
    this.timeout = const Duration(seconds: 15),
    this.parser = const TranscriptParser(),
  });

  final http.Client _client;
  final int maxBytes;
  final Duration timeout;
  final TranscriptParser parser;

  /// Fetches and parses a single [TranscriptRef].
  Future<Result<Transcript>> fetchRef(TranscriptRef ref) async {
    final format = classifyTranscriptFormat(ref.type, url: ref.url);
    if (format == null) {
      return Err(ParseFailure('Unsupported transcript format: ${ref.type}'));
    }
    final uri = SafeUrl.parseHttps(ref.url);
    if (uri == null) {
      return Err(ParseFailure('Invalid transcript URL: ${ref.url}'));
    }
    final responseResult = await cappedGet(
      _client,
      uri,
      maxBytes: maxBytes,
      timeout: timeout,
    );
    switch (responseResult) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final response):
        if (response.statusCode != 200) {
          return Err(HttpStatusFailure(response.statusCode, uri));
        }
        return parser.parse(
          response.body,
          format: format,
          language: ref.language,
        );
    }
  }

  /// Fetches the highest-ranked supported transcript from [refs], falling back
  /// through lower-ranked candidates if fetching or parsing fails.
  ///
  /// Returns `Err(NotFoundFailure('Transcript'))` when [refs] contains no
  /// supported format, or the last failure if all candidates fail.
  Future<Result<Transcript>> fetchPreferred(
    List<TranscriptRef> refs, {
    String? preferredLanguage,
  }) async {
    final ranked = rankTranscriptRefs(
      refs,
      preferredLanguage: preferredLanguage,
    );
    if (ranked.isEmpty) return const Err(NotFoundFailure('Transcript'));
    Failure? lastFailure;
    for (final ref in ranked) {
      final result = await fetchRef(ref);
      switch (result) {
        case Ok():
          return result;
        case Err(:final failure):
          lastFailure = failure;
      }
    }
    return Err(lastFailure ?? const NotFoundFailure('Transcript'));
  }
}
