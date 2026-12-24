import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/podcast/data/notes_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions.dart';
import 'package:pod_cast_app/ui/components/timestamp_text.dart';
import 'package:podcast_core/podcast_core.dart';

/// The playing episode's show notes under the Now Playing controls, as the
/// same plain text the episode screen shows. Renders nothing without notes.
class NowPlayingNotes extends ConsumerWidget {
  const NowPlayingNotes({
    super.key,
    required this.episode,
    this.padding = EdgeInsets.zero,
  });

  final Episode episode;

  /// Space around the section, applied only when there are notes.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notes = ref.watch(
      richNotesProvider(episode.contentHtml ?? episode.description),
    );
    if (notes.text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              context.l10n.playerNotesHeading,
              style: context.text.titleMedium,
            ),
          ),
          const SizedBox(height: Space.sm),
          _NotesText(notes, episode: episode),
        ],
      ),
    );
  }
}

/// The notes body: timestamps ("12:34") jump within the playing episode and
/// links open in an in-app browser.
class _NotesText extends ConsumerWidget {
  const _NotesText(this.notes, {required this.episode});

  final RichNotes notes;
  final Episode episode;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TimestampText(
    text: notes.text,
    links: notes.links,
    onLink: (uri) => unawaited(ref.read(linkOpenerProvider)(context, uri)),
    style: context.text.bodyLarge,
    maxPosition: episode.duration,
    onTimestamp: (position) {
      unawaited(AppHaptics.selectionClick());
      unawaited(playAtPosition(context, ref, episode.id, position));
    },
  );
}
