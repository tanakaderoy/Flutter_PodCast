import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_messages.dart';
import 'package:pod_cast_app/features/downloads/presentation/user_downloads.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('DownloadButton');

/// Asks before deleting a downloaded file, then removes it.
Future<void> confirmDeleteDownload(
  BuildContext context,
  WidgetRef ref,
  String episodeId,
) async {
  final l10n = context.l10n;
  final manager = ref.read(downloadManagerProvider);
  final ok = await showDialog<bool>(
    context: context,
    anchorPoint: foldAnchorPoint,
    builder: (context) => AlertDialog(
      title: Text(l10n.downloadDeleteTitle),
      content: Text(l10n.downloadDeleteMessage),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.downloadDeleteDismiss),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.downloadDeleteConfirm),
        ),
      ],
    ),
  );
  if (ok ?? false) {
    unawaited(AppHaptics.destructive());
    await _run(() => manager.remove(episodeId));
  }
}

Future<void> _run(Future<void> Function() action) async {
  try {
    await action();
  } on Object catch (e, s) {
    _log.warning('Download command failed', e, s);
  }
}

/// Whether the user can see [context]'s widget right now: no haptic for
/// hidden tabs, covered pages or a backgrounded app.
bool _onScreen(BuildContext context) {
  final lifecycle = WidgetsBinding.instance.lifecycleState;
  return (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? true);
}

/// Download control of one episode: download, progress with cancel, resume,
/// retry, and delete once downloaded. [labeled] shows a text button (episode
/// screen) and the failure reason; otherwise a 48dp icon button (rows).
class DownloadButton extends ConsumerWidget {
  const DownloadButton({
    super.key,
    required this.episode,
    this.labeled = false,
    this.onBeforeDownload,
  });

  final Episode episode;
  final bool labeled;
  final Future<void> Function()? onBeforeDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(downloadInfoProvider(episode.id));
    final l10n = context.l10n;
    final colors = context.colors;
    final manager = ref.read(downloadManagerProvider);
    final wifiOnly = ref.watch(downloadWifiOnlyProvider);
    final status = info?.status;
    final fraction = info?.fraction;
    final percent = fraction == null ? null : (fraction * 100).round();

    ref.listen(downloadInfoProvider(episode.id), (previous, next) {
      if (previous?.status != DownloadStatus.complete &&
          (next?.isComplete ?? false) &&
          _onScreen(context) &&
          ref.read(userDownloadsProvider).takeRecent(episode.id)) {
        unawaited(AppHaptics.success());
      }
    });

    void download() {
      unawaited(AppHaptics.tap());
      unawaited(
        _run(() async {
          await onBeforeDownload?.call();
          ref.read(userDownloadsProvider).started(episode.id);
          await manager.download(episode);
        }),
      );
    }

    void cancel() {
      unawaited(AppHaptics.tap());
      unawaited(_run(() => manager.cancel(episode.id)));
    }

    final Widget icon;
    final String label;
    final String tooltip;
    final VoidCallback onPressed;
    String? semanticValue;
    switch (status) {
      case null || DownloadStatus.canceled:
        icon = const Icon(Icons.download_rounded);
        label = l10n.downloadAction;
        tooltip = l10n.downloadEpisodeTooltip;
        onPressed = download;
      case DownloadStatus.queued:
        icon = _Ring(value: null, color: colors.primary);
        label = wifiOnly ? l10n.downloadQueuedWifi : l10n.downloadQueued;
        tooltip = l10n.downloadCancel;
        onPressed = cancel;
      case DownloadStatus.running:
        icon = _Ring(value: fraction, color: colors.primary);
        label = percent == null
            ? l10n.downloadCancel
            : l10n.downloadPercent(percent);
        tooltip = l10n.downloadCancel;
        semanticValue = percent == null
            ? null
            : l10n.downloadProgressLabel(percent);
        onPressed = cancel;
      case DownloadStatus.paused:
        icon = const Icon(Icons.pause_circle_outline_rounded);
        label = l10n.downloadPaused;
        tooltip = l10n.downloadResume;
        onPressed = download;
      case DownloadStatus.failed:
        icon = Icon(Icons.error_outline_rounded, color: colors.error);
        label = l10n.downloadRetry;
        tooltip = l10n.downloadRetry;
        onPressed = download;
      case DownloadStatus.complete:
        icon = Icon(
          Icons.download_done_rounded,
          color: context.podColors.downloaded,
        );
        label = l10n.downloadDownloaded;
        tooltip = l10n.downloadDeleteTooltip;
        onPressed = () =>
            unawaited(confirmDeleteDownload(context, ref, episode.id));
    }

    if (labeled) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: tooltip,
            child: OutlinedButton.icon(
              onPressed: onPressed,
              icon: icon,
              label: Text(label),
            ),
          ),
          if (status == DownloadStatus.failed)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  downloadErrorMessage(l10n, info?.error),
                  style: context.text.bodyMedium?.copyWith(color: colors.error),
                ),
              ),
            ),
        ],
      );
    }
    return Semantics(
      value: semanticValue,
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: icon,
        constraints: const BoxConstraints(
          minWidth: Sizes.minTouch,
          minHeight: Sizes.minTouch,
        ),
      ),
    );
  }
}

/// 24dp progress ring with a stop glyph; indeterminate when [value] is null.
class _Ring extends StatelessWidget {
  const _Ring({required this.value, required this.color});

  final double? value;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 24,
    child: Stack(
      alignment: Alignment.center,
      children: [
        ExcludeSemantics(
          child: CircularProgressIndicator(
            value: value,
            strokeWidth: 2.5,
            backgroundColor: context.podColors.progressTrack,
          ),
        ),
        Icon(Icons.close_rounded, size: 12, color: color),
      ],
    ),
  );
}
