import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:podcast_core/podcast_core.dart';

/// The playing episode's show notes under the Now Playing controls, as the
/// same plain text the episode screen shows. Renders nothing without notes.
class NowPlayingNotes extends StatelessWidget {
  const NowPlayingNotes({
    super.key,
    required this.episode,
    this.padding = EdgeInsets.zero,
  });

  final Episode episode;

  /// Space around the section, applied only when there are notes.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final notes = htmlToPlainText(episode.contentHtml ?? episode.description)
        .trim();
    if (notes.isEmpty) return const SizedBox.shrink();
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
          _NotesText(notes),
        ],
      ),
    );
  }
}

/// The notes body: one widget so it can become tappable-timestamp text.
class _NotesText extends StatelessWidget {
  const _NotesText(this.notes);

  final String notes;

  @override
  Widget build(BuildContext context) =>
      SelectableText(notes, style: context.text.bodyLarge);
}
