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

  test('genre ids are unique', () {
    final ids = ChartGenre.values.map((g) => g.id).toSet();
    expect(ids, hasLength(ChartGenre.values.length));
  });
}
