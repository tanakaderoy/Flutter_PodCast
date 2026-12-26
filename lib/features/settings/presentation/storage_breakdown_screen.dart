import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/utils/format_bytes.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// Storage used by downloaded episodes broken down by podcast (#13).
class StorageBreakdownScreen extends ConsumerStatefulWidget {
  const StorageBreakdownScreen({super.key});

  @override
  ConsumerState<StorageBreakdownScreen> createState() =>
      _StorageBreakdownScreenState();
}

class _StorageBreakdownScreenState
    extends ConsumerState<StorageBreakdownScreen> {
  bool _busy = false;

  Future<void> _confirmDeleteShow(PodcastStorageUsage item) async {
    if (_busy) return;
    final l10n = context.l10n;
    final title = item.title.isEmpty
        ? l10n.storageBreakdownUnknownShow
        : item.title;
    final manager = ref.read(downloadManagerProvider);
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);

    final confirmed = await showDialog<bool>(
      context: context,
      anchorPoint: foldAnchorPoint,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(l10n.storageDeletePodcastConfirmTitle(title)),
        content: Text(
          l10n.storageDeletePodcastConfirmMessage(item.episodeCount),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.settingsCancelAction),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: dialogContext.colors.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.settingsDeleteAction),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    if (mounted) setState(() => _busy = true);
    try {
      await manager.removeForPodcast(item.feedUrl);
      showAppSnackBar(
        messenger,
        l10n.settingsDownloadsDeletedSnack(item.episodeCount),
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    } on Object {
      showAppSnackBar(
        messenger,
        l10n.settingsDeleteFailedSnack,
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final breakdownAsync = ref.watch(storageByPodcastProvider);
    final usage = ref.watch(downloadUsageProvider).value;
    final compact = MediaQuery.sizeOf(context).width < Breakpoints.medium;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.storageBreakdownTitle)),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Sizes.maxContentWidth),
            child: AsyncValueView<List<PodcastStorageUsage>>(
              value: breakdownAsync,
              onRetry: () => ref.invalidate(storageByPodcastProvider),
              data: (items) {
                if (items.isEmpty) {
                  return EmptyState(
                    icon: Icons.storage_rounded,
                    title: l10n.downloadsEmptyTitle,
                    message: l10n.storageBreakdownEmptyMessage,
                  );
                }
                final totalBytes = items.fold<int>(0, (a, i) => a + i.bytes);
                final totalCount = items.fold<int>(
                  0,
                  (a, i) => a + i.episodeCount,
                );
                final playedCount = usage?.playedCount ?? 0;

                return ListView(
                  padding: EdgeInsets.only(
                    top: compact ? Space.md : Space.xl,
                    bottom: Space.xxl,
                  ),
                  children: [
                    _TotalSummaryCard(
                      compact: compact,
                      totalBytes: totalBytes,
                      totalCount: totalCount,
                      playedCount: playedCount,
                    ),
                    SettingsSectionCard(
                      title: l10n.storageBreakdownByShow,
                      compact: compact,
                      children: [
                        for (final item in items)
                          _PodcastStorageTile(
                            item: item,
                            totalBytes: totalBytes,
                            busy: _busy,
                            onDelete: () => unawaited(_confirmDeleteShow(item)),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TotalSummaryCard extends StatelessWidget {
  const _TotalSummaryCard({
    required this.compact,
    required this.totalBytes,
    required this.totalCount,
    required this.playedCount,
  });

  final bool compact;
  final int totalBytes;
  final int totalCount;
  final int playedCount;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return SettingsSectionCard(
      compact: compact,
      children: [
        Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                formatBytes(l10n, totalBytes),
                style: context.text.headlineMedium?.copyWith(
                  color: colors.primary,
                  fontFeatures: tabular,
                ),
              ),
              const SizedBox(height: Space.xs),
              Text(
                l10n.storageBreakdownTotalSubtitle(totalCount),
                style: context.text.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: tabular,
                ),
              ),
              if (playedCount > 0) ...[
                const SizedBox(height: Space.xxs),
                Text(
                  l10n.storageBreakdownPlayedNote(playedCount),
                  style: context.text.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: tabular,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PodcastStorageTile extends StatelessWidget {
  const _PodcastStorageTile({
    required this.item,
    required this.totalBytes,
    required this.busy,
    required this.onDelete,
  });

  final PodcastStorageUsage item;
  final int totalBytes;
  final bool busy;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final displayTitle = item.title.isEmpty
        ? l10n.storageBreakdownUnknownShow
        : item.title;
    final share = totalBytes > 0
        ? (item.bytes / totalBytes).clamp(0.0, 1.0)
        : 0.0;

    return InkWell(
      // Not pushed: the tabs are already under Settings, and a second copy of
      // them on top would clash.
      onTap: () => context.go(Routes.podcast(item.feedUrl)),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.md,
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: ArtworkImage(url: item.artworkUrl, size: Sizes.artRow),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium,
                  ),
                  const SizedBox(height: Space.xxs),
                  Text(
                    l10n.settingsStorageUsedValue(
                      formatBytes(l10n, item.bytes),
                      item.episodeCount,
                    ),
                    style: context.text.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: tabular,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(Radii.xs),
                      child: LinearProgressIndicator(
                        value: share,
                        minHeight: Space.xs,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.xs),
            IconButton(
              tooltip: l10n.storageDeletePodcastTooltip(displayTitle),
              icon: Icon(Icons.delete_outline_rounded, color: colors.error),
              constraints: const BoxConstraints(
                minWidth: Sizes.minTouch,
                minHeight: Sizes.minTouch,
              ),
              onPressed: busy ? null : onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
