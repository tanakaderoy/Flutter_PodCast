import 'package:pod_cast_app/l10n/gen/app_localizations.dart';

/// `850 KB` / `12.4 MB` / `1.2 GB`, localized (decimal units).
String formatBytes(AppLocalizations l10n, int bytes) {
  final b = bytes < 0 ? 0 : bytes;
  String one(double v) =>
      v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  if (b >= 1000 * 1000 * 1000) return l10n.fileSizeGb(one(b / 1e9));
  if (b >= 1000 * 1000) return l10n.fileSizeMb(one(b / 1e6));
  return l10n.fileSizeKb((b / 1000).round().toString());
}
