import 'package:meta/meta.dart';
import 'package:xml/xml.dart';

import '../models/episode.dart';
import '../models/podcast.dart';
import '../models/transcript_ref.dart';
import '../net/safe_url.dart';
import '../result.dart';
import 'html_text.dart';
import 'itunes_duration.dart';
import 'rfc822_date.dart';

/// XML namespace URIs, matched by URI (never by prefix).
abstract final class FeedNamespaces {
  static const itunes = 'http://www.itunes.com/dtds/podcast-1.0.dtd';
  static const content = 'http://purl.org/rss/1.0/modules/content/';
  static const podcast = 'https://podcastindex.org/namespace/1.0';
}

/// Limits applied to untrusted feed content.
abstract final class FeedLimits {
  static const maxEpisodes = 5000;
  static const maxTitle = 1000;
  static const maxDescription = 20000;
  static const maxContentHtml = 200000;
  static const maxShort = 500;
}

/// Output of [FeedParser.parse].
@immutable
final class ParsedFeed {
  const ParsedFeed({required this.podcast, required this.episodes});

  final Podcast podcast;
  final List<Episode> episodes;

  @override
  String toString() => 'ParsedFeed(${podcast.title}, ${episodes.length})';
}

/// RSS 2.0 + iTunes + Podcasting 2.0 parser. Atom is not supported.
final class FeedParser {
  const FeedParser();

  /// Parses [xml]. Items without an enclosure URL are skipped.
  Result<ParsedFeed> parse(String xml, {required String feedUrl}) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(_stripPrologNoise(xml));
    } on XmlException catch (e) {
      return Err(ParseFailure('Invalid XML: ${e.message}'));
    }
    final root = doc.rootElement;
    if (root.localName != 'rss') {
      return Err(ParseFailure('Not an RSS feed (root <${root.localName}>)'));
    }
    final channel = root.getElement('channel');
    if (channel == null) {
      return const Err(ParseFailure('RSS feed without <channel>'));
    }
    try {
      final canonical = SafeUrl.canonicalFeedUrl(feedUrl);
      final podcast = _podcast(channel, canonical);
      final episodes = <Episode>[];
      final seen = <String>{};
      for (final item in channel.findElements('item')) {
        final episode = _episode(item, canonical);
        if (episode != null && seen.add(episode.id)) episodes.add(episode);
        if (episodes.length >= FeedLimits.maxEpisodes) break;
      }
      return Ok(ParsedFeed(podcast: podcast, episodes: episodes));
    } on XmlException catch (e) {
      return Err(ParseFailure('Malformed feed: ${e.message}'));
    }
  }

  Podcast _podcast(XmlElement channel, String feedUrl) {
    final imageHref = _attr(
      channel.getElement('image', namespaceUri: FeedNamespaces.itunes),
      'href',
    );
    final fallbackImage = _text(channel.getElement('image')?.getElement('url'));
    final summary =
        _text(channel.getElement('description')) ??
        _text(
          channel.getElement('summary', namespaceUri: FeedNamespaces.itunes),
        );
    final categories = <String>[];
    for (final c in channel.findElements(
      'category',
      namespaceUri: FeedNamespaces.itunes,
    )) {
      final name = c.getAttribute('text')?.trim();
      if (name != null && name.isNotEmpty && !categories.contains(name)) {
        categories.add(name);
      }
    }
    return Podcast(
      feedUrl: feedUrl,
      title:
          _cap(_text(channel.getElement('title')), FeedLimits.maxTitle) ??
          feedUrl,
      author:
          _text(
            channel.getElement('author', namespaceUri: FeedNamespaces.itunes),
          ) ??
          _text(channel.getElement('managingEditor')) ??
          '',
      description: _cap(htmlToPlainText(summary), FeedLimits.maxDescription)!,
      artworkUrl:
          SafeUrl.httpsString(imageHref) ?? SafeUrl.httpsString(fallbackImage),
      websiteUrl: SafeUrl.parse(_text(channel.getElement('link')))?.toString(),
      categories: categories,
      explicit: _explicit(
        channel.getElement('explicit', namespaceUri: FeedNamespaces.itunes),
      ),
    );
  }

  Episode? _episode(XmlElement item, String feedUrl) {
    final enclosure = item.getElement('enclosure');
    final audioUrl = SafeUrl.httpsString(_attr(enclosure, 'url'));
    if (audioUrl == null) return null;
    final guid = _cap(_text(item.getElement('guid')), FeedLimits.maxShort);
    final descriptionHtml =
        _text(item.getElement('description')) ??
        _text(item.getElement('summary', namespaceUri: FeedNamespaces.itunes));
    final encoded = _text(
      item.getElement('encoded', namespaceUri: FeedNamespaces.content),
    );
    final transcripts = [
      for (final t in item.findElements(
        'transcript',
        namespaceUri: FeedNamespaces.podcast,
      ))
        if (SafeUrl.httpsString(_attr(t, 'url')) case final url?)
          TranscriptRef(
            url: url,
            type: _attr(t, 'type') ?? '',
            language: _attr(t, 'language'),
            rel: _attr(t, 'rel'),
          ),
    ];
    return Episode(
      id: Episode.idOf(feedUrl, guid ?? audioUrl),
      feedUrl: feedUrl,
      guid: guid,
      title:
          _cap(_text(item.getElement('title')), FeedLimits.maxTitle) ??
          'Untitled episode',
      description: _cap(
        htmlToPlainText(descriptionHtml),
        FeedLimits.maxDescription,
      )!,
      contentHtml: _cap(encoded ?? descriptionHtml, FeedLimits.maxContentHtml),
      audioUrl: audioUrl,
      mimeType: _cap(_attr(enclosure, 'type'), 100),
      lengthBytes: _positiveInt(_attr(enclosure, 'length')),
      duration: parseItunesDuration(
        _text(item.getElement('duration', namespaceUri: FeedNamespaces.itunes)),
      ),
      publishedAt: parseRfc822(_text(item.getElement('pubDate'))),
      artworkUrl: SafeUrl.httpsString(
        _attr(
          item.getElement('image', namespaceUri: FeedNamespaces.itunes),
          'href',
        ),
      ),
      season: _positiveInt(
        _text(item.getElement('season', namespaceUri: FeedNamespaces.itunes)),
      ),
      episodeNumber: _positiveInt(
        _text(item.getElement('episode', namespaceUri: FeedNamespaces.itunes)),
      ),
      link: SafeUrl.parse(_text(item.getElement('link')))?.toString(),
      chaptersUrl: _chaptersUrl(item),
      transcripts: transcripts,
    );
  }
}

