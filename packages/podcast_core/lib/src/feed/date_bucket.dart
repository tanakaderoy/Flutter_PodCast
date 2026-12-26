/// Relative recency bucket for grouping episodes under date headers.
enum DateBucket {
  /// Published today (in local time) or later.
  today,

  /// Published within the last 6 calendar days before today.
  thisWeek,

  /// Published 7 or more days ago, or undated.
  earlier,
}

/// Groups [publishedAt] relative to [now] using local calendar dates.
///
/// Undated episodes (`publishedAt == null`) fall into [DateBucket.earlier].
/// Dates in the future relative to [now] (for instance from clock skew or
/// timezone differences) land in [DateBucket.today].
DateBucket dateBucketFor(DateTime? publishedAt, {required DateTime now}) {
  if (publishedAt == null) return DateBucket.earlier;
  final localNow = now.toLocal();
  final localDate = publishedAt.toLocal();
  // Compare calendar days in UTC so DST transitions never shorten a day.
  final today = DateTime.utc(localNow.year, localNow.month, localNow.day);
  final day = DateTime.utc(localDate.year, localDate.month, localDate.day);
  final daysAgo = today.difference(day).inDays;
  if (daysAgo <= 0) return DateBucket.today;
  if (daysAgo < 7) return DateBucket.thisWeek;
  return DateBucket.earlier;
}

/// A non-empty [DateBucket] section of items in display order.
typedef DateSection<T> = ({DateBucket bucket, List<T> items});

/// Partitions [items] into non-empty [DateSection]s ordered from
/// [DateBucket.today] to [DateBucket.earlier], preserving each bucket's item
/// order.
List<DateSection<T>> groupByDateBucket<T>(
  Iterable<T> items, {
  required DateTime? Function(T item) dateOf,
  required DateTime now,
}) {
  final buckets = <DateBucket, List<T>>{};
  for (final item in items) {
    final bucket = dateBucketFor(dateOf(item), now: now);
    (buckets[bucket] ??= []).add(item);
  }
  return [
    for (final bucket in DateBucket.values)
      if (buckets[bucket] case final group? when group.isNotEmpty)
        (bucket: bucket, items: group),
  ];
}
