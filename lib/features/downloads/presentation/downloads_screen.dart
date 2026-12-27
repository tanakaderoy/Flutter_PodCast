import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/format_bytes.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_messages.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_button.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';

/// Downloaded and in-flight episodes, storage used, and the Wi-Fi switch.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(downloadEntriesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.downloadsTitle)),
      body: AsyncValueView<List<DownloadEntry>>(
        value: entries,
        onRetry: () => ref.invalidate(downloadEntriesProvider),
        data: (list) => ListView(
          padding: const EdgeInsets.only(bottom: Space.xl),
          children: [
            const _WifiSwitch(),
            if (list.isEmpty)
              SizedBox(
                height: 360,
                child: EmptyState(
                  icon: Icons.download_for_offline_rounded,
                  title: context.l10n.downloadsEmptyTitle,
                  message: context.l10n.downloadsEmptyMessage,
                ),
              )
            else ...[
              const _UsageHeader(),
              for (final e in list) _DownloadTile(entry: e),
            ],
          ],
        ),
      ),
    );
  }
}

class _WifiSwitch extends ConsumerWidget {
  const _WifiSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) => HapticSwitchListTile(
    value: ref.watch(downloadWifiOnlyProvider),
    onChanged: (v) =>
        unawaited(ref.read(downloadWifiOnlyProvider.notifier).set(v)),
    title: Text(context.l10n.downloadsWifiOnly),
    subtitle: Text(context.l10n.downloadsWifiOnlyHint),
  );
}

class _UsageHeader extends ConsumerWidget {
  const _UsageHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(downloadUsageProvider).value;
    if (usage == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.md,
        Space.lg,
        Space.sm,
      ),
      child: Semantics(
        header: true,
        child: Text(
          l10n.downloadsUsage(usage.count, formatBytes(l10n, usage.bytes)),
          style: context.text.titleSmall?.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _DownloadTile extends ConsumerWidget {
  const _DownloadTile({required this.entry});

  final DownloadEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // Live row state, so progress updates without re-querying the join.
    final info =
        ref.watch(downloadInfoProvider(entry.episode.id)) ?? entry.info;
    final percent = info.fraction == null
        ? null
        : (info.fraction! * 100).round();
    final wifiOnly = ref.watch(downloadWifiOnlyProvider);
    final (String status, bool isError) = switch (info.status) {
      DownloadStatus.complete => (formatBytes(l10n, info.bytesDone), false),
      DownloadStatus.running when percent != null => (
        l10n.downloadPercent(percent),
        false,
      ),
      DownloadStatus.paused => (l10n.downloadPaused, false),
      DownloadStatus.failed => (downloadErrorMessage(l10n, info.error), true),
      _ => (wifiOnly ? l10n.downloadQueuedWifi : l10n.downloadQueued, false),
    };
    final colors = context.colors;
    final canPlay = info.isComplete;
    return Semantics(
      container: true,
      child: InkWell(
        onTap: canPlay
            ? () => unawaited(
                togglePlayback(
                  context,
                  ref,
                  entry.episode.id,
                  openPlayer: true,
                ),
              )
            : null,
        child: Padding(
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
              QueueButton(episodeId: entry.episode.id),
              DownloadButton(episode: entry.episode),
            ],
          ),
        ),
      ),
    );
  }
}
