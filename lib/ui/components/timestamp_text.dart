import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:podcast_core/podcast_core.dart';

/// Selectable rich text whose timestamps ("12:34") and web links are
/// highlighted and tappable.
///
/// Links are shown only when [onLink] is set. [links] are the link ranges
/// (HTML anchors included, see `RichNotes`); when null, bare URLs in [text]
/// are detected. A timestamp overlapping a link stays part of the link.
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
    this.links,
    this.onLink,
  });

  final String text;
  final TextStyle? style;
  final Duration? maxPosition;
  final void Function(Duration position) onTimestamp;
  final List<LinkMatch>? links;
  final void Function(Uri uri)? onLink;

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
        old.style != widget.style ||
        !listEquals(old.links, widget.links) ||
        (old.onLink == null) != (widget.onLink == null)) {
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
    final onLink = widget.onLink;
    final links = onLink == null
        ? const <LinkMatch>[]
        : (widget.links ?? findLinks(widget.text));
    // Both lists are sorted, so one pass drops timestamps inside links.
    final sortedLinks = [...links]..sort((a, b) => a.start.compareTo(b.start));
    var li = 0;
    final matches = <TimestampMatch>[];
    for (final m in findTimestamps(widget.text)) {
      if (limit != null && m.position > limit) continue;
      while (li < sortedLinks.length && sortedLinks[li].end <= m.start) {
        li++;
      }
      if (li < sortedLinks.length && sortedLinks[li].start < m.end) continue;
      matches.add(m);
    }
    final base = widget.style ?? DefaultTextStyle.of(context).style;
    final link = base.copyWith(
      color: context.colors.primary,
      fontWeight: FontWeight.w500,
    );
    final l10n = context.l10n;
    // One entry per tappable range, in text order.
    final ranges = <({int start, int end, VoidCallback onTap, String label})>[
      for (final m in matches)
        (
          start: m.start,
          end: m.end,
          onTap: () => widget.onTimestamp(m.position),
          label: l10n.timestampSemantics(formatClock(m.position)),
        ),
      for (final l in links)
        (
          start: l.start,
          end: l.end,
          onTap: () => widget.onLink?.call(l.uri),
          label: l10n.linkSemantics(l.uri.host),
        ),
    ]..sort((a, b) => a.start.compareTo(b.start));
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final r in ranges) {
      if (r.start < cursor || r.end > widget.text.length) continue;
      if (r.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, r.start)));
      }
      final recognizer = TapGestureRecognizer()..onTap = r.onTap;
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: widget.text.substring(r.start, r.end),
          style: link,
          recognizer: recognizer,
          semanticsLabel: r.label,
          mouseCursor: SystemMouseCursors.click,
        ),
      );
      cursor = r.end;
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
