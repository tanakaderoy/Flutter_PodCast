import 'package:material_ui/material_ui.dart';

@immutable
class PodColors extends ThemeExtension<PodColors> {
  const PodColors({
    required this.played,
    required this.downloaded,
    required this.newEpisode,
    required this.progressTrack,
    required this.artworkPlaceholder,
    required this.scrim,
    required this.nowPlayingRow,
  });

  factory PodColors.fromScheme(ColorScheme cs) => PodColors(
    played: cs.onSurfaceVariant,
    downloaded: cs.tertiary,
    newEpisode: cs.primary,
    progressTrack: cs.secondaryContainer,
    artworkPlaceholder: cs.surfaceContainerHighest,
    scrim: Colors.black.withValues(alpha: 0.72),
    nowPlayingRow: cs.secondaryContainer.withValues(alpha: 0.35),
  );

  /// Text/icon color for played episodes.
  final Color played;

  /// Downloaded indicator.
  final Color downloaded;

  /// "New" dot in Inbox / episode lists.
  final Color newEpisode;

  /// Inactive track for progress bars (rows, mini-player).
  final Color progressTrack;

  /// Background behind loading/failed artwork; also skeletons.
  final Color artworkPlaceholder;

  /// Bottom-end color of the gradient behind text on artwork.
  final Color scrim;

  /// Highlight behind the currently playing row.
  final Color nowPlayingRow;

  @override
  PodColors copyWith({
    Color? played,
    Color? downloaded,
    Color? newEpisode,
    Color? progressTrack,
    Color? artworkPlaceholder,
    Color? scrim,
    Color? nowPlayingRow,
  }) => PodColors(
    played: played ?? this.played,
    downloaded: downloaded ?? this.downloaded,
    newEpisode: newEpisode ?? this.newEpisode,
    progressTrack: progressTrack ?? this.progressTrack,
    artworkPlaceholder: artworkPlaceholder ?? this.artworkPlaceholder,
    scrim: scrim ?? this.scrim,
    nowPlayingRow: nowPlayingRow ?? this.nowPlayingRow,
  );

  @override
  PodColors lerp(ThemeExtension<PodColors>? other, double t) {
    if (other is! PodColors) return this;
    return PodColors(
      played: Color.lerp(played, other.played, t)!,
      downloaded: Color.lerp(downloaded, other.downloaded, t)!,
      newEpisode: Color.lerp(newEpisode, other.newEpisode, t)!,
      progressTrack: Color.lerp(progressTrack, other.progressTrack, t)!,
      artworkPlaceholder: Color.lerp(
        artworkPlaceholder,
        other.artworkPlaceholder,
        t,
      )!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      nowPlayingRow: Color.lerp(nowPlayingRow, other.nowPlayingRow, t)!,
    );
  }
}

extension ThemeContextX on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  PodColors get podColors => Theme.of(this).extension<PodColors>()!;
}
