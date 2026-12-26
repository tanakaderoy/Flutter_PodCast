import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  const feedA = 'https://feeds.test/a.xml';
  const feedB = 'https://feeds.test/b.xml';

  group('shouldAutoDownload', () {
    test('requires subscription', () {
      expect(
        shouldAutoDownload(
          isSubscribed: false,
          globalDefault: true,
          podcastOverride: true,
          isPlayed: false,
          isAlreadyDownloadedOrActive: false,
          hasValidAudioUrl: true,
        ),
        isFalse,
      );
    });

    test('uses podcast override when set, otherwise global default', () {
      expect(
        shouldAutoDownload(
          isSubscribed: true,
          globalDefault: false,
          podcastOverride: null,
          isPlayed: false,
          isAlreadyDownloadedOrActive: false,
          hasValidAudioUrl: true,
        ),
        isFalse,
      );
      expect(
        shouldAutoDownload(
          isSubscribed: true,
          globalDefault: false,
          podcastOverride: true,
          isPlayed: false,
          isAlreadyDownloadedOrActive: false,
          hasValidAudioUrl: true,
        ),
        isTrue,
      );
      expect(
        shouldAutoDownload(
          isSubscribed: true,
          globalDefault: true,
          podcastOverride: false,
          isPlayed: false,
          isAlreadyDownloadedOrActive: false,
          hasValidAudioUrl: true,
        ),
        isFalse,
      );
      expect(
        shouldAutoDownload(
          isSubscribed: true,
          globalDefault: true,
          podcastOverride: null,
          isPlayed: false,
          isAlreadyDownloadedOrActive: false,
          hasValidAudioUrl: true,
        ),
        isTrue,
      );
    });

    test('skips played, existing downloads, and invalid URLs', () {
      expect(
        shouldAutoDownload(
          isSubscribed: true,
          globalDefault: true,
          isPlayed: true,
          isAlreadyDownloadedOrActive: false,
          hasValidAudioUrl: true,
        ),
        isFalse,
      );
      expect(
        shouldAutoDownload(
          isSubscribed: true,
          globalDefault: true,
          isPlayed: false,
          isAlreadyDownloadedOrActive: true,
          hasValidAudioUrl: true,
        ),
        isFalse,
      );
      expect(
        shouldAutoDownload(
          isSubscribed: true,
          globalDefault: true,
          isPlayed: false,
          isAlreadyDownloadedOrActive: false,
          hasValidAudioUrl: false,
        ),
        isFalse,
      );
    });
  });

  group('selectAutoDownloadEpisodeIds', () {
    test('caps new episodes per podcast by keep-latest newest first', () {
      final selected = selectAutoDownloadEpisodeIds(
        globalAutoDownloadDefault: false,
        globalKeepLatest: const KeepLatestSetting.count(5),
        podcastConfigs: const {
          feedA: PodcastAutoDownloadConfig(
            autoDownloadOverride: true,
            keepLatestOverride: KeepLatestSetting.count(2),
          ),
          feedB: PodcastAutoDownloadConfig(autoDownloadOverride: false),
        },
        candidates: [
          AutoDownloadCandidate(
            episodeId: 'a1',
            feedUrl: feedA,
            publishedAt: DateTime.utc(2026, 1, 1),
          ),
          AutoDownloadCandidate(
            episodeId: 'a3',
            feedUrl: feedA,
            publishedAt: DateTime.utc(2026, 1, 3),
          ),
          const AutoDownloadCandidate(episodeId: 'a-undated', feedUrl: feedA),
          AutoDownloadCandidate(
            episodeId: 'a2',
            feedUrl: feedA,
            publishedAt: DateTime.utc(2026, 1, 2),
          ),
          AutoDownloadCandidate(
            episodeId: 'b1',
            feedUrl: feedB,
            publishedAt: DateTime.utc(2026, 1, 4),
          ),
        ],
      );

      expect(selected, ['a3', 'a2']);
    });

    test('explicit KeepLatestSetting.all overrides finite global limit', () {
      final selected = selectAutoDownloadEpisodeIds(
        globalAutoDownloadDefault: true,
        globalKeepLatest: const KeepLatestSetting.count(1),
        podcastConfigs: const {
          feedA: PodcastAutoDownloadConfig(
            keepLatestOverride: KeepLatestSetting.all(),
          ),
        },
        candidates: [
          AutoDownloadCandidate(
            episodeId: 'a1',
            feedUrl: feedA,
            publishedAt: DateTime.utc(2026, 1, 1),
          ),
          AutoDownloadCandidate(
            episodeId: 'a2',
            feedUrl: feedA,
            publishedAt: DateTime.utc(2026, 1, 2),
          ),
        ],
      );

      expect(selected, ['a2', 'a1']);
    });
  });

  group('selectDownloadsToDelete', () {
    final now = DateTime.utc(2026, 2, 10, 12, 0);

    DownloadedEpisodeSnapshot snap(
      String id, {
      String feedUrl = feedA,
      DateTime? publishedAt,
      DateTime? downloadedAt,
      bool isPlayed = false,
      DateTime? playedAt,
      bool isSubscribed = true,
      bool isAutomatic = true,
      DateTime? noticedAt,
    }) => DownloadedEpisodeSnapshot(
      episodeId: id,
      feedUrl: feedUrl,
      publishedAt: publishedAt,
      downloadedAt: downloadedAt ?? DateTime.utc(2026, 1, 1),
      isPlayed: isPlayed,
      playedAt: playedAt,
      isSubscribed: isSubscribed,
      isAutomatic: isAutomatic,
      playedNoticedAt: noticedAt,
    );

    test('deletes played episodes only after 24h grace period', () {
      final decisions = selectDownloadsToDelete(
        now: now,
        autoDeleteSince: DateTime.utc(2026),
        autoDeletePlayed: true,
        downloads: [
          snap(
            'within-grace',
            isPlayed: true,
            playedAt: now.subtract(
              const Duration(hours: 23, minutes: 59, seconds: 59),
            ),
          ),
          snap(
            'exact-grace',
            isPlayed: true,
            playedAt: now.subtract(const Duration(hours: 24)),
          ),
          snap(
            'past-grace',
            isPlayed: true,
            playedAt: now.subtract(const Duration(hours: 30)),
          ),
          snap('played-no-date', isPlayed: true, playedAt: null),
          snap(
            'future-played',
            isPlayed: true,
            playedAt: now.add(const Duration(minutes: 5)),
          ),
          snap('unplayed'),
        ],
      );

      expect(decisions, const [
        CleanupDecision(
          episodeId: 'exact-grace',
          reason: CleanupReason.playedGraceExpired,
        ),
        CleanupDecision(
          episodeId: 'past-grace',
          reason: CleanupReason.playedGraceExpired,
        ),
      ]);
    });

    test('does not delete played episodes when autoDeletePlayed is off', () {
      final decisions = selectDownloadsToDelete(
        now: now,
        autoDeleteSince: DateTime.utc(2026),
        autoDeletePlayed: false,
        downloads: [
          snap(
            'old-played',
            isPlayed: true,
            playedAt: now.subtract(const Duration(days: 7)),
          ),
        ],
      );

      expect(decisions, isEmpty);
    });

    test('keeps latest N downloaded episodes per podcast', () {
      final decisions = selectDownloadsToDelete(
        now: now,
        autoDeleteSince: DateTime.utc(2026),
        autoDeletePlayed: false,
        globalKeepLatest: const KeepLatestSetting.count(10),
        podcastKeepLatestOverrides: const {
          feedA: KeepLatestSetting.count(3),
          feedB: KeepLatestSetting.all(),
        },
        downloads: [
          snap('a1', feedUrl: feedA, publishedAt: DateTime.utc(2026, 2, 1)),
          snap('a2', feedUrl: feedA, publishedAt: DateTime.utc(2026, 2, 2)),
          snap('a3', feedUrl: feedA, publishedAt: DateTime.utc(2026, 2, 3)),
          snap('a4', feedUrl: feedA, publishedAt: DateTime.utc(2026, 2, 4)),
          snap('a-undated', feedUrl: feedA),
          snap('b1', feedUrl: feedB, publishedAt: DateTime.utc(2026, 2, 1)),
          snap('b2', feedUrl: feedB, publishedAt: DateTime.utc(2026, 2, 2)),
          snap('b3', feedUrl: feedB, publishedAt: DateTime.utc(2026, 2, 3)),
        ],
      );

      expect(decisions, const [
        CleanupDecision(
          episodeId: 'a1',
          reason: CleanupReason.exceededKeepLatest,
        ),
        CleanupDecision(
          episodeId: 'a-undated',
          reason: CleanupReason.exceededKeepLatest,
        ),
      ]);
    });

    test('expired played episode does not steal a keep-latest slot', () {
      final decisions = selectDownloadsToDelete(
        now: now,
        autoDeleteSince: DateTime.utc(2026),
        autoDeletePlayed: true,
        globalKeepLatest: const KeepLatestSetting.count(3),
        downloads: [
          snap(
            'e4-played',
            publishedAt: DateTime.utc(2026, 2, 4),
            isPlayed: true,
            playedAt: now.subtract(const Duration(hours: 25)),
          ),
          snap('e3', publishedAt: DateTime.utc(2026, 2, 3)),
          snap('e2', publishedAt: DateTime.utc(2026, 2, 2)),
          snap('e1', publishedAt: DateTime.utc(2026, 2, 1)),
        ],
      );

      expect(decisions, const [
        CleanupDecision(
          episodeId: 'e4-played',
          reason: CleanupReason.playedGraceExpired,
        ),
      ]);
    });

    test('never deletes episodes in Up Next or currently playing', () {
      final decisions = selectDownloadsToDelete(
        now: now,
        autoDeleteSince: DateTime.utc(2026),
        autoDeletePlayed: true,
        globalKeepLatest: const KeepLatestSetting.count(1),
        queuedEpisodeIds: {'queued-played', 'queued-old'},
        currentlyPlayingEpisodeId: 'playing-played',
        downloads: [
          snap('newest', publishedAt: DateTime.utc(2026, 2, 5)),
          snap(
            'queued-played',
            publishedAt: DateTime.utc(2026, 2, 4),
            isPlayed: true,
            playedAt: now.subtract(const Duration(days: 5)),
          ),
          snap(
            'playing-played',
            publishedAt: DateTime.utc(2026, 2, 3),
            isPlayed: true,
            playedAt: now.subtract(const Duration(days: 5)),
          ),
          snap('queued-old', publishedAt: DateTime.utc(2026, 2, 2)),
          snap('unprotected-old', publishedAt: DateTime.utc(2026, 2, 1)),
        ],
      );

      expect(decisions, const [
        CleanupDecision(
          episodeId: 'unprotected-old',
          reason: CleanupReason.exceededKeepLatest,
        ),
      ]);
    });

    test('unsubscribed shows without explicit override are not trimmed by global keep-latest', () {
      final decisions = selectDownloadsToDelete(
        now: now,
        autoDeleteSince: DateTime.utc(2026),
        autoDeletePlayed: false,
        globalKeepLatest: const KeepLatestSetting.count(1),
        downloads: [
          snap(
            'u1',
            publishedAt: DateTime.utc(2026, 2, 1),
            isSubscribed: false,
          ),
          snap(
            'u2',
            publishedAt: DateTime.utc(2026, 2, 2),
            isSubscribed: false,
          ),
        ],
      );

      expect(decisions, isEmpty);
    });

    List<String> deleted(
      List<DownloadedEpisodeSnapshot> downloads, {
      DateTime? since,
    }) => [
      for (final d in selectDownloadsToDelete(
        now: now,
        autoDeletePlayed: true,
        autoDeleteSince: since ?? DateTime.utc(2026),
        globalKeepLatest: const KeepLatestSetting.count(1),
        downloads: downloads,
      ))
        d.episodeId,
    ];

    test('never deletes for a play from before auto-delete arrived', () {
      final played = now.subtract(const Duration(days: 3));
      final download = snap('old', isPlayed: true, playedAt: played);

      expect(
        deleted([download], since: played.add(const Duration(seconds: 1))),
        isEmpty,
      );
      expect(deleted([download], since: played), ['old']);
    });

    test('keeps a download made after the episode was played', () {
      expect(
        deleted([
          snap(
            'again',
            isPlayed: true,
            playedAt: now.subtract(const Duration(days: 3)),
            downloadedAt: now.subtract(const Duration(days: 2)),
          ),
        ]),
        isEmpty,
      );
    });

    test('the grace period of a synced play starts when it arrived', () {
      DownloadedEpisodeSnapshot synced(Duration ago) => snap(
        'synced',
        isPlayed: true,
        playedAt: now.subtract(const Duration(days: 3)),
        noticedAt: now.subtract(ago),
      );

      expect(deleted([synced(const Duration(hours: 1))]), isEmpty);
      expect(deleted([synced(const Duration(hours: 24))]), ['synced']);
    });

    test('keep latest neither counts nor deletes manual downloads', () {
      expect(
        deleted([
          snap(
            'manual-new',
            publishedAt: DateTime.utc(2026, 2, 9),
            isAutomatic: false,
          ),
          snap('auto-new', publishedAt: DateTime.utc(2026, 2, 8)),
          snap('auto-old', publishedAt: DateTime.utc(2026, 2, 7)),
          snap(
            'manual-old',
            publishedAt: DateTime.utc(2026, 2, 1),
            isAutomatic: false,
          ),
        ]),
        ['auto-old'],
      );
    });
  });
}
