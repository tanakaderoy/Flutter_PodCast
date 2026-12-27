import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/open_detail.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/core/utils/format_bytes.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_messages.dart';
import 'package:pod_cast_app/features/inbox/data/feed_refresh_controller.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/library/presentation/opml_actions.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions_sheet.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_actions_sheet.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_button.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_screen.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:pod_cast_app/ui/components/swipe_action_row.dart';

/// Library (DESIGN_SYSTEM 11.9): Shows / Downloads / History tabs, sorting,
/// and pull-to-refresh.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: LibraryTab.values.length,
    vsync: this,
    initialIndex: ref.read(libraryTabProvider).index,
  );
  final _downloadsScroll = ScrollController();
  final _historyScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (_tabs.indexIsChanging) return;
    final tab = LibraryTab.values[_tabs.index];
    ref.read(libraryTabProvider.notifier).select(tab);
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    _downloadsScroll.dispose();
    _historyScroll.dispose();
    super.dispose();
  }

  Future<void> _confirmClearHistory(BuildContext context) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final ok = await showDialog<bool>(
      context: context,
      anchorPoint: foldAnchorPoint,
      builder: (context) => AlertDialog(
        title: Text(l10n.libraryClearHistoryTitle),
        content: Text(l10n.libraryClearHistoryMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.settingsCancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.libraryClearHistory),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final loadedId = ref.read(nowPlayingProvider).value?.episode.id;
    await ref
        .read(libraryRepositoryProvider)
        .clearHistory(exceptEpisodeId: loadedId);
    showAppSnackBar(
      messenger,
      l10n.libraryHistoryCleared,
      accessible: accessible,
      bottomOffset: bottomOffset,
    );
  }

  String _sortLabel(AppLocalizations l10n, LibrarySort sort) => switch (sort) {
    LibrarySort.recentlyUpdated => l10n.librarySortRecentlyUpdated,
    LibrarySort.titleAZ => l10n.librarySortTitleAZ,
    LibrarySort.recentlyPlayed => l10n.librarySortRecentlyPlayed,
  };

  @override
  Widget build(BuildContext context) {
    ref.listen(libraryTabProvider, (_, next) {
      if (_tabs.index != next.index) _tabs.animateTo(next.index);
    });
    ref.listen(tabReselectProvider, (_, next) {
      if (next.$1 != 3) return;
      final sc = switch (ref.read(libraryTabProvider)) {
        LibraryTab.shows => null, // TopLevelScaffold animates its controller.
        LibraryTab.downloads => _downloadsScroll,
        LibraryTab.history => _historyScroll,
      };
      if (sc != null && sc.hasClients) {
        sc.animateTo(
          0,
          duration: context.motion(Durations.medium4),
          curve: Easing.emphasizedDecelerate,
        );
      }
    });

    final l10n = context.l10n;
    final activeTab = ref.watch(libraryTabProvider);
    final sort = ref.watch(librarySortProvider);
    final history = ref.watch(libraryHistoryProvider).value ?? const [];

    return TopLevelScaffold(
      branch: 3,
      title: l10n.libraryTitle,
      actions: [
        if (activeTab == LibraryTab.shows)
          PopupMenuButton<LibrarySort>(
            tooltip: l10n.librarySortTooltip,
            icon: const Icon(Icons.swap_vert_rounded),
            initialValue: sort,
            onSelected: (s) =>
                unawaited(ref.read(librarySortProvider.notifier).set(s)),
            itemBuilder: (context) => [
              for (final option in LibrarySort.values)
                CheckedPopupMenuItem<LibrarySort>(
                  value: option,
                  checked: option == sort,
                  child: Text(_sortLabel(l10n, option)),
                ),
            ],
          ),
        if (activeTab == LibraryTab.history && history.isNotEmpty)
          IconButton(
            tooltip: l10n.libraryClearHistory,
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () => unawaited(_confirmClearHistory(context)),
          ),
        IconButton(
          tooltip: l10n.queueTitle,
          icon: const Icon(Icons.queue_music_rounded),
          constraints: const BoxConstraints(
            minWidth: Sizes.minTouch,
            minHeight: Sizes.minTouch,
          ),
          onPressed: () => openQueue(context),
        ),
        IconButton(
          tooltip: l10n.downloadsTitle,
          icon: const Icon(Icons.download_for_offline_outlined),
          constraints: const BoxConstraints(
            minWidth: Sizes.minTouch,
            minHeight: Sizes.minTouch,
          ),
          onPressed: () => context.push(Routes.downloads),
        ),
      ],
      body: (context, showsController) => Column(
        children: [
          TabBar.secondary(
            controller: _tabs,
            tabs: [
              Tab(text: l10n.libraryTabShows),
              Tab(text: l10n.libraryTabDownloads),
              Tab(text: l10n.libraryTabHistory),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _ShowsTab(controller: showsController),
                _DownloadsTab(controller: _downloadsScroll),
                _HistoryTab(controller: _historyScroll),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ShowsTab extends ConsumerWidget {
  const _ShowsTab({required this.controller});

  final ScrollController controller;

  Future<void> _pull(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final l10n = context.l10n;
    final summary = await ref.read(feedRefreshProvider.notifier).refresh();
    if (summary.newEpisodes.isEmpty) return;
    showAppSnackBar(
      messenger,
      l10n.inboxNewEpisodesCount(summary.newEpisodes.length),
      accessible: accessible,
      bottomOffset: bottomOffset,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shows = ref.watch(libraryShowsProvider);
    final unplayed = ref.watch(unplayedCountsProvider).value ?? const {};
    return HapticRefreshIndicator(
      onRefresh: () => _pull(context, ref),
      child: AsyncValueView(
        value: shows,
        onRetry: () => ref.invalidate(libraryShowsProvider),
        data: (podcasts) {
          if (podcasts.isEmpty) {
            return CustomScrollView(
              controller: controller,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.library_music_rounded,
                    title: context.l10n.libraryEmptyTitle,
                    message: context.l10n.libraryEmptyMessage,
                    actionLabel: context.l10n.libraryEmptyAction,
                    onAction: () => context.go(Routes.home),
                    secondaryActionLabel: context.l10n.libraryImportOpml,
                    onSecondaryAction: () =>
                        unawaited(importOpmlWithUi(context, ref)),
                  ),
                ),
              ],
            );
          }
          return LayoutBuilder(
            builder: (context, c) => GridView.builder(
              controller: controller,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(Space.lg),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: Sizes.artCardMedium + Space.lg,
                mainAxisSpacing: Space.lg,
                crossAxisSpacing: Space.lg,
                mainAxisExtent: PodcastCard.gridMainAxisExtent(
                  context: context,
                  maxWidth: c.maxWidth,
                  horizontalPadding: Space.lg,
                  crossAxisSpacing: Space.lg,
                  maxCrossAxisExtent: Sizes.artCardMedium + Space.lg,
                ),
              ),
              itemCount: podcasts.length,
              itemBuilder: (context, i) {
                final p = podcasts[i];
                final heroTag = p.itunesId != null
                    ? 'art-${p.itunesId}'
                    : 'art-${p.feedUrl}';
                return LayoutBuilder(
                  builder: (context, tileConstraints) => PodcastCard(
                    width: tileConstraints.maxWidth,
                    title: p.title,
                    author: p.author,
                    artworkUrl: p.artworkUrl,
                    subscribed: true,
                    unplayedCount: unplayed[p.feedUrl] ?? 0,
                    heroTag: heroTag,
                    onTap: () => openDetail(
                      context,
                      Routes.podcast(
                        p.feedUrl,
                        itunesId: p.itunesId,
                        base: Routes.branchOf(context),
                        heroTag: heroTag,
                      ),
                    ),
                    onLongPress: () => unawaited(
                      showPodcastActionsSheet(context, ref, podcast: p),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _DownloadsTab extends ConsumerWidget {
  const _DownloadsTab({required this.controller});

  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(downloadEntriesProvider);
    final usage = ref.watch(downloadUsageProvider).value;
    final l10n = context.l10n;
    return AsyncValueView<List<DownloadEntry>>(
      value: entries,
      onRetry: () => ref.invalidate(downloadEntriesProvider),
      data: (list) {
        if (list.isEmpty) {
          return EmptyState(
            icon: Icons.download_for_offline_rounded,
            title: l10n.downloadsEmptyTitle,
            message: l10n.downloadsEmptyMessage,
          );
        }
        final active = [
          for (final e in list)
            if (e.info.status != DownloadStatus.complete) e,
        ];
        final completed = [
          for (final e in list)
            if (e.info.status == DownloadStatus.complete) e,
        ];
        return ListView(
          controller: controller,
          padding: const EdgeInsets.only(bottom: Space.xxl),
          children: [
            if (usage != null) _StorageSummary(usage: usage),
            for (final e in active) _ActiveDownloadRow(entry: e),
            for (final e in completed) _CompletedDownloadRow(entry: e),
          ],
        );
      },
    );
  }
}

class _StorageSummary extends StatelessWidget {
  const _StorageSummary({required this.usage});

  final DownloadUsage usage;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.md,
        Space.sm,
        Space.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                l10n.downloadsUsage(
                  usage.count,
                  formatBytes(l10n, usage.bytes),
                ),
                style: context.text.titleSmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: () => context.push(Routes.downloads),
            child: Text(l10n.libraryDownloadsManage),
          ),
        ],
      ),
    );
  }
}

class _ActiveDownloadRow extends ConsumerWidget {
  const _ActiveDownloadRow({required this.entry});

  final DownloadEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.colors;
    final info =
        ref.watch(downloadInfoProvider(entry.episode.id)) ?? entry.info;
    final percent = info.fraction == null
        ? null
        : (info.fraction! * 100).round();
    final wifiOnly = ref.watch(downloadWifiOnlyProvider);
    final (String status, bool isError) = switch (info.status) {
      DownloadStatus.running when percent != null => (
        l10n.downloadPercent(percent),
        false,
      ),
      DownloadStatus.paused => (l10n.downloadPaused, false),
      DownloadStatus.failed => (downloadErrorMessage(l10n, info.error), true),
      _ => (wifiOnly ? l10n.downloadQueuedWifi : l10n.downloadQueued, false),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.lg,
        vertical: Space.sm,
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: ArtworkImage(
              url: entry.episode.artworkUrl ?? entry.podcast?.artworkUrl,
              size: Sizes.artRow,
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.episode.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleMedium,
                ),
                if (entry.podcast?.title case final t? when t.isNotEmpty)
                  Text(
                    t,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                Text(
                  status,
                  style: context.text.labelMedium?.copyWith(
                    color: isError ? colors.error : colors.onSurfaceVariant,
                  ),
                ),
                if (info.status == DownloadStatus.running)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: ExcludeSemantics(
                      child: LinearProgressIndicator(value: info.fraction),
                    ),
                  ),
              ],
            ),
          ),
          DownloadButton(episode: entry.episode),
        ],
      ),
    );
  }
}

class _CompletedDownloadRow extends ConsumerWidget {
  const _CompletedDownloadRow({required this.entry});

  final DownloadEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.colors;
    final e = entry.episode;
    final playStatus = ref.watch(episodePlayStatusProvider(e.id));
    final deleteAction = SwipeAction(
      icon: Icons.delete_outline_rounded,
      label: l10n.downloadDeleteConfirm,
      color: colors.errorContainer,
      foreground: colors.onErrorContainer,
      onInvoke: () => unawaited(confirmDeleteDownload(context, ref, e.id)),
    );
    return SwipeActionRow(
      end: [deleteAction],
      child: EpisodeRow(
        title: e.title,
        source: entry.podcast?.title,
        publishedAt: e.publishedAt,
        duration: e.duration,
        status: playStatus,
        artworkUrl: e.artworkUrl ?? entry.podcast?.artworkUrl ?? '',
        onTap: () => openDetail(
          context,
          Routes.episode(e.id, base: Routes.branchOf(context)),
        ),
        onPlay: () => togglePlayback(context, ref, e.id),
        onLongPress: () => unawaited(
          showEpisodeActionsSheet(
            context,
            ref,
            episode: e,
            podcast: entry.podcast,
          ),
        ),
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DownloadButton(episode: e),
            QueueButton(episodeId: e.id),
          ],
        ),
      ),
    );
  }
}

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab({required this.controller});

  final ScrollController controller;

  String _dayHeader(BuildContext context, DateTime playedAt, DateTime now) {
    final l10n = context.l10n;
    final local = playedAt.toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return l10n.libraryHistoryToday;
    if (diff == 1) return l10n.libraryHistoryYesterday;
    return context.formatDate(local);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(libraryHistoryProvider);
    final l10n = context.l10n;
    final now = ref.read(clockProvider)();
    return AsyncValueView<List<HistoryEntry>>(
      value: history,
      onRetry: () => ref.invalidate(libraryHistoryProvider),
      data: (list) {
        if (list.isEmpty) {
          return EmptyState(
            icon: Icons.history_rounded,
            title: l10n.libraryHistoryEmptyTitle,
            message: l10n.libraryHistoryEmptyMessage,
          );
        }
        final children = <Widget>[];
        String? lastHeader;
        for (final item in list) {
          final header = _dayHeader(context, item.playedAt, now);
          if (header != lastHeader) {
            lastHeader = header;
            children.add(
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.md,
                  Space.lg,
                  Space.xs,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    header.toUpperCase(),
                    style: context.text.labelMedium?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            );
          }
          final e = item.episode;
          final s = item.entry.state;
          final playStatus = ref.watch(episodePlayStatusProvider(e.id));
          final played = s?.played ?? false;
          children.add(
            EpisodeRow(
              title: e.title,
              source: item.podcastTitle,
              publishedAt: e.publishedAt,
              duration: item.entry.duration,
              position: s?.position,
              status: played && playStatus == EpisodePlayStatus.idle
                  ? EpisodePlayStatus.played
                  : playStatus,
              artworkUrl: item.artworkUrl ?? '',
              onTap: () => openDetail(
                context,
                Routes.episode(e.id, base: Routes.branchOf(context)),
              ),
              onPlay: () => togglePlayback(context, ref, e.id),
              onLongPress: () =>
                  unawaited(showEpisodeActionsSheet(context, ref, episode: e)),
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DownloadButton(episode: e),
                  QueueButton(episodeId: e.id),
                ],
              ),
            ),
          );
        }
        return ListView(
          controller: controller,
          padding: const EdgeInsets.only(bottom: Space.xxl),
          children: children,
        );
      },
    );
  }
}
