import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:podcast_core/podcast_core.dart';

/// Selectable text whose timestamps ("12:34") are highlighted and tappable.
///
/// Timestamps past [maxPosition] (the episode length, when known) stay plain.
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

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final max = widget.maxPosition;
    final matches = [
      for (final m in findTimestamps(widget.text))
        if (max == null || m.position <= max) m,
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
    return SelectableText.rich(TextSpan(style: base, children: spans));
  }
}
