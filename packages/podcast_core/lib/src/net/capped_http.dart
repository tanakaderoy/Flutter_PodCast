import 'dart:async';
import 'dart:convert';
import 'dart:io' show IOException;

import 'package:http/http.dart' as http;

import '../result.dart';

/// Response size limits. Bodies are streamed and aborted beyond the cap.
abstract final class BodyLimits {
  /// RSS feeds.
  static const feedBytes = 10 * 1024 * 1024;

  /// iTunes / Apple charts JSON.
  static const apiBytes = 2 * 1024 * 1024;
}

/// Maximum redirects followed for any request.
const kMaxRedirects = 5;

/// A capped, timed-out GET's outcome.
final class CappedResponse {
  const CappedResponse(this.statusCode, this.headers, this.bodyBytes);

  final int statusCode;
  final Map<String, String> headers;
  final List<int> bodyBytes;

  /// UTF-8 decoded body (malformed sequences replaced).
  String get body => utf8.decode(bodyBytes, allowMalformed: true);
}

/// Sends a GET to [uri] and reads at most [maxBytes] of the body.
///
/// [timeout] bounds the whole exchange (headers + body). Network errors map to
/// [NetworkFailure]; an oversized body to [ResponseTooLargeFailure].
Future<Result<CappedResponse>> cappedGet(
  http.Client client,
  Uri uri, {
  required int maxBytes,
  required Duration timeout,
  Map<String, String> headers = const {},
}) async {
  final request = http.Request('GET', uri)
    ..followRedirects = true
    ..maxRedirects = kMaxRedirects
    ..headers.addAll(headers);
  try {
    return await _send(client, request, maxBytes).timeout(timeout);
  } on TimeoutException catch (e) {
    return Err(NetworkFailure(e));
  } on http.ClientException catch (e) {
    return Err(NetworkFailure(e));
  } on IOException catch (e) {
    return Err(NetworkFailure(e));
  }
}

Future<Result<CappedResponse>> _send(
  http.Client client,
  http.Request request,
  int maxBytes,
) async {
  final response = await client.send(request);
  final declared = response.contentLength;
  if (declared != null && declared > maxBytes) {
    unawaited(response.stream.listen(null).cancel());
    return Err(ResponseTooLargeFailure(maxBytes));
  }
  final bytes = <int>[];
  await for (final chunk in response.stream) {
    if (bytes.length + chunk.length > maxBytes) {
      return Err(ResponseTooLargeFailure(maxBytes));
    }
    bytes.addAll(chunk);
  }
  return Ok(CappedResponse(response.statusCode, response.headers, bytes));
}
