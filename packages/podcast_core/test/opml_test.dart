import 'dart:io';

import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

String _fixture(String name) => File('test/fixtures/$name').readAsStringSync();

OpmlDocument _parseOk(String xml) {
  final result = const OpmlParser().parse(xml);
  expect(result, isA<Ok<OpmlDocument>>(), reason: '$result');
  return result.valueOrNull!;
}

void main() {
  group('lenient input', () {
    test('matches element names case-insensitively', () {
      final doc = _parseOk(
        '<OPML><Head><Title>T</Title></Head><BODY>'
        '<Outline XMLURL="https://example.com/a.xml" Title="A"/>'
        '</BODY></OPML>',
      );
      expect(doc.title, 'T');
      expect(doc.feeds.single.title, 'A');
    });

    test('reads outlines nested under a feed outline', () {
      final doc = _parseOk(
        '<opml><body><outline text="Folder">'
        '<outline text="Parent" xmlUrl="https://example.com/p.xml">'
        '<outline text="Child" xmlUrl="https://example.com/c.xml"/>'
        '</outline></outline></body></opml>',
      );
      expect(doc.feeds.map((f) => (f.title, f.category)), [
        ('Parent', 'Folder'),
        ('Child', 'Folder'),
      ]);
    });

    test('maps feed:// to https://', () {
      final doc = _parseOk(
        '<opml><body><outline xmlUrl="FEED://example.com/a.xml"/></body></opml>',
      );
      expect(doc.invalidEntries, isEmpty);
      expect(doc.feeds.single.feedUrl, 'https://example.com/a.xml');
    });
  });

  group('limits', () {
    String flat(int count, {String extra = ''}) =>
        '<opml><body>'
        '${List.generate(count, (i) => '<outline xmlUrl="https://example.com/$i"/>').join()}'
        '$extra</body></opml>';

    String nested(int folders) =>
        '<opml><body>${'<outline text="f">' * folders}'
        '<outline xmlUrl="https://example.com/deep"/>'
        '${'</outline>' * folders}</body></opml>';

    test('a document at the feed limit is not truncated', () {
      final doc = _parseOk(
        flat(
          OpmlLimits.maxFeeds,
          extra: '<outline xmlUrl="https://example.com/0"/>',
        ),
      );
      expect(doc.feeds, hasLength(OpmlLimits.maxFeeds));
      expect(doc.truncated, isFalse);
    });

    test('reports feeds beyond the limit', () {
      final doc = _parseOk(flat(OpmlLimits.maxFeeds + 1));
      expect(doc.feeds, hasLength(OpmlLimits.maxFeeds));
      expect(doc.truncated, isTrue);
    });

    test('reports outlines nested too deeply', () {
      final atLimit = _parseOk(nested(OpmlLimits.maxDepth));
      expect(atLimit.feeds, hasLength(1));
      expect(atLimit.truncated, isFalse);

      final tooDeep = _parseOk(nested(OpmlLimits.maxDepth + 1));
      expect(tooDeep.feeds, isEmpty);
      expect(tooDeep.truncated, isTrue);
    });
  });

  group('fixtures', () {
    test('parses Apple Podcasts OPML 2.0 fixture', () {
      final doc = _parseOk(_fixture('opml_apple.opml'));
      expect(doc.title, 'Apple Podcasts Subscriptions');
      expect(doc.invalidEntries, isEmpty);
      expect(doc.feeds, [
        const OpmlFeed(
          feedUrl: 'https://feeds.simplecast.com/BqbsxVfO',
          title: '99% Invisible',
          websiteUrl: 'https://99percentinvisible.org/',
        ),
        const OpmlFeed(
          feedUrl: 'https://feeds.npr.org/510289/podcast.xml',
          title: 'Planet Money',
          websiteUrl: 'https://www.npr.org/podcasts/510289/planet-money',
        ),
        const OpmlFeed(
          feedUrl: 'https://feeds.feedburner.com/dancarlin/history?format=xml',
          title: 'Hardcore History',
        ),
      ]);
    });

    test('parses Pocket Casts fixture with case-insensitive attributes', () {
      final doc = _parseOk(_fixture('opml_pocket_casts.opml'));
      expect(doc.title, 'Pocket Casts Feeds');
      expect(doc.invalidEntries, isEmpty);
      expect(doc.feeds, [
        const OpmlFeed(
          feedUrl: 'https://feeds.transistor.fm/acquired',
          title: 'Acquired',
          category: 'feeds',
        ),
        const OpmlFeed(
          feedUrl: 'https://atp.fm/episodes?format=rss',
          title: 'Accidental Tech Podcast',
          websiteUrl: 'https://atp.fm/',
          category: 'feeds',
        ),
        const OpmlFeed(
          feedUrl: 'https://feeds.megaphone.fm/darknetdiaries',
          title: 'Darknet Diaries',
          category: 'feeds',
        ),
      ]);
    });

    test('parses Overcast fixture and flattens nested folders', () {
      final doc = _parseOk(_fixture('opml_overcast.opml'));
      expect(doc.title, 'Overcast Podcast Subscriptions');
      expect(doc.invalidEntries, isEmpty);
      expect(doc.feeds, [
        const OpmlFeed(
          feedUrl: 'https://daringfireball.net/thetalkshow/rss',
          title: 'The Talk Show With John Gruber',
          websiteUrl: 'https://daringfireball.net/thetalkshow/',
          category: 'Technology',
        ),
        const OpmlFeed(
          feedUrl: 'https://www.swiftbysundell.com/podcast/feed.rss',
          title: 'Swift by Sundell',
          websiteUrl: 'https://www.swiftbysundell.com/podcast',
          category: 'Apple & Swift',
        ),
        const OpmlFeed(
          feedUrl: 'https://feeds.simplecast.com/EmVW7VGp',
          title: 'Radiolab',
          category: 'Science & Culture',
        ),
        const OpmlFeed(
          feedUrl: 'https://example.com/top.xml',
          title: 'Top Level Show',
        ),
      ]);
    });

    test('parses AntennaPod fixture with escapes, invalid URL, and dupe', () {
      final doc = _parseOk(_fixture('opml_antennapod.opml'));
      expect(doc.title, 'AntennaPod Subscriptions');
      expect(doc.feeds, [
        const OpmlFeed(
          feedUrl: 'https://example.com/qa.xml',
          title: 'Q&A <Live> "Café" — 日本語',
          websiteUrl: 'https://example.com/qa?a=1&b=2',
        ),
        const OpmlFeed(
          feedUrl: 'https://example.com/http-feed.xml',
          title: 'Local HTTP Feed',
          websiteUrl: 'http://example.com/site',
        ),
      ]);
      expect(doc.invalidEntries, [
        const OpmlInvalidEntry(
          rawUrl: 'javascript:alert(1)',
          title: 'Bad Script',
        ),
      ]);
    });
  });

  group('OpmlParser edge cases', () {
    test('handles BOM, leading whitespace, and blank xmlUrl containers', () {
      const xml = '''\uFEFF   
<?xml version="1.0" encoding="UTF-8"?>
<opml version="2.0">
  <head><title>  My List  </title></head>
  <body>
    <outline title="Outer" xmlUrl="   ">
      <outline text=" ">
        <outline xmlUrl="https://example.com/feed.xml" />
      </outline>
    </outline>
  </body>
</opml>''';
      final doc = _parseOk(xml);
      expect(doc.title, 'My List');
      expect(doc.feeds, [
        const OpmlFeed(
          feedUrl: 'https://example.com/feed.xml',
          title: 'https://example.com/feed.xml',
          category: 'Outer',
        ),
      ]);
    });

    test('deduplicates http/https variants keeping the first entry', () {
      const xml = '''
<opml version="2.0">
  <body>
    <outline title="First" xmlUrl="http://example.com/feed.xml" htmlUrl="https://first.example" />
    <outline title="Second" xmlUrl="https://example.com/feed.xml" htmlUrl="https://second.example" />
  </body>
</opml>''';
      final doc = _parseOk(xml);
      expect(doc.feeds, [
        const OpmlFeed(
          feedUrl: 'https://example.com/feed.xml',
          title: 'First',
          websiteUrl: 'https://first.example',
        ),
      ]);
    });

    test('records unsafe and malformed xmlUrls without failing parse', () {
      const xml = '''
<opml version="2.0">
  <body>
    <outline title="Good" xmlUrl="https://example.com/good.xml" htmlUrl="javascript:void(0)" />
    <outline text="JS" xmlUrl="javascript:alert(1)" />
    <outline title="File" xmlUrl="file:///etc/passwd" />
    <outline title="UserInfo" xmlUrl="https://user:pass@example.com/feed.xml" />
    <outline text="Relative" xmlUrl="/relative/feed.xml" />
  </body>
</opml>''';
      final doc = _parseOk(xml);
      expect(doc.feeds, [
        const OpmlFeed(feedUrl: 'https://example.com/good.xml', title: 'Good'),
      ]);
      expect(doc.invalidEntries, [
        const OpmlInvalidEntry(rawUrl: 'javascript:alert(1)', title: 'JS'),
        const OpmlInvalidEntry(rawUrl: 'file:///etc/passwd', title: 'File'),
        const OpmlInvalidEntry(
          rawUrl: 'https://user:pass@example.com/feed.xml',
          title: 'UserInfo',
        ),
        const OpmlInvalidEntry(rawUrl: '/relative/feed.xml', title: 'Relative'),
      ]);
    });

    test('fails on malformed XML, non-opml root, and missing body', () {
      const parser = OpmlParser();
      expect(parser.parse(''), isA<Err<OpmlDocument>>());
      expect(
        parser.parse('<opml><body><outline').failureOrNull,
        isA<ParseFailure>(),
      );
      expect(
        parser.parse('<rss><channel /></rss>').failureOrNull,
        isA<ParseFailure>(),
      );
      expect(
        parser.parse('<html><body></body></html>').failureOrNull,
        isA<ParseFailure>(),
      );
      expect(
        parser.parse('<opml version="2.0"><head /></opml>').failureOrNull,
        isA<ParseFailure>(),
      );
    });

    test('caps feed titles and total feed count', () {
      final longTitle = 'A' * (OpmlLimits.maxTitle + 50);
      final outlines = List.generate(
        OpmlLimits.maxFeeds + 15,
        (i) =>
            '<outline title="$longTitle" xmlUrl="https://example.com/$i.xml" />',
      ).join('\n');
      final xml = '<opml version="2.0"><body>$outlines</body></opml>';
      final doc = _parseOk(xml);
      expect(doc.feeds, hasLength(OpmlLimits.maxFeeds));
      expect(doc.feeds.first.title.length, OpmlLimits.maxTitle);
    });

    test('model value equality, hashCode, and toString', () {
      const feedA = OpmlFeed(
        feedUrl: 'https://example.com/a.xml',
        title: 'Show A',
        websiteUrl: 'https://example.com',
        category: 'Tech',
      );
      const feedB = OpmlFeed(
        feedUrl: 'https://example.com/a.xml',
        title: 'Show A',
        websiteUrl: 'https://example.com',
        category: 'Tech',
      );
      expect(feedA, feedB);
      expect(feedA.hashCode, feedB.hashCode);
      expect(feedA.toString(), contains('Show A'));

      const invA = OpmlInvalidEntry(rawUrl: 'bad', title: 'Bad');
      const invB = OpmlInvalidEntry(rawUrl: 'bad', title: 'Bad');
      expect(invA, invB);
      expect(invA.hashCode, invB.hashCode);
      expect(invA.toString(), contains('bad'));

      const docA = OpmlDocument(
        feeds: [feedA],
        invalidEntries: [invA],
        title: 'List',
      );
      const docB = OpmlDocument(
        feeds: [feedB],
        invalidEntries: [invB],
        title: 'List',
      );
      expect(docA, docB);
      expect(docA.hashCode, docB.hashCode);
      expect(docA.toString(), contains('1 feeds, 1 invalid'));
    });
  });

  group('OpmlWriter', () {
    test('writes valid OPML 2.0 with escaped XML and RFC 822 UTC date', () {
      final createdAt = DateTime.utc(2026, 12, 24, 14, 15, 30);
      final xml = const OpmlWriter().write(
        const [
          Podcast(
            feedUrl: 'https://example.com/special.xml?a=1&b=2',
            title: 'Tom & Jerry <"Live"> \'Café\' 日本語',
            websiteUrl: 'https://example.com/show?x=1&y=2',
          ),
          Podcast(
            feedUrl: 'https://example.com/minimal.xml',
            title: 'Minimal Show',
          ),
        ],
        title: 'My & Shows',
        createdAt: createdAt,
      );

      expect(xml, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
      final parsedXml = XmlDocument.parse(xml);
      final root = parsedXml.rootElement;
      expect(root.localName, 'opml');
      expect(root.getAttribute('version'), '2.0');
      expect(
        root.getElement('head')?.getElement('title')?.innerText,
        'My & Shows',
      );
      final dateText = root
          .getElement('head')
          ?.getElement('dateCreated')
          ?.innerText;
      expect(dateText, 'Thu, 24 Dec 2026 14:15:30 GMT');
      expect(parseRfc822(dateText), createdAt);

      final outlines = root
          .getElement('body')!
          .findElements('outline')
          .toList();
      expect(outlines, hasLength(2));
      expect(outlines[1].getAttribute('htmlUrl'), isNull);

      final doc = _parseOk(xml);
      expect(doc.title, 'My & Shows');
      expect(doc.invalidEntries, isEmpty);
      expect(doc.feeds, [
        const OpmlFeed(
          feedUrl: 'https://example.com/special.xml?a=1&b=2',
          title: 'Tom & Jerry <"Live"> \'Café\' 日本語',
          websiteUrl: 'https://example.com/show?x=1&y=2',
        ),
        const OpmlFeed(
          feedUrl: 'https://example.com/minimal.xml',
          title: 'Minimal Show',
        ),
      ]);
    });

    test('writes an empty OPML document cleanly', () {
      final xml = const OpmlWriter().write(const []);
      final doc = _parseOk(xml);
      expect(doc.title, 'Podcast subscriptions');
      expect(doc.feeds, isEmpty);
      expect(doc.invalidEntries, isEmpty);
    });
  });
}
