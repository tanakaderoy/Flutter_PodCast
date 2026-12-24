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

/// `1 hr 5 min` / `52 min` / `45 sec`, localized. Negative values clamp to 0.
String formatMinutes(AppLocalizations l10n, Duration d) {
  final safe = d.isNegative ? Duration.zero : d;
  final h = safe.inHours;
  final m = safe.inMinutes.remainder(60);
  if (h > 0) {
    return m > 0 ? l10n.durationHoursMinutes(h, m) : l10n.durationHours(h);
  }
  if (safe.inMinutes > 0) return l10n.durationMinutes(safe.inMinutes);
  return l10n.durationSeconds(safe.inSeconds);
}

/// Spoken duration preserving seconds (e.g. `2 min 30 sec`, `1 hr 2 min 5 sec`).
/// Negative values clamp to 0.
String formatSpokenDuration(AppLocalizations l10n, Duration d) {
  final safe = d.isNegative ? Duration.zero : d;
  final h = safe.inHours;
  final m = safe.inMinutes.remainder(60);
  final s = safe.inSeconds.remainder(60);
  if (h > 0) {
    if (s > 0) return l10n.durationHoursMinutesSeconds(h, m, s);
    return m > 0 ? l10n.durationHoursMinutes(h, m) : l10n.durationHours(h);
  }
  if (m > 0) {
    return s > 0 ? l10n.durationMinutesSeconds(m, s) : l10n.durationMinutes(m);
  }
  return l10n.durationSeconds(s);
}
