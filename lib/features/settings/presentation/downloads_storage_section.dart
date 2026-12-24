import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/settings/data/settings_providers.dart';
import 'package:pod_cast_app/features/settings/domain/download_storage_repository.dart';
import 'package:pod_cast_app/features/settings/presentation/format_storage_bytes.dart';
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
    final summary = ref.read(downloadStorageSummaryProvider).value;
    final count = playedOnly
        ? (summary?.playedDownloadedCount ?? 0)
        : (summary?.downloadedCount ?? 0);
    if (count == 0 || _busy) return;

    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);

    final confirmed = await showDialog<bool>(
      context: context,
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
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final repo = ref.read(downloadStorageRepositoryProvider);
      final deleted = playedOnly
          ? await repo.deletePlayedDownloads()
          : await repo.deleteAllDownloads();
      showAppSnackBar(
        messenger,
        l10n.settingsDownloadsDeletedSnack(deleted),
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
    final behavior = ref.watch(appBehaviorSettingsProvider);
    final summaryAsync = ref.watch(downloadStorageSummaryProvider);
    final summary = summaryAsync.value ?? DownloadStorageSummary.empty;
    final hasSummary = summaryAsync.hasValue;
    final canDeletePlayed =
        !_busy && hasSummary && summary.playedDownloadedCount > 0;
    final canDeleteAll = !_busy && hasSummary && summary.downloadedCount > 0;

    return SettingsSectionCard(
      title: l10n.settingsSectionDownloads,
      compact: widget.compact,
      children: [
        // #13 adds auto-download configuration above Wi-Fi-only.
        SwitchListTile(
          secondary: const Icon(Icons.wifi_rounded),
          title: Text(l10n.settingsDownloadWifiOnlyTitle),
          subtitle: Text(l10n.settingsDownloadWifiOnlySubtitle),
          value: behavior.downloadWifiOnly,
          onChanged: (value) {
            unawaited(AppHaptics.selectionClick());
            unawaited(
              ref
                  .read(appBehaviorSettingsProvider.notifier)
                  .setDownloadWifiOnly(value),
            );
          },
        ),
        ListTile(
          leading: const Icon(Icons.storage_rounded),
          title: Text(l10n.settingsStorageUsedTitle),
          subtitle: Text(
            hasSummary
                ? l10n.settingsStorageUsedValue(
                    formatStorageBytes(summary.totalBytes),
                    summary.downloadedCount,
                  )
                : l10n.commonLoading,
            style: const TextStyle(fontFeatures: tabular),
          ),
        ),
        ListTile(
          enabled: canDeletePlayed,
          leading: const Icon(Icons.cleaning_services_outlined),
          title: Text(l10n.settingsDeletePlayedTitle),
          subtitle: Text(
            l10n.settingsDeletePlayedSubtitle(summary.playedDownloadedCount),
          ),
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
          subtitle: Text(
            l10n.settingsDeleteAllSubtitle(summary.downloadedCount),
          ),
          onTap: canDeleteAll
              ? () => unawaited(_confirmAndDelete(playedOnly: false))
              : null,
        ),
      ],
    );
  }
}
