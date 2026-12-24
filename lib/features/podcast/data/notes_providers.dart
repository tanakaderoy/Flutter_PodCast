import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:podcast_core/podcast_core.dart';

/// Show notes (plain text and links) parsed from an episode's HTML or
/// description. Parsing is costly for long notes, so it is memoized per
/// source string instead of redone on every rebuild.
final richNotesProvider = Provider.autoDispose.family<RichNotes, String>(
  (ref, html) => RichNotes.fromHtml(html),
);
