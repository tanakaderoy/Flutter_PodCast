import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/sync/domain/sync_merge.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';

ProgressRecord progress(int positionMs, int at, {bool played = false}) =>
    ProgressRecord(
      episodeId: 'e',
      feedUrl: 'f',
      positionMs: positionMs,
      played: played,
      updatedAt: at,
    );

void main() {
  group('resolve', () {
    MergeOutcome resolve(SyncRecord local, SyncRecord remote, {bool? first}) =>
        SyncMerge.resolve(
          local: local,
          remote: remote,
          firstMeeting: first ?? false,
        );

    test('the newest version wins', () {
      expect(
        resolve(progress(60000, 2), progress(90000, 1)),
        MergeOutcome.keepLocal,
      );
      expect(
        resolve(progress(60000, 1), progress(90000, 2)),
        MergeOutcome.takeRemote,
      );
    });

    test('the cloud wins a tie', () {
      expect(
        resolve(progress(60000, 1), progress(90000, 1)),
        MergeOutcome.takeRemote,
      );
    });

    test('a blank record never replaces progress at the first merge', () {
      expect(
        resolve(progress(1000, 9), progress(90000, 1), first: true),
        MergeOutcome.takeRemote,
      );
      expect(
        resolve(progress(90000, 1), progress(1000, 9), first: true),
        MergeOutcome.keepLocalAsNewest,
      );
      expect(
        resolve(progress(0, 9), progress(0, 1, played: true), first: true),
        MergeOutcome.takeRemote,
      );
    });

    SubscriptionRecord show(int at, {required bool subscribed}) =>
        SubscriptionRecord(
          feedUrl: 'f',
          title: 'Show',
          subscribed: subscribed,
          updatedAt: at,
        );

    test('a followed show beats an unfollow from before the first merge', () {
      final unfollowed = show(9, subscribed: false);
      final followed = show(1, subscribed: true);
      expect(
        resolve(unfollowed, followed, first: true),
        MergeOutcome.takeRemote,
      );
      expect(resolve(unfollowed, followed), MergeOutcome.keepLocal);
    });

    test('an unfollow already in the cloud beats an older follow', () {
      expect(
        resolve(
          show(1, subscribed: true),
          show(9, subscribed: false),
          first: true,
        ),
        MergeOutcome.takeRemote,
      );
    });

    test('later, marking unplayed does replace progress', () {
      expect(
        resolve(progress(0, 9), progress(0, 1, played: true)),
        MergeOutcome.keepLocal,
      );
    });
  });

  test('a change is stamped later than what was seen', () {
    expect(SyncMerge.stamp(now: 10, seen: 5), 10);
    expect(SyncMerge.stamp(now: 10, seen: 50), 51);
  });

  group('push delay', () {
    final now = DateTime(2026, 1, 1, 12);
    Duration delay(SyncKind kind, {required bool playing, DateTime? last}) =>
        PushPolicy.delay(
          kind: kind,
          playing: playing,
          lastPush: last,
          now: now,
        );

    test('positions wait 30 s after the last upload while playing', () {
      final last = now.subtract(const Duration(seconds: 10));
      expect(
        delay(SyncKind.progress, playing: true, last: last),
        const Duration(seconds: 20),
      );
      expect(
        delay(SyncKind.progress, playing: false, last: last),
        PushPolicy.settle,
      );
      expect(
        delay(SyncKind.subscription, playing: true, last: last),
        PushPolicy.settle,
      );
    });

    test('a clock set back holds uploads for one interval at most', () {
      expect(
        delay(
          SyncKind.progress,
          playing: true,
          last: now.add(const Duration(days: 1)),
        ),
        PushPolicy.progressInterval,
      );
    });
  });

  test('retries slow down to once a minute', () {
    expect(
      [for (var i = 1; i <= 5; i++) PushPolicy.retryDelay(i).inSeconds],
      [10, 20, 40, 60, 60],
    );
  });

  test('unusable cloud documents are ignored', () {
    expect(SyncRecord.fromJson(SyncKind.progress, const {}), isNull);
    expect(
      SyncRecord.fromJson(SyncKind.subscription, const {
        'feedUrl': 'javascript:alert(1)',
        'subscribed': true,
        'updatedAt': 1,
      }),
      isNull,
    );
  });

  test('document ids are short and have no slashes', () {
    final id = SyncRecord.docId('https://a.test/${'x' * 5000}|guid/1');
    expect(id, matches(RegExp(r'^[0-9a-f]{64}$')));
  });
}
