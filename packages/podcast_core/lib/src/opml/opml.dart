import 'package:meta/meta.dart';
import 'package:xml/xml.dart';

import '../models/podcast.dart';
import '../net/safe_url.dart';
import '../result.dart';

/// Limits applied to untrusted OPML input.
abstract final class OpmlLimits {
  static const maxTitle = 1000;
  static const maxFeeds = 2000;
  static const maxDepth = 64;
}

/// A single valid podcast subscription parsed from an OPML document.
@immutable
final class OpmlFeed {
  const OpmlFeed({
    required this.feedUrl,
    required this.title,
    this.websiteUrl,
    this.category,
  });

  /// Normalized `https://` feed URL validated by [SafeUrl.httpsString].
  final String feedUrl;

  /// Display title, falling back from `title` to `text` to [feedUrl].
  final String title;

  /// Optional website URL validated by [SafeUrl.parse].
  final String? websiteUrl;

  /// Name of the nearest enclosing folder outline, if any.
  final String? category;

  @override
  bool operator ==(Object other) =>
      other is OpmlFeed &&
      other.feedUrl == feedUrl &&
      other.title == title &&
      other.websiteUrl == websiteUrl &&
      other.category == category;

  @override
  int get hashCode => Object.hash(feedUrl, title, websiteUrl, category);

  @override
  String toString() => 'OpmlFeed($title, $feedUrl)';
}

/// An `<outline>` entry whose `xmlUrl` was invalid or unsafe.
@immutable
final class OpmlInvalidEntry {
  const OpmlInvalidEntry({required this.rawUrl, this.title});

  final String rawUrl;
  final String? title;

  @override
  bool operator ==(Object other) =>
      other is OpmlInvalidEntry &&
      other.rawUrl == rawUrl &&
      other.title == title;

  @override
  int get hashCode => Object.hash(rawUrl, title);

  @override
  String toString() => 'OpmlInvalidEntry($rawUrl, $title)';
}

/// Output of [OpmlParser.parse].
@immutable
final class OpmlDocument {
  const OpmlDocument({
    required this.feeds,
    this.invalidEntries = const [],
    this.title,
  });

  final List<OpmlFeed> feeds;
  final List<OpmlInvalidEntry> invalidEntries;
  final String? title;

  @override
  bool operator ==(Object other) =>
      other is OpmlDocument &&
      other.title == title &&
      _listEquals(other.feeds, feeds) &&
      _listEquals(other.invalidEntries, invalidEntries);

  @override
  int get hashCode =>
      Object.hash(title, Object.hashAll(feeds), Object.hashAll(invalidEntries));

  @override
  String toString() =>
      'OpmlDocument(${feeds.length} feeds, ${invalidEntries.length} invalid)';
}

/// Parses OPML 1.0 and 2.0 subscription exports.
final class OpmlParser {
  const OpmlParser();

