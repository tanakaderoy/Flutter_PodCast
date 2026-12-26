import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:podcast_core/podcast_core.dart';

/// Selectable rich text whose formatting (bold, italic, headings, lists),
/// timestamps ("12:34") and web links are styled and tappable.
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
    this.formats = const [],
    this.onLink,
  });

  final String text;
  final TextStyle? style;
  final Duration? maxPosition;
  final void Function(Duration position) onTimestamp;
  final List<LinkMatch>? links;
  final List<FormatSpan> formats;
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
        !listEquals(old.formats, widget.formats) ||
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
    final textTheme = context.text;
    final primary = context.colors.primary;
    final l10n = context.l10n;
    final length = widget.text.length;

    final interactive =
        <
          ({
            int start,
            int end,
            bool isTimestamp,
            TapGestureRecognizer recognizer,
            String label,
          })
        >[
          for (final m in matches)
            (
              start: m.start,
              end: m.end,
              isTimestamp: true,
              recognizer: _newRecognizer(() => widget.onTimestamp(m.position)),
              label: l10n.timestampSemantics(formatClock(m.position)),
            ),
          for (final l in sortedLinks)
            (
              start: l.start,
              end: l.end,
              isTimestamp: false,
              recognizer: _newRecognizer(() => widget.onLink?.call(l.uri)),
              label: l10n.linkSemantics(l.uri.host),
            ),
        ];

    final bounds = <int>{
      0,
      length,
      for (final i in interactive) ...[
        i.start.clamp(0, length),
        i.end.clamp(0, length),
      ],
      for (final f in widget.formats) ...[
        f.start.clamp(0, length),
        f.end.clamp(0, length),
      ],
    }.toList()..sort();

    final spans = <InlineSpan>[];
    for (var b = 0; b + 1 < bounds.length; b++) {
      final start = bounds[b];
      final end = bounds[b + 1];
      if (start >= end) continue;

      var style = base;
      var bold = false;
      var italic = false;
      NoteFormatKind? heading;
      for (final f in widget.formats) {
        if (f.start <= start && f.end >= end) {
          switch (f.kind) {
            case NoteFormatKind.bold:
              bold = true;
            case NoteFormatKind.italic:
              italic = true;
            case NoteFormatKind.h1:
              heading = NoteFormatKind.h1;
            case NoteFormatKind.h2:
              heading ??= NoteFormatKind.h2;
            case NoteFormatKind.h3:
              heading ??= NoteFormatKind.h3;
          }
        }
      }
      if (heading != null) {
        final hStyle = switch (heading) {
          NoteFormatKind.h1 => textTheme.titleLarge,
          NoteFormatKind.h2 => textTheme.titleMedium,
          _ => textTheme.titleSmall,
        };
        if (hStyle != null) {
          style = style.merge(hStyle).copyWith(fontWeight: FontWeight.w700);
        }
      }
      if (bold) style = style.copyWith(fontWeight: FontWeight.w700);
      if (italic) style = style.copyWith(fontStyle: FontStyle.italic);

      final hit = interactive
          .where((r) => r.start <= start && r.end >= end)
          .firstOrNull;
      if (hit != null) {
        if (hit.isTimestamp && hit.start == start) {
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: Space.xxs),
                child: ExcludeSemantics(
                  child: Icon(
                    Icons.play_circle_outline_rounded,
                    size: 16,
                    color: primary,
                  ),
                ),
              ),
            ),
          );
        }
        final linkStyle = style.copyWith(
          color: primary,
          fontWeight: hit.isTimestamp
              ? FontWeight.w600
              : (bold ? FontWeight.w700 : FontWeight.w500),
          decoration: hit.isTimestamp ? null : TextDecoration.underline,
          decorationColor: hit.isTimestamp ? null : primary,
        );
        spans.add(
          TextSpan(
            text: widget.text.substring(start, end),
            style: linkStyle,
            recognizer: hit.recognizer,
            semanticsLabel: hit.label,
            mouseCursor: SystemMouseCursors.click,
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: widget.text.substring(start, end),
            style: style == base ? null : style,
          ),
        );
      }
    }
    return TextSpan(style: base, children: spans);
  }

  TapGestureRecognizer _newRecognizer(VoidCallback onTap) {
    final recognizer = TapGestureRecognizer()..onTap = onTap;
    _recognizers.add(recognizer);
    return recognizer;
  }

  @override
  Widget build(BuildContext context) {
    final span = _span ??= _buildSpan(context);
    // Text.rich (not SelectableText) so each timestamp is announced as its
    // own tappable link; SelectionArea keeps the notes selectable.
    return SelectionArea(child: Text.rich(span));
  }
}
