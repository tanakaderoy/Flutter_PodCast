import 'dart:convert';

import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  const xml =
      '<opml><body><outline title="Café 日本 🎧" '
      'xmlUrl="https://example.com/a.xml"/></body></opml>';

  List<int> utf16(String s, {required bool bigEndian}) => [
    ...bigEndian ? [0xFE, 0xFF] : [0xFF, 0xFE],
    for (final unit in s.codeUnits)
      ...bigEndian ? [unit >> 8, unit & 0xFF] : [unit & 0xFF, unit >> 8],
  ];

  test('decodes UTF-8 with and without a BOM', () {
    expect(decodeOpmlBytes(utf8.encode(xml)), xml);
    expect(decodeOpmlBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(xml)]), xml);
  });

  test('decodes UTF-16 little and big endian', () {
    expect(decodeOpmlBytes(utf16(xml, bigEndian: false)), xml);
    expect(decodeOpmlBytes(utf16(xml, bigEndian: true)), xml);
  });

  test('falls back to Latin-1 when the bytes are not UTF-8', () {
    const text = '<opml><body><outline title="Café"/></body></opml>';
    expect(decodeOpmlBytes(latin1.encode(text)), text);
    expect(decodeOpmlBytes([0xEF, 0xBB, 0xBF, ...latin1.encode(text)]), text);
  });

  test('tolerates empty and truncated input', () {
    expect(decodeOpmlBytes(const []), '');
    expect(decodeOpmlBytes(const [0xFF, 0xFE, 0x41, 0x00, 0x42]), 'A');
  });
}
