import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/discover/presentation/discover_providers.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/inbox/presentation/played_actions.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/share_providers.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('PodcastActionsSheet');

/// Follows or unfollows [podcast], confirming before deleting any downloads
/// when unfollowing.
Future<void> togglePodcastSubscription(
  BuildContext context,
  WidgetRef ref, {
  required Podcast podcast,
  required bool subscribed,
}) async {
  final library = ref.read(libraryControllerProvider);
  final downloads = ref.read(downloadRepositoryProvider);
  final downloadManager = ref.read(downloadManagerProvider);
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final l10n = context.l10n;
  final feedUrl = SafeUrl.canonicalFeedUrl(podcast.feedUrl);

  try {
    if (subscribed) {
      unawaited(AppHaptics.lightImpact());
      final count = await downloads.downloadCountForFeed(feedUrl);
      bool deleteDownloads = false;
      if (count > 0) {
        if (!context.mounted) return;
        final decision = await showDialog<bool>(
          context: context,
          anchorPoint: foldAnchorPoint,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: Text(l10n.unfollowDownloadsTitle),
            content: Text(l10n.unfollowDownloadsMessage(count)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.settingsCancelAction),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.unfollowDownloadsKeep),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.unfollowDownloadsDelete),
              ),
            ],
          ),
        );
        if (decision == null) return;
        deleteDownloads = decision;
      }
      await library.unsubscribe(feedUrl);
      if (deleteDownloads) {
        await downloadManager.removeForPodcast(feedUrl);
      }
    } else {
      unawaited(AppHaptics.mediumImpact());
      await library.subscribe(podcast);
      showAppSnackBar(
        messenger,
        l10n.podcastFollowingSnack(podcast.title),
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    }
  } on Object catch (e) {
    _log.warning('Could not update subscription for $feedUrl', e);
    showAppSnackBar(
      messenger,
      l10n.podcastSubscribeFailed,
      accessible: accessible,
      bottomOffset: bottomOffset,
    );
  }
}

/// Long-press actions sheet for a [PodcastCard] (DESIGN_SYSTEM 8.2, 8.10):
/// Subscribe/Unsubscribe, Share, Mark all played.
Future<void> showPodcastActionsSheet(
  BuildContext context,
  WidgetRef ref, {
  required Podcast podcast,
}) async {
  final feedUrl = SafeUrl.canonicalFeedUrl(podcast.feedUrl);
  final l10n = context.l10n;
  final share = ref.read(shareServiceProvider);
  final playedActions = PlayedActions.of(context, ref);
  final subscribed =
      ref.read(isSubscribedProvider(feedUrl)).value ??
      (await ref.read(libraryRepositoryProvider).subscriptions()).any(
        (p) => p.feedUrl == feedUrl,
      );
  if (!context.mounted) return;

  final action = await showModalBottomSheet<_PodcastAction>(
    context: context,
    anchorPoint: foldAnchorPoint,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                0,
                Space.lg,
                Space.md,
              ),
              child: Row(
                children: [
                  ArtworkImage(url: podcast.artworkUrl, size: Sizes.artRow),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          podcast.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleMedium,
                        ),
                        if (podcast.author.isNotEmpty)
                          Text(
                            podcast.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                subscribed ? Icons.check_rounded : Icons.add_rounded,
              ),
              title: Text(
                subscribed
                    ? l10n.podcastUnfollowButton
                    : l10n.podcastFollowButton,
              ),
              onTap: () => Navigator.of(context).pop(_PodcastAction.subscribe),
            ),
            ListTile(
              leading: const Icon(Icons.share_rounded),
              title: Text(l10n.shareTooltip),
              onTap: () => Navigator.of(context).pop(_PodcastAction.share),
            ),
            ListTile(
              leading: const Icon(Icons.done_all_rounded),
              title: Text(l10n.podcastMarkAllPlayed),
              onTap: () =>
                  Navigator.of(context).pop(_PodcastAction.markAllPlayed),
            ),
            const SizedBox(height: Space.sm),
          ],
        ),
      ),
    ),
  );

  if (!context.mounted) return;
  switch (action) {
    case null:
      return;
    case _PodcastAction.subscribe:
      await togglePodcastSubscription(
        context,
        ref,
        podcast: podcast,
        subscribed: subscribed,
      );
    case _PodcastAction.share:
      final url = podcast.websiteUrl ?? podcast.feedUrl;
      await share.share('${podcast.title}\n$url', subject: podcast.title);
    case _PodcastAction.markAllPlayed:
      await playedActions.markAllPlayed(feedUrl);
  }
}

/// Resolves a chart entry to its feed URL, then opens [showPodcastActionsSheet].
Future<void> showChartPodcastActionsSheet(
  BuildContext context,
  WidgetRef ref,
  ChartEntry entry,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final l10n = context.l10n;
  final result = await resolveItunesId(
    ref.read(itunesApiProvider),
    entry.itunesId,
  );
  if (!context.mounted) return;
  switch (result) {
    case Ok(:final value):
      final feed = value.feedUrl;
      if (feed == null) return;
      await showPodcastActionsSheet(
        context,
        ref,
        podcast: Podcast(
          feedUrl: SafeUrl.canonicalFeedUrl(feed),
          itunesId: value.itunesId,
          title: value.title,
          author: value.author,
          artworkUrl: value.artworkUrl,
        ),
      );
    case Err(:final failure):
      showAppSnackBar(
        messenger,
        failureMessage(l10n, failure),
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
  }
}

enum _PodcastAction { subscribe, share, markAllPlayed }
