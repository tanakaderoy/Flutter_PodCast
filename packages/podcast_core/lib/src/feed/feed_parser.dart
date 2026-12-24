import 'package:meta/meta.dart';
import 'package:xml/xml.dart';

import '../models/episode.dart';
import '../models/podcast.dart';
import '../models/transcript_ref.dart';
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
      final podcast = _podcast(channel, feedUrl);
      final episodes = <Episode>[];
      final seen = <String>{};
      for (final item in channel.findElements('item')) {
        final episode = _episode(item, feedUrl);
        if (episode != null && seen.add(episode.id)) episodes.add(episode);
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
      title: _text(channel.getElement('title')) ?? feedUrl,
      author:
          _text(
            channel.getElement('author', namespaceUri: FeedNamespaces.itunes),
          ) ??
          _text(channel.getElement('managingEditor')) ??
          '',
      description: htmlToPlainText(summary),
      artworkUrl: imageHref ?? fallbackImage,
      websiteUrl: _text(channel.getElement('link')),
      categories: categories,
      explicit: _explicit(
        channel.getElement('explicit', namespaceUri: FeedNamespaces.itunes),
      ),
    );
  }

  Episode? _episode(XmlElement item, String feedUrl) {
    final enclosure = item.getElement('enclosure');
    final audioUrl = _attr(enclosure, 'url');
    if (audioUrl == null) return null;
    final guid = _text(item.getElement('guid'));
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
        if (_attr(t, 'url') case final url?)
          TranscriptRef(
            url: url,
            type: _attr(t, 'type') ?? '',
            language: _attr(t, 'language'),
          ),
    ];
    return Episode(
      id: Episode.idOf(feedUrl, guid ?? audioUrl),
      feedUrl: feedUrl,
      guid: guid,
      title: _text(item.getElement('title')) ?? 'Untitled episode',
      description: htmlToPlainText(descriptionHtml),
      contentHtml: encoded ?? descriptionHtml,
      audioUrl: audioUrl,
      mimeType: _attr(enclosure, 'type'),
      lengthBytes: _positiveInt(_attr(enclosure, 'length')),
      duration: parseItunesDuration(
        _text(item.getElement('duration', namespaceUri: FeedNamespaces.itunes)),
      ),
      publishedAt: parseRfc822(_text(item.getElement('pubDate'))),
      artworkUrl: _attr(
        item.getElement('image', namespaceUri: FeedNamespaces.itunes),
        'href',
      ),
      season: _positiveInt(
        _text(item.getElement('season', namespaceUri: FeedNamespaces.itunes)),
      ),
      episodeNumber: _positiveInt(
        _text(item.getElement('episode', namespaceUri: FeedNamespaces.itunes)),
      ),
      link: _text(item.getElement('link')),
      chaptersUrl: _attr(
        item.getElement('chapters', namespaceUri: FeedNamespaces.podcast),
        'url',
      ),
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
