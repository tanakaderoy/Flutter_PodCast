import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:podcast_core/podcast_core.dart';

/// What is synced. The index is stored in the database: only append.
enum SyncKind { subscription, progress }

/// One synced record, on this device or in the cloud.
@immutable
sealed class SyncRecord {
  const SyncRecord({required this.updatedAt});

  /// Feed URL or episode id.
  String get id;

  /// When the user last changed it (epoch ms, clock of the changing device).
  /// The newest version wins.
  final int updatedAt;

  /// Holds nothing worth keeping, such as an episode opened for a moment.
  bool get isBlank;

  Map<String, Object?> toJson();

  /// Document name of [id]: a hash, as ids can be longer than Firestore
  /// allows and contain slashes.
  static String docId(String id) => sha256.convert(utf8.encode(id)).toString();

  /// Reads a cloud document; null if it is not one this app can use.
  static SyncRecord? fromJson(SyncKind kind, Map<String, Object?> json) =>
      switch (kind) {
        SyncKind.subscription => SubscriptionRecord._fromJson(json),
        SyncKind.progress => ProgressRecord._fromJson(json),
      };
}

/// A followed show, or with [subscribed] false the trace of an unfollowed
/// one, which keeps other devices from bringing it back.
final class SubscriptionRecord extends SyncRecord {
  const SubscriptionRecord({
    required this.feedUrl,
    required this.title,
    required this.subscribed,
    required super.updatedAt,
    this.subscribedAt,
    this.artworkUrl,
    this.itunesId,
  });

  final String feedUrl;
  final String title;
  final bool subscribed;
  final int? subscribedAt;
  final String? artworkUrl;
  final int? itunesId;

  @override
  String get id => feedUrl;

  @override
  bool get isBlank => false;

  @override
  Map<String, Object?> toJson() => {
    'feedUrl': feedUrl,
    'title': title,
    'subscribed': subscribed,
    'subscribedAt': subscribedAt,
    'artworkUrl': artworkUrl,
    'itunesId': itunesId,
    'updatedAt': updatedAt,
  };

  static SubscriptionRecord? _fromJson(Map<String, Object?> json) {
    final feedUrl = SafeUrl.httpsString(_string(json['feedUrl']));
    final updatedAt = _int(json['updatedAt']);
    final subscribed = json['subscribed'];
    if (feedUrl == null || updatedAt == null || subscribed is! bool) {
      return null;
    }
    return SubscriptionRecord(
      feedUrl: feedUrl,
      title: _string(json['title']) ?? feedUrl,
      subscribed: subscribed,
      subscribedAt: _int(json['subscribedAt']),
      artworkUrl: SafeUrl.httpsString(_string(json['artworkUrl'])),
      itunesId: _int(json['itunesId']),
      updatedAt: updatedAt,
    );
  }
}

/// Playback position and played state of an episode.
final class ProgressRecord extends SyncRecord {
  const ProgressRecord({
    required this.episodeId,
    required this.feedUrl,
    required this.positionMs,
    required this.played,
    required super.updatedAt,
    this.durationMs,
    this.lastPlayedAt,
  });

  /// Positions shorter than this start from the beginning anyway.
  static const _blankBelowMs = 5000;

  final String episodeId;
  final String feedUrl;
  final int positionMs;
  final int? durationMs;
  final bool played;
  final int? lastPlayedAt;

  @override
  String get id => episodeId;

  @override
  bool get isBlank => !played && positionMs < _blankBelowMs;

  @override
  Map<String, Object?> toJson() => {
    'episodeId': episodeId,
    'feedUrl': feedUrl,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'played': played,
    'lastPlayedAt': lastPlayedAt,
    'updatedAt': updatedAt,
  };

  static ProgressRecord? _fromJson(Map<String, Object?> json) {
    final episodeId = _string(json['episodeId']);
    final feedUrl = _string(json['feedUrl']);
    final positionMs = _int(json['positionMs']);
    final updatedAt = _int(json['updatedAt']);
    final played = json['played'];
    if (episodeId == null ||
        feedUrl == null ||
        positionMs == null ||
        positionMs < 0 ||
        updatedAt == null ||
        played is! bool) {
      return null;
    }
    return ProgressRecord(
      episodeId: episodeId,
      feedUrl: feedUrl,
      positionMs: positionMs,
      durationMs: _int(json['durationMs']),
      played: played,
      lastPlayedAt: _int(json['lastPlayedAt']),
      updatedAt: updatedAt,
    );
  }
}

String? _string(Object? v) => v is String && v.isNotEmpty ? v : null;
int? _int(Object? v) => v is int ? v : null;
