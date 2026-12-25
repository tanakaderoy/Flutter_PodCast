import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guardrail: JSON silently keeps the last of two equal keys, so an edit to an
/// earlier copy of a string in an ARB file would do nothing.
void main() {
  test('no duplicate keys in ARB files', () {
    final files = Directory('lib/l10n')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.arb'));
    expect(files, isNotEmpty);
    for (final f in files) {
      expect(_duplicateKeys(f.readAsStringSync()), isEmpty, reason: f.path);
    }
  });

  test('duplicate key finder checks each object on its own', () {
    expect(
      _duplicateKeys('{"a": "{x}", "b": {"a": 1}, "c": {"a": 2}}'),
      isEmpty,
    );
    expect(_duplicateKeys('{"a": 1, "b": {"c": 1, "c": 2}, "a": 2}'), [
      'c',
      'a',
    ]);
  });
}

/// Keys that appear more than once within the same object of [source].
List<String> _duplicateKeys(String source) {
  jsonDecode(source); // The scan below assumes valid JSON.
  // Whole strings (with the colon that marks a key) and object braces.
  final tokens = RegExp(r'("(?:\\.|[^"\\])*")(\s*:)?|[{}]');
  final objects = <Set<String>>[];
  final duplicates = <String>[];
  for (final token in tokens.allMatches(source)) {
    if (token[0] == '{') {
      objects.add({});
    } else if (token[0] == '}') {
      objects.removeLast();
    } else if (token[2] != null) {
      final key = jsonDecode(token[1]!) as String;
      if (!objects.last.add(key)) duplicates.add(key);
    }
  }
  return duplicates;
}
