import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 6, 15, 14, 30);

  group('dateBucketFor', () {
    test('classifies same-day timestamps as today', () {
      expect(
        dateBucketFor(DateTime(2026, 6, 15, 0, 0), now: now),
        DateBucket.today,
      );
      expect(
        dateBucketFor(DateTime(2026, 6, 15, 23, 59), now: now),
        DateBucket.today,
      );
    });

    test('classifies future timestamps as today', () {
      expect(
        dateBucketFor(DateTime(2026, 6, 16, 9, 0), now: now),
        DateBucket.today,
      );
    });

    test('classifies 1 to 6 days ago as thisWeek', () {
      for (var days = 1; days <= 6; days++) {
        expect(
          dateBucketFor(DateTime(2026, 6, 15 - days, 23, 59), now: now),
          DateBucket.thisWeek,
          reason: '$days days ago should be thisWeek',
        );
      }
    });

    test('classifies 7 or more days ago as earlier', () {
      expect(
        dateBucketFor(DateTime(2026, 6, 8, 23, 59), now: now),
        DateBucket.earlier,
      );
      expect(
        dateBucketFor(DateTime(2025, 12, 1), now: now),
        DateBucket.earlier,
      );
    });

    test('classifies null dates as earlier', () {
      expect(dateBucketFor(null, now: now), DateBucket.earlier);
    });
  });

  group('groupByDateBucket', () {
    test('groups items into non-empty buckets in display order', () {
      final items = [
        (id: 't1', date: DateTime(2026, 6, 15, 12)),
        (id: 't2', date: DateTime(2026, 6, 15, 8)),
        (id: 'w1', date: DateTime(2026, 6, 14, 20)),
        (id: 'w2', date: DateTime(2026, 6, 9, 1)),
        (id: 'e1', date: DateTime(2026, 6, 8, 12)),
        (id: 'e2', date: null),
      ];

      final sections = groupByDateBucket(
        items,
        dateOf: (i) => i.date,
        now: now,
      );

      expect(sections.map((s) => s.bucket), [
        DateBucket.today,
        DateBucket.thisWeek,
        DateBucket.earlier,
      ]);
      expect(sections[0].items.map((i) => i.id), ['t1', 't2']);
      expect(sections[1].items.map((i) => i.id), ['w1', 'w2']);
      expect(sections[2].items.map((i) => i.id), ['e1', 'e2']);
    });

    test('omits empty buckets', () {
      final items = [
        (id: 't1', date: DateTime(2026, 6, 15, 12)),
        (id: 'e1', date: DateTime(2026, 6, 1, 12)),
      ];

      final sections = groupByDateBucket(
        items,
        dateOf: (i) => i.date,
        now: now,
      );

      expect(sections.map((s) => s.bucket), [
        DateBucket.today,
        DateBucket.earlier,
      ]);
    });

    test('returns empty list for empty input', () {
      final sections = groupByDateBucket<(String, DateTime?)>(
        const [],
        dateOf: (i) => i.$2,
        now: now,
      );
      expect(sections, isEmpty);
    });
  });
}
