import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_lines.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_state.dart';
import 'package:podcast_core/podcast_core.dart';

/// Where in the viewport the current line is put.
const _followAlignment = 0.3;

/// The text of a transcript. A timed one highlights and follows the current
/// cue until the listener scrolls away, and a tap on a cue seeks to it.
class TranscriptView extends ConsumerStatefulWidget {
  const TranscriptView({
    super.key,
    required this.transcript,
    required this.lines,
    this.matches = const [],
    this.currentMatch = 0,
    this.matchRequest = 0,
  });

  final Transcript transcript;

  /// [transcriptLines] of [transcript].
  final List<TranscriptLine> lines;

  /// Search hits to mark, with the one at [currentMatch] standing out.
  final List<TranscriptMatch> matches;
  final int currentMatch;

  /// A new value scrolls to the current hit, also when it is the same one.
  final int matchRequest;

  @override
  ConsumerState<TranscriptView> createState() => _TranscriptViewState();
}

class _TranscriptViewState extends ConsumerState<TranscriptView> {
  final _controller = ScrollController(keepScrollOffset: false);

  /// Rows built right now, by index.
  final _rows = <int, BuildContext>{};

  /// The row the list is laid out from. Far rows are reached by moving it, as
  /// rows have no fixed height.
  int _anchor = 0;

  /// Bumped to rebuild the list from [_anchor], even an unchanged one.
  int _layout = 0;
  bool _following = true;

  TranscriptMatch? get _match => widget.currentMatch < widget.matches.length
      ? widget.matches[widget.currentMatch]
      : null;

  @override
  void initState() {
    super.initState();
    if (widget.transcript.isTimed) {
      final active = ref.read(activeCueIndexProvider(widget.transcript));
      if (active >= 0) {
        _anchor = active;
        _scrollAfterFrame(active, animate: false);
      }
    }
  }

  @override
  void didUpdateWidget(TranscriptView old) {
    super.didUpdateWidget(old);
    if (!identical(old.transcript, widget.transcript)) _keepPlace(old.lines);
    final match = _match;
    if (match != null && widget.matchRequest != old.matchRequest) {
      // Playback must not pull the list away from what was searched for.
      _following = false;
      _scrollTo(
        match.line,
        alignment: match.start / widget.lines[match.line].text.length,
      );
    }
  }