  /// Parses [xml] into an [OpmlDocument].
  ///
  /// Nested folder outlines are flattened with the nearest enclosing folder's
  /// name carried into [OpmlFeed.category]. Duplicate feed URLs are skipped,
  /// keeping the first occurrence. Individual entries with invalid or unsafe
  /// `xmlUrl` values are recorded in [OpmlDocument.invalidEntries] instead of
  /// failing the whole document.
  Result<OpmlDocument> parse(String xml) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(_stripPrologNoise(xml));
    } on XmlException catch (e) {
      return Err(ParseFailure('Invalid XML: ${e.message}'));
    }

    final root = doc.rootElement;
    if (root.localName != 'opml') {
      return Err(
        ParseFailure('Not an OPML document (root <${root.localName}>)'),
      );
    }

    final body = root.getElement('body');
    if (body == null) {
      return const Err(ParseFailure('OPML document without <body>'));
    }

    final rawTitle = root.getElement('head')?.getElement('title')?.innerText;
    final docTitle = _cap(_nonBlank(rawTitle), OpmlLimits.maxTitle);

    final feeds = <OpmlFeed>[];
    final invalidEntries = <OpmlInvalidEntry>[];
    final seenUrls = <String>{};

    _walkOutlines(
      body,
      category: null,
      depth: 0,
      feeds: feeds,
      invalidEntries: invalidEntries,
      seenUrls: seenUrls,
    );

    return Ok(
      OpmlDocument(
        feeds: List.unmodifiable(feeds),
        invalidEntries: List.unmodifiable(invalidEntries),
        title: docTitle,
      ),
    );
  }

  void _walkOutlines(
    XmlElement parent, {
    required String? category,
    required int depth,
    required List<OpmlFeed> feeds,
    required List<OpmlInvalidEntry> invalidEntries,
    required Set<String> seenUrls,
  }) {
    if (depth > OpmlLimits.maxDepth || feeds.length >= OpmlLimits.maxFeeds) {
      return;
    }

    for (final child in parent.childElements) {
      if (child.localName != 'outline') continue;
      if (feeds.length >= OpmlLimits.maxFeeds) return;

      final rawXmlUrl = _attrIgnoreCase(child, 'xmlurl');
      final rawTitle = _attrIgnoreCase(child, 'title');
      final rawText = _attrIgnoreCase(child, 'text');
      final entryTitle = _cap(rawTitle ?? rawText, OpmlLimits.maxTitle);

      if (rawXmlUrl == null) {
        final folderCategory = entryTitle ?? category;
        _walkOutlines(
          child,
          category: folderCategory,
          depth: depth + 1,
          feeds: feeds,
          invalidEntries: invalidEntries,
          seenUrls: seenUrls,
        );
        continue;
      }

      final feedUrl = SafeUrl.httpsString(rawXmlUrl);
      if (feedUrl == null) {
        invalidEntries.add(
          OpmlInvalidEntry(rawUrl: rawXmlUrl, title: entryTitle),
        );
        continue;
      }

      if (!seenUrls.add(feedUrl)) continue;

      final rawHtmlUrl = _attrIgnoreCase(child, 'htmlurl');
      final websiteUrl = SafeUrl.parse(rawHtmlUrl)?.toString();
      feeds.add(
        OpmlFeed(
          feedUrl: feedUrl,
          title: entryTitle ?? feedUrl,
          websiteUrl: websiteUrl,
          category: category,
        ),
      );
    }
  }
}

/// Serializes [Podcast] subscriptions to OPML 2.0 XML.
final class OpmlWriter {
  const OpmlWriter();

  /// Returns an OPML 2.0 XML document listing [podcasts].
  String write(
    Iterable<Podcast> podcasts, {
    String title = 'Podcast subscriptions',
    DateTime? createdAt,
  }) {
    final timestamp = _formatRfc822Utc((createdAt ?? DateTime.now()).toUtc());
    final builder = XmlBuilder();
    builder.processing('xml', 'version="1.0" encoding="UTF-8"');
    builder.element(
      'opml',
      attributes: {'version': '2.0'},
      nest: () {
        builder.element(
          'head',
          nest: () {
            builder.element('title', nest: title);
            builder.element('dateCreated', nest: timestamp);
          },
        );
        builder.element(
          'body',
          nest: () {
            for (final podcast in podcasts) {
              final attributes = <String, String>{
                'type': 'rss',
                'text': podcast.title,
                'title': podcast.title,
                'xmlUrl': podcast.feedUrl,
              };
              final websiteUrl = podcast.websiteUrl;
              if (websiteUrl != null && websiteUrl.trim().isNotEmpty) {
                attributes['htmlUrl'] = websiteUrl;
              }
              builder.element('outline', attributes: attributes);
            }
          },
        );
      },
    );
    return builder.buildDocument().toXmlString(pretty: true, indent: '  ');
  }
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatRfc822Utc(DateTime utc) {
  String two(int n) => n.toString().padLeft(2, '0');
  final day = _weekdays[utc.weekday - 1];
  final month = _months[utc.month - 1];
  return '$day, ${two(utc.day)} $month ${utc.year} '
      '${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} GMT';
}

String _stripPrologNoise(String xml) {
  var s = xml;
  if (s.startsWith('\uFEFF')) s = s.substring(1);
  return s.trimLeft();
}

String? _nonBlank(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

String? _attrIgnoreCase(XmlElement element, String lowerName) {
  for (final attr in element.attributes) {
    if (attr.localName.toLowerCase() == lowerName) {
      return _nonBlank(attr.value);
    }
  }
  return null;
}

String? _cap(String? s, int max) =>
    (s == null || s.length <= max) ? s : s.substring(0, max);

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
