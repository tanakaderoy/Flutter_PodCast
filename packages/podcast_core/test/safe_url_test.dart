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
        SafeUrl.httpsString('http://a.com:80/ep.mp3'),
        'https://a.com/ep.mp3',
      );
      expect(
        SafeUrl.httpsString('http://a.com:8080/x'),
        'https://a.com:8080/x',
      );
      expect(
        SafeUrl.httpsString('  HTTP://A.COM/feed?x=1&y=2  '),
        'https://a.com/feed?x=1&y=2',
      );
      expect(SafeUrl.httpsString('https://a.com:443/x'), 'https://a.com/x');
      expect(SafeUrl.httpsString('https://a.com/x'), 'https://a.com/x');
      expect(SafeUrl.httpsString('ftp://a.com'), isNull);
    });

    test('canonicalFeedUrl upgrades valid urls and trims others', () {
      expect(
        SafeUrl.canonicalFeedUrl('  HTTP://Example.COM:80/feed.xml?a=1  '),
        'https://example.com/feed.xml?a=1',
      );
      expect(
        SafeUrl.canonicalFeedUrl('http://example.com:8080/feed'),
        'https://example.com:8080/feed',
      );
      expect(
        SafeUrl.canonicalFeedUrl('https://example.com/feed.xml'),
        'https://example.com/feed.xml',
      );
      expect(
        SafeUrl.canonicalFeedUrl('  ftp://example.com  '),
        'ftp://example.com',
      );
      expect(SafeUrl.canonicalFeedUrl('   '), '');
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

    test('blocks https to http redirect downgrade', () async {
      final seen = <Uri>[];
      final client = MockClient((req) async {
        seen.add(req.url);
        expect(req.followRedirects, isFalse);
        return http.Response(
          '',
          302,
          headers: {'location': 'http://insecure.example.com/feed.xml'},
        );
      });
      final r = await cappedGet(
        client,
        Uri.parse('https://example.com/feed.xml'),
        maxBytes: 100,
        timeout: const Duration(seconds: 1),
      );
      expect(r.failureOrNull, isA<ParseFailure>());
      expect(seen, [Uri.parse('https://example.com/feed.xml')]);
    });

    test('blocks redirects to non-http schemes and userinfo URLs', () async {
      for (final target in [
        'file:///etc/passwd',
        'javascript:alert(1)',
        'ftp://example.com/a',
        'https://user:pw@example.com/a',
      ]) {
        final client = MockClient(
          (req) async => http.Response('', 302, headers: {'location': target}),
        );
        final r = await cappedGet(
          client,
          Uri.parse('https://example.com/start'),
          maxBytes: 100,
          timeout: const Duration(seconds: 1),
        );
        expect(r.failureOrNull, isA<ParseFailure>(), reason: target);
      }
    });

    test(
      'follows relative https redirect and strips auth cross-origin',
      () async {
        final seen = <http.Request>[];
        final client = MockClient((req) async {
          seen.add(req);
          if (req.url.path == '/start') {
            return http.Response('', 301, headers: {'location': '/hop'});
          }
          if (req.url.path == '/hop') {
            return http.Response(
              '',
              307,
              headers: {'location': 'https://cdn.other.test/final'},
            );
          }
          return http.Response('ok', 200);
        });
        final r = await cappedGet(
          client,
          Uri.parse('https://feeds.test/start'),
          maxBytes: 100,
          timeout: const Duration(seconds: 1),
          headers: {'Authorization': 'Bearer secret', 'Cookie': 'a=1'},
        );
        expect(r.valueOrNull?.body, 'ok');
        expect(seen, hasLength(3));
        expect(seen[1].url, Uri.parse('https://feeds.test/hop'));
        expect(seen[1].headers['Authorization'], 'Bearer secret');
        expect(seen[2].url, Uri.parse('https://cdn.other.test/final'));
        expect(seen[2].headers.containsKey('Authorization'), isFalse);
        expect(seen[2].headers.containsKey('Cookie'), isFalse);
      },
    );

    test('enforces kMaxRedirects limit', () async {
      final client = MockClient(
        (req) async => http.Response(
          '',
          302,
          headers: {'location': 'https://example.com/loop'},
        ),
      );
      final r = await cappedGet(
        client,
        Uri.parse('https://example.com/loop'),
        maxBytes: 100,
        timeout: const Duration(seconds: 1),
      );
      expect(r.failureOrNull, isA<NetworkFailure>());
    });

    test('cancels response stream on timeout', () async {
      var canceled = false;
      final client = MockClient.streaming((req, _) async {
        final stream = Stream<List<int>>.multi((controller) {
          controller.onCancel = () => canceled = true;
        });
        return http.StreamedResponse(stream, 200);
      });
      final r = await cappedGet(
        client,
        Uri.parse('https://example.com/slow'),
        maxBytes: 100,
        timeout: const Duration(milliseconds: 50),
      );
      expect(r.failureOrNull, isA<NetworkFailure>());
      await Future<void>.delayed(Duration.zero);
      expect(canceled, isTrue);
    });

    test('cancels response stream on body overflow', () async {
      var canceled = false;
      final client = MockClient.streaming((req, _) async {
        final stream = Stream<List<int>>.multi((controller) {
          controller.onCancel = () => canceled = true;
          controller.add(List.filled(6, 1));
        });
        return http.StreamedResponse(stream, 200);
      });
      final r = await cappedGet(
        client,
        Uri.parse('https://example.com/big'),
        maxBytes: 5,
        timeout: const Duration(seconds: 1),
      );
      expect(r.failureOrNull, isA<ResponseTooLargeFailure>());
      await Future<void>.delayed(Duration.zero);
      expect(canceled, isTrue);
    });
  });
}
