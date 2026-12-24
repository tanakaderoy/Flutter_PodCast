import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

Episode _episode({
  String title = 'Title',
  String description = '',
  String? contentHtml,
}) => Episode(
  id: 'id',
  feedUrl: 'https://feeds.test/a.xml',
  title: title,
  description: description,
  contentHtml: contentHtml,
  audioUrl: 'https://cdn.test/a.mp3',
);

bool _matches(Episode e, String query) =>
    EpisodeSearch().matches(e, EpisodeSearch.termsOf(query));

void main() {
  test('matches the title and description, ignoring case', () {
    final e = _episode(title: 'The Deep Sea', description: 'About Squid');
    expect(_matches(e, 'deep'), isTrue);
    expect(_matches(e, 'SQUID'), isTrue);
    expect(_matches(e, 'whale'), isFalse);
  });

  test('every word must appear, in any order and field', () {
    final e = _episode(title: 'The Deep Sea', description: 'About squid');
    expect(_matches(e, '  squid   deep '), isTrue);
    expect(_matches(e, 'squid whale'), isFalse);
  });

  test('an empty query matches', () {
    expect(_matches(_episode(), '   '), isTrue);
  });

  test('searches the text of the notes, not their markup', () {
    final e = _episode(
      contentHtml:
          '<p>Guest:<br/>Ada <b>Love</b>lace</p><!-- hidden -->'
          '<a href="https://example.test/secret">link</a>'
          '<script>var tracking = 1;</script><p>Caf&eacute;&nbsp;R&amp;D</p>',
    );
    expect(_matches(e, 'lovelace'), isTrue);
    expect(_matches(e, 'guest: ada'), isTrue);
    expect(_matches(e, 'café r&d'), isTrue);
    for (final hidden in ['secret', 'href', 'hidden', 'tracking', 'nbsp']) {
      expect(_matches(e, hidden), isFalse, reason: hidden);
    }
  });

  test('a straight apostrophe finds a curly one', () {
    expect(_matches(_episode(title: 'Don\u2019t panic'), "don't"), isTrue);
    expect(_matches(_episode(contentHtml: 'it&#8217;s'), "it's"), isTrue);
  });

  test('keeps text around a stray "<" and survives unclosed tags', () {
    final e = _episode(contentHtml: 'if a < b then <unclosed');
    expect(_matches(e, 'a < b then'), isTrue);
    final hostile = _episode(contentHtml: '<a' * 100000);
    expect(_matches(hostile, 'zzz'), isFalse);
  });

  test('ignores accents, composed or not', () {
    final e = _episode(
      title: 'Caf\u00e9 Zu\u0308rich',
      contentHtml: 'Se\u00f1or',
    );
    for (final query in [
      'cafe',
      'Caf\u00c9',
      'cafe\u0301',
      'zurich',
      'senor',
    ]) {
      expect(_matches(e, query), isTrue, reason: query);
    }
  });

  test('text built elsewhere is used, and each query scans it once', () {
    final search = EpisodeSearch();
    final e = _episode(title: 'Squid');
    expect(search.missing([e]), [e]);
    search.add([e], EpisodeSearch.textsOf([e]));
    // The same words read again from the database.
    final again = e.copyWith();
    expect(search.missing([again]), isEmpty);
    final terms = EpisodeSearch.termsOf('squid');
    expect(search.matches(again, terms), isTrue);
    expect(search.matches(again, terms), isTrue);
    expect(search.scans, 1);
    expect(search.matches(again, EpisodeSearch.termsOf('whale')), isFalse);
    expect(search.scans, 2);
    expect(search.missing([e.copyWith(title: 'Whale')]), hasLength(1));
  });

  test('sees new notes for the same episode', () {
    final search = EpisodeSearch();
    final terms = EpisodeSearch.termsOf('squid');
    expect(search.matches(_episode(contentHtml: 'whale'), terms), isFalse);
    expect(search.matches(_episode(contentHtml: 'squid'), terms), isTrue);
  });
}
