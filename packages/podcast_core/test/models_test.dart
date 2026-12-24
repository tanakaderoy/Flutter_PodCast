import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  test('Podcast equality, hashCode and copyWith', () {
    const a = Podcast(feedUrl: 'f', title: 't', categories: ['News']);
    const b = Podcast(feedUrl: 'f', title: 't', categories: ['News']);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a.copyWith(title: 'u').title, 'u');
    expect(a.copyWith(title: 'u'), isNot(a));
  });

  test('Episode.idOf and equality', () {
    expect(Episode.idOf('https://f', 'g1'), 'https://f|g1');
    const e = Episode(id: 'i', feedUrl: 'f', title: 't', audioUrl: 'a');
    expect(e.copyWith(), e);
    expect(e.copyWith(duration: const Duration(seconds: 1)), isNot(e));
  });

  test('PodcastSearchResult.fromItunesJson', () {
    final r = PodcastSearchResult.fromItunesJson({
      'collectionId': 42,
      'collectionName': 'Show',
      'artistName': 'Me',
      'feedUrl': 'https://feed',
      'artworkUrl600': 'https://art600',
      'artworkUrl100': 'https://art100',
      'primaryGenreName': 'News',
      'trackCount': 7,
    });
    expect(r.itunesId, 42);
    expect(r.title, 'Show');
    expect(r.artworkUrl, 'https://art600');
    expect(r.trackCount, 7);
    expect(
      () => PodcastSearchResult.fromItunesJson({'collectionName': 'x'}),
      throwsFormatException,
    );
  });

  test('ChartEntry.fromJson parses string ids and upscales artwork', () {
    final c = ChartEntry.fromJson({
      'id': '123',
      'name': 'Top',
      'artistName': 'A',
      'artworkUrl100': 'https://is1.mzstatic.com/x/100x100bb.png',
      'genres': [
        {'name': 'Comedy'},
        {'name': 'Podcasts'},
      ],
    });
    expect(c.itunesId, 123);
    expect(c.artworkUrl, 'https://is1.mzstatic.com/x/600x600bb.jpg');
    expect(c.genres, ['Comedy']);
    expect(() => ChartEntry.fromJson({'name': 'x'}), throwsFormatException);
  });

  test('TranscriptRef json round trip', () {
    const t = TranscriptRef(url: 'u', type: 'text/vtt', language: 'en');
    expect(TranscriptRef.fromJson(t.toJson()), t);
  });
}
