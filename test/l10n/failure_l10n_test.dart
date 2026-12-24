import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:podcast_core/podcast_core.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  test('failures map to localized messages', () {
    expect(
      failureMessage(l10n, const NetworkFailure('x')),
      'Network error. Check your connection.',
    );
    expect(
      failureMessage(l10n, HttpStatusFailure(503, Uri.parse('https://a.b'))),
      'Server error (503).',
    );
    expect(
      failureMessage(l10n, const NotFoundFailure('Podcast')),
      'Podcast not found.',
    );
    expect(failureMessage(l10n, const NotFoundFailure()), 'Not found.');
  });

  test('plural strings', () {
    expect(l10n.playerSkipBackTooltip(1), 'Skip back 1 second');
    expect(l10n.playerSkipBackTooltip(10), 'Skip back 10 seconds');
  });
}
