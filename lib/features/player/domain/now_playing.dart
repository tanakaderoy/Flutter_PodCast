import 'package:flutter/foundation.dart' show immutable;
import 'package:podcast_core/podcast_core.dart';

/// The loaded episode (playing or paused).
@immutable
final class NowPlaying {
  const NowPlaying({required this.episode, this.podcast});

  final Episode episode;
  final Podcast? podcast;

  String get title => episode.title;
  String get subtitle => podcast?.title ?? '';
  String? get artworkUrl => episode.artworkUrl ?? podcast?.artworkUrl;

  @override
  bool operator ==(Object other) =>
      other is NowPlaying &&
      other.episode == episode &&
      other.podcast == podcast;

  @override
  int get hashCode => Object.hash(episode, podcast);
}

enum PlayerProcessing { idle, loading, buffering, ready, completed }

/// Combined player state for the UI.
@immutable
final class PlayerSnapshot {
  const PlayerSnapshot({
    this.playing = false,
    this.processing = PlayerProcessing.idle,
    this.position = Duration.zero,
    this.buffered = Duration.zero,
    this.duration,
    this.speed = 1.0,
    this.failed = false,
  });

  static const idle = PlayerSnapshot();

  final bool playing;
  final PlayerProcessing processing;
  final Duration position;
  final Duration buffered;
  final Duration? duration;
  final double speed;

  /// Playback stopped because of an error; playing again retries.
  final bool failed;

  bool get isBuffering =>
      processing == PlayerProcessing.loading ||
      processing == PlayerProcessing.buffering;

  PlayerSnapshot copyWith({
    bool? playing,
    PlayerProcessing? processing,
    Duration? position,
    Duration? buffered,
    Duration? duration,
    double? speed,
    bool? failed,
  }) => PlayerSnapshot(
    playing: playing ?? this.playing,
    processing: processing ?? this.processing,
    position: position ?? this.position,
    buffered: buffered ?? this.buffered,
    duration: duration ?? this.duration,
    speed: speed ?? this.speed,
    failed: failed ?? this.failed,
  );

  @override
  bool operator ==(Object other) =>
      other is PlayerSnapshot &&
      other.playing == playing &&
      other.processing == processing &&
      other.position == position &&
      other.buffered == buffered &&
      other.duration == duration &&
      other.speed == speed &&
      other.failed == failed;

  @override
  int get hashCode => Object.hash(
    playing,
    processing,
    position,
    buffered,
    duration,
    speed,
    failed,
  );
}
