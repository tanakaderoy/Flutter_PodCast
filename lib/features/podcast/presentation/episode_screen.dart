import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/presentation/played_actions.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/notes_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions.dart';
import 'package:pod_cast_app/features/podcast/presentation/share_button.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_button.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/timestamp_text.dart';
import 'package:podcast_core/podcast_core.dart';

/// Episode detail with plain-text show notes (rich notes arrive with #3).
class EpisodeScreen extends ConsumerWidget {
  const EpisodeScreen({super.key, required this.episodeId});

  final String episodeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final episode = ref.watch(episodeProvider(episodeId));
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (episode.value case final e?) QueueButton(episodeId: e.id),
          if (episode.value case final e?)
            ShareButton(
              episode: e,
              podcast: ref.watch(podcastProvider(e.feedUrl)).value,
            ),
        ],
      ),
      body: AsyncValueView<Episode?>(
        value: episode,
        onRetry: () => ref.invalidate(episodeProvider(episodeId)),
        data: (e) => e == null
            ? EmptyState(
                icon: Icons.search_off_rounded,
                title: context.l10n.episodeNotFoundTitle,
              )
            : _EpisodeBody(episode: e),
      ),
    );
  }
}

class _EpisodeBody extends ConsumerWidget {
  const _EpisodeBody({required this.episode});

  final Episode episode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = episode;
    final podcast = ref.watch(podcastProvider(e.feedUrl)).value;
    final status = ref.watch(episodePlayStatusProvider(e.id));
    // The real audio length beats the feed's when this episode is loaded.
    final isLoaded = ref.watch(nowPlayingProvider).value?.episode.id == e.id;
    final loadedDuration = isLoaded
        ? ref.watch(playerSnapshotProvider.select((s) => s.value?.duration))
        : null;
    final notes = ref.watch(richNotesProvider(e.contentHtml ?? e.description));
    final meta = [
      if (e.publishedAt case final d?) context.formatDate(d),
      if (e.duration case final d?) formatMinutes(context.l10n, d),
    ].join(' · ');
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Sizes.maxContentWidth),
        child: ListView(
          padding: const EdgeInsets.all(Space.lg),
          children: [
            Row(
              children: [
                ArtworkImage(
                  url: e.artworkUrl ?? podcast?.artworkUrl,
                  size: Sizes.artRow + Space.xl,
                ),
                if (podcast?.title case final pt? when pt.isNotEmpty) ...[
                  const SizedBox(width: Space.lg),
                  Expanded(
                    child: Text(
                      pt,
                      style: context.text.titleSmall?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: Space.lg),
            Semantics(
              header: true,
              child: Text(e.title, style: context.text.headlineSmall),
            ),
            if (meta.isNotEmpty) ...[
              const SizedBox(height: Space.xs),
              Text(
                meta,
                style: context.text.labelLarge?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: Space.lg),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: () =>
                    togglePlayback(context, ref, e.id, openPlayer: true),
                icon: status == EpisodePlayStatus.loading
                    ? const EpisodeLoadingIcon()
                    : Icon(
                        status == EpisodePlayStatus.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                label: Text(switch (status) {
                  EpisodePlayStatus.loading =>
                    context.l10n.episodeStatusLoading,
                  EpisodePlayStatus.playing => context.l10n.episodePause,
                  _ => context.l10n.episodePlay,
                }),
              ),
            ),
            const SizedBox(height: Space.md),
            Align(
              alignment: Alignment.centerLeft,
              child: DownloadButton(episode: e, labeled: true),
            ),
            // Not for the loaded episode: the player writes its progress.
            if (!isLoaded) _PlayedButton(episode: e),
            if (notes.text.isNotEmpty) ...[
              const SizedBox(height: Space.xl),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Sizes.minTouch),
                child: TimestampText(
                  text: notes.text,
                  links: notes.links,
                  formats: notes.formats,
                  onLink: (uri) =>
                      unawaited(ref.read(linkOpenerProvider)(context, uri)),
                  style: context.text.bodyLarge,
                  maxPosition: loadedDuration ?? e.duration,
                  onTimestamp: (position) {
                    unawaited(AppHaptics.selectionClick());
                    unawaited(playAtPosition(context, ref, e.id, position));
                  },
                ),
              ),
            ],
            if (e.link case final link?) ...[
              const SizedBox(height: Space.lg),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => openExternalLink(context, link),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: Text(context.l10n.episodePage),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlayedButton extends ConsumerWidget {
  const _PlayedButton({required this.episode});

  final Episode episode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(episodeStateProvider(episode.id));
    // Waits for the state, so the label never flips under a finger.
    if (!state.hasValue) return const SizedBox.shrink();
    final played = state.value?.played ?? false;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => unawaited(
          PlayedActions.of(context, ref).setPlayed(episode, played: !played),
        ),
        icon: Icon(
          played
              ? Icons.remove_done_rounded
              : Icons.check_circle_outline_rounded,
        ),
        label: Text(
          played
              ? context.l10n.episodeMarkUnplayed
              : context.l10n.inboxMarkPlayed,
        ),
      ),
    );
  }
}
