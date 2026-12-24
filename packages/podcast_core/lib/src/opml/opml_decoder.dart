import 'dart:convert';

/// Decodes the bytes of an OPML file.
///
/// Honours UTF-8 and UTF-16 (LE and BE) byte order marks. Anything else is
/// read as UTF-8, falling back to Latin-1 when it is not valid UTF-8, as
/// exports from older apps often are.
String decodeOpmlBytes(List<int> bytes) {
  if (bytes.length >= 2) {
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16(bytes, high: 1, low: 0);
    }
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes, high: 0, low: 1);
    }
  }
  final hasUtf8Bom =
      bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF;
  final content = hasUtf8Bom ? bytes.sublist(3) : bytes;
  try {
    return utf8.decode(content);
  } on FormatException {
    return latin1.decode(content);
  }
}

/// Decodes the code units after the BOM; a trailing odd byte is dropped.
String _decodeUtf16(List<int> bytes, {required int high, required int low}) =>
    String.fromCharCodes([
      for (var i = 2; i + 1 < bytes.length; i += 2)
        bytes[i + high] << 8 | bytes[i + low],
    ]);
