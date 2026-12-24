import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guardrail: user-facing text lives in lib/l10n/app_en.arb, not in widgets.
///
/// Scans widget sources for common bare-literal patterns. Mark an intentional
/// exception with `// l10n-ignore` on the same line (explain why).
void main() {
  // Matches `Text('...')`, `tooltip: '...'`, `hintText: '...'` etc. with a
  // letter in the literal. `$variable`-only literals do not match.
  final patterns = <RegExp>[
    RegExp(
      r'''\b(?:const\s+)?(?:Text|SelectableText)\(\s*['"][^'"]*[A-Za-z]''',
    ),
    RegExp(
      r'''\b(?:tooltip|hintText|labelText|helperText|errorText|semanticLabel|'''
      r'''semanticsLabel|actionLabel|title|subtitle|message|label|'''
      r'''applicationName):\s*(?:const\s+)?(?:Text\(\s*)?['"][^'"]*[A-Za-z]''',
    ),
    RegExp(r'''SnackBar\(\s*content:\s*(?:const\s+)?Text\(\s*['"]'''),
  ];

  bool scanned(String path) {
    final p = path.replaceAll(r'\', '/');
    if (!p.endsWith('.dart') || p.contains('/l10n/gen/')) return false;
    return p.startsWith('lib/ui/') || p.contains('/presentation/');
  }

  test('no bare user-facing string literals in widgets', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !scanned(f.path)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.contains('// l10n-ignore') ||
            line.trimLeft().startsWith('//')) {
          continue;
        }
        // Join with the next line so `Text(\n 'x')` is caught too.
        final window = i + 1 < lines.length
            ? '$line ${lines[i + 1].trim()}'
            : line;
        // Interpolations alone (`'$rank'`) are not text.
        final text = window.replaceAll(RegExp(r'\$\{[^}]*\}|\$\w+'), '');
        if (patterns.any((r) => r.hasMatch(text))) {
          offenders.add('${f.path}:${i + 1}: ${line.trim()}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Move user-facing strings to lib/l10n/app_en.arb and use '
          'context.l10n (or add `// l10n-ignore` for non-user-facing text).',
    );
  });
}
