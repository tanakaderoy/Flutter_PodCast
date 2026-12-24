/// Formats a byte count using compact binary units (B, KB, MB, GB).
String formatStorageBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const kb = 1024.0;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes < kb) return '$bytes B';
  if (bytes < mb) {
    final value = bytes / kb;
    return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} KB';
  }
  if (bytes < gb) {
    final value = bytes / mb;
    return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} MB';
  }
  final value = bytes / gb;
  return '${value.toStringAsFixed(value >= 10 ? 1 : 2)} GB';
}

/// Formats a playback speed multiplier without trailing noise (e.g. `1.0`, `1.25`).
String formatPlaybackSpeed(double speed) {
  final tenths = (speed * 10).round();
  if ((speed * 10 - tenths).abs() < 0.001) {
    return speed.toStringAsFixed(1);
  }
  return speed.toStringAsFixed(2);
}
