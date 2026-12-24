import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  List<String> found(String text) => [
    for (final m in findLinks(text)) text.substring(m.start, m.end),
  ];

  group('findLinks', () {
    test('finds https, http and www links', () {
      const t = 'See https://a.example/x, http://b.example and www.c.example.';
      expect(found(t), [
        'https://a.example/x',
        'http://b.example',
        'www.c.example',
      ]);
    });

    test('www links normalize to https', () {
      expect(
        findLinks('go www.example.com/a').single.uri,
        Uri.parse('https://www.example.com/a'),
      );
    });

    test('trailing punctuation is excluded', () {
      expect(found('Visit https://a.example/x! Or https://b.example?'), [
        'https://a.example/x',
        'https://b.example',
      ]);
      expect(found('(see https://a.example/x).'), ['https://a.example/x']);
      expect(found('"https://a.example/x";'), ['https://a.example/x']);
    });

    test('balanced parentheses stay, unbalanced are trimmed', () {
      expect(found('https://en.example/wiki/Foo_(bar)'), [
        'https://en.example/wiki/Foo_(bar)',
      ]);
      expect(found('(https://en.example/wiki/Foo_(bar))'), [
        'https://en.example/wiki/Foo_(bar)',
      ]);
    });

    test('offsets are exact', () {
      final m = findLinks('ab https://a.example/x.').single;
      expect((m.start, m.end), (3, 22));
    });

    test('non web schemes and junk are ignored', () {
      expect(
        found('javascript:alert(1) intent://x#Intent;end file:///etc'),
        isEmpty,
      );
      expect(found('mailto:a@b.example ftp://x.example www.com'), isEmpty);
      expect(found('user@www.example.com'), isEmpty);
    });
  });

  group('RichNotes.fromHtml', () {
    test('keeps anchor targets over their text', () {
      final n = RichNotes.fromHtml(
        '<p>Thanks to <a href="https://sponsor.example/x">our sponsor</a>!</p>',
      );
      expect(n.text, 'Thanks to our sponsor!');
      expect(n.links, [
        LinkMatch(
          start: 10,
          end: 21,
          uri: Uri.parse('https://sponsor.example/x'),
        ),
      ]);
    });

    test('anchor with a URL as text yields one link', () {
      final n = RichNotes.fromHtml(
        '<a href="https://a.example">https://a.example</a>',
      );
      expect(n.links, hasLength(1));
      expect(n.links.single.uri, Uri.parse('https://a.example'));
    });

    test('bare urls in html text are linked too, in order', () {
      final n = RichNotes.fromHtml(
        'Bare https://b.example then <a href="http://a.example/">anchor</a>',
      );
      expect(n.text, 'Bare https://b.example then anchor');
      expect(n.links.map((l) => n.text.substring(l.start, l.end)), [
        'https://b.example',
        'anchor',
      ]);
    });

    test('unsafe or missing hrefs leave plain text', () {
      final n = RichNotes.fromHtml(
        '<a href="javascript:x()">one</a> <a href="intent://x">two</a> '
        '<a href="file:///x">three</a> <a>four</a> <a href="/rel">five</a>',
      );
      expect(n.text, 'one two three four five');
      expect(n.links, isEmpty);
    });

    test('offsets survive whitespace collapsing and paragraphs', () {
      final n = RichNotes.fromHtml(
        '<p>  Hello\n  world </p><p>Go <a href="https://a.example"> here </a></p>',
      );
      expect(n.text, 'Hello world\n\nGo here');
      final l = n.links.single;
      expect(n.text.substring(l.start, l.end), 'here');
    });

    test('htmlToPlainText output has no markers', () {
      expect(htmlToPlainText('<a href="https://a.example">x</a> y'), 'x y');
    });

    test('a timestamp inside a URL is neither link nor timestamp', () {
      const t = 'https://a.example/ep/12:34 and at 5:00';
      final n = RichNotes.plain(t);
      expect(n.links.single.end, 26);
      expect(findTimestamps(t).map((m) => m.position), [
        const Duration(minutes: 5),
      ]);
    });
  });
}
