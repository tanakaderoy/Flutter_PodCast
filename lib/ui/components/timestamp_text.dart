import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:podcast_core/podcast_core.dart';

/// Selectable rich text whose timestamps ("12:34") are highlighted and tappable.
///
/// Timestamps well past [maxPosition] (the episode length, when known; a
/// grace margin covers feed durations that omit inserted ads) stay plain.
class TimestampText extends StatefulWidget {
  const TimestampText({
    super.key,
    required this.text,
    required this.onTimestamp,
    this.style,
    this.maxPosition,
  });

  final String text;
  final TextStyle? style;
  final Duration? maxPosition;
  final void Function(Duration position) onTimestamp;

  @override
  State<TimestampText> createState() => _TimestampTextState();
}

class _TimestampTextState extends State<TimestampText> {
  final _recognizers = <TapGestureRecognizer>[];

  /// Built lazily (it needs theme and l10n, unavailable in initState) and
  /// kept across parent rebuilds so a selection in the text survives.
  TextSpan? _span;

  @override
  void didUpdateWidget(TimestampText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text ||
        old.maxPosition != widget.maxPosition ||
        old.style != widget.style) {
      _span = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _span = null; // theme or locale changed
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  static Duration _withGrace(Duration d) {
    final scaled = d * 1.25;
    final padded = d + const Duration(minutes: 15);
    return scaled > padded ? scaled : padded;
  }

  TextSpan _buildSpan(BuildContext context) {
    _disposeRecognizers();
    final max = widget.maxPosition;
    // Feeds with dynamically inserted ads often report a duration shorter than
    // the real audio, so allow a grace margin (25% or 15 minutes, whichever is
    // larger). Timestamps well past that could not be played and stay plain.
    final limit = max == null ? null : _withGrace(max);
    final matches = [
      for (final m in findTimestamps(widget.text))
        if (limit == null || m.position <= limit) m,
    ];
    final base = widget.style ?? DefaultTextStyle.of(context).style;
    final link = base.copyWith(
      color: context.colors.primary,
      fontWeight: FontWeight.w500,
    );
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, m.start)));
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => widget.onTimestamp(m.position);
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: widget.text.substring(m.start, m.end),
          style: link,
          recognizer: recognizer,
          semanticsLabel: context.l10n.timestampSemantics(
            formatClock(m.position),
          ),
          mouseCursor: SystemMouseCursors.click,
        ),
      );
      cursor = m.end;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }
    return TextSpan(style: base, children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final span = _span ??= _buildSpan(context);
    // Text.rich (not SelectableText) so each timestamp is announced as its
    // own tappable link; SelectionArea keeps the notes selectable.
    return SelectionArea(child: Text.rich(span));
  }
}
