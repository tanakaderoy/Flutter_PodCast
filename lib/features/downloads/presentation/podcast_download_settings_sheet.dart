import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/player/presentation/speed_sheet.dart';
import 'package:podcast_core/podcast_core.dart';

/// Localized compact label for a [KeepLatestSetting] (`All`, `3 episodes`, ...).
String formatKeepLatestShort(
  AppLocalizations l10n,
  KeepLatestSetting setting,
) => l10n.settingsKeepLatestShort(setting.count ?? 0);

/// Localized full label for a [KeepLatestSetting] (`All episodes`, `Latest 3 episodes`, ...).
String formatKeepLatestValue(
  AppLocalizations l10n,
  KeepLatestSetting setting,
) => l10n.settingsKeepLatestValue(setting.count ?? 0);

/// Opens the bottom sheet for choosing the global keep-latest limit.
Future<void> showKeepLatestPickerSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      anchorPoint: foldAnchorPoint,
      isScrollControlled: true,
      builder: (_) => const _GlobalKeepLatestSheet(),
    );

class _GlobalKeepLatestSheet extends ConsumerWidget {
  const _GlobalKeepLatestSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final current = ref.watch(keepLatestDownloadsProvider);
    final selectedCode = current.count ?? 0;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.xl,
                0,
                Space.xl,
                Space.sm,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  l10n.settingsKeepLatestTitle,
                  style: context.text.titleLarge,
                ),
              ),
            ),
            RadioGroup<int>(
              groupValue: selectedCode,
              onChanged: (value) {
                if (value == null) return;
                unawaited(AppHaptics.selectionClick());
                final next = value <= 0
                    ? const KeepLatestSetting.all()
                    : KeepLatestSetting.count(value);
                unawaited(
                  ref.read(keepLatestDownloadsProvider.notifier).set(next),
                );
                Navigator.of(context).pop();
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final option in kKeepLatestSettings)
                    RadioListTile<int>(
                      value: option.count ?? 0,
                      title: Text(formatKeepLatestValue(l10n, option)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the bottom sheet to configure auto-download and keep-latest for
/// [podcast].
Future<void> showPodcastDownloadSettingsSheet(
  BuildContext context,
  Podcast podcast,
) => showModalBottomSheet<void>(
  context: context,
  anchorPoint: foldAnchorPoint,
  isScrollControlled: true,
  builder: (_) => _PodcastDownloadSettingsSheet(podcast: podcast),
);

enum _AutoDownloadChoice { useDefault, alwaysOn, alwaysOff }

class _PodcastDownloadSettingsSheet extends ConsumerWidget {
  const _PodcastDownloadSettingsSheet({required this.podcast});

  final Podcast podcast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final globalAuto = ref.watch(autoDownloadDefaultProvider);
    final globalKeep = ref.watch(keepLatestDownloadsProvider);
    final override = ref.watch(
      podcastDownloadSettingsProvider(podcast.feedUrl),
    );
    final repo = ref.read(podcastSettingsRepositoryProvider);

    final autoChoice = switch (override?.autoDownload) {
      null => _AutoDownloadChoice.useDefault,
      true => _AutoDownloadChoice.alwaysOn,
      false => _AutoDownloadChoice.alwaysOff,
    };

    // -1 = use default, 0 = keep all, >0 = keep latest N.
    final keepCode = switch (override?.keepLatest) {
      null => -1,
      KeepLatestSetting(count: null) => 0,
      KeepLatestSetting(:final count?) => count,
    };

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.xl,
                0,
                Space.xl,
                Space.xs,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  l10n.podcastSettingsTitle,
                  style: context.text.titleLarge,
                ),
              ),
            ),
            if (podcast.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.xl,
                  0,
                  Space.xl,
                  Space.md,
                ),
                child: Text(
                  podcast.title,
                  style: context.text.bodyMedium?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.xl,
                Space.sm,
                Space.xl,
                Space.xs,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  l10n.podcastSettingsAutoDownloadTitle,
                  style: context.text.titleSmall?.copyWith(
                    color: context.colors.primary,
                  ),
                ),
              ),
            ),
            RadioGroup<_AutoDownloadChoice>(
              groupValue: autoChoice,
              onChanged: (choice) {
                if (choice == null) return;
                unawaited(AppHaptics.selectionClick());
                final value = switch (choice) {
                  _AutoDownloadChoice.useDefault => null,
                  _AutoDownloadChoice.alwaysOn => true,
                  _AutoDownloadChoice.alwaysOff => false,
                };
                unawaited(repo.setAutoDownload(podcast.feedUrl, value));
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RadioListTile<_AutoDownloadChoice>(
                    value: _AutoDownloadChoice.useDefault,
                    title: Text(
                      l10n.podcastSettingsUseDefault(
                        globalAuto
                            ? l10n.autoDownloadRuleOn
                            : l10n.autoDownloadRuleOff,
                      ),
                    ),
                  ),
                  RadioListTile<_AutoDownloadChoice>(
                    value: _AutoDownloadChoice.alwaysOn,
                    title: Text(l10n.podcastSettingsAutoDownloadOn),
                  ),
                  RadioListTile<_AutoDownloadChoice>(
                    value: _AutoDownloadChoice.alwaysOff,
                    title: Text(l10n.podcastSettingsAutoDownloadOff),
                  ),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.xl,
                Space.md,
                Space.xl,
                Space.xs,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  l10n.podcastSettingsKeepLatestTitle,
                  style: context.text.titleSmall?.copyWith(
                    color: context.colors.primary,
                  ),
                ),
              ),
            ),
            RadioGroup<int>(
              groupValue: keepCode,
              onChanged: (code) {
                if (code == null) return;
                unawaited(AppHaptics.selectionClick());
                final KeepLatestSetting? value = switch (code) {
                  -1 => null,
                  <= 0 => const KeepLatestSetting.all(),
                  final int n => KeepLatestSetting.count(n),
                };
                unawaited(repo.setKeepLatest(podcast.feedUrl, value));
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RadioListTile<int>(
                    value: -1,
                    title: Text(
                      l10n.podcastSettingsUseDefault(
                        formatKeepLatestShort(l10n, globalKeep),
                      ),
                    ),
                  ),
                  for (final count in kKeepLatestCounts)
                    RadioListTile<int>(
                      value: count,
                      title: Text(
                        formatKeepLatestValue(
                          l10n,
                          KeepLatestSetting.count(count),
                        ),
                      ),
                    ),
                  RadioListTile<int>(
                    value: 0,
                    title: Text(l10n.podcastSettingsKeepLatestAll),
                  ),
                ],
              ),
            ),
            const Divider(),
            ShowSpeedTile(
              feedUrl: podcast.feedUrl,
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.xl,
                Space.md,
                Space.xl,
                0,
              ),
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.settingsDoneAction),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
