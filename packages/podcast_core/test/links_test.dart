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

  group('bare domains', () {
    test('are linked and normalized to https', () {
      expect(found('patreon.com/mrsundaymovies'), [
        'patreon.com/mrsundaymovies',
      ]);
      expect(found('Support us at patreon.com/mrsundaymovies.'), [
        'patreon.com/mrsundaymovies',
      ]);
      expect(found('instagram.com/x and bit.ly/abc'), [
        'instagram.com/x',
        'bit.ly/abc',
      ]);
      expect(found('example.co.uk/path twitch.tv/name'), [
        'example.co.uk/path',
        'twitch.tv/name',
      ]);
      expect(found('Visit patreon.com.'), ['patreon.com']);
      expect(found('(patreon.com/x) PATREON.COM:8080/a?b=1#c'), [
        'patreon.com/x',
        'PATREON.COM:8080/a?b=1#c',
      ]);
      expect(
        findLinks('patreon.com/x').single.uri,
        Uri.parse('https://patreon.com/x'),
      );
    });

    test('lookalikes stay plain text', () {
      for (final t in [
        'me@patreon.com',
        'file.txt',
        'v1.2',
        'e.g. this',
        'node.js',
        '3.14',
        'Mr.Sunday',
        'a.b.c',
        '1.5.com',
        'see https://a.example/x.com/y',
      ]) {
        final all = found(t);
        expect(
          all.where((l) => l.contains('.com') && !l.startsWith('http')),
          isEmpty,
          reason: t,
        );
        if (!t.startsWith('see')) expect(all, isEmpty, reason: t);
      }
    });

    test('a url followed by a bare domain-looking path is one link', () {
      expect(found('see https://a.example/x.com/y'), [
        'https://a.example/x.com/y',
      ]);
    });
  });

  group('block structure inside anchors', () {
    test('plain text matches the output without anchor handling', () {
      expect(
        htmlToPlainText('<a href="https://a.example"><p>text</p></a>'),
        'text',
      );
      expect(
        htmlToPlainText(
          '<p>a</p><a href="https://a.example"><div>b</div><div>c</div></a>'
          '<p>d</p>',
        ),
        'a\n\nb\n\nc\n\nd',
      );
      expect(htmlToPlainText('x<a href="https://a.example"><br></a>y'), 'x\ny');
    });

    test('ranges point at the anchor text', () {
      final n = RichNotes.fromHtml(
        '<p>a</p><a href="https://a.example"><div>b</div><div>c</div></a>'
        '<p>d</p>',
      );
      expect(n.links.map((l) => n.text.substring(l.start, l.end)), ['b', 'c']);
      final m = RichNotes.fromHtml(
        '<a href="https://a.example"> one <b>two</b> three</a>',
      );
      expect(m.text, 'one two three');
      expect(m.links.single.start, 0);
      expect(m.links.single.end, m.text.length);
    });
  });

  group('edge cases', () {
    test('http hosts need a dot', () {
      expect(found('see http://www. and http://www.example.com'), [
        'http://www.example.com',
      ]);
    });

    test('tabs and newlines in hrefs are dropped', () {
      expect(
        normalizeLink('https://a.example/a\n\tb'),
        Uri.parse('https://a.example/ab'),
      );
    });

    test('full-width closing punctuation is trimmed', () {
      expect(found('見て https://a.example/x。 次https://b.example/y）'), [
        'https://a.example/x',
        'https://b.example/y',
      ]);
    });
  });

  group('performance', () {
    Duration time(void Function() f) {
      final sw = Stopwatch()..start();
      f();
      return sw.elapsed;
    }

    const limit = Duration(milliseconds: 500);

    test('long runs of bare-domain lookalikes', () {
      for (final unit in ['a.', 'com.', 'a-', 'a', '1.', 'x.com/']) {
        final text = unit * (200000 ~/ unit.length);
        expect(time(() => findLinks(text)), lessThan(limit), reason: unit);
      }
    });

    test('long dotted and bracketed urls', () {
      final dots = 'https://a${'.' * 200000}';
      final parens = 'https://a/${'(' * 100000}${')' * 100000}';
      expect(time(() => findLinks(dots)), lessThan(limit));
      expect(time(() => findLinks(parens)), lessThan(limit));
    });

    test('thousands of anchors and bare urls (~200k chars)', () {
      final html = List.generate(
        3000,
        (i) => '<a href="https://a.example/$i">l$i</a> https://b.example/$i',
      ).join(' ');
      late RichNotes n;
      expect(time(() => n = RichNotes.fromHtml(html)), lessThan(limit * 2));
      expect(n.links, hasLength(6000));
    });
  });

  test('a link survives deeply nested markup', () {
    final open = '<div>' * 3000;
    final notes = RichNotes.fromHtml(
      '$open<a href="https://a.example/x">Go <b>here</b></a> now',
    );
    expect(notes.text, 'Go here now');
    expect(notes.links.single.uri, Uri.parse('https://a.example/x'));
    expect(
      notes.text.substring(notes.links.single.start, notes.links.single.end),
      'Go here',
    );
  });
}
