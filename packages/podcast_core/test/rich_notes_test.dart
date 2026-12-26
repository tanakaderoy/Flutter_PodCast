import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  group('RichNotes formatting', () {
    test('extracts bold and italic spans with exact offsets', () {
      final notes = RichNotes.fromHtml(
        '<p>Hello <b>bold</b> and <strong>strong</strong> and '
        '<i>italic</i> and <em>emphasis</em>.</p>',
      );
      expect(notes.text, 'Hello bold and strong and italic and emphasis.');
      expect(notes.formats, [
        const FormatSpan(start: 6, end: 10, kind: NoteFormatKind.bold),
        const FormatSpan(start: 15, end: 21, kind: NoteFormatKind.bold),
        const FormatSpan(start: 26, end: 32, kind: NoteFormatKind.italic),
        const FormatSpan(start: 37, end: 45, kind: NoteFormatKind.italic),
      ]);
    });

    test('extracts heading spans h1 through h6', () {
      final notes = RichNotes.fromHtml(
        '<h1>Top</h1><h2>Sub</h2><h3>Minor</h3><h4>Small</h4>',
      );
      expect(notes.text, 'Top\n\nSub\n\nMinor\n\nSmall');
      expect(notes.formats, [
        const FormatSpan(start: 0, end: 3, kind: NoteFormatKind.h1),
        const FormatSpan(start: 5, end: 8, kind: NoteFormatKind.h2),
        const FormatSpan(start: 10, end: 15, kind: NoteFormatKind.h3),
        const FormatSpan(start: 17, end: 22, kind: NoteFormatKind.h3),
      ]);
    });

    test('formats unordered, ordered, and nested lists', () {
      final notes = RichNotes.fromHtml(
        '<p>Topics:</p>'
        '<ul><li>First</li><li>Second<ul><li>Nested</li></ul></li></ul>'
        '<ol><li>One</li><li>Two</li></ol>',
      );
      expect(
        notes.text,
        'Topics:\n\n• First\n• Second\n  • Nested\n\n1. One\n2. Two',
      );
    });

    test('ignores remote img tags and keeps nested bold inside headings', () {
      final notes = RichNotes.fromHtml(
        '<h2><b>Chapter</b> 1</h2><img src="https://evil.example/tracker.png">'
        '<p>See <a href="https://a.example"><b>link</b></a> at 1:23</p>',
      );
      expect(notes.text, 'Chapter 1\n\nSee link at 1:23');
      expect(notes.links.single.uri, Uri.parse('https://a.example'));
      expect(
        notes.text.substring(notes.links.single.start, notes.links.single.end),
        'link',
      );
      expect(
        notes.formats,
        containsAll([
          const FormatSpan(start: 0, end: 9, kind: NoteFormatKind.h2),
          const FormatSpan(start: 0, end: 7, kind: NoteFormatKind.bold),
          const FormatSpan(start: 15, end: 19, kind: NoteFormatKind.bold),
        ]),
      );
    });

    test('detects bare URLs even without anchor or formatting tags', () {
      final notes = RichNotes.fromHtml('<p>Visit https://example.com/show</p>');
      expect(notes.text, 'Visit https://example.com/show');
      expect(notes.links, hasLength(1));
      expect(notes.links.single.uri, Uri.parse('https://example.com/show'));
    });
  });
}
