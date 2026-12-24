import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';

export 'package:pod_cast_app/l10n/gen/app_localizations.dart';

/// `context.l10n.someKey` shorthand for the generated [AppLocalizations].
extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);

  /// `Dec 24, 2026` in the current locale.
  String formatDate(DateTime d) =>
      DateFormat.yMMMd(l10n.localeName).format(d.toLocal());
}

/// Strings for code that runs outside the widget tree (e.g. the media
/// notification channel), resolved from the device locale; English if the
/// device locale is not supported.
AppLocalizations deviceL10n() {
  try {
    return lookupAppLocalizations(PlatformDispatcher.instance.locale);
  } on FlutterError {
    return lookupAppLocalizations(const Locale('en'));
  }
}
