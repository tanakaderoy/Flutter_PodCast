import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  test('takes the first region Apple has a storefront for', () {
    expect(storefrontFor(['GB']), 'GB');
    expect(storefrontFor(['za', 'GB']), 'ZA');
    expect(storefrontFor([null, '419', 'MX']), 'MX');
  });

  test('falls back to the US', () {
    expect(storefrontFor([]), 'US');
    expect(storefrontFor([null, '', '001']), 'US');
    expect(storefrontFor(['CU']), 'US');
  });

  test('storefronts without charts get US charts but search locally', () {
    for (final country in [
      'AD',
      'BD',
      'CF',
      'ET',
      'GN',
      'LI',
      'MC',
      'PS',
      'WS',
    ]) {
      expect(storefrontFor([country]), country);
      final client = ItunesClient(
        MockClient((_) async => http.Response('', 200)),
        country: country,
      );
      expect(client.topChartsUri().path, startsWith('/api/v2/us/'));
      expect(client.topChartsUri(genreId: 1303).path, startsWith('/us/rss/'));
      expect(client.lookupUri([1]).queryParameters['country'], 'US');
      expect(client.searchUri('x').queryParameters['country'], country);
    }
    expect(chartStorefront('GB'), 'GB');
  });

  test('genre ids are unique', () {
    final ids = ChartGenre.values.map((g) => g.id).toSet();
    expect(ids, hasLength(ChartGenre.values.length));
  });
}