  /// Keeps the reader where they are when a newer copy of the text replaces
  /// [oldLines]: the list is laid out again from the line at the top, at the
  /// same height.
  void _keepPlace(List<TranscriptLine> oldLines) {
    if (!_controller.hasClients) return;
    final viewport = context.findRenderObject();
    int? top;
    var height = 0.0;
    for (final MapEntry(key: index, value: row) in _rows.entries) {
      final box = row.findRenderObject();
      if (box is! RenderBox || !box.hasSize || index >= oldLines.length) {
        continue;
      }
      final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (y + box.size.height > 0 && (top == null || index < top)) {
        top = index;
        height = y;
      }
    }
    if (top == null) return;
    _anchor = sameLineIn(widget.lines, oldLines[top], top);
    _controller.position.correctPixels(-height);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scrollAfterFrame(
    int index, {
    required bool animate,
    double alignment = _followAlignment,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _rows[index];
      if (!mounted || row == null || !row.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          row,
          alignment: alignment,
          duration: animate ? context.motion(Durations.medium2) : Duration.zero,
          curve: Easing.emphasizedDecelerate,
        ),
      );
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _scrollTo(int index, {double alignment = _followAlignment}) {
    if (_rows.containsKey(index)) {
      _scrollAfterFrame(index, animate: true, alignment: alignment);
    } else {
      setState(() {
        _anchor = index;
        _layout++;
      });
      _scrollAfterFrame(index, animate: false, alignment: alignment);
    }
  }

  void _follow() {
    setState(() => _following = true);
    final active = ref.read(activeCueIndexProvider(widget.transcript));
    if (active >= 0) _scrollTo(active);
  }

  void _seek(Duration start) {
    // Seeking to the end or past it would finish the episode.
    final total = ref.read(playingDurationProvider);
    if (total != null && start >= total - const Duration(seconds: 1)) return;
    unawaited(AppHaptics.selectionClick());
    unawaited(ref.read(playerControllerProvider.notifier).seekTo(start));
    setState(() => _following = true);
  }

  Widget _row(BuildContext context, int index, int active) {
    final line = widget.lines[index];
    final speaker = line.speaker;
    final newSpeaker =
        speaker != null &&
        (index == 0 || widget.lines[index - 1].speaker != speaker);
    final start = line.start;
    return _TrackedRow(
      key: ValueKey(index),
      index: index,
      rows: _rows,
      child: _Line(
        line: line,
        showSpeaker: newSpeaker,
        selected: index == active,
        matches: [
          for (final m in widget.matches)
            if (m.line == index) m,
        ],
        currentMatch: _match,
        onTap: start == null ? null : () => _seek(start),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final timed = widget.transcript.isTimed;
    var active = -1;
    if (timed) {
      final provider = activeCueIndexProvider(widget.transcript);
      active = ref.watch(provider);
      ref.listen(provider, (_, index) {
        if (_following && index >= 0) _scrollTo(index);
      });
    }
    const center = ValueKey('transcript-center');
    final anchor = _anchor.clamp(0, widget.lines.length);
    return Stack(
      children: [
        NotificationListener<UserScrollNotification>(
          onNotification: (n) {
            if (timed && _following && n.direction != ScrollDirection.idle) {
              setState(() => _following = false);
            }
            return false;
          },
          child: CustomScrollView(
            // A new list per layout, starting at offset zero.
            key: ValueKey(_layout),
            controller: _controller,
            center: center,
            slivers: [
              SliverList.builder(
                itemCount: anchor,
                itemBuilder: (context, i) =>
                    _row(context, anchor - 1 - i, active),
              ),
              SliverList.builder(
                key: center,
                itemCount: widget.lines.length - anchor,
                itemBuilder: (context, i) => _row(context, anchor + i, active),
              ),
            ],
          ),
        ),
        if (timed)
          Positioned(
            left: Space.lg,
            right: Space.lg,
            bottom: Space.lg,
            child: Center(
              child: AnimatedScale(
                scale: _following ? 0 : 1,
                duration: context.motion(Durations.short4),
                curve: Easing.emphasizedDecelerate,
                child: Visibility(
                  visible: !_following,
                  child: FilledButton.tonalIcon(
                    onPressed: _follow,
                    icon: const Icon(Icons.my_location_rounded),
                    label: Text(context.l10n.transcriptBackToCurrent),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Colors of the current search hit and of the others.
typedef _HitColors = ({
  Color current,
  Color onCurrent,
  Color other,
  Color onOther,
});

/// Records its context under [index] while it is built.
class _TrackedRow extends StatefulWidget {
  const _TrackedRow({
    super.key,
    required this.index,
    required this.rows,
    required this.child,
  });

  final int index;
  final Map<int, BuildContext> rows;
  final Widget child;

  @override
  State<_TrackedRow> createState() => _TrackedRowState();
}

class _TrackedRowState extends State<_TrackedRow> {
  @override
  void initState() {
    super.initState();
    widget.rows[widget.index] = context;
  }

  @override
  void dispose() {
    if (widget.rows[widget.index] == context) widget.rows.remove(widget.index);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Line extends StatelessWidget {
  const _Line({
    required this.line,
    required this.showSpeaker,
    required this.selected,
    required this.matches,
    required this.currentMatch,
    required this.onTap,
  });

  final TranscriptLine line;
  final bool showSpeaker;
  final bool selected;

  /// The search hits within this line.
  final List<TranscriptMatch> matches;
  final TranscriptMatch? currentMatch;
  final VoidCallback? onTap;

  List<TextSpan> _spans(_HitColors colors) {
    final spans = <TextSpan>[];
    var from = 0;
    for (final match in matches) {
      final current = match == currentMatch;
      spans
        ..add(TextSpan(text: line.text.substring(from, match.start)))
        ..add(
          TextSpan(
            text: line.text.substring(match.start, match.end),
            style: TextStyle(
              backgroundColor: current ? colors.current : colors.other,
              color: current ? colors.onCurrent : colors.onOther,
            ),
          ),
        );
      from = match.end;
    }
    return spans..add(TextSpan(text: line.text.substring(from)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final start = line.start;
    final style = context.text.bodyLarge?.copyWith(
      height: 1.5,
      color: selected ? colors.onSecondaryContainer : colors.onSurface,
    );
    return AnimatedContainer(
      duration: context.motion(Durations.medium2),
      color: selected
          ? colors.secondaryContainer
          : colors.secondaryContainer.withValues(alpha: 0),
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          selected: selected,
          button: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.minTouch),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.lg,
                  vertical: Space.sm,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showSpeaker && start != null)
                      Text(
                        '${line.speaker} · ${formatClock(start)}',
                        style: context.text.labelLarge?.copyWith(
                          color: selected
                              ? colors.onSecondaryContainer
                              : colors.primary,
                          fontFeatures: tabular,
                        ),
                      ),
                    Text.rich(
                      TextSpan(
                        children: _spans((
                          current: colors.primary,
                          onCurrent: colors.onPrimary,
                          other: colors.tertiaryContainer,
                          onOther: colors.onTertiaryContainer,
                        )),
                      ),
                      style: style,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
