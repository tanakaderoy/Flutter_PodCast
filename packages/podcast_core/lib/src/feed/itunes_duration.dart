import '../duration_limits.dart';

/// Parses `itunes:duration`: `HH:MM:SS`, `MM:SS`, plain or fractional seconds.
/// Returns `null` for anything else, including values over 100 years.
Duration? parseItunesDuration(String? raw) {
  final s = raw?.trim();
  if (s == null || s.isEmpty) return null;
  final parts = s.split(':');
  if (parts.length > 3) return null;
  var seconds = 0.0;
  for (var i = 0; i < parts.length; i++) {
    final part = parts[i].trim();
    final isLast = i == parts.length - 1;
    final num? value = isLast ? double.tryParse(part) : int.tryParse(part);
    if (value == null || value < 0 || value.isNaN || value.isInfinite) {
      return null;
    }
    seconds = seconds * 60 + value;
  }
  if (seconds > maxMediaSeconds) return null;
  return Duration(milliseconds: (seconds * 1000).round());
}
