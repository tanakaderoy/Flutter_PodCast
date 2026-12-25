/// Apple's top-level podcast genres, for per-category charts. Ordered by how
/// they are offered to the listener; names are localized by the app.
enum ChartGenre {
  news(1489),
  comedy(1303),
  trueCrime(1488),
  society(1324),
  business(1321),
  technology(1318),
  sports(1545),
  health(1512),
  history(1487),
  science(1533),
  education(1304),
  arts(1301),
  tv(1309),
  music(1310),
  fiction(1483),
  leisure(1502),
  kids(1305),
  religion(1314),
  government(1511);

  const ChartGenre(this.id);

  /// The iTunes genre id.
  final int id;
}
