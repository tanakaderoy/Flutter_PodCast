import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_screen.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_state.dart';

/// Opens the transcript of the loaded episode. Takes no space when it has none.
class TranscriptButton extends ConsumerWidget {
  const TranscriptButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(nowPlayingTranscriptSourceProvider) == null) {
      return const SizedBox.shrink();
    }
    return IconButton(
      tooltip: context.l10n.transcriptTitle,
      icon: const Icon(Icons.subtitles_rounded),
      onPressed: () => unawaited(
        showDialog<void>(
          context: context,
          anchorPoint: foldAnchorPoint,
          useSafeArea: false,
          builder: (context) =>
              const Dialog.fullscreen(child: TranscriptScreen()),
        ),
      ),
    );
  }
}
