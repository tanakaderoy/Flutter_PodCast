import 'dart:convert';

import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Row <-> model mapping for the podcasts / episodes / episode_state tables.
abstract final class PodcastMappers {
  static Map<String, Object?> podcastRow(Podcast p) => {
    'feed_url': p.feedUrl,
    'itunes_id': p.itunesId,
    'title': p.title,
    'author': p.author,
    'description': p.description,
    'artwork_url': p.artworkUrl,
    'website_url': p.websiteUrl,
    'categories': jsonEncode(p.categories),
    'explicit': p.explicit ? 1 : 0,
  };

  static Podcast podcast(Map<String, Object?> r) => Podcast(
    feedUrl: r['feed_url']! as String,
    itunesId: r['itunes_id'] as int?,
    title: r['title']! as String,
    author: r['author'] as String? ?? '',
    description: r['description'] as String? ?? '',
    artworkUrl: r['artwork_url'] as String?,
    websiteUrl: r['website_url'] as String?,
    categories: _stringList(r['categories']),
    explicit: r['explicit'] == 1,
  );

  static Map<String, Object?> episodeRow(Episode e) => {
    'id': e.id,
    'feed_url': e.feedUrl,
    'guid': e.guid,
    'title': e.title,
    'description': e.description,
    'content_html': e.contentHtml,
    'audio_url': e.audioUrl,
    'mime_type': e.mimeType,
    'length_bytes': e.lengthBytes,
    'duration_ms': e.duration?.inMilliseconds,
    'published_at': e.publishedAt?.millisecondsSinceEpoch,
    'artwork_url': e.artworkUrl,
    'season': e.season,
    'episode_number': e.episodeNumber,
    'link': e.link,
    'chapters_url': e.chaptersUrl,
    'transcripts': jsonEncode([for (final t in e.transcripts) t.toJson()]),
  };

  static Episode episode(Map<String, Object?> r) => Episode(
    id: r['id']! as String,
    feedUrl: r['feed_url']! as String,
    guid: r['guid'] as String?,
    title: r['title']! as String,
    description: r['description'] as String? ?? '',
    contentHtml: r['content_html'] as String?,
    audioUrl: r['audio_url']! as String,
    mimeType: r['mime_type'] as String?,
    lengthBytes: r['length_bytes'] as int?,
    duration: _duration(r['duration_ms']),
    publishedAt: _time(r['published_at']),
    artworkUrl: r['artwork_url'] as String?,
    season: r['season'] as int?,
    episodeNumber: r['episode_number'] as int?,
    link: r['link'] as String?,
    chaptersUrl: r['chapters_url'] as String?,
    transcripts: [
      for (final t in _jsonList(r['transcripts']))
        if (t is Map<String, Object?>) TranscriptRef.fromJson(t),
    ],
  );

  /// Reads `episode_state` columns aliased with an `s_` prefix (LEFT JOIN).
  static EpisodeState? joinedState(Map<String, Object?> r) {
    final updatedAt = r['s_updated_at'] as int?;
    if (updatedAt == null) return null;
    return EpisodeState(
      episodeId: r['id']! as String,
      feedUrl: r['feed_url']! as String,
      position: Duration(milliseconds: r['s_position_ms'] as int? ?? 0),
      duration: _duration(r['s_duration_ms']),
      played: r['s_played'] == 1,
      lastPlayedAt: _time(r['s_last_played_at']),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt, isUtc: true),
    );
  }

  static EpisodeState state(Map<String, Object?> r) => EpisodeState(
    episodeId: r['episode_id']! as String,
    feedUrl: r['feed_url']! as String,
    position: Duration(milliseconds: r['position_ms'] as int? ?? 0),
    duration: _duration(r['duration_ms']),
    played: r['played'] == 1,
    lastPlayedAt: _time(r['last_played_at']),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      r['updated_at']! as int,
      isUtc: true,
    ),
  );

  static Map<String, Object?> stateRow(EpisodeState s) => {
    'episode_id': s.episodeId,
    'feed_url': s.feedUrl,
    'position_ms': s.position.inMilliseconds,
    'duration_ms': s.duration?.inMilliseconds,
    'played': s.played ? 1 : 0,
    'last_played_at': s.lastPlayedAt?.millisecondsSinceEpoch,
    'updated_at': s.updatedAt.millisecondsSinceEpoch,
  };

  static Duration? _duration(Object? ms) =>
      ms is int ? Duration(milliseconds: ms) : null;

  static DateTime? _time(Object? ms) =>
      ms is int ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true) : null;

  static List<Object?> _jsonList(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List<Object?> ? decoded : const [];
    } on FormatException {
      return const [];
    }
  }

  static List<String> _stringList(Object? raw) =>
      _jsonList(raw).whereType<String>().toList();
}
