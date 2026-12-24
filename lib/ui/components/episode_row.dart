import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';

/// Playback status shown by the play chip.
enum EpisodePlayStatus { idle, playing, paused, played }

/// Episode list row (DESIGN_SYSTEM 8.5). Pure widget: data + callbacks.
class EpisodeRow extends StatelessWidget {
  const EpisodeRow({
    super.key,
    required this.title,
    required this.onTap,
    required this.onPlay,
    this.description,
    this.publishedAt,
    this.duration,
    this.position,
    this.status = EpisodePlayStatus.idle,
    this.artworkUrl,
  });

  final String title;
  final String? description;
  final DateTime? publishedAt;
  final Duration? duration;

  /// Saved position (in progress) if any.
  final Duration? position;
  final EpisodePlayStatus status;

  /// Shown only when the list mixes shows.
  final String? artworkUrl;
  final VoidCallback onTap;
  final VoidCallback onPlay;

  String get _metadata {
    final parts = <String>[
      if (publishedAt case final d?)
        DateFormat.yMMMd().format(d.toLocal()).toUpperCase(),
      if (duration case final d?) formatMinutes(d).toUpperCase(),
    ];
    return parts.join(' · ');
  }

  String get _chipLabel {
    final d = duration;
    final p = position;
    return switch (status) {
      EpisodePlayStatus.playing => 'Playing',
      EpisodePlayStatus.paused when p != null && d != null =>
        '${formatMinutes(d - p)} left',
      EpisodePlayStatus.paused => 'Paused',
      EpisodePlayStatus.played => 'Played',
      EpisodePlayStatus.idle when p != null && d != null && p > Duration.zero =>
        '${formatMinutes(d - p)} left',
      EpisodePlayStatus.idle => d == null ? 'Play' : formatMinutes(d),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final played = status == EpisodePlayStatus.played;
    final nowPlaying =
        status == EpisodePlayStatus.playing ||
        status == EpisodePlayStatus.paused;
    final d = duration;
    final p = position;
    final progress = (p != null && d != null && d > Duration.zero && !played)
        ? (p.inMilliseconds / d.inMilliseconds).clamp(0.0, 1.0)
        : null;
    final icon = switch (status) {
      EpisodePlayStatus.playing => Icons.pause_rounded,
      EpisodePlayStatus.played => Icons.check_circle_rounded,
      _ => Icons.play_arrow_rounded,
    };
    return Material(
      color: nowPlaying ? context.podColors.nowPlayingRow : Colors.transparent,
      borderRadius: BorderRadius.circular(Radii.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.lg,
            vertical: Space.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (artworkUrl != null) ...[
                ArtworkImage(url: artworkUrl, size: Sizes.artRow),
                const SizedBox(width: Space.md),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_metadata.isNotEmpty)
                      Text(
                        _metadata,
                        style: context.text.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    const SizedBox(height: Space.xs),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium?.copyWith(
                        color: played ? colors.onSurfaceVariant : null,
                      ),
                    ),
                    if (description case final desc? when desc.isNotEmpty) ...[
                      const SizedBox(height: Space.xs),
                      Text(
                        desc,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: Space.sm),
                    Row(
                      children: [
                        played
                            ? TextButton.icon(
                                onPressed: onPlay,
                                icon: Icon(icon),
                                label: Text(_chipLabel),
                              )
                            : FilledButton.tonalIcon(
                                onPressed: onPlay,
                                icon: Icon(icon),
                                label: Text(_chipLabel),
                              ),
                        if (progress != null) ...[
                          const SizedBox(width: Space.md),
                          SizedBox(
                            width: 48,
                            child: LinearProgressIndicator(
                              value: progress,
                              backgroundColor: context.podColors.progressTrack,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
