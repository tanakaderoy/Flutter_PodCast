import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

ItunesClient clientReturning(String body, {int status = 200, List<Uri>? log}) {
  return ItunesClient(
    MockClient((req) async {
      log?.add(req.url);
      return http.Response(body, status);
    }),
  );
}

void main() {
  group('URL construction', () {
    final c = ItunesClient(MockClient((_) async => http.Response('', 200)));

    test('search encodes term, limit and country', () {
      final uri = c.searchUri(' planet money & co ', limit: 10);
      expect(uri.scheme, 'https');
      expect(uri.host, 'itunes.apple.com');
      expect(uri.path, '/search');
      expect(uri.queryParameters, {
        'media': 'podcast',
        'entity': 'podcast',
        'term': 'planet money & co',
        'limit': '10',
        'country': 'US',
      });
      expect(uri.toString(), contains('term=planet+money+%26+co'));
    });

    test('lookup joins ids', () {
      final uri = c.lookupUri([1, 2, 3]);
      expect(uri.path, '/lookup');
      expect(uri.queryParameters['id'], '1,2,3');
      expect(uri.queryParameters['entity'], 'podcast');
    });

    test('top charts and per-genre charts', () {
      expect(
        c.topChartsUri(limit: 25).toString(),
        'https://rss.marketingtools.apple.com/api/v2/us/podcasts/top/25/podcasts.json',
      );
      expect(
        c.topChartsUri(limit: 50, genreId: 1303).toString(),
        'https://itunes.apple.com/us/rss/toppodcasts/limit=50/genre=1303/json',
      );
    });

    test('country is configurable', () {
      final gb = ItunesClient(http.Client(), country: 'GB');
      expect(gb.searchUri('x').queryParameters['country'], 'GB');
      expect(gb.topChartsUri().path, startsWith('/api/v2/gb/'));
    });
  });

  test('search parses results and drops rows without feedUrl', () async {
    final log = <Uri>[];
    final r = await clientReturning(
      fixture('itunes_search.json'),
      log: log,
    ).search('planet money');
    final list = r.valueOrNull!;
    expect(list, hasLength(3));
    expect(list.first.title, 'Planet Money');
    expect(list.first.feedUrl, 'https://feeds.npr.org/510289/podcast.xml');
    expect(list.every((e) => e.artworkUrl!.startsWith('https://')), isTrue);
    expect(log.single.path, '/search');
  });

  test('blank search does not hit the network', () async {
    final log = <Uri>[];
    final r = await clientReturning('{}', log: log).search('  ');
    expect(r.valueOrNull, isEmpty);
    expect(log, isEmpty);
  });

  test('lookup returns feed urls', () async {
    final r = await clientReturning(fixture('itunes_lookup.json'))
        .lookup([290783428]);
    expect(r.valueOrNull!.single.itunesId, 290783428);
  });

  test('search and lookup canonicalize http feed urls to https', () async {
    const body = '''
{"results":[
  {"collectionId":1,"collectionName":"Http Show","feedUrl":"  HTTP://Example.COM:80/feed.xml?a=1  ","artworkUrl600":"http://cdn.example.com/1.jpg"},
  {"collectionId":2,"collectionName":"Bad Feed","feedUrl":"ftp://example.com/feed.xml"},
  {"collectionId":3,"collectionName":"Custom Port","feedUrl":"http://example.com:8080/feed"}
]}''';
    final searched = (await clientReturning(body).search('http')).valueOrNull!;
    expect(searched.map((e) => e.itunesId), [1, 3]);
    expect(searched[0].feedUrl, 'https://example.com/feed.xml?a=1');
    expect(searched[1].feedUrl, 'https://example.com:8080/feed');

    final lookedUp = (await clientReturning(body).lookup([1, 3])).valueOrNull!;
    expect(lookedUp.map((e) => e.feedUrl), [
      'https://example.com/feed.xml?a=1',
      'https://example.com:8080/feed',
    ]);
  });

  test('topCharts parses Apple chart rows', () async {
    final r = await clientReturning(fixture('apple_top_charts.json'))
        .topCharts(limit: 3);
    final list = r.valueOrNull!;
    expect(list.map((e) => e.title), [
      'The Daily',
      'Crime Junkie',
      'The Joe Rogan Experience',
    ]);
    expect(list.first.itunesId, 1200361736);
    expect(list.first.genres, ['News']);
    expect(list.first.artworkUrl, endsWith('/600x600bb.jpg'));
  });

  test('legacy genre chart shape', () async {
    const body = '''
{"feed":{"entry":[{"im:name":{"label":"Show"},"im:artist":{"label":"Me"},
"im:image":[{"label":"http://a/55x55bb.png"},{"label":"http://a/170x170bb.png"}],
"id":{"label":"x","attributes":{"im:id":"77"}},
"category":{"attributes":{"label":"Comedy"}}}]}}''';
    final r = await clientReturning(body).topCharts(genreId: 1303);
    final e = r.valueOrNull!.single;
    expect(e.itunesId, 77);
    expect(e.title, 'Show');
    expect(e.genres, ['Comedy']);
    expect(e.artworkUrl, 'https://a/600x600bb.jpg');
  });

  test('non-200 maps to HttpStatusFailure', () async {
    final r = await clientReturning('nope', status: 503).search('x');
    expect(r.failureOrNull, isA<HttpStatusFailure>());
    expect((r.failureOrNull! as HttpStatusFailure).statusCode, 503);
  });

  test('bad JSON maps to ParseFailure', () async {
    expect(
      (await clientReturning('not json').search('x')).failureOrNull,
      isA<ParseFailure>(),
    );
    expect(
      (await clientReturning('{"results": 3}').search('x')).failureOrNull,
      isA<ParseFailure>(),
    );
  });

  test('socket and client errors map to NetworkFailure', () async {
    final socket = ItunesClient(
      MockClient((_) async => throw const SocketException('down')),
    );
    expect((await socket.search('x')).failureOrNull, isA<NetworkFailure>());
    final client = ItunesClient(
      MockClient((_) async => throw http.ClientException('x')),
    );
    expect((await client.lookup([1])).failureOrNull, isA<NetworkFailure>());
  });

  test('timeout maps to NetworkFailure', () async {
    final slow = ItunesClient(
      MockClient((_) => Completer<http.Response>().future),
      timeout: const Duration(milliseconds: 20),
    );
    expect((await slow.search('x')).failureOrNull, isA<NetworkFailure>());
  });

  test('oversized body is rejected', () async {
    final big = 'x' * (BodyLimits.apiBytes + 1);
    expect(
      (await clientReturning(big).search('x')).failureOrNull,
      isA<ResponseTooLargeFailure>(),
    );
  });
}
