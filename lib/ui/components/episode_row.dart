import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';

/// Playback status shown by the play chip.
enum EpisodePlayStatus {
  idle,
  loading,
  playing,
  paused,
  played;

  /// Playing or about to: the button pauses.
  bool get isActive => this == loading || this == playing;
}

/// Spinner in place of a button's play icon while an episode loads.
class EpisodeLoadingIcon extends StatelessWidget {
  const EpisodeLoadingIcon({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: Space.lg,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: IconTheme.of(context).color,
      ),
    ),
  );
}

/// The 8dp dot of an unseen episode.
class NewDot extends StatelessWidget {
  const NewDot({super.key});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: Space.sm,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.podColors.newEpisode,
        shape: BoxShape.circle,
      ),
    ),
  );
}

/// Episode list row (DESIGN_SYSTEM 8.5). Pure widget: data + callbacks.
class EpisodeRow extends StatelessWidget {
  const EpisodeRow({
    super.key,
    required this.title,
    required this.onTap,
    required this.onPlay,
    this.onLongPress,
    this.description,
    this.publishedAt,
    this.duration,
    this.position,
    this.status = EpisodePlayStatus.idle,
    this.artworkUrl,
    this.trailing,
    this.source,
    this.semanticActions = const {},
    this.isNew = false,
  });

  /// Shows the "new" dot before the metadata line.
  final bool isNew;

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
  final VoidCallback? onLongPress;

  /// Extra control at the end of the row (e.g. download); keeps its own
  /// semantics and touch target.
  final Widget? trailing;

  /// The show's name, read out when the list mixes shows.
  final String? source;

  /// Further screen reader actions, besides play and pause.
  final Map<CustomSemanticsAction, VoidCallback> semanticActions;

  Duration _remaining(Duration d, Duration p) => p >= d ? Duration.zero : d - p;

  String _metadata(BuildContext context) {
    final parts = <String>[
      if (publishedAt case final d?) context.formatDate(d).toUpperCase(),
      if (duration case final d?) formatMinutes(context.l10n, d).toUpperCase(),
    ];
    return parts.join(' · ');
  }

  String _chipLabel(AppLocalizations l10n) {
    final d = duration;
    final p = position;
    return switch (status) {
      EpisodePlayStatus.loading => l10n.episodeStatusLoading,
      EpisodePlayStatus.playing => l10n.episodeStatusPlaying,
      EpisodePlayStatus.paused when p != null && d != null =>
        l10n.episodeTimeLeft(formatMinutes(l10n, _remaining(d, p))),
      EpisodePlayStatus.paused => l10n.episodeStatusPaused,
      EpisodePlayStatus.played => l10n.episodeStatusPlayed,
      EpisodePlayStatus.idle when p != null && d != null && p > Duration.zero =>
        l10n.episodeTimeLeft(formatMinutes(l10n, _remaining(d, p))),
      EpisodePlayStatus.idle =>
        d == null ? l10n.episodeStatusPlay : formatMinutes(l10n, d),
    };
  }

  String _actionLabel(AppLocalizations l10n) => switch (status) {
    EpisodePlayStatus.loading || EpisodePlayStatus.playing => l10n.episodePause,
    EpisodePlayStatus.played => l10n.episodeStatusReplay,
    _ => l10n.episodePlay,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final played = status == EpisodePlayStatus.played;
    final nowPlaying = status.isActive || status == EpisodePlayStatus.paused;
    final d = duration;
    final p = position;
    final progress = (p != null && d != null && d > Duration.zero && !played)
        ? (p.inMilliseconds / d.inMilliseconds).clamp(0.0, 1.0)
        : null;
    final icon = switch (status) {
      EpisodePlayStatus.loading => const EpisodeLoadingIcon(),
      EpisodePlayStatus.playing => const Icon(Icons.pause_rounded),
      EpisodePlayStatus.played => const Icon(Icons.check_circle_rounded),
      _ => const Icon(Icons.play_arrow_rounded),
    };
    final meta = _metadata(context);
    final chip = _chipLabel(l10n);
    final rowLabel = [
      title,
      ?source,
      if (isNew) l10n.inboxNewLabel,
      if (meta.isNotEmpty) meta,
      chip,
    ].join(', ');
    return Semantics(
      container: true,
      button: true,
      label: rowLabel,
      hint: l10n.episodeRowHint,
      customSemanticsActions: {
        CustomSemanticsAction(label: _actionLabel(l10n)): onPlay,
        ...semanticActions,
      },
      child: Material(
        color: nowPlaying
            ? context.podColors.nowPlayingRow
            : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.md),
        child: HapticInkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(Radii.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.lg,
              vertical: Space.md,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ExcludeSemantics(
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
                              if (meta.isNotEmpty || isNew)
                                Row(
                                  children: [
                                    if (isNew) ...[
                                      const NewDot(),
                                      const SizedBox(width: Space.sm),
                                    ],
                                    Flexible(
                                      child: Text(
                                        meta,
                                        style: context.text.labelMedium
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              const SizedBox(height: Space.xs),
                              Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.titleMedium?.copyWith(
                                  color: played
                                      ? colors.onSurfaceVariant
                                      : null,
                                ),
                              ),
                              if (description case final desc?
                                  when desc.isNotEmpty) ...[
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
                              Wrap(
                                spacing: Space.md,
                                runSpacing: Space.xs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  played
                                      ? TextButton.icon(
                                          onPressed: onPlay,
                                          icon: icon,
                                          label: Text(chip),
                                        )
                                      : FilledButton.tonalIcon(
                                          onPressed: onPlay,
                                          icon: icon,
                                          label: Text(chip),
                                        ),
                                  if (progress != null)
                                    SizedBox(
                                      width: 48,
                                      child: ExcludeSemantics(
                                        child: LinearProgressIndicator(
                                          value: progress,
                                          backgroundColor:
                                              context.podColors.progressTrack,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (trailing != null)
                  Semantics(container: true, child: trailing),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