/// Removes a BOM and whitespace before the XML declaration.
String _stripPrologNoise(String xml) {
  var s = xml;
  if (s.startsWith('﻿')) s = s.substring(1);
  return s.trimLeft();
}

/// Trimmed inner text (CDATA-safe), or `null` when missing/blank.
String? _text(XmlElement? e) {
  final t = e?.innerText.trim();
  return (t == null || t.isEmpty) ? null : t;
}

String? _attr(XmlElement? e, String name) {
  final v = e?.getAttribute(name)?.trim();
  return (v == null || v.isEmpty) ? null : v;
}

int? _positiveInt(String? raw) {
  final v = int.tryParse(raw?.trim() ?? '');
  return (v == null || v < 0) ? null : v;
}

bool _explicit(XmlElement? e) {
  final v = _text(e)?.toLowerCase();
  return v == 'yes' || v == 'true' || v == 'explicit';
}

/// The JSON chapters link, else the first untyped one. Links declaring another
/// type (XML and so on) are skipped, as only JSON can be read.
String? _chaptersUrl(XmlElement item) {
  String? untyped;
  for (final el in item.findElements(
    'chapters',
    namespaceUri: FeedNamespaces.podcast,
  )) {
    final url = SafeUrl.httpsString(_attr(el, 'url'));
    if (url == null) continue;
    final type = _attr(el, 'type')?.toLowerCase();
    if (type == null) {
      untyped ??= url;
    } else if (type.contains('json')) {
      return url;
    }
  }
  return untyped;
}

String? _cap(String? s, int max) =>
    (s == null || s.length <= max) ? s : s.substring(0, max);
