/// Formats a playback speed multiplier without trailing noise (e.g. `1.0`, `1.25`).
String formatPlaybackSpeed(double speed) {
  final tenths = (speed * 10).round();
  if ((speed * 10 - tenths).abs() < 0.001) {
    return speed.toStringAsFixed(1);
  }
  return speed.toStringAsFixed(2);
}
