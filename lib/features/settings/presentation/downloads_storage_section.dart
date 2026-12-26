import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/utils/format_bytes.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';

/// Wi-Fi download preference, storage usage, and destructive cleanup actions.
///
/// Ticket #13 adds auto-download rules here.
class DownloadsStorageSection extends ConsumerStatefulWidget {
  const DownloadsStorageSection({super.key, this.compact = true});

  final bool compact;

  @override
  ConsumerState<DownloadsStorageSection> createState() =>
      _DownloadsStorageSectionState();
}

class _DownloadsStorageSectionState
    extends ConsumerState<DownloadsStorageSection> {
  bool _busy = false;

  Future<void> _confirmAndDelete({required bool playedOnly}) async {
    final l10n = context.l10n;
    final usage = ref.read(downloadUsageProvider).value;
    final count = playedOnly ? (usage?.playedCount ?? 0) : (usage?.count ?? 0);
    if (count == 0 || _busy) return;

    final manager = ref.read(downloadManagerProvider);
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);

    final confirmed = await showDialog<bool>(
      context: context,
      anchorPoint: foldAnchorPoint,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          playedOnly
              ? l10n.settingsDeletePlayedConfirmTitle
              : l10n.settingsDeleteAllConfirmTitle,
        ),
        content: Text(
          playedOnly
              ? l10n.settingsDeletePlayedConfirmMessage(count)
              : l10n.settingsDeleteAllConfirmMessage(count),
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

    // A resize across 600dp while the dialog is open replaces this section;
    // the confirmed delete still runs, using what was read above.
    if (mounted) setState(() => _busy = true);
    try {
      final result = playedOnly
          ? await manager.removePlayed()
          : await manager.removeAll();
      showAppSnackBar(
        messenger,
        result.failed > 0
            ? l10n.settingsDeleteIncompleteSnack(result.failed)
            : l10n.settingsDownloadsDeletedSnack(result.removed),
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
    final wifiOnly = ref.watch(downloadWifiOnlyProvider);
    final usageAsync = ref.watch(downloadUsageProvider);
    final usage = usageAsync.value ?? const DownloadUsage();
    final canDeletePlayed = !_busy && usage.playedCount > 0;
    final canDeleteAll = !_busy && usage.count > 0;

    return SettingsSectionCard(
      title: l10n.settingsSectionDownloads,
      compact: widget.compact,
      children: [
        // #13 adds auto-download configuration above Wi-Fi-only.
        SwitchListTile(
          secondary: const Icon(Icons.wifi_rounded),
          title: Text(l10n.settingsDownloadWifiOnlyTitle),
          subtitle: Text(l10n.settingsDownloadWifiOnlySubtitle),
          value: wifiOnly,
          onChanged: (value) {
            unawaited(AppHaptics.selectionClick());
            unawaited(ref.read(downloadWifiOnlyProvider.notifier).set(value));
          },
        ),
        ListTile(
          leading: const Icon(Icons.storage_rounded),
          title: Text(l10n.settingsStorageUsedTitle),
          subtitle: Text(
            usageAsync.hasValue
                ? l10n.settingsStorageUsedValue(
                    formatBytes(l10n, usage.bytes),
                    usage.count,
                  )
                : l10n.commonLoading,
            style: const TextStyle(fontFeatures: tabular),
          ),
        ),
        ListTile(
          enabled: canDeletePlayed,
          leading: const Icon(Icons.cleaning_services_outlined),
          title: Text(l10n.settingsDeletePlayedTitle),
          subtitle: Text(l10n.settingsDeletePlayedSubtitle(usage.playedCount)),
          onTap: canDeletePlayed
              ? () => unawaited(_confirmAndDelete(playedOnly: true))
              : null,
        ),
        ListTile(
          enabled: canDeleteAll,
          leading: Icon(
            Icons.delete_outline_rounded,
            color: canDeleteAll ? context.colors.error : null,
          ),
          title: Text(
            l10n.settingsDeleteAllTitle,
            style: canDeleteAll ? TextStyle(color: context.colors.error) : null,
          ),
          subtitle: Text(l10n.settingsDeleteAllSubtitle(usage.count)),
          onTap: canDeleteAll
              ? () => unawaited(_confirmAndDelete(playedOnly: false))
              : null,
        ),
      ],
    );
  }
}
