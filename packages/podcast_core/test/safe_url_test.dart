import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  group('SafeUrl.parse', () {
    test('accepts http and https', () {
      expect(SafeUrl.parse('https://a.com/x?y=1'), isNotNull);
      expect(SafeUrl.parse('  http://a.com  ').toString(), 'http://a.com');
      expect(SafeUrl.parse('HTTPS://A.com'), isNotNull);
    });

    test('rejects dangerous and malformed urls', () {
      for (final raw in [
        'javascript:alert(1)',
        'intent://x#Intent;scheme=http;end',
        'file:///etc/passwd',
        'content://com.android.contacts',
        'data:text/html,<b>x</b>',
        'https://user:pw@a.com/',
        '/relative/path',
        'https://',
        '',
        null,
        'https://a.com/${'x' * 3000}',
      ]) {
        expect(SafeUrl.parse(raw), isNull, reason: raw);
      }
    });

    test('parseHttps upgrades http', () {
      expect(
        SafeUrl.httpsString('http://a.com/ep.mp3'),
        'https://a.com/ep.mp3',
      );
      expect(
        SafeUrl.httpsString('http://a.com:8080/x'),
        'https://a.com:8080/x',
      );
      expect(SafeUrl.httpsString('https://a.com/x'), 'https://a.com/x');
      expect(SafeUrl.httpsString('ftp://a.com'), isNull);
    });
  });

  group('cappedGet', () {
    test('rejects by declared content-length', () async {
      final client = MockClient.streaming(
        (req, _) async => http.StreamedResponse(
          Stream.value(List.filled(10, 1)),
          200,
          contentLength: 10,
        ),
      );
      final r = await cappedGet(
        client,
        Uri.parse('https://a'),
        maxBytes: 5,
        timeout: const Duration(seconds: 1),
      );
      expect(r.failureOrNull, isA<ResponseTooLargeFailure>());
    });

    test('rejects streamed bodies beyond the cap', () async {
      final client = MockClient.streaming(
        (req, _) async => http.StreamedResponse(
          Stream.fromIterable([List.filled(4, 1), List.filled(4, 1)]),
          200,
        ),
      );
      final r = await cappedGet(
        client,
        Uri.parse('https://a'),
        maxBytes: 5,
        timeout: const Duration(seconds: 1),
      );
      expect(r.failureOrNull, isA<ResponseTooLargeFailure>());
    });

    test('returns body, status and headers within the cap', () async {
      final client = MockClient(
        (req) async => http.Response(
          'héllo',
          200,
          headers: {'etag': 'v1', 'content-type': 'text/plain; charset=utf-8'},
        ),
      );
      final r = await cappedGet(
        client,
        Uri.parse('https://a'),
        maxBytes: 100,
        timeout: const Duration(seconds: 1),
        headers: {'If-None-Match': 'v0'},
      );
      final res = r.valueOrNull!;
      expect(res.statusCode, 200);
      expect(res.body, 'héllo');
      expect(res.headers['etag'], 'v1');
    });
  });
}
