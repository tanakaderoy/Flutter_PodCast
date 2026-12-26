import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  test('searchEpisodesUri encodes podcastEpisode parameters', () {
    final client = ItunesClient(
      MockClient((_) async => http.Response('', 200)),
      country: 'GB',
    );
    final uri = client.searchEpisodesUri(' dart & flutter ', limit: 15);
    expect(uri.scheme, 'https');
    expect(uri.host, 'itunes.apple.com');
    expect(uri.path, '/search');
    expect(uri.queryParameters, {
      'media': 'podcast',
      'entity': 'podcastEpisode',
      'term': 'dart & flutter',
      'limit': '15',
      'country': 'GB',
    });
  });

  test(
    'searchEpisodes parses valid items and skips unsafe or incomplete rows',
    () async {
      final payload = jsonEncode({
        'results': [
          {
            'trackId': 101,
            'trackName': 'State Management Deep Dive',
            'collectionId': 55,
            'collectionName': 'Flutter Pod',
            'feedUrl': 'http://feeds.example.com/flutter.xml',
            'episodeUrl': 'https://cdn.example.com/ep101.mp3',
            'episodeGuid': 'ep-101',
            'description': 'All about Riverpod.',
            'trackTimeMillis': 1800000,
            'releaseDate': '2026-02-01T10:00:00Z',
            'artworkUrl600': 'http://cdn.example.com/art.jpg',
          },
          {
            'trackId': 102,
            'trackName': 'Missing audio',
            'feedUrl': 'https://feeds.example.com/flutter.xml',
          },
          {
            'trackId': 103,
            'trackName': 'Bad scheme',
            'feedUrl': 'ftp://feeds.example.com/bad.xml',
            'episodeUrl': 'https://cdn.example.com/ep103.mp3',
          },
        ],
      });
      final client = ItunesClient(
        MockClient((_) async => http.Response(payload, 200)),
      );
      final result = await client.searchEpisodes('riverpod');
      final items = result.valueOrNull!;
      expect(items, hasLength(1));
      final ep = items.single;
      expect(ep.itunesId, 101);
      expect(ep.title, 'State Management Deep Dive');
      expect(ep.podcastTitle, 'Flutter Pod');
      expect(ep.podcastItunesId, 55);
      expect(ep.feedUrl, 'https://feeds.example.com/flutter.xml');
      expect(ep.audioUrl, 'https://cdn.example.com/ep101.mp3');
      expect(ep.duration, const Duration(minutes: 30));
      expect(ep.artworkUrl, 'https://cdn.example.com/art.jpg');
      expect(ep.publishedAt, DateTime.utc(2026, 2, 1, 10));

      final model = ep.toEpisode();
      expect(
        model.id,
        Episode.idOf('https://feeds.example.com/flutter.xml', 'ep-101'),
      );
      expect(model.title, 'State Management Deep Dive');
    },
  );

  test('blank episode search returns empty without hitting network', () async {
    var calls = 0;
    final client = ItunesClient(
      MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    final result = await client.searchEpisodes('   ');
    expect(result.valueOrNull, isEmpty);
    expect(calls, 0);
  });
}
