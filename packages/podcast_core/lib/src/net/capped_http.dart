import 'dart:async';
import 'dart:convert';
import 'dart:io' show IOException;

import 'package:http/http.dart' as http;

import '../result.dart';
import 'safe_url.dart';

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

sealed class _HopOutcome {
  const _HopOutcome();
}

final class _HopRedirect extends _HopOutcome {
  const _HopRedirect(this.location);

  final String location;
}

final class _HopComplete extends _HopOutcome {
  const _HopComplete(this.result);

  final Result<CappedResponse> result;
}

/// Sends a GET to [uri] and reads at most [maxBytes] of the body.
///
/// Redirects are followed manually (up to [kMaxRedirects]) so each hop is
/// validated by [SafeUrl.parse] and `https://` requests never downgrade to
/// cleartext `http://`. [timeout] bounds the whole exchange (headers + body).
/// Network errors map to [NetworkFailure]; an oversized body to
/// [ResponseTooLargeFailure]; unsafe redirects to [ParseFailure].
Future<Result<CappedResponse>> cappedGet(
  http.Client client,
  Uri uri, {
  required int maxBytes,
  required Duration timeout,
  Map<String, String> headers = const {},
}) async {
  final deadline = DateTime.now().add(timeout);
  var current = uri;
  final requestHeaders = Map<String, String>.from(headers);
  final requireHttps = current.scheme.toLowerCase() == 'https';
  try {
    for (var hop = 0; hop <= kMaxRedirects; hop++) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        return Err(
          NetworkFailure(TimeoutException('Request timed out', timeout)),
        );
      }
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers.addAll(requestHeaders);
      final outcome = await _sendHop(client, request, maxBytes, remaining);
      switch (outcome) {
        case _HopRedirect(:final location):
          if (hop == kMaxRedirects) {
            return Err(
              NetworkFailure(
                http.ClientException('Too many redirects', current),
              ),
            );
          }
          final next = _resolveRedirect(
            current,
            location,
            requireHttps: requireHttps,
          );
          if (next == null) {
            return const Err(ParseFailure('Blocked redirect URL'));
          }
          if (next.origin != current.origin) {
            requestHeaders.removeWhere((k, _) {
              final lower = k.toLowerCase();
              return lower == 'authorization' || lower == 'cookie';
            });
          }
          current = next;
        case _HopComplete(:final result):
          return result;
      }
    }
    return Err(
      NetworkFailure(http.ClientException('Too many redirects', current)),
    );
  } on TimeoutException catch (e) {
    return Err(NetworkFailure(e));
  } on http.ClientException catch (e) {
    return Err(NetworkFailure(e));
  } on IOException catch (e) {
    return Err(NetworkFailure(e));
  }
}

Uri? _resolveRedirect(
  Uri current,
  String location, {
  required bool requireHttps,
}) {
  final trimmed = location.trim();
  if (trimmed.isEmpty) return null;
  final Uri resolved;
  try {
    resolved = current.resolve(trimmed);
  } on FormatException {
    return null;
  }
  final parsed = SafeUrl.parse(resolved.toString());
  if (parsed == null) return null;
  if (requireHttps && parsed.scheme.toLowerCase() != 'https') return null;
  return parsed;
}

bool _isRedirectStatus(int code) =>
    code == 301 || code == 302 || code == 303 || code == 307 || code == 308;

void _cancelStream(http.ByteStream stream) {
  stream.listen(null).cancel().ignore();
}

Future<_HopOutcome> _sendHop(
  http.Client client,
  http.Request request,
  int maxBytes,
  Duration timeout,
) async {
  final sendFuture = client.send(request);
  var timedOut = false;
  unawaited(
    sendFuture.then((r) {
      if (timedOut) _cancelStream(r.stream);
    }, onError: (Object _) {}),
  );
  final http.StreamedResponse response;
  try {
    response = await sendFuture.timeout(timeout);
  } on TimeoutException {
    timedOut = true;
    rethrow;
  }
  final status = response.statusCode;
  final location = response.headers['location'];
  if (_isRedirectStatus(status) &&
      location != null &&
      location.trim().isNotEmpty) {
    _cancelStream(response.stream);
    return _HopRedirect(location);
  }
  final declared = response.contentLength;
  if (declared != null && declared > maxBytes) {
    _cancelStream(response.stream);
    return _HopComplete(Err(ResponseTooLargeFailure(maxBytes)));
  }
  final completer = Completer<Result<CappedResponse>>();
  final bytes = <int>[];
  late final StreamSubscription<List<int>> sub;
  sub = response.stream.listen(
    (chunk) {
      if (bytes.length + chunk.length > maxBytes) {
        sub.cancel().ignore();
        if (!completer.isCompleted) {
          completer.complete(Err(ResponseTooLargeFailure(maxBytes)));
        }
        return;
      }
      bytes.addAll(chunk);
    },
    onError: (Object e, StackTrace st) {
      if (!completer.isCompleted) completer.completeError(e, st);
    },
    onDone: () {
      if (!completer.isCompleted) {
        completer.complete(Ok(CappedResponse(status, response.headers, bytes)));
      }
    },
    cancelOnError: true,
  );
  try {
    return _HopComplete(await completer.future.timeout(timeout));
  } on TimeoutException {
    sub.cancel().ignore();
    rethrow;
  }
}
