import 'package:pod_cast_app/l10n/gen/app_localizations.dart';

/// `1:02:03` / `2:03` style clock text.
String formatClock(Duration d) {
  final negative = d.isNegative;
  final abs = d.abs();
  final h = abs.inHours;
  final m = abs.inMinutes.remainder(60);
  final s = abs.inSeconds.remainder(60);
  String two(int v) => v.toString().padLeft(2, '0');
  final text = h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  return negative ? '-$text' : text;
}

/// `1 hr 5 min` / `52 min` / `45 sec`, localized.
String formatMinutes(AppLocalizations l10n, Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  if (h > 0) {
    return m > 0 ? l10n.durationHoursMinutes(h, m) : l10n.durationHours(h);
  }
  if (d.inMinutes > 0) return l10n.durationMinutes(d.inMinutes);
  return l10n.durationSeconds(d.inSeconds);
}
