import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/features/transcripts/data/transcript_providers.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_lines.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_state.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_view.dart';
import 'package:podcast_core/podcast_core.dart';

/// The loaded episode's transcript as part of another layout, without search.
class TranscriptPane extends ConsumerStatefulWidget {
  const TranscriptPane({super.key});

  @override
  ConsumerState<TranscriptPane> createState() => _TranscriptPaneState();
}

class _TranscriptPaneState extends ConsumerState<TranscriptPane> {
  Transcript? _transcript;
  List<TranscriptLine> _lines = const [];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final source = ref.watch(nowPlayingTranscriptSourceProvider);
    if (source == null) return Center(child: Text(l10n.transcriptUnavailable));
    final loaded = ref.watch(transcriptProvider(source));
    final result = loaded.value;
    if (result case Ok(:final value)) {
      if (!identical(value, _transcript)) {
        _transcript = value;
        _lines = transcriptLines(value);
      }
      return TranscriptView(
        key: ValueKey(source.episodeId),
        transcript: value,
        lines: _lines,
      );
    }
    if (loaded.isLoading || (result == null && !loaded.hasError)) {
      return Center(
        child: CircularProgressIndicator(
          semanticsLabel: l10n.transcriptLoading,
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.transcriptLoadFailed),
          TextButton(
            onPressed: () => ref.invalidate(transcriptProvider(source)),
            child: Text(l10n.commonRetry),
          ),
        ],
      ),
    );
  }
}
