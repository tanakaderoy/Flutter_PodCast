import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/features/transcripts/data/transcript_providers.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_lines.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_state.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_view.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:podcast_core/podcast_core.dart';

/// The loaded episode's transcript over the whole window, with search.
class TranscriptScreen extends ConsumerStatefulWidget {
  const TranscriptScreen({super.key});

  @override
  ConsumerState<TranscriptScreen> createState() => _TranscriptScreenState();
}

class _TranscriptScreenState extends ConsumerState<TranscriptScreen> {
  final _search = TextEditingController();

  Transcript? _transcript;
  List<TranscriptLine> _lines = const [];
  List<TranscriptMatch> _matches = const [];
  String _query = '';
  int _current = 0;

  /// Counts the times the reader asked to see a match.
  int _request = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _show(Transcript transcript) {
    if (identical(transcript, _transcript)) return;
    _transcript = transcript;
    _lines = transcriptLines(transcript);
    _matches = searchLines(_lines, _query);
    // A newer copy of the text: stay on the same hit, without scrolling.
    if (_current >= _matches.length) _current = 0;
  }

  void _onQuery(String query) => setState(() {
    _query = query;
    _matches = searchLines(_lines, query);
    _current = 0;
    _request++;
  });

  void _step(int by) {
    if (_matches.isEmpty) return;
    setState(() {
      _current = (_current + by) % _matches.length;
      _request++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final source = ref.watch(nowPlayingTranscriptSourceProvider);
    final loaded = source == null
        ? null
        : ref.watch(transcriptProvider(source));
    final result = loaded?.value;
    // Retrying shows the spinner again, not the old failure.
    final busy = loaded != null && loaded.isLoading && result is! Ok;

    Widget body;
    var searchable = false;
    if (source == null) {
      body = EmptyState(
        icon: Icons.subtitles_off_rounded,
        title: l10n.transcriptUnavailable,
      );
    } else if (busy || (result == null && !(loaded?.hasError ?? false))) {
      body = Center(
        child: CircularProgressIndicator(
          semanticsLabel: l10n.transcriptLoading,
        ),
      );
    } else if (result case Ok(:final value)) {
      _show(value);
      searchable = true;
      body = TranscriptView(
        key: ValueKey(source.episodeId),
        transcript: value,
        lines: _lines,
        matches: _matches,
        currentMatch: _current,
        matchRequest: _request,
      );
    } else {
      body = EmptyState(
        icon: Icons.cloud_off_rounded,
        title: l10n.transcriptLoadFailed,
        isError: true,
        announce: true,
        actionLabel: l10n.commonRetry,
        onAction: () => ref.invalidate(transcriptProvider(source)),
      );
    }

    final searching = searchable && _query.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        titleSpacing: 0,
        title: searchable
            ? TextField(
                controller: _search,
                onChanged: _onQuery,
                onSubmitted: (_) => _step(1),
                textInputAction: TextInputAction.search,
                style: context.text.bodyLarge,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  hintText: l10n.transcriptSearchHint,
                ),
              )
            : Text(l10n.transcriptTitle),
        actions: [
          if (searching) ...[
            Center(
              child: Text(
                l10n.transcriptMatchCount(
                  _matches.isEmpty ? 0 : _current + 1,
                  _matches.length,
                ),
                style: context.text.labelMedium?.copyWith(
                  fontFeatures: tabular,
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.transcriptSearchPrevious,
              icon: const Icon(Icons.keyboard_arrow_up_rounded),
              onPressed: _matches.isEmpty ? null : () => _step(-1),
            ),
            IconButton(
              tooltip: l10n.transcriptSearchNext,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              onPressed: _matches.isEmpty ? null : () => _step(1),
            ),
            IconButton(
              tooltip: l10n.transcriptSearchClear,
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _search.clear();
                _onQuery('');
              },
            ),
          ],
          const SizedBox(width: Space.xs),
        ],
      ),
      body: SafeArea(top: false, child: body),
    );
  }
}
